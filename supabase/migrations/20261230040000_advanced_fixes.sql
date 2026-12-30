-- ============================================================
-- ADVANCED FIXES (2026-12-30 audit highs)
-- Idempotent / rerunnable. Apply AFTER
--   20261230000000_security_fixes.sql,
--   20261230010000_tenant_alerts.sql,
--   20261230020000_security_hardening.sql
-- (20261230030000 realtime may run before or after this file).
-- Do NOT re-run older files after this one: they would replace the
-- guard functions / RPCs below with weaker versions (audit §4.3).
--
-- Fixes:
--  1. document_type enum ensure (citizenship_back, live_face_photo).
--  2. rental_applications.rejection_reason column (audit §2.2).
--  3. profiles.verification_status -> 'pending' on document upload:
--     trigger + guard_profiles relaxation for exactly the own-user
--     not_submitted/rejected/pending -> pending transition (§3.2).
--  4. approve_rental_application(): landlord/manager/admin approval
--     atomically approves + creates active lease + marks property
--     rented; refuses non-approved/non-available property or a second
--     active lease (§3.4).
--  5. admin_review_property() / admin_review_identity(): atomic admin
--     approval; identity moves pending documents + profile together
--     (§3.1).
--  6. Admin approval policies ensured (properties/profiles/
--     user_documents/payments/audit_logs) without weakening others.
--  7. Composite indexes for the app's actual query shapes (§5.2) and
--     guarded uniqueness (one active lease per property) — skipped with a NOTICE if existing
--     duplicate rows would violate them, never deleting data.
-- ============================================================

-- 1. Enum ensure -------------------------------------------------
ALTER TYPE public.document_type ADD VALUE IF NOT EXISTS 'citizenship_back';
ALTER TYPE public.document_type ADD VALUE IF NOT EXISTS 'live_face_photo';

-- 2. Rejection reason -------------------------------------------
ALTER TABLE public.rental_applications
  ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'rental_applications_rejection_reason_len') THEN
    ALTER TABLE public.rental_applications
      ADD CONSTRAINT rental_applications_rejection_reason_len
      CHECK (rejection_reason IS NULL OR char_length(rejection_reason) <= 2000);
  END IF;
END $$;

-- Helpers (ensure; same definitions as security_fixes) ----------
CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS public.user_role
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT role FROM public.profiles WHERE id = auth.uid() $$;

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

REVOKE EXECUTE ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_privileged_actor() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_privileged_actor() TO authenticated, service_role;

-- 3a. guard_profiles: hardening version + own pending transition -
CREATE OR REPLACE FUNCTION public.guard_profiles()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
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
    -- Own-user identity submission: the ONLY verification change a
    -- non-admin may make is moving themselves to 'pending' from
    -- not_submitted/rejected/pending (document upload, audit §3.2).
    -- Approving/rejecting oneself remains impossible.
    IF OLD.id = auth.uid()
       AND NEW.id IS NOT DISTINCT FROM OLD.id
       AND NEW.role IS NOT DISTINCT FROM OLD.role
       AND NEW.account_status IS NOT DISTINCT FROM OLD.account_status
       AND NEW.created_at IS NOT DISTINCT FROM OLD.created_at
       AND NEW.verification_status = 'pending'
       AND OLD.verification_status IN ('not_submitted', 'rejected', 'pending') THEN
      RETURN NEW;
    END IF;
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

DROP TRIGGER IF EXISTS profiles_guard ON public.profiles;
CREATE TRIGGER profiles_guard
  BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.guard_profiles();

-- 3b. Document insert -> profile pending (unless already approved)
CREATE OR REPLACE FUNCTION public.mark_profile_pending_on_document()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  UPDATE public.profiles
     SET verification_status = 'pending'
   WHERE id = NEW.user_id
     AND verification_status IN ('not_submitted', 'rejected', 'pending');
  RETURN NEW;
END $$;

REVOKE EXECUTE ON FUNCTION public.mark_profile_pending_on_document()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS user_documents_mark_pending ON public.user_documents;
CREATE TRIGGER user_documents_mark_pending
  AFTER INSERT ON public.user_documents
  FOR EACH ROW EXECUTE FUNCTION public.mark_profile_pending_on_document();

-- 4. Approve application -> lease + rented -----------------------
CREATE OR REPLACE FUNCTION public.approve_rental_application(p_application_id UUID)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_app public.rental_applications%ROWTYPE;
  v_property public.properties%ROWTYPE;
  v_lease_id UUID;
  v_start DATE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Please sign in.' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_app FROM public.rental_applications
   WHERE id = p_application_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application not found.' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_property FROM public.properties
   WHERE id = v_app.property_id FOR UPDATE;
  IF NOT (public.is_admin()
          OR v_property.landlord_id = auth.uid()
          OR v_property.assigned_manager_id = auth.uid()) THEN
    RAISE EXCEPTION 'Only the property landlord, its manager, or an admin can approve this application.'
      USING ERRCODE = '42501';
  END IF;
  IF v_app.status NOT IN ('pending', 'under_review') THEN
    RAISE EXCEPTION 'This application is already %.', v_app.status
      USING ERRCODE = '42501';
  END IF;
  IF v_property.verification_status <> 'approved'
     OR v_property.availability_status <> 'available' THEN
    RAISE EXCEPTION 'This property is not approved and available, so it cannot be rented yet.'
      USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.leases
              WHERE property_id = v_app.property_id AND status = 'active') THEN
    RAISE EXCEPTION 'This property already has an active lease.'
      USING ERRCODE = '42501';
  END IF;

  v_start := COALESCE(v_app.preferred_move_in_date, CURRENT_DATE);

  UPDATE public.rental_applications
     SET status = 'approved', reviewed_by = auth.uid(), reviewed_at = now(),
         rejection_reason = NULL
   WHERE id = v_app.id;

  INSERT INTO public.leases (
    property_id, tenant_id, landlord_id, manager_id,
    start_date, end_date, monthly_rent, security_deposit, status)
  VALUES (
    v_app.property_id, v_app.tenant_id, v_property.landlord_id,
    v_property.assigned_manager_id,
    v_start, (v_start + INTERVAL '1 year' - INTERVAL '1 day')::date,
    v_property.monthly_rent, v_property.security_deposit, 'active')
  RETURNING id INTO v_lease_id;

  UPDATE public.properties
     SET availability_status = 'rented'
   WHERE id = v_property.id;

  RETURN v_lease_id;
END $$;

REVOKE EXECUTE ON FUNCTION public.approve_rental_application(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_rental_application(UUID)
  TO authenticated, service_role;

-- 5a. Admin property review --------------------------------------
CREATE OR REPLACE FUNCTION public.admin_review_property(
  p_property_id UUID, p_approve BOOLEAN, p_rejection_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Property approval is admin-only.' USING ERRCODE = '42501';
  END IF;
  IF NOT p_approve AND COALESCE(btrim(p_rejection_reason), '') = '' THEN
    RAISE EXCEPTION 'Please give a reason for rejecting.' USING ERRCODE = '42501';
  END IF;
  IF char_length(COALESCE(p_rejection_reason, '')) > 2000 THEN
    RAISE EXCEPTION 'Reason must be 2000 characters or fewer.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.properties
     SET verification_status = CASE WHEN p_approve THEN 'approved'::public.verification_status
                                    ELSE 'rejected'::public.verification_status END,
         rejection_reason = CASE WHEN p_approve THEN NULL ELSE btrim(p_rejection_reason) END
   WHERE id = p_property_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Property not found.' USING ERRCODE = 'P0002';
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION public.admin_review_property(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_property(UUID, BOOLEAN, TEXT)
  TO authenticated, service_role;

-- 5b. Admin identity review --------------------------------------
CREATE OR REPLACE FUNCTION public.admin_review_identity(
  p_user_id UUID, p_approve BOOLEAN, p_rejection_reason TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Identity review is admin-only.' USING ERRCODE = '42501';
  END IF;
  IF NOT p_approve AND COALESCE(btrim(p_rejection_reason), '') = '' THEN
    RAISE EXCEPTION 'Please give a reason for rejecting.' USING ERRCODE = '42501';
  END IF;
  IF char_length(COALESCE(p_rejection_reason, '')) > 2000 THEN
    RAISE EXCEPTION 'Reason must be 2000 characters or fewer.' USING ERRCODE = '42501';
  END IF;
  UPDATE public.user_documents
     SET verification_status = CASE WHEN p_approve THEN 'approved'::public.verification_status
                                    ELSE 'rejected'::public.verification_status END,
         rejection_reason = CASE WHEN p_approve THEN NULL ELSE btrim(p_rejection_reason) END,
         reviewed_by = auth.uid(), reviewed_at = now()
   WHERE user_id = p_user_id AND verification_status = 'pending';
  UPDATE public.profiles
     SET verification_status = CASE WHEN p_approve THEN 'approved'::public.verification_status
                                    ELSE 'rejected'::public.verification_status END
   WHERE id = p_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'User not found.' USING ERRCODE = 'P0002';
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION public.admin_review_identity(UUID, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_identity(UUID, BOOLEAN, TEXT)
  TO authenticated, service_role;

-- 6. Admin approval policies (ensure, idempotent) ----------------
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.properties ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "profiles_admin_all" ON public.profiles;
CREATE POLICY "profiles_admin_all" ON public.profiles
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "properties_admin_all" ON public.properties;
CREATE POLICY "properties_admin_all" ON public.properties
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "user_documents_admin_all" ON public.user_documents;
CREATE POLICY "user_documents_admin_all" ON public.user_documents
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "payments_admin_all" ON public.payments;
CREATE POLICY "payments_admin_all" ON public.payments
  FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- Landlord payment confirmation policy (ensure; guard restricts the
-- transition itself to pending/partial/overdue -> paid etc.).
DROP POLICY IF EXISTS "payments_update_landlord" ON public.payments;
CREATE POLICY "payments_update_landlord" ON public.payments
  FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.leases l
                  WHERE l.id = payments.lease_id AND l.landlord_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.leases l
                       WHERE l.id = payments.lease_id AND l.landlord_id = auth.uid()));

DROP POLICY IF EXISTS "audit_logs_select_admin" ON public.audit_logs;
CREATE POLICY "audit_logs_select_admin" ON public.audit_logs
  FOR SELECT TO authenticated USING (public.is_admin());

-- 7. Composite indexes + guarded uniqueness ----------------------
CREATE INDEX IF NOT EXISTS idx_properties_listing
  ON public.properties (verification_status, availability_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_properties_landlord_created
  ON public.properties (landlord_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_properties_manager_created
  ON public.properties (assigned_manager_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_payments_tenant_due
  ON public.payments (tenant_id, due_date DESC);
CREATE INDEX IF NOT EXISTS idx_payments_lease_due
  ON public.payments (lease_id, due_date DESC);
CREATE INDEX IF NOT EXISTS idx_payments_status_due
  ON public.payments (payment_status, due_date);
CREATE INDEX IF NOT EXISTS idx_leases_tenant_created
  ON public.leases (tenant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_leases_landlord_created
  ON public.leases (landlord_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_leases_manager_created
  ON public.leases (manager_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_leases_status_end
  ON public.leases (status, end_date);
CREATE INDEX IF NOT EXISTS idx_applications_status_created
  ON public.rental_applications (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_applications_tenant_created
  ON public.rental_applications (tenant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_maintenance_tenant_created
  ON public.maintenance_requests (tenant_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_maintenance_property_created
  ON public.maintenance_requests (property_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_user_documents_user_status
  ON public.user_documents (user_id, verification_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_profiles_verification_created
  ON public.profiles (verification_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_profiles_account_created
  ON public.profiles (account_status, created_at DESC);

DO $$
BEGIN
  BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS idx_leases_one_active_per_property
      ON public.leases (property_id) WHERE status = 'active';
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'one-active-lease index skipped (existing duplicates?): %', SQLERRM;
  END;
  -- NOTE: no unique (user_id, document_type) pending index: re-uploading
  -- a clearer photo before review must keep working; admin review
  -- moves all pending documents together.
END $$;
