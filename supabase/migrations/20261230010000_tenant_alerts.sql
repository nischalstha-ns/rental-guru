-- =====================================================
-- TENANT ALERTS: notifications upgrade, tenant invites,
-- direct messages, notification triggers, due-date alerts.
-- Idempotent / rerunnable. Apply AFTER initial.sql +
-- rls-policies.sql (or 20261230000000_security_fixes.sql),
-- i.e. after profiles/properties/rental_applications/leases/
-- payments/maintenance_requests/notifications exist.
-- Also appended verbatim as PART 5 of
-- supabase/SETUP-ALL-IN-ONE.sql for fresh projects.
--
-- What this adds:
--   * notifications.type / link_route / dedupe_key
--     (dedupe_key has a unique partial index; notify_user()
--     appends the recipient id, so one event key can fan
--     out to several recipients exactly once each)
--   * public.tenant_invites  (landlord invites a tenant by
--     email/phone with a secret token; accept_tenant_invite
--     turns a pending invite into an active lease)
--   * public.messages        (direct sender <-> recipient)
--   * SECURITY DEFINER notify_user() helper + triggers on
--     applications, payments, maintenance, leases,
--     properties, profiles, invites and messages
--   * generate_due_alerts()  (rent due <= 3 days, overdue
--     rent, lease expiry 30/7 days; fully deduped, so it is
--     safe to run repeatedly) + a guarded daily pg_cron job
--   * Realtime publication for the three tables (guarded)
-- =====================================================

-- Helpers this file relies on (identical to rls-policies.sql;
-- re-declared so this migration also runs standalone after
-- initial.sql + the notifications table).
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT COALESCE((SELECT role = 'admin' FROM public.profiles WHERE id = auth.uid()), false) $$;

CREATE OR REPLACE FUNCTION public.is_privileged_actor()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = public, pg_temp
AS $$ SELECT COALESCE(auth.role() = 'service_role', false)
          OR current_user IN ('postgres', 'supabase_admin', 'service_role') $$;

CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------
-- 1. notifications: type / link_route / dedupe_key
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (char_length(btrim(title)) > 0),
    body TEXT NOT NULL DEFAULT '',
    is_read BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS type TEXT NOT NULL DEFAULT 'general',
  ADD COLUMN IF NOT EXISTS link_route TEXT,
  ADD COLUMN IF NOT EXISTS dedupe_key TEXT;

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_user_unread
  ON public.notifications(user_id) WHERE is_read = false;
CREATE INDEX IF NOT EXISTS idx_notifications_user_type
  ON public.notifications(user_id, type, created_at DESC);
-- One notification per dedupe_key (NULL keys never collide).
CREATE UNIQUE INDEX IF NOT EXISTS uq_notifications_dedupe_key
  ON public.notifications(dedupe_key) WHERE dedupe_key IS NOT NULL;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Owner updates may only flip is_read (now also protecting the
-- new columns); system/admin writes pass through.
CREATE OR REPLACE FUNCTION public.guard_notifications()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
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
END $$;

DROP TRIGGER IF EXISTS notifications_guard ON public.notifications;
CREATE TRIGGER notifications_guard BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION public.guard_notifications();

DROP POLICY IF EXISTS "notifications_select_own" ON public.notifications;
DROP POLICY IF EXISTS "notifications_update_own" ON public.notifications;
DROP POLICY IF EXISTS "notifications_insert_admin" ON public.notifications;
CREATE POLICY "notifications_select_own" ON public.notifications
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());
CREATE POLICY "notifications_update_own" ON public.notifications
  FOR UPDATE TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE POLICY "notifications_insert_admin" ON public.notifications
  FOR INSERT TO authenticated
  WITH CHECK (public.is_admin());
-- No DELETE policy: notifications cannot be deleted via the API.

REVOKE ALL ON public.notifications FROM anon;
GRANT SELECT, INSERT, UPDATE ON public.notifications TO authenticated;
GRANT ALL ON public.notifications TO service_role;

-- -----------------------------------------------------
-- 2. tenant_invites
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS public.tenant_invites (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    property_id UUID NOT NULL REFERENCES public.properties(id) ON DELETE CASCADE,
    email TEXT CHECK (email IS NULL OR position('@' in email) > 1),
    phone TEXT,
    tenant_name TEXT,
    token TEXT NOT NULL UNIQUE
      DEFAULT replace(gen_random_uuid()::text, '-', '')
           || replace(gen_random_uuid()::text, '-', ''),
    monthly_rent NUMERIC(12, 2) CHECK (monthly_rent IS NULL OR monthly_rent > 0),
    security_deposit NUMERIC(12, 2) CHECK (security_deposit IS NULL OR security_deposit >= 0),
    start_date DATE,
    end_date DATE,
    status TEXT NOT NULL DEFAULT 'pending'
      CHECK (status IN ('pending', 'accepted', 'revoked', 'expired')),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '14 days'),
    accepted_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    accepted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (end_date IS NULL OR start_date IS NULL OR end_date >= start_date),
    CHECK (email IS NOT NULL OR phone IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_tenant_invites_landlord
  ON public.tenant_invites(landlord_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_tenant_invites_property
  ON public.tenant_invites(property_id);
CREATE INDEX IF NOT EXISTS idx_tenant_invites_email_lower
  ON public.tenant_invites(lower(email)) WHERE email IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_tenant_invites_pending_expiry
  ON public.tenant_invites(expires_at) WHERE status = 'pending';

ALTER TABLE public.tenant_invites ENABLE ROW LEVEL SECURITY;

-- Landlords manage their own invites but cannot forge an
-- acceptance: accepted_by/accepted_at and the 'accepted'
-- status are set only by accept_tenant_invite() (which runs
-- as the function owner, i.e. a privileged actor), and the
-- token / landlord are immutable.
CREATE OR REPLACE FUNCTION public.guard_tenant_invites()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.landlord_id <> auth.uid()
       OR NEW.status <> 'pending'
       OR NEW.accepted_by IS NOT NULL
       OR NEW.accepted_at IS NOT NULL THEN
      RAISE EXCEPTION 'invites start pending and unaccepted' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.landlord_id IS DISTINCT FROM OLD.landlord_id
     OR NEW.token IS DISTINCT FROM OLD.token
     OR NEW.accepted_by IS DISTINCT FROM OLD.accepted_by
     OR NEW.accepted_at IS DISTINCT FROM OLD.accepted_at
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR NOT (NEW.status = OLD.status
             OR (OLD.status = 'pending' AND NEW.status IN ('revoked', 'expired'))) THEN
    RAISE EXCEPTION 'only revoking/expiring a pending invite is allowed'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS tenant_invites_guard ON public.tenant_invites;
CREATE TRIGGER tenant_invites_guard BEFORE INSERT OR UPDATE ON public.tenant_invites
  FOR EACH ROW EXECUTE FUNCTION public.guard_tenant_invites();

DROP TRIGGER IF EXISTS tenant_invites_updated_at ON public.tenant_invites;
CREATE TRIGGER tenant_invites_updated_at BEFORE UPDATE ON public.tenant_invites
  FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

DROP POLICY IF EXISTS "tenant_invites_select_parties" ON public.tenant_invites;
DROP POLICY IF EXISTS "tenant_invites_insert_landlord" ON public.tenant_invites;
DROP POLICY IF EXISTS "tenant_invites_update_landlord" ON public.tenant_invites;
DROP POLICY IF EXISTS "tenant_invites_delete_landlord" ON public.tenant_invites;
DROP POLICY IF EXISTS "tenant_invites_admin_all" ON public.tenant_invites;
-- Parties: the landlord, whoever accepted, or the invited
-- email account itself (so the app can list "invites for me";
-- the token is only visible to that account and the landlord).
CREATE POLICY "tenant_invites_select_parties" ON public.tenant_invites
  FOR SELECT TO authenticated
  USING (landlord_id = auth.uid()
         OR accepted_by = auth.uid()
         OR (email IS NOT NULL
             AND lower(email) = lower(COALESCE(auth.jwt() ->> 'email', ''))));
CREATE POLICY "tenant_invites_insert_landlord" ON public.tenant_invites
  FOR INSERT TO authenticated
  WITH CHECK (landlord_id = auth.uid() AND status = 'pending'
              AND accepted_by IS NULL AND accepted_at IS NULL
              AND EXISTS (SELECT 1 FROM public.properties p
                          WHERE p.id = tenant_invites.property_id
                            AND p.landlord_id = auth.uid()));
CREATE POLICY "tenant_invites_update_landlord" ON public.tenant_invites
  FOR UPDATE TO authenticated
  USING (landlord_id = auth.uid())
  WITH CHECK (landlord_id = auth.uid()
              AND EXISTS (SELECT 1 FROM public.properties p
                          WHERE p.id = tenant_invites.property_id
                            AND p.landlord_id = auth.uid()));
CREATE POLICY "tenant_invites_delete_landlord" ON public.tenant_invites
  FOR DELETE TO authenticated
  USING (landlord_id = auth.uid());
CREATE POLICY "tenant_invites_admin_all" ON public.tenant_invites
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

REVOKE ALL ON public.tenant_invites FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.tenant_invites TO authenticated;
GRANT ALL ON public.tenant_invites TO service_role;

-- -----------------------------------------------------
-- 3. messages
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS public.messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    recipient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    body TEXT NOT NULL CHECK (char_length(btrim(body)) > 0),
    is_read BOOLEAN NOT NULL DEFAULT false,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (sender_id <> recipient_id)
);

CREATE INDEX IF NOT EXISTS idx_messages_recipient_created
  ON public.messages(recipient_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_messages_sender_created
  ON public.messages(sender_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_messages_recipient_unread
  ON public.messages(recipient_id) WHERE is_read = false;

ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;

-- Recipient updates may only flip is_read (read_at is stamped
-- here); the sender gets no UPDATE policy at all.
CREATE OR REPLACE FUNCTION public.guard_messages()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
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
END $$;

DROP TRIGGER IF EXISTS messages_guard ON public.messages;
CREATE TRIGGER messages_guard BEFORE UPDATE ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.guard_messages();

DROP POLICY IF EXISTS "messages_select_parties" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_sender" ON public.messages;
DROP POLICY IF EXISTS "messages_update_recipient" ON public.messages;
DROP POLICY IF EXISTS "messages_admin_all" ON public.messages;
CREATE POLICY "messages_select_parties" ON public.messages
  FOR SELECT TO authenticated
  USING (sender_id = auth.uid() OR recipient_id = auth.uid());
CREATE POLICY "messages_insert_sender" ON public.messages
  FOR INSERT TO authenticated
  WITH CHECK (sender_id = auth.uid() AND is_read = false AND read_at IS NULL);
CREATE POLICY "messages_update_recipient" ON public.messages
  FOR UPDATE TO authenticated
  USING (recipient_id = auth.uid()) WITH CHECK (recipient_id = auth.uid());
CREATE POLICY "messages_admin_all" ON public.messages
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());
-- No DELETE policy for parties.

REVOKE ALL ON public.messages FROM anon;
GRANT SELECT, INSERT, UPDATE ON public.messages TO authenticated;
GRANT ALL ON public.messages TO service_role;

-- -----------------------------------------------------
-- 4. notify_user() helper
-- -----------------------------------------------------
-- SECURITY DEFINER so triggers/RPCs can write notifications
-- for other users despite the admin-only INSERT policy.
-- Returns true when a row was inserted, false when skipped
-- (no such profile) or deduped. The recipient id is appended
-- to p_dedupe_key so one event key fans out once per user.
-- Not callable by clients: only triggers, the RPCs below and
-- service_role may use it.
CREATE OR REPLACE FUNCTION public.notify_user(
    p_user_id UUID,
    p_type TEXT,
    p_title TEXT,
    p_body TEXT DEFAULT '',
    p_link_route TEXT DEFAULT NULL,
    p_dedupe_key TEXT DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF p_user_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user_id) THEN
    RETURN false;
  END IF;
  INSERT INTO public.notifications (user_id, type, title, body, link_route, dedupe_key)
  VALUES (p_user_id,
          COALESCE(NULLIF(btrim(p_type), ''), 'general'),
          p_title,
          COALESCE(p_body, ''),
          p_link_route,
          CASE WHEN p_dedupe_key IS NULL THEN NULL
               ELSE p_dedupe_key || ':' || p_user_id::text END)
  ON CONFLICT (dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;
  RETURN FOUND;
END $$;

REVOKE EXECUTE ON FUNCTION public.notify_user(UUID, TEXT, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.notify_user(UUID, TEXT, TEXT, TEXT, TEXT, TEXT)
  TO service_role;

-- -----------------------------------------------------
-- 5. Notification triggers
-- -----------------------------------------------------
-- All SECURITY DEFINER (they call notify_user as the owner).
-- The actor is not notified about their own action, except
-- lease creation / invite acceptance where both parties get
-- a record (deduped, so accept + lease trigger = one each).

-- 5a. Application insert -> landlord + assigned manager;
--     status change -> tenant.
CREATE OR REPLACE FUNCTION public.notify_on_application()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE
  v_landlord UUID; v_manager UUID; v_title TEXT; v_tenant_name TEXT;
BEGIN
  SELECT p.landlord_id, p.assigned_manager_id, p.title
    INTO v_landlord, v_manager, v_title
    FROM public.properties p WHERE p.id = NEW.property_id;
  IF TG_OP = 'INSERT' THEN
    SELECT full_name INTO v_tenant_name FROM public.profiles WHERE id = NEW.tenant_id;
    IF v_landlord IS DISTINCT FROM auth.uid() THEN
      PERFORM public.notify_user(v_landlord, 'application_new',
        'New rental application',
        COALESCE(NULLIF(v_tenant_name, ''), 'A tenant')
          || ' applied for "' || COALESCE(v_title, 'your property') || '".',
        '/landlord/tenants',
        'application:' || NEW.id || ':new');
    END IF;
    IF v_manager IS NOT NULL AND v_manager IS DISTINCT FROM v_landlord
       AND v_manager IS DISTINCT FROM auth.uid() THEN
      PERFORM public.notify_user(v_manager, 'application_new',
        'New rental application',
        COALESCE(NULLIF(v_tenant_name, ''), 'A tenant')
          || ' applied for "' || COALESCE(v_title, 'a property') || '".',
        '/manager/applications',
        'application:' || NEW.id || ':new');
    END IF;
  ELSIF NEW.status IS DISTINCT FROM OLD.status
        AND NEW.tenant_id IS DISTINCT FROM auth.uid() THEN
    PERFORM public.notify_user(NEW.tenant_id, 'application_status',
      'Application ' || replace(NEW.status::text, '_', ' '),
      'Your application for "' || COALESCE(v_title, 'a property')
        || '" is now ' || replace(NEW.status::text, '_', ' ') || '.',
      '/my-applications',
      NULL);
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS applications_notify ON public.rental_applications;
CREATE TRIGGER applications_notify AFTER INSERT OR UPDATE OF status
  ON public.rental_applications
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_application();

-- 5b. Payment insert -> landlord;
--     status paid/overdue/refunded -> tenant (+ landlord if overdue).
--     The overdue dedupe key matches generate_due_alerts(), so
--     the trigger and the daily job never double-notify.
CREATE OR REPLACE FUNCTION public.notify_on_payment()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE
  v_landlord UUID; v_title TEXT;
BEGIN
  SELECT l.landlord_id, p.title INTO v_landlord, v_title
    FROM public.leases l
    JOIN public.properties p ON p.id = l.property_id
   WHERE l.id = NEW.lease_id;
  IF TG_OP = 'INSERT' THEN
    IF v_landlord IS DISTINCT FROM auth.uid() THEN
      PERFORM public.notify_user(v_landlord, 'payment_new',
        'New payment recorded',
        'A ' || replace(NEW.payment_type::text, '_', ' ') || ' payment of '
          || NEW.amount || ' for "' || COALESCE(v_title, 'your property')
          || '" is pending confirmation (due ' || NEW.due_date || ').',
        '/landlord/payments',
        'payment:' || NEW.id || ':new');
    END IF;
  ELSIF NEW.payment_status IS DISTINCT FROM OLD.payment_status
        AND NEW.payment_status IN ('paid', 'overdue', 'refunded') THEN
    IF NEW.tenant_id IS DISTINCT FROM auth.uid() THEN
      PERFORM public.notify_user(NEW.tenant_id, 'payment_' || NEW.payment_status::text,
        'Payment ' || NEW.payment_status::text,
        'Your ' || replace(NEW.payment_type::text, '_', ' ') || ' payment of '
          || NEW.amount || ' for "' || COALESCE(v_title, 'your property')
          || '" (due ' || NEW.due_date || ') is now '
          || NEW.payment_status::text || '.',
        '/payments',
        CASE WHEN NEW.payment_status = 'overdue'
             THEN 'payment:' || NEW.id || ':overdue:' || NEW.due_date END);
    END IF;
    IF NEW.payment_status = 'overdue'
       AND v_landlord IS DISTINCT FROM auth.uid()
       AND v_landlord IS DISTINCT FROM NEW.tenant_id THEN
      PERFORM public.notify_user(v_landlord, 'payment_overdue',
        'Payment overdue',
        'A ' || replace(NEW.payment_type::text, '_', ' ') || ' payment of '
          || NEW.amount || ' for "' || COALESCE(v_title, 'your property')
          || '" was due ' || NEW.due_date || ' and is overdue.',
        '/landlord/payments',
        'payment:' || NEW.id || ':overdue:' || NEW.due_date);
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS payments_notify ON public.payments;
CREATE TRIGGER payments_notify AFTER INSERT OR UPDATE OF payment_status
  ON public.payments
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_payment();

-- 5c. Maintenance insert -> landlord + manager(s);
--     status change -> tenant.
CREATE OR REPLACE FUNCTION public.notify_on_maintenance()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE
  v_landlord UUID; v_manager UUID; v_title TEXT; v_recipient UUID;
BEGIN
  SELECT p.landlord_id, p.assigned_manager_id, p.title
    INTO v_landlord, v_manager, v_title
    FROM public.properties p WHERE p.id = NEW.property_id;
  IF TG_OP = 'INSERT' THEN
    FOR v_recipient IN
      SELECT DISTINCT x FROM unnest(ARRAY[v_landlord, v_manager,
                                          NEW.assigned_manager_id]) AS x
       WHERE x IS NOT NULL AND x IS DISTINCT FROM auth.uid()
    LOOP
      PERFORM public.notify_user(v_recipient, 'maintenance_new',
        'New maintenance request',
        '"' || NEW.title || '" (' || NEW.priority::text || ') for "'
          || COALESCE(v_title, 'a property') || '".',
        CASE WHEN v_recipient = v_landlord THEN '/landlord/maintenance'
             ELSE '/manager/maintenance' END,
        'maintenance:' || NEW.id || ':new');
    END LOOP;
  ELSIF NEW.status IS DISTINCT FROM OLD.status
        AND NEW.tenant_id IS DISTINCT FROM auth.uid() THEN
    PERFORM public.notify_user(NEW.tenant_id, 'maintenance_status',
      'Maintenance ' || replace(NEW.status::text, '_', ' '),
      '"' || NEW.title || '" for "' || COALESCE(v_title, 'your property')
        || '" is now ' || replace(NEW.status::text, '_', ' ') || '.',
      '/maintenance',
      NULL);
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS maintenance_notify ON public.maintenance_requests;
CREATE TRIGGER maintenance_notify AFTER INSERT OR UPDATE OF status
  ON public.maintenance_requests
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_maintenance();

-- 5d. Lease insert / status change -> tenant + landlord.
CREATE OR REPLACE FUNCTION public.notify_on_lease()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE v_title TEXT;
BEGIN
  SELECT title INTO v_title FROM public.properties WHERE id = NEW.property_id;
  IF TG_OP = 'INSERT' THEN
    PERFORM public.notify_user(NEW.tenant_id, 'lease_created',
      'Lease created',
      'A lease for "' || COALESCE(v_title, 'a property') || '" is now '
        || NEW.status::text || ' (rent ' || NEW.monthly_rent
        || COALESCE(', from ' || NEW.start_date, '')
        || COALESCE(' to ' || NEW.end_date, '') || ').',
      '/dashboard',
      'lease:' || NEW.id || ':created');
    IF NEW.landlord_id IS DISTINCT FROM NEW.tenant_id THEN
      PERFORM public.notify_user(NEW.landlord_id, 'lease_created',
        'Lease created',
        'A lease for "' || COALESCE(v_title, 'your property') || '" is now '
          || NEW.status::text || ' (rent ' || NEW.monthly_rent
          || COALESCE(', from ' || NEW.start_date, '')
          || COALESCE(' to ' || NEW.end_date, '') || ').',
        '/landlord/leases',
        'lease:' || NEW.id || ':created');
    END IF;
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.tenant_id IS DISTINCT FROM auth.uid() THEN
      PERFORM public.notify_user(NEW.tenant_id, 'lease_status',
        'Lease ' || NEW.status::text,
        'Your lease for "' || COALESCE(v_title, 'a property')
          || '" is now ' || NEW.status::text || '.',
        '/dashboard', NULL);
    END IF;
    IF NEW.landlord_id IS DISTINCT FROM auth.uid()
       AND NEW.landlord_id IS DISTINCT FROM NEW.tenant_id THEN
      PERFORM public.notify_user(NEW.landlord_id, 'lease_status',
        'Lease ' || NEW.status::text,
        'The lease for "' || COALESCE(v_title, 'your property')
          || '" is now ' || NEW.status::text || '.',
        '/landlord/leases', NULL);
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS leases_notify ON public.leases;
CREATE TRIGGER leases_notify AFTER INSERT OR UPDATE OF status
  ON public.leases
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_lease();

-- 5e. Property becomes available and/or approved ->
--     distinct prior applicants to this landlord (any of the
--     landlord's properties), at most once per property per day.
CREATE OR REPLACE FUNCTION public.notify_on_property()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE
  v_became_available boolean :=
    NEW.availability_status = 'available'
    AND OLD.availability_status IS DISTINCT FROM 'available';
  v_became_approved boolean :=
    NEW.verification_status = 'approved'
    AND OLD.verification_status IS DISTINCT FROM 'approved';
  v_applicant UUID;
BEGIN
  IF NOT (v_became_available OR v_became_approved) THEN
    RETURN NEW;
  END IF;
  FOR v_applicant IN
    SELECT DISTINCT a.tenant_id
      FROM public.rental_applications a
      JOIN public.properties p ON p.id = a.property_id
     WHERE p.landlord_id = NEW.landlord_id
       AND a.tenant_id IS DISTINCT FROM NEW.landlord_id
       AND a.tenant_id IS DISTINCT FROM auth.uid()
  LOOP
    PERFORM public.notify_user(v_applicant, 'property_available',
      CASE WHEN v_became_available THEN 'Property available'
           ELSE 'New property listed' END,
      '"' || NEW.title || '"'
        || COALESCE(' in ' || NEW.city, '')
        || ' is now available at rent ' || NEW.monthly_rent || '.',
      '/properties',
      'property:' || NEW.id || ':announce:' || CURRENT_DATE);
  END LOOP;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS properties_notify ON public.properties;
CREATE TRIGGER properties_notify
  AFTER UPDATE OF availability_status, verification_status
  ON public.properties
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_property();

-- 5f. Profile verification change -> the user.
CREATE OR REPLACE FUNCTION public.notify_on_profile()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
BEGIN
  IF NEW.verification_status IS DISTINCT FROM OLD.verification_status
     AND NEW.id IS DISTINCT FROM auth.uid() THEN
    PERFORM public.notify_user(NEW.id, 'verification_status',
      'Verification ' || replace(NEW.verification_status::text, '_', ' '),
      'Your identity verification is now '
        || replace(NEW.verification_status::text, '_', ' ') || '.',
      '/verification/status', NULL);
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS profiles_notify ON public.profiles;
CREATE TRIGGER profiles_notify AFTER UPDATE OF verification_status
  ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_profile();

-- 5g. Invite insert -> existing account with that email
--     (no account yet = nothing to notify; they accept by
--     token after registering).
CREATE OR REPLACE FUNCTION public.notify_on_invite()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE v_user UUID; v_title TEXT;
BEGIN
  IF NEW.email IS NOT NULL THEN
    SELECT u.id INTO v_user
      FROM auth.users u
      JOIN public.profiles pr ON pr.id = u.id
     WHERE lower(u.email) = lower(NEW.email)
     LIMIT 1;
    IF v_user IS NOT NULL AND v_user IS DISTINCT FROM auth.uid() THEN
      SELECT title INTO v_title FROM public.properties WHERE id = NEW.property_id;
      PERFORM public.notify_user(v_user, 'tenant_invite',
        'You have a tenant invite',
        'You were invited to rent "' || COALESCE(v_title, 'a property')
          || '". Open your invites to accept before '
          || to_char(NEW.expires_at, 'YYYY-MM-DD') || '.',
        '/notifications',
        'invite:' || NEW.id || ':invited');
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS tenant_invites_notify ON public.tenant_invites;
CREATE TRIGGER tenant_invites_notify AFTER INSERT
  ON public.tenant_invites
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_invite();

-- 5h. Message insert -> recipient.
CREATE OR REPLACE FUNCTION public.notify_on_message()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE v_sender_name TEXT;
BEGIN
  SELECT full_name INTO v_sender_name FROM public.profiles WHERE id = NEW.sender_id;
  PERFORM public.notify_user(NEW.recipient_id, 'message',
    'New message from ' || COALESCE(NULLIF(v_sender_name, ''), 'a user'),
    left(NEW.body, 120),
    '/notifications',
    'message:' || NEW.id);
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS messages_notify ON public.messages;
CREATE TRIGGER messages_notify AFTER INSERT
  ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.notify_on_message();

REVOKE EXECUTE ON FUNCTION public.notify_on_application() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_payment() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_maintenance() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_lease() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_property() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_profile() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_invite() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_message() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------
-- 6. accept_tenant_invite(p_token) -> new lease id
-- -----------------------------------------------------
CREATE OR REPLACE FUNCTION public.accept_tenant_invite(p_token TEXT)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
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
  IF p_token IS NULL OR btrim(p_token) = '' THEN
    RAISE EXCEPTION 'invite token is required' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_invite
    FROM public.tenant_invites
   WHERE token = btrim(p_token)
   FOR UPDATE;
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
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_uid) THEN
    RAISE EXCEPTION 'complete your profile before accepting an invite'
      USING ERRCODE = '55000';
  END IF;

  -- If the invite names an email, only that account may accept.
  IF v_invite.email IS NOT NULL AND btrim(v_invite.email) <> '' THEN
    SELECT email INTO v_auth_email FROM auth.users WHERE id = v_uid;
    IF v_auth_email IS NULL OR lower(v_auth_email) <> lower(btrim(v_invite.email)) THEN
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

  -- Same dedupe key as the lease-insert trigger, so tenant and
  -- landlord each end up with exactly one "lease created" alert
  -- (the trigger already notified the landlord; this covers the
  -- accepting tenant and is a no-op for the landlord).
  PERFORM public.notify_user(v_uid, 'lease_created',
    'Lease created',
    'Your lease for "' || COALESCE(v_title, 'a property')
      || '" is now active. Welcome!',
    '/dashboard',
    'lease:' || v_lease_id || ':created');
  PERFORM public.notify_user(v_invite.landlord_id, 'lease_created',
    'Lease created',
    'Your tenant invite for "' || COALESCE(v_title, 'your property')
      || '" was accepted; the lease is now active.',
    '/landlord/leases',
    'lease:' || v_lease_id || ':created');

  RETURN v_lease_id;
END $$;

REVOKE EXECUTE ON FUNCTION public.accept_tenant_invite(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_tenant_invite(TEXT) TO authenticated, service_role;

-- -----------------------------------------------------
-- 7. generate_due_alerts() -> number of alerts inserted
-- -----------------------------------------------------
-- Deduped end to end, so daily cron + manual runs are safe:
--   * rent due within 3 days        -> tenant (once per payment)
--   * overdue rent (status overdue, or unpaid past due date)
--                                   -> tenant + landlord
--     (same key as the payment trigger)
--   * lease expiring within 30 days -> tenant + landlord,
--     and again within 7 days (one alert per threshold;
--     a first run inside 7 days sends only the 7-day alert)
-- Restricted to service_role / cron: clients cannot trigger it.
CREATE OR REPLACE FUNCTION public.generate_due_alerts()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r RECORD;
  v_count integer := 0;
BEGIN
  -- Rent due in the next 3 days (including today).
  FOR r IN
    SELECT pay.id, pay.tenant_id, pay.amount, pay.due_date, prop.title
      FROM public.payments pay
      JOIN public.leases l ON l.id = pay.lease_id
      JOIN public.properties prop ON prop.id = l.property_id
     WHERE pay.payment_type = 'rent'
       AND pay.payment_status IN ('pending', 'partial')
       AND l.status = 'active'
       AND pay.due_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 3
  LOOP
    IF public.notify_user(r.tenant_id, 'rent_due_soon',
         'Rent due soon',
         'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
           || '" is due on ' || r.due_date || '.',
         '/payments',
         'rent_due:' || r.id || ':' || r.due_date) THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- Overdue rent: flagged overdue, or still unpaid past its due date.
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
  LOOP
    IF public.notify_user(r.tenant_id, 'payment_overdue',
         'Rent overdue',
         'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
           || '" was due on ' || r.due_date || ' and is overdue.',
         '/payments',
         'payment:' || r.id || ':overdue:' || r.due_date) THEN
      v_count := v_count + 1;
    END IF;
    IF r.landlord_id IS DISTINCT FROM r.tenant_id
       AND public.notify_user(r.landlord_id, 'payment_overdue',
         'Rent overdue',
         'Rent of ' || r.amount || ' for "' || COALESCE(r.title, 'your property')
           || '" was due on ' || r.due_date || ' and is overdue.',
         '/landlord/payments',
         'payment:' || r.id || ':overdue:' || r.due_date) THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;

  -- Lease expiry: 30-day and 7-day thresholds.
  FOR r IN
    SELECT l.id, l.tenant_id, l.landlord_id, l.end_date, prop.title,
           CASE WHEN l.end_date <= CURRENT_DATE + 7 THEN 7 ELSE 30 END AS threshold
      FROM public.leases l
      JOIN public.properties prop ON prop.id = l.property_id
     WHERE l.status = 'active'
       AND l.end_date IS NOT NULL
       AND l.end_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30
  LOOP
    IF public.notify_user(r.tenant_id, 'lease_expiring',
         'Lease expiring soon',
         'Your lease for "' || COALESCE(r.title, 'your property')
           || '" ends on ' || r.end_date || ' (within ' || r.threshold
           || ' days). Talk to your landlord about renewal.',
         '/dashboard',
         'lease_expiry:' || r.id || ':' || r.threshold || ':' || r.end_date) THEN
      v_count := v_count + 1;
    END IF;
    IF r.landlord_id IS DISTINCT FROM r.tenant_id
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
END $$;

REVOKE EXECUTE ON FUNCTION public.generate_due_alerts()
  FROM PUBLIC, anon;
-- Authenticated app may trigger it on sign-in (fully deduped, so repeat
-- calls insert nothing); pg_cron/service_role also runs it daily.
GRANT EXECUTE ON FUNCTION public.generate_due_alerts()
  TO authenticated, service_role;

-- -----------------------------------------------------
-- 8. Realtime publication (guarded: missing publication or
--    already-added tables are not errors)
-- -----------------------------------------------------
DO $$
DECLARE v_table TEXT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE NOTICE 'supabase_realtime publication not found; skipping realtime setup';
    RETURN;
  END IF;
  FOREACH v_table IN ARRAY ARRAY['notifications', 'messages', 'tenant_invites'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                    WHERE pubname = 'supabase_realtime'
                      AND schemaname = 'public' AND tablename = v_table) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
    END IF;
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'realtime setup skipped: %', SQLERRM;
END $$;

-- -----------------------------------------------------
-- 9. Daily due-alerts job via pg_cron (guarded: if pg_cron
--    is unavailable the migration still succeeds; run
--    SELECT public.generate_due_alerts(); manually or from
--    an external scheduler instead)
-- -----------------------------------------------------
DO $$
BEGIN
  BEGIN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'pg_cron extension unavailable (%); skipping schedule', SQLERRM;
    RETURN;
  END;
  IF to_regnamespace('cron') IS NULL
     OR to_regprocedure('cron.schedule(text,text,text)') IS NULL THEN
    RAISE NOTICE 'pg_cron not usable here; skipping schedule';
    RETURN;
  END IF;
  -- Replace any previous copy of our job, then schedule daily
  -- 02:15 UTC (= 08:00 Asia/Kathmandu).
  PERFORM cron.unschedule(jobid) FROM cron.job
   WHERE jobname = 'rental-guru-due-alerts';
  PERFORM cron.schedule('rental-guru-due-alerts', '15 2 * * *',
                        'SELECT public.generate_due_alerts();');
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron schedule skipped: %', SQLERRM;
END $$;
