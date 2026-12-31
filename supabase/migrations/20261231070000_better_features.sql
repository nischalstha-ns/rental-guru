-- ============================================================
-- Rent Guru better-features migration (2026-12-31)
-- Run AFTER 20261230050000_ecosystem.sql and
-- 20261231060000_role_codes_pricing.sql. Idempotent; safe to re-run.
--
-- Adds:
--   * landlord_payment_settings: landlord's own static eSewa /
--     FonePay QR images + labels (tenant scans, landlord confirms
--     manually -- no payment gateway, no merchant secret stored).
--   * payments.payment_method + payment_proof_path.
--   * maintenance_requests.photo_path (tenant's problem photo).
--   * utility_bills previous/current meter reading + meter photo.
--   * Storage: tenants may upload evidence photos into their own
--     folder of the public property-images bucket.
-- Guards keep tenants unable to mark their own rent paid.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Landlord static-QR payment settings
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.landlord_payment_settings (
  landlord_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  esewa_qr_path TEXT,
  esewa_label TEXT,
  fonepay_qr_path TEXT,
  fonepay_label TEXT,
  bank_label TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT landlord_payment_settings_esewa_path_len
    CHECK (esewa_qr_path IS NULL OR char_length(esewa_qr_path) <= 1000),
  CONSTRAINT landlord_payment_settings_fonepay_path_len
    CHECK (fonepay_qr_path IS NULL OR char_length(fonepay_qr_path) <= 1000),
  CONSTRAINT landlord_payment_settings_label_len
    CHECK ((esewa_label IS NULL OR char_length(esewa_label) <= 200)
       AND (fonepay_label IS NULL OR char_length(fonepay_label) <= 200)
       AND (bank_label IS NULL OR char_length(bank_label) <= 500))
);

ALTER TABLE public.landlord_payment_settings ENABLE ROW LEVEL SECURITY;

-- QR paths must live in the landlord's own storage folder.
CREATE OR REPLACE FUNCTION public.guard_landlord_payment_settings()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF NEW.landlord_id <> auth.uid()
     OR public.current_user_role() <> 'landlord' THEN
    RAISE EXCEPTION 'only the landlord manages their payment QR'
      USING ERRCODE = '42501';
  END IF;
  IF (NEW.esewa_qr_path IS NOT NULL
        AND NEW.esewa_qr_path NOT LIKE NEW.landlord_id::text || '/%')
     OR (NEW.fonepay_qr_path IS NOT NULL
        AND NEW.fonepay_qr_path NOT LIKE NEW.landlord_id::text || '/%') THEN
    RAISE EXCEPTION 'QR image must be inside the landlord folder'
      USING ERRCODE = '42501';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS landlord_payment_settings_guard
  ON public.landlord_payment_settings;
CREATE TRIGGER landlord_payment_settings_guard
  BEFORE INSERT OR UPDATE ON public.landlord_payment_settings
  FOR EACH ROW EXECUTE FUNCTION public.guard_landlord_payment_settings();

DROP POLICY IF EXISTS "landlord_payment_settings_select" ON public.landlord_payment_settings;
CREATE POLICY "landlord_payment_settings_select"
  ON public.landlord_payment_settings FOR SELECT TO authenticated
  USING (
    landlord_id = auth.uid()
    OR public.is_admin()
    -- A tenant may see the QR of a landlord they lease from.
    OR EXISTS (SELECT 1 FROM public.leases l
               WHERE l.landlord_id = landlord_payment_settings.landlord_id
                 AND l.tenant_id = auth.uid()
                 AND l.status <> 'terminated')
  );
DROP POLICY IF EXISTS "landlord_payment_settings_insert_own" ON public.landlord_payment_settings;
CREATE POLICY "landlord_payment_settings_insert_own"
  ON public.landlord_payment_settings FOR INSERT TO authenticated
  WITH CHECK (landlord_id = auth.uid()
              AND public.current_user_role() = 'landlord');
DROP POLICY IF EXISTS "landlord_payment_settings_update_own" ON public.landlord_payment_settings;
CREATE POLICY "landlord_payment_settings_update_own"
  ON public.landlord_payment_settings FOR UPDATE TO authenticated
  USING (landlord_id = auth.uid())
  WITH CHECK (landlord_id = auth.uid()
              AND public.current_user_role() = 'landlord');
DROP POLICY IF EXISTS "landlord_payment_settings_delete_own" ON public.landlord_payment_settings;
CREATE POLICY "landlord_payment_settings_delete_own"
  ON public.landlord_payment_settings FOR DELETE TO authenticated
  USING (landlord_id = auth.uid() OR public.is_admin());

REVOKE ALL ON public.landlord_payment_settings FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON public.landlord_payment_settings TO authenticated;

-- ------------------------------------------------------------
-- 2. Payment method + proof, maintenance photo, meter reading
-- ------------------------------------------------------------
ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS payment_method TEXT,
  ADD COLUMN IF NOT EXISTS payment_proof_path TEXT;
ALTER TABLE public.maintenance_requests
  ADD COLUMN IF NOT EXISTS photo_path TEXT;
ALTER TABLE public.utility_bills
  ADD COLUMN IF NOT EXISTS previous_reading NUMERIC,
  ADD COLUMN IF NOT EXISTS current_reading NUMERIC,
  ADD COLUMN IF NOT EXISTS meter_photo_path TEXT;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'payments_payment_method_check') THEN
    ALTER TABLE public.payments ADD CONSTRAINT payments_payment_method_check
      CHECK (payment_method IS NULL OR payment_method IN
        ('esewa', 'fonepay', 'bank', 'cash', 'other'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'payments_payment_proof_path_len') THEN
    ALTER TABLE public.payments ADD CONSTRAINT payments_payment_proof_path_len
      CHECK (payment_proof_path IS NULL
             OR char_length(payment_proof_path) <= 1000);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'maintenance_photo_path_len') THEN
    ALTER TABLE public.maintenance_requests
      ADD CONSTRAINT maintenance_photo_path_len
      CHECK (photo_path IS NULL OR char_length(photo_path) <= 1000);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'utility_bills_reading_bounds') THEN
    ALTER TABLE public.utility_bills
      ADD CONSTRAINT utility_bills_reading_bounds
      CHECK ((previous_reading IS NULL
                OR (previous_reading >= 0 AND previous_reading <= 100000000))
         AND (current_reading IS NULL
                OR (current_reading >= 0 AND current_reading <= 100000000))
         AND (previous_reading IS NULL OR current_reading IS NULL
                OR current_reading >= previous_reading)
         AND (meter_photo_path IS NULL
                OR char_length(meter_photo_path) <= 1000));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_payments_method_due
  ON public.payments (payment_method, due_date DESC);

-- ------------------------------------------------------------
-- 3. Guard updates (hardening versions + new-column bounds).
--    Tenant still cannot change payment status: QR payment stays
--    pending until the landlord confirms.
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_payments()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE v_landlord UUID; v_rent NUMERIC; v_deposit NUMERIC;
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF NEW.payment_proof_path IS NOT NULL
     AND (TG_OP = 'INSERT'
          OR NEW.payment_proof_path IS DISTINCT FROM OLD.payment_proof_path)
     AND NEW.payment_proof_path NOT LIKE NEW.tenant_id::text || '/%' THEN
    RAISE EXCEPTION 'payment proof must be inside the tenant folder'
      USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    SELECT l.monthly_rent, l.security_deposit INTO v_rent, v_deposit
      FROM public.leases l WHERE l.id = NEW.lease_id;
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
    IF NEW.payment_method IS DISTINCT FROM OLD.payment_method
       OR NEW.payment_proof_path IS DISTINCT FROM OLD.payment_proof_path THEN
      RAISE EXCEPTION 'landlord may not edit payment method/proof'
        USING ERRCODE = '42501';
    END IF;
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
  IF NEW.photo_path IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.photo_path IS DISTINCT FROM OLD.photo_path)
     AND NEW.photo_path NOT LIKE NEW.tenant_id::text || '/%' THEN
    RAISE EXCEPTION 'maintenance photo must be inside the tenant folder'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.assigned_manager_id IS NOT NULL
     AND NOT public.profile_has_role(NEW.assigned_manager_id, 'property_manager') THEN
    RAISE EXCEPTION 'assigned manager must have property_manager role' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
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
       OR NEW.priority IS DISTINCT FROM OLD.priority
       OR NEW.photo_path IS DISTINCT FROM OLD.photo_path THEN
      RAISE EXCEPTION 'landlord/manager may not edit request content' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- ------------------------------------------------------------
-- 4. Storage: tenant evidence photos (payment proof / repair /
--    meter) into the tenant's own folder of property-images.
--    Existing landlord/manager/admin policies are untouched.
--    NOTE: property-images is a public bucket (property photos are
--    public listings), so evidence photos are reachable by anyone
--    who has the unguessable file URL. Do not upload ID documents.
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "storage_property_images_insert_tenant_evidence"
  ON storage.objects;
CREATE POLICY "storage_property_images_insert_tenant_evidence"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'property-images'
              AND (storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() = 'tenant');
DROP POLICY IF EXISTS "storage_property_images_update_tenant_evidence"
  ON storage.objects;
CREATE POLICY "storage_property_images_update_tenant_evidence"
  ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'property-images'
         AND (storage.foldername(name))[1] = auth.uid()::text
         AND public.current_user_role() = 'tenant')
  WITH CHECK (bucket_id = 'property-images'
              AND (storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() = 'tenant');
DROP POLICY IF EXISTS "storage_property_images_delete_tenant_evidence"
  ON storage.objects;
CREATE POLICY "storage_property_images_delete_tenant_evidence"
  ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'property-images'
         AND (storage.foldername(name))[1] = auth.uid()::text
         AND public.current_user_role() = 'tenant');

COMMIT;
