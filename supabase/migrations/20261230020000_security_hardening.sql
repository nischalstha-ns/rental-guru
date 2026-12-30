-- =====================================================
-- SECURITY HARDENING (2026-12-30 audit, round 2)
-- Idempotent / rerunnable. Apply AFTER
--   20261230000000_security_fixes.sql  AND
--   20261230010000_tenant_alerts.sql
-- (fresh projects: appended as PART 6 of SETUP-ALL-IN-ONE.sql).
-- No data is deleted or rewritten; existing rows keep working
-- except where a rule below intentionally blocks an actor.
--
-- Fixes:
--  1. Suspended / pending-review accounts kept full API access
--     (only the app UI blocked them). Restrictive RLS policies
--     now require an active profile for every table + private
--     storage writes. Own-profile SELECT stays allowed so the
--     account-status screen can load; service_role/SQL editor
--     bypass RLS as before, so an admin can still be restored.
--  2. Tenant invites: client-chosen weak tokens, far-future
--     expiry, and landlord-editable terms after sending
--     (bait-and-switch rent/property/email). Tokens must now be
--     >=16 alphanumerics, expiry <=30 days, terms immutable.
--     Email invites are visible/acceptable only by an account
--     whose email is CONFIRMED (registering with someone else's
--     email while confirmation is off no longer steals invites),
--     and only an active tenant-role account may accept.
--  3. Messages: any user could message any profile (spam).
--     Recipient must now be a related party (lease/application/
--     manager relation, i.e. can_view_profile) or admin, body
--     capped at 2000 chars.
--  4. Maintenance requests could target ANY property (fake
--     requests spamming a landlord). An active lease for that
--     property is now required.
--  5. generate_due_alerts() was callable by every signed-in
--     user and scanned/notified ALL users. Authenticated calls
--     are now scoped to the caller; cron/service_role stay global.
--  6. Input bounds in guard triggers (text lengths, lat/long,
--     money caps, document path/mime/size, avatar path ownership,
--     notification link_route shape) so direct API calls cannot
--     store unbounded or misplaced data.
--  7. document_type enum gains citizenship_back + live_face_photo
--     (the app already uploads both; inserts previously failed
--     after the storage upload, orphaning identity documents).
--  8. anon loses table grants (RLS already denied it; this is
--     defence in depth), audit_logs becomes read-only for
--     authenticated, trigger functions lose EXECUTE for clients.
-- =====================================================

ALTER TYPE public.document_type ADD VALUE IF NOT EXISTS 'citizenship_back';
ALTER TYPE public.document_type ADD VALUE IF NOT EXISTS 'live_face_photo';

-- -----------------------------------------------------
-- Helpers
-- -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_active_account()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT COALESCE(
         (SELECT account_status = 'active' FROM public.profiles
           WHERE id = auth.uid()), false) $$;

CREATE OR REPLACE FUNCTION public.email_is_confirmed()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT COALESCE(
         (SELECT email_confirmed_at IS NOT NULL FROM auth.users
           WHERE id = auth.uid()), false) $$;

-- Related party (same relation rules as profile visibility) with an
-- active account. Admins can message anyone via can_view_profile.
CREATE OR REPLACE FUNCTION public.can_message(p_recipient UUID)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT p_recipient IS NOT NULL
         AND p_recipient <> auth.uid()
         AND public.can_view_profile(p_recipient)
         AND EXISTS (SELECT 1 FROM public.profiles
                      WHERE id = p_recipient AND account_status = 'active') $$;

REVOKE EXECUTE ON FUNCTION public.is_active_account() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.email_is_confirmed() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.can_message(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_active_account() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.email_is_confirmed() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.can_message(UUID) TO authenticated, service_role;

-- -----------------------------------------------------
-- 1. Restrictive active-account policies
-- -----------------------------------------------------
DO $$
DECLARE v_table TEXT;
BEGIN
  -- profiles: SELECT stays (account-status screen); writes need active.
  DROP POLICY IF EXISTS "active_account_update" ON public.profiles;
  CREATE POLICY "active_account_update" ON public.profiles
    AS RESTRICTIVE FOR UPDATE TO authenticated
    USING (public.is_active_account())
    WITH CHECK (public.is_active_account());
  DROP POLICY IF EXISTS "active_account_delete" ON public.profiles;
  CREATE POLICY "active_account_delete" ON public.profiles
    AS RESTRICTIVE FOR DELETE TO authenticated
    USING (public.is_active_account());

  FOREACH v_table IN ARRAY ARRAY[
    'properties', 'properties_images', 'user_documents',
    'rental_applications', 'leases', 'payments',
    'maintenance_requests', 'audit_logs',
    'notifications', 'tenant_invites', 'messages']
  LOOP
    IF to_regclass('public.' || v_table) IS NULL THEN
      RAISE NOTICE 'table % not found; skipping active-account policy', v_table;
      CONTINUE;
    END IF;
    EXECUTE format('DROP POLICY IF EXISTS "active_account_all" ON public.%I', v_table);
    EXECUTE format(
      'CREATE POLICY "active_account_all" ON public.%I '
      'AS RESTRICTIVE FOR ALL TO authenticated '
      'USING (public.is_active_account()) '
      'WITH CHECK (public.is_active_account())', v_table);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon', v_table);
  END LOOP;
  EXECUTE 'REVOKE ALL ON public.profiles FROM anon';
END $$;

REVOKE INSERT, UPDATE, DELETE ON public.audit_logs FROM authenticated;

-- Private storage: suspended accounts cannot read/write documents or
-- avatars, nor write property images. Public property-image reads and
-- anon access are unchanged.
DROP POLICY IF EXISTS "storage_active_account_write" ON storage.objects;
CREATE POLICY "storage_active_account_write" ON storage.objects
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (public.is_active_account());
DROP POLICY IF EXISTS "storage_active_account_update" ON storage.objects;
CREATE POLICY "storage_active_account_update" ON storage.objects
  AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (public.is_active_account())
  WITH CHECK (public.is_active_account());
DROP POLICY IF EXISTS "storage_active_account_delete" ON storage.objects;
CREATE POLICY "storage_active_account_delete" ON storage.objects
  AS RESTRICTIVE FOR DELETE TO authenticated
  USING (public.is_active_account());
DROP POLICY IF EXISTS "storage_active_account_private_read" ON storage.objects;
CREATE POLICY "storage_active_account_private_read" ON storage.objects
  AS RESTRICTIVE FOR SELECT TO authenticated
  USING (bucket_id = 'property-images' OR public.is_active_account());

-- -----------------------------------------------------
-- 2. Guard-trigger input bounds (replace functions in place;
--    existing triggers keep pointing at them)
-- -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_profiles()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  -- Avatar must live in the profile owner's own storage folder.
  IF NEW.avatar_path IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.avatar_path IS DISTINCT FROM OLD.avatar_path)
     AND NEW.avatar_path NOT LIKE NEW.id::text || '/%' THEN
    RAISE EXCEPTION 'avatar_path must be inside the owner folder'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.phone IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.phone IS DISTINCT FROM OLD.phone)
     AND NEW.phone !~ '^[\d\s+()-]{7,20}$' THEN
    RAISE EXCEPTION 'invalid phone number' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.id <> auth.uid() OR NEW.role = 'admin'
       OR NEW.verification_status <> 'not_submitted'
       OR NEW.account_status <> 'active' THEN
      RAISE EXCEPTION 'profile creation may not set privileged fields' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF OLD.id <> auth.uid()
       OR NEW.id IS DISTINCT FROM OLD.id
       OR NEW.role IS DISTINCT FROM OLD.role
       OR NEW.verification_status IS DISTINCT FROM OLD.verification_status
       OR NEW.account_status IS DISTINCT FROM OLD.account_status
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'role/verification/account status are admin-managed' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_properties()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF char_length(COALESCE(NEW.description, '')) > 10000
     OR char_length(COALESCE(NEW.address_line, '')) > 1000
     OR char_length(COALESCE(NEW.rejection_reason, '')) > 2000
     OR (NEW.latitude IS NOT NULL AND (NEW.latitude < -90 OR NEW.latitude > 90))
     OR (NEW.longitude IS NOT NULL AND (NEW.longitude < -180 OR NEW.longitude > 180))
     OR COALESCE(NEW.bedrooms, 0) > 100
     OR COALESCE(NEW.bathrooms, 0) > 100
     OR COALESCE(NEW.area_sq_ft, 0) < 0 OR COALESCE(NEW.area_sq_ft, 0) > 10000000
     OR NEW.monthly_rent > 100000000 OR NEW.security_deposit > 100000000 THEN
    RAISE EXCEPTION 'property field out of range' USING ERRCODE = '42501';
  END IF;
  IF NEW.assigned_manager_id IS NOT NULL
     AND NOT public.profile_has_role(NEW.assigned_manager_id, 'property_manager') THEN
    RAISE EXCEPTION 'assigned manager must have property_manager role' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.landlord_id <> auth.uid()
       OR NEW.verification_status <> 'pending'
       OR NEW.rejection_reason IS NOT NULL THEN
      RAISE EXCEPTION 'new properties start pending verification' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NEW.landlord_id IS DISTINCT FROM OLD.landlord_id
       OR NEW.verification_status IS DISTINCT FROM OLD.verification_status
       OR NEW.rejection_reason IS DISTINCT FROM OLD.rejection_reason
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
      RAISE EXCEPTION 'property verification is admin-managed' USING ERRCODE = '42501';
    END IF;
    IF auth.uid() = OLD.assigned_manager_id AND auth.uid() <> OLD.landlord_id THEN
      IF NEW.assigned_manager_id IS DISTINCT FROM OLD.assigned_manager_id
         OR NEW.monthly_rent IS DISTINCT FROM OLD.monthly_rent
         OR NEW.security_deposit IS DISTINCT FROM OLD.security_deposit THEN
        RAISE EXCEPTION 'managers may not change rent, deposit or assignment' USING ERRCODE = '42501';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_user_documents()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF public.is_privileged_actor() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NOT public.is_admin() AND (NEW.user_id <> auth.uid()
       OR NEW.verification_status <> 'pending'
       OR NEW.rejection_reason IS NOT NULL
       OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL) THEN
      RAISE EXCEPTION 'documents start pending review' USING ERRCODE = '42501';
    END IF;
    -- Metadata must describe an object in the owner's private folder.
    IF NEW.file_path NOT LIKE NEW.user_id::text || '/%'
       OR NEW.file_path LIKE '%..%'
       OR NEW.mime_type NOT IN ('application/pdf', 'image/jpeg', 'image/png')
       OR NEW.file_size <= 0 OR NEW.file_size > 10485760 THEN
      RAISE EXCEPTION 'invalid document file metadata' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NOT public.is_admin() THEN
      RAISE EXCEPTION 'document review is admin-only' USING ERRCODE = '42501';
    END IF;
    IF NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.file_path IS DISTINCT FROM OLD.file_path THEN
      RAISE EXCEPTION 'document owner/file is immutable' USING ERRCODE = '42501';
    END IF;
    IF NEW.verification_status IS DISTINCT FROM OLD.verification_status THEN
      NEW.reviewed_by := auth.uid();
      NEW.reviewed_at := now();
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_rental_applications()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE v_is_property_party boolean;
BEGIN
  IF char_length(COALESCE(NEW.message, '')) > 2000 THEN
    RAISE EXCEPTION 'application message too long' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.tenant_id <> auth.uid() OR NEW.status <> 'pending'
       OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL THEN
      RAISE EXCEPTION 'applications start pending' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.property_id IS DISTINCT FROM OLD.property_id
     OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'application parties are immutable' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() = OLD.tenant_id THEN
    IF NEW.reviewed_by IS DISTINCT FROM OLD.reviewed_by
       OR NEW.reviewed_at IS DISTINCT FROM OLD.reviewed_at
       OR NOT (NEW.status = OLD.status
               OR (OLD.status IN ('pending', 'under_review') AND NEW.status = 'withdrawn')) THEN
      RAISE EXCEPTION 'tenants may only edit or withdraw an open application' USING ERRCODE = '42501';
    END IF;
  ELSE
    SELECT EXISTS (SELECT 1 FROM public.properties p
                   WHERE p.id = OLD.property_id
                     AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid()))
      INTO v_is_property_party;
    IF NOT v_is_property_party THEN
      RAISE EXCEPTION 'only the property landlord/manager may review' USING ERRCODE = '42501';
    END IF;
    IF NEW.message IS DISTINCT FROM OLD.message
       OR NEW.preferred_move_in_date IS DISTINCT FROM OLD.preferred_move_in_date
       OR NOT (NEW.status = OLD.status
               OR (OLD.status = 'pending' AND NEW.status IN ('under_review', 'approved', 'rejected'))
               OR (OLD.status = 'under_review' AND NEW.status IN ('approved', 'rejected'))) THEN
      RAISE EXCEPTION 'invalid application review transition' USING ERRCODE = '42501';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status THEN
      NEW.reviewed_by := auth.uid();
      NEW.reviewed_at := now();
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_leases()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF (NEW.start_date IS NOT NULL AND NEW.end_date IS NOT NULL
        AND NEW.end_date < NEW.start_date)
     OR NEW.monthly_rent > 100000000 OR NEW.security_deposit > 100000000
     OR (NEW.lease_document_path IS NOT NULL
         AND NEW.lease_document_path NOT LIKE NEW.landlord_id::text || '/%') THEN
    RAISE EXCEPTION 'lease field out of range' USING ERRCODE = '42501';
  END IF;
  IF NEW.manager_id IS NOT NULL
     AND NOT public.profile_has_role(NEW.manager_id, 'property_manager') THEN
    RAISE EXCEPTION 'lease manager must have property_manager role' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.landlord_id <> auth.uid()
       OR NOT EXISTS (SELECT 1 FROM public.properties p
                      WHERE p.id = NEW.property_id AND p.landlord_id = auth.uid()) THEN
      RAISE EXCEPTION 'leases may only be created by the property landlord' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.property_id IS DISTINCT FROM OLD.property_id
     OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
     OR NEW.landlord_id IS DISTINCT FROM OLD.landlord_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'lease parties are immutable' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() = OLD.manager_id AND auth.uid() <> OLD.landlord_id THEN
    IF NEW.manager_id IS DISTINCT FROM OLD.manager_id
       OR NEW.monthly_rent IS DISTINCT FROM OLD.monthly_rent
       OR NEW.security_deposit IS DISTINCT FROM OLD.security_deposit
       OR NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'managers may not change lease money, status or assignment' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_payments()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE v_landlord UUID; v_rent NUMERIC; v_deposit NUMERIC;
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    SELECT l.monthly_rent, l.security_deposit INTO v_rent, v_deposit
      FROM public.leases l WHERE l.id = NEW.lease_id;
    -- Sanity cap: at most a year of rent + deposit in one record, and a
    -- due date within a year either way (client records "today").
    IF NEW.tenant_id <> auth.uid()
       OR NEW.payment_status <> 'pending'
       OR NEW.paid_at IS NOT NULL
       OR NEW.amount > COALESCE(v_rent, 0) * 12 + COALESCE(v_deposit, 0)
       OR NEW.due_date < CURRENT_DATE - 366
       OR NEW.due_date > CURRENT_DATE + 366
       OR NOT EXISTS (SELECT 1 FROM public.leases l
                      WHERE l.id = NEW.lease_id AND l.tenant_id = auth.uid()
                        AND l.status <> 'terminated') THEN
      RAISE EXCEPTION 'tenant payments start pending on their own lease' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.lease_id IS DISTINCT FROM OLD.lease_id
     OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.payment_type IS DISTINCT FROM OLD.payment_type
     OR NEW.due_date IS DISTINCT FROM OLD.due_date
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'payment amount/lease/tenant are immutable' USING ERRCODE = '42501';
  END IF;
  SELECT l.landlord_id INTO v_landlord FROM public.leases l WHERE l.id = OLD.lease_id;
  IF auth.uid() = OLD.tenant_id THEN
    IF OLD.payment_status <> 'pending'
       OR NEW.payment_status IS DISTINCT FROM OLD.payment_status
       OR NEW.paid_at IS DISTINCT FROM OLD.paid_at THEN
      RAISE EXCEPTION 'tenants may not change payment status' USING ERRCODE = '42501';
    END IF;
  ELSIF auth.uid() = v_landlord THEN
    IF NOT (NEW.payment_status = OLD.payment_status
            OR (OLD.payment_status = 'pending'  AND NEW.payment_status IN ('paid', 'partial', 'overdue'))
            OR (OLD.payment_status = 'partial'  AND NEW.payment_status IN ('paid', 'overdue', 'refunded'))
            OR (OLD.payment_status = 'overdue'  AND NEW.payment_status IN ('paid', 'partial'))
            OR (OLD.payment_status = 'paid'     AND NEW.payment_status = 'refunded')) THEN
      RAISE EXCEPTION 'invalid payment status transition' USING ERRCODE = '42501';
    END IF;
    IF NEW.payment_status IN ('paid', 'partial') AND NEW.paid_at IS NULL THEN
      NEW.paid_at := now();
    ELSIF NEW.payment_status IN ('pending', 'overdue') THEN
      NEW.paid_at := NULL;
    END IF;
  ELSE
    RAISE EXCEPTION 'only the lease landlord may confirm payments' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.guard_maintenance_requests()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF char_length(NEW.description) > 5000 THEN
    RAISE EXCEPTION 'maintenance description too long' USING ERRCODE = '42501';
  END IF;
  IF NEW.assigned_manager_id IS NOT NULL
     AND NOT public.profile_has_role(NEW.assigned_manager_id, 'property_manager') THEN
    RAISE EXCEPTION 'assigned manager must have property_manager role' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    -- Only the tenant of an active lease for this property may open a
    -- request (previously any tenant could target any property).
    IF NEW.tenant_id <> auth.uid() OR NEW.status <> 'open'
       OR NEW.assigned_manager_id IS NOT NULL
       OR NOT EXISTS (SELECT 1 FROM public.leases l
                      WHERE l.property_id = NEW.property_id
                        AND l.tenant_id = auth.uid()
                        AND l.status = 'active') THEN
      RAISE EXCEPTION 'requests need an active lease for the property'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.property_id IS DISTINCT FROM OLD.property_id
     OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'request parties are immutable' USING ERRCODE = '42501';
  END IF;
  IF auth.uid() = OLD.tenant_id THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       OR NEW.assigned_manager_id IS DISTINCT FROM OLD.assigned_manager_id THEN
      RAISE EXCEPTION 'tenants may not change request status/assignment' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NEW.title IS DISTINCT FROM OLD.title
       OR NEW.description IS DISTINCT FROM OLD.description
       OR NEW.priority IS DISTINCT FROM OLD.priority THEN
      RAISE EXCEPTION 'landlord/manager may not edit request content' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- Property images metadata guard (no guard existed before).
CREATE OR REPLACE FUNCTION public.guard_properties_images()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF NEW.mime_type NOT IN ('image/jpeg', 'image/png', 'image/webp')
     OR NEW.sort_order < 0 OR NEW.sort_order > 1000
     OR char_length(NEW.file_path) > 1000
     OR NEW.file_path LIKE '%..%'
     OR NEW.file_path LIKE 'http%' THEN
    RAISE EXCEPTION 'invalid property image metadata' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS properties_images_guard ON public.properties_images;
CREATE TRIGGER properties_images_guard BEFORE INSERT OR UPDATE
  ON public.properties_images
  FOR EACH ROW EXECUTE FUNCTION public.guard_properties_images();

-- -----------------------------------------------------
-- 3. Notifications / messages / invites guards + policies
--    (only when tenant_alerts was applied)
-- -----------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.notifications') IS NOT NULL THEN
    EXECUTE $f$
      CREATE OR REPLACE FUNCTION public.guard_notifications()
      RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $g$
      BEGIN
        IF char_length(NEW.title) > 500 OR char_length(NEW.body) > 5000
           OR char_length(COALESCE(NEW.type, '')) > 50
           OR (NEW.link_route IS NOT NULL
               AND NEW.link_route !~ '^/[a-z0-9][a-z0-9/_-]*$') THEN
          RAISE EXCEPTION 'invalid notification content' USING ERRCODE = '42501';
        END IF;
        IF TG_OP = 'INSERT' THEN
          RETURN NEW;
        END IF;
        IF public.is_privileged_actor() OR public.is_admin() THEN
          RETURN NEW;
        END IF;
        IF NEW.id IS DISTINCT FROM OLD.id
           OR NEW.user_id IS DISTINCT FROM OLD.user_id
           OR NEW.title IS DISTINCT FROM OLD.title
           OR NEW.body IS DISTINCT FROM OLD.body
           OR NEW.type IS DISTINCT FROM OLD.type
           OR NEW.link_route IS DISTINCT FROM OLD.link_route
           OR NEW.dedupe_key IS DISTINCT FROM OLD.dedupe_key
           OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
          RAISE EXCEPTION 'owners may only mark a notification read/unread'
            USING ERRCODE = '42501';
        END IF;
        RETURN NEW;
      END $g$ $f$;
    EXECUTE 'DROP TRIGGER IF EXISTS notifications_guard ON public.notifications';
    EXECUTE 'CREATE TRIGGER notifications_guard BEFORE INSERT OR UPDATE '
            'ON public.notifications FOR EACH ROW '
            'EXECUTE FUNCTION public.guard_notifications()';
  END IF;

  IF to_regclass('public.messages') IS NOT NULL THEN
    EXECUTE $f$
      CREATE OR REPLACE FUNCTION public.guard_messages()
      RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $g$
      BEGIN
        IF char_length(NEW.body) > 2000 THEN
          RAISE EXCEPTION 'message too long' USING ERRCODE = '42501';
        END IF;
        IF TG_OP = 'INSERT' THEN
          RETURN NEW;
        END IF;
        IF public.is_privileged_actor() OR public.is_admin() THEN
          RETURN NEW;
        END IF;
        IF NEW.id IS DISTINCT FROM OLD.id
           OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
           OR NEW.recipient_id IS DISTINCT FROM OLD.recipient_id
           OR NEW.body IS DISTINCT FROM OLD.body
           OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
          RAISE EXCEPTION 'recipients may only mark a message read/unread'
            USING ERRCODE = '42501';
        END IF;
        IF NEW.is_read AND NOT OLD.is_read THEN
          NEW.read_at := now();
        ELSIF NOT NEW.is_read THEN
          NEW.read_at := NULL;
        END IF;
        RETURN NEW;
      END $g$ $f$;
    EXECUTE 'DROP TRIGGER IF EXISTS messages_guard ON public.messages';
    EXECUTE 'CREATE TRIGGER messages_guard BEFORE INSERT OR UPDATE '
            'ON public.messages FOR EACH ROW '
            'EXECUTE FUNCTION public.guard_messages()';
    EXECUTE 'DROP POLICY IF EXISTS "messages_insert_sender" ON public.messages';
    EXECUTE 'CREATE POLICY "messages_insert_sender" ON public.messages '
            'FOR INSERT TO authenticated '
            'WITH CHECK (sender_id = auth.uid() AND is_read = false '
            'AND read_at IS NULL AND char_length(body) <= 2000 '
            'AND public.can_message(recipient_id))';
  END IF;

  IF to_regclass('public.tenant_invites') IS NOT NULL THEN
    EXECUTE $f$
      CREATE OR REPLACE FUNCTION public.guard_tenant_invites()
      RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $g$
      BEGIN
        IF public.is_privileged_actor() OR public.is_admin() THEN
          RETURN NEW;
        END IF;
        IF TG_OP = 'INSERT' THEN
          IF NEW.landlord_id <> auth.uid()
             OR NEW.status <> 'pending'
             OR NEW.accepted_by IS NOT NULL
             OR NEW.accepted_at IS NOT NULL
             OR NEW.token !~ '^[A-Za-z0-9]{16,128}$'
             OR NEW.expires_at <= now()
             OR NEW.expires_at > now() + interval '30 days'
             OR char_length(COALESCE(NEW.email, '')) > 254
             OR char_length(COALESCE(NEW.phone, '')) > 20
             OR char_length(COALESCE(NEW.tenant_name, '')) > 255 THEN
            RAISE EXCEPTION 'invalid invite (token >=16 chars, expiry <=30 days)'
              USING ERRCODE = '42501';
          END IF;
          RETURN NEW;
        END IF;
        -- Terms are immutable once sent; only revoke/expire a pending invite.
        IF NEW.landlord_id IS DISTINCT FROM OLD.landlord_id
           OR NEW.property_id IS DISTINCT FROM OLD.property_id
           OR NEW.email IS DISTINCT FROM OLD.email
           OR NEW.phone IS DISTINCT FROM OLD.phone
           OR NEW.tenant_name IS DISTINCT FROM OLD.tenant_name
           OR NEW.token IS DISTINCT FROM OLD.token
           OR NEW.monthly_rent IS DISTINCT FROM OLD.monthly_rent
           OR NEW.security_deposit IS DISTINCT FROM OLD.security_deposit
           OR NEW.start_date IS DISTINCT FROM OLD.start_date
           OR NEW.end_date IS DISTINCT FROM OLD.end_date
           OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
           OR NEW.accepted_by IS DISTINCT FROM OLD.accepted_by
           OR NEW.accepted_at IS DISTINCT FROM OLD.accepted_at
           OR NEW.created_at IS DISTINCT FROM OLD.created_at
           OR NOT (NEW.status = OLD.status
                   OR (OLD.status = 'pending' AND NEW.status IN ('revoked', 'expired'))) THEN
          RAISE EXCEPTION 'invite terms are immutable; only revoking/expiring is allowed'
            USING ERRCODE = '42501';
        END IF;
        RETURN NEW;
      END $g$ $f$;
    EXECUTE 'DROP POLICY IF EXISTS "tenant_invites_select_parties" ON public.tenant_invites';
    EXECUTE 'CREATE POLICY "tenant_invites_select_parties" ON public.tenant_invites '
            'FOR SELECT TO authenticated '
            'USING (landlord_id = auth.uid() OR accepted_by = auth.uid() '
            'OR (email IS NOT NULL AND public.email_is_confirmed() '
            'AND lower(email) = lower(COALESCE(auth.jwt() ->> ''email'', ''''))))';
    EXECUTE 'DROP POLICY IF EXISTS "tenant_invites_insert_landlord" ON public.tenant_invites';
    EXECUTE 'CREATE POLICY "tenant_invites_insert_landlord" ON public.tenant_invites '
            'FOR INSERT TO authenticated '
            'WITH CHECK (landlord_id = auth.uid() AND status = ''pending'' '
            'AND accepted_by IS NULL AND accepted_at IS NULL '
            'AND public.current_user_role() IN (''landlord'', ''admin'') '
            'AND EXISTS (SELECT 1 FROM public.properties p '
            'WHERE p.id = tenant_invites.property_id '
            'AND p.landlord_id = auth.uid()))';
  END IF;
END $$;

-- Applications only to approved AND available properties; maintenance
-- insert policy mirrors the guard (active lease required).
DROP POLICY IF EXISTS "applications_insert_tenant_pending" ON public.rental_applications;
CREATE POLICY "applications_insert_tenant_pending" ON public.rental_applications
  FOR INSERT TO authenticated
  WITH CHECK (tenant_id = auth.uid() AND public.current_user_role() = 'tenant'
              AND status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL
              AND char_length(COALESCE(message, '')) <= 2000
              AND EXISTS (SELECT 1 FROM public.properties p
                          WHERE p.id = rental_applications.property_id
                            AND p.verification_status = 'approved'
                            AND p.availability_status = 'available'));

DROP POLICY IF EXISTS "maintenance_insert_tenant_open" ON public.maintenance_requests;
CREATE POLICY "maintenance_insert_tenant_open" ON public.maintenance_requests
  FOR INSERT TO authenticated
  WITH CHECK (tenant_id = auth.uid() AND status = 'open'
              AND assigned_manager_id IS NULL
              AND EXISTS (SELECT 1 FROM public.leases l
                          WHERE l.property_id = maintenance_requests.property_id
                            AND l.tenant_id = auth.uid()
                            AND l.status = 'active'));

-- -----------------------------------------------------
-- 4. notify_user: validate/truncate so a bad link or long text
--    can never break the business transaction that triggered it
-- -----------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public.notify_user(uuid,text,text,text,text,text)') IS NOT NULL THEN
    EXECUTE $f$
      CREATE OR REPLACE FUNCTION public.notify_user(
          p_user_id UUID, p_type TEXT, p_title TEXT,
          p_body TEXT DEFAULT '', p_link_route TEXT DEFAULT NULL,
          p_dedupe_key TEXT DEFAULT NULL)
      RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
      SET search_path = public, pg_temp AS $g$
      BEGIN
        IF p_user_id IS NULL
           OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
          RETURN false;
        END IF;
        INSERT INTO public.notifications (user_id, type, title, body, link_route, dedupe_key)
        VALUES (p_user_id,
                left(COALESCE(NULLIF(btrim(p_type), ''), 'general'), 50),
                left(p_title, 200),
                left(COALESCE(p_body, ''), 2000),
                CASE WHEN p_link_route ~ '^/[a-z0-9][a-z0-9/_-]*$'
                     THEN p_link_route ELSE NULL END,
                CASE WHEN p_dedupe_key IS NULL THEN NULL
                     ELSE p_dedupe_key || ':' || p_user_id::text END)
        ON CONFLICT (dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;
        RETURN FOUND;
      END $g$ $f$;
  END IF;
END $$;

-- -----------------------------------------------------
-- 5. accept_tenant_invite: active tenant + confirmed email
-- -----------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.tenant_invites') IS NULL THEN
    RAISE NOTICE 'tenant_invites not found; skipping accept_tenant_invite hardening';
    RETURN;
  END IF;
  EXECUTE $f$
    CREATE OR REPLACE FUNCTION public.accept_tenant_invite(p_token TEXT)
    RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public, pg_temp AS $g$
    DECLARE
      v_uid UUID := auth.uid();
      v_invite public.tenant_invites%ROWTYPE;
      v_auth_email TEXT;
      v_manager UUID;
      v_prop_rent NUMERIC(12, 2);
      v_prop_deposit NUMERIC(12, 2);
      v_title TEXT;
      v_lease_id UUID;
    BEGIN
      IF v_uid IS NULL THEN
        RAISE EXCEPTION 'authentication required' USING ERRCODE = '28000';
      END IF;
      IF p_token IS NULL OR btrim(p_token) = '' OR char_length(p_token) > 128 THEN
        RAISE EXCEPTION 'invite token is required' USING ERRCODE = '22023';
      END IF;
      IF NOT public.is_active_account() THEN
        RAISE EXCEPTION 'your account is not active' USING ERRCODE = '42501';
      END IF;
      IF NOT EXISTS (SELECT 1 FROM public.profiles
                      WHERE id = v_uid AND role = 'tenant') THEN
        RAISE EXCEPTION 'sign in with a tenant account to accept an invite'
          USING ERRCODE = '42501';
      END IF;

      SELECT * INTO v_invite FROM public.tenant_invites
       WHERE token = btrim(p_token) FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'invite not found' USING ERRCODE = 'P0002';
      END IF;
      IF v_invite.status <> 'pending' THEN
        RAISE EXCEPTION 'invite is no longer pending (status: %)', v_invite.status
          USING ERRCODE = '55000';
      END IF;
      IF v_invite.expires_at <= now() THEN
        RAISE EXCEPTION 'invite has expired' USING ERRCODE = '55000';
      END IF;
      IF v_invite.landlord_id = v_uid THEN
        RAISE EXCEPTION 'the landlord cannot accept their own invite'
          USING ERRCODE = '42501';
      END IF;

      -- Email invites: only the confirmed owner of that email may accept.
      IF v_invite.email IS NOT NULL AND btrim(v_invite.email) <> '' THEN
        SELECT email INTO v_auth_email FROM auth.users
         WHERE id = v_uid AND email_confirmed_at IS NOT NULL;
        IF v_auth_email IS NULL
           OR lower(v_auth_email) <> lower(btrim(v_invite.email)) THEN
          RAISE EXCEPTION 'this invite was sent to a different email address'
            USING ERRCODE = '42501';
        END IF;
      END IF;

      SELECT assigned_manager_id, monthly_rent, security_deposit, title
        INTO v_manager, v_prop_rent, v_prop_deposit, v_title
        FROM public.properties WHERE id = v_invite.property_id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'invited property no longer exists' USING ERRCODE = 'P0002';
      END IF;

      INSERT INTO public.leases (
          property_id, tenant_id, landlord_id, manager_id,
          start_date, end_date, monthly_rent, security_deposit, status)
      VALUES (
          v_invite.property_id, v_uid, v_invite.landlord_id, v_manager,
          COALESCE(v_invite.start_date, CURRENT_DATE), v_invite.end_date,
          COALESCE(v_invite.monthly_rent, v_prop_rent),
          COALESCE(v_invite.security_deposit, v_prop_deposit),
          'active')
      RETURNING id INTO v_lease_id;

      UPDATE public.tenant_invites
         SET status = 'accepted', accepted_by = v_uid, accepted_at = now()
       WHERE id = v_invite.id;

      PERFORM public.notify_user(v_uid, 'lease_created',
        'Lease created',
        'Your lease for "' || COALESCE(v_title, 'a property')
          || '" is now active. Welcome!',
        '/dashboard', 'lease:' || v_lease_id || ':created');
      PERFORM public.notify_user(v_invite.landlord_id, 'lease_created',
        'Lease created',
        'Your tenant invite for "' || COALESCE(v_title, 'your property')
          || '" was accepted; the lease is now active.',
        '/landlord/leases', 'lease:' || v_lease_id || ':created');

      RETURN v_lease_id;
    END $g$ $f$;
  EXECUTE 'REVOKE EXECUTE ON FUNCTION public.accept_tenant_invite(TEXT) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public.accept_tenant_invite(TEXT) TO authenticated, service_role';
END $$;

-- -----------------------------------------------------
-- 6. generate_due_alerts: authenticated = own alerts only;
--    cron / service_role / SQL editor = global
-- -----------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public.generate_due_alerts()') IS NULL THEN
    RAISE NOTICE 'generate_due_alerts not found; skipping';
    RETURN;
  END IF;
  EXECUTE $f$
    CREATE OR REPLACE FUNCTION public.generate_due_alerts()
    RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
    SET search_path = public, pg_temp AS $g$
    DECLARE
      r RECORD;
      v_count integer := 0;
      v_uid UUID := auth.uid();
      -- NOTE: not is_privileged_actor() -- inside this SECURITY DEFINER
      -- function current_user is the owner, which would make every
      -- caller look privileged. auth.uid()/auth.role() still describe
      -- the real caller (both NULL for cron / SQL editor).
      v_all boolean := auth.uid() IS NULL
                       OR COALESCE(auth.role() = 'service_role', false);
    BEGIN
      IF NOT v_all AND NOT public.is_active_account() THEN
        RETURN 0;
      END IF;

      FOR r IN
        SELECT pay.id, pay.tenant_id, pay.amount, pay.due_date, prop.title
          FROM public.payments pay
          JOIN public.leases l ON l.id = pay.lease_id
          JOIN public.properties prop ON prop.id = l.property_id
         WHERE pay.payment_type = 'rent'
           AND pay.payment_status IN ('pending', 'partial')
           AND l.status = 'active'
           AND pay.due_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 3
           AND (v_all OR pay.tenant_id = v_uid)
      LOOP
        IF public.notify_user(r.tenant_id, 'rent_due_soon',
             'Rent due soon',
             'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
               || '" is due on ' || r.due_date || '.',
             '/payments', 'rent_due:' || r.id || ':' || r.due_date) THEN
          v_count := v_count + 1;
        END IF;
      END LOOP;

      FOR r IN
        SELECT pay.id, pay.tenant_id, pay.amount, pay.due_date,
               l.landlord_id, prop.title
          FROM public.payments pay
          JOIN public.leases l ON l.id = pay.lease_id
          JOIN public.properties prop ON prop.id = l.property_id
         WHERE pay.payment_type = 'rent'
           AND l.status = 'active'
           AND (pay.payment_status = 'overdue'
                OR (pay.payment_status IN ('pending', 'partial')
                    AND pay.due_date < CURRENT_DATE))
           AND (v_all OR pay.tenant_id = v_uid OR l.landlord_id = v_uid)
      LOOP
        IF (v_all OR r.tenant_id = v_uid)
           AND public.notify_user(r.tenant_id, 'payment_overdue',
             'Rent overdue',
             'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
               || '" was due on ' || r.due_date || ' and is overdue.',
             '/payments', 'payment:' || r.id || ':overdue:' || r.due_date) THEN
          v_count := v_count + 1;
        END IF;
        IF r.landlord_id IS DISTINCT FROM r.tenant_id
           AND (v_all OR r.landlord_id = v_uid)
           AND public.notify_user(r.landlord_id, 'payment_overdue',
             'Rent overdue',
             'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
               || '" was due on ' || r.due_date || ' and is overdue.',
             '/landlord/payments', 'payment:' || r.id || ':overdue:' || r.due_date) THEN
          v_count := v_count + 1;
        END IF;
      END LOOP;

      FOR r IN
        SELECT l.id, l.tenant_id, l.landlord_id, l.end_date, prop.title,
               CASE WHEN l.end_date <= CURRENT_DATE + 7 THEN 7 ELSE 30 END AS threshold
          FROM public.leases l
          JOIN public.properties prop ON prop.id = l.property_id
         WHERE l.status = 'active'
           AND l.end_date IS NOT NULL
           AND l.end_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30
           AND (v_all OR l.tenant_id = v_uid OR l.landlord_id = v_uid)
      LOOP
        IF (v_all OR r.tenant_id = v_uid)
           AND public.notify_user(r.tenant_id, 'lease_expiring',
             'Lease expiring soon',
             'Your lease for "' || COALESCE(r.title, 'your property')
               || '" ends on ' || r.end_date || ' (within ' || r.threshold
               || ' days). Talk to your landlord about renewal.',
             '/dashboard',
             'lease_expiry:' || r.id || ':' || r.threshold || ':' || r.end_date) THEN
          v_count := v_count + 1;
        END IF;
        IF r.landlord_id IS DISTINCT FROM r.tenant_id
           AND (v_all OR r.landlord_id = v_uid)
           AND public.notify_user(r.landlord_id, 'lease_expiring',
             'Lease expiring soon',
             'The lease for "' || COALESCE(r.title, 'your property')
               || '" ends on ' || r.end_date || ' (within ' || r.threshold
               || ' days).',
             '/landlord/leases',
             'lease_expiry:' || r.id || ':' || r.threshold || ':' || r.end_date) THEN
          v_count := v_count + 1;
        END IF;
      END LOOP;

      RETURN v_count;
    END $g$ $f$;
END $$;

-- -----------------------------------------------------
-- 7. Trigger functions are not client-callable
-- -----------------------------------------------------
DO $$
DECLARE v_fn TEXT;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[
    'guard_profiles()', 'guard_properties()', 'guard_user_documents()',
    'guard_rental_applications()', 'guard_leases()', 'guard_payments()',
    'guard_maintenance_requests()', 'guard_properties_images()',
    'guard_notifications()', 'guard_messages()', 'guard_tenant_invites()',
    'handle_new_user()', 'log_audit_event()']
  LOOP
    IF to_regprocedure('public.' || v_fn) IS NOT NULL THEN
      EXECUTE format(
        'REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated',
        v_fn);
    END IF;
  END LOOP;
END $$;
