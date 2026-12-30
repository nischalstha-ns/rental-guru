-- =====================================================
-- SECURITY FIXES for an EXISTING Rental Guru database.
-- Self-contained and rerunnable: drops/recreates policies and guard
-- triggers, replaces the audit function, and applies the small schema
-- additions from the updated initial.sql, plus the notifications table
-- (final block). Fresh setups instead run the one-paste
-- supabase/SETUP-ALL-IN-ONE.sql (initial.sql -> rls-policies.sql ->
-- storage-policies.sql -> notifications), whose logic this file mirrors.
--
-- Before applying: review existing data for rows created under the old
-- policies (self-approved properties/documents, paid payments recorded
-- by tenants, admin profiles). This migration stops new escalation; it
-- does not rewrite historical rows.
-- First/only admin must be set via service_role or SQL editor:
--   UPDATE public.profiles SET role = 'admin' WHERE id = '<auth uid>';
-- =====================================================

-- Schema additions -------------------------------------------------
ALTER TABLE payments ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE OR REPLACE FUNCTION handle_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS payments_updated_at ON payments;
CREATE TRIGGER payments_updated_at BEFORE UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION handle_updated_at();

CREATE INDEX IF NOT EXISTS idx_properties_manager ON properties(assigned_manager_id);
CREATE INDEX IF NOT EXISTS idx_leases_manager ON leases(manager_id);
CREATE INDEX IF NOT EXISTS idx_payments_status ON payments(payment_status);
CREATE INDEX IF NOT EXISTS idx_applications_status ON rental_applications(status);
CREATE INDEX IF NOT EXISTS idx_maintenance_manager ON maintenance_requests(assigned_manager_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_entity ON audit_logs(entity, entity_id);

-- audit_logs.performed_by: ON DELETE SET NULL so deleting a profile is
-- not blocked by its audit history. Constraint name is looked up, not
-- assumed.
DO $$
DECLARE v_constraint TEXT;
BEGIN
  SELECT conname INTO v_constraint
  FROM pg_constraint
  WHERE conrelid = 'public.audit_logs'::regclass AND contype = 'f'
    AND conkey = ARRAY[(SELECT attnum FROM pg_attribute
                        WHERE attrelid = 'public.audit_logs'::regclass
                          AND attname = 'performed_by')];
  IF v_constraint IS NOT NULL THEN
    EXECUTE format('ALTER TABLE public.audit_logs DROP CONSTRAINT %I', v_constraint);
  END IF;
  ALTER TABLE public.audit_logs
    ADD CONSTRAINT audit_logs_performed_by_fkey
    FOREIGN KEY (performed_by) REFERENCES public.profiles(id) ON DELETE SET NULL;
END $$;

-- Audit: actor = auth.uid() (was NEW.id), explicit entity mapping
-- (TG_TABLE_NAME::audit_entity threw for rental_applications etc.),
-- DELETE handled with OLD, SECURITY DEFINER so writes bypass the
-- admin-read-only RLS on audit_logs and cannot be forged by clients.
CREATE OR REPLACE FUNCTION log_audit_event()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_entity public.audit_entity;
    v_actor UUID := auth.uid();
    v_changes JSONB;
BEGIN
    v_entity := CASE TG_TABLE_NAME
        WHEN 'profiles' THEN 'profile'
        WHEN 'properties' THEN 'property'
        WHEN 'rental_applications' THEN 'application'
        WHEN 'leases' THEN 'lease'
        WHEN 'payments' THEN 'payment'
        WHEN 'maintenance_requests' THEN 'maintenance_request'
        WHEN 'user_documents' THEN 'user_document'
        ELSE NULL
    END;
    IF v_entity IS NULL THEN
        RETURN COALESCE(NEW, OLD);
    END IF;
    IF v_actor IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_actor) THEN
        v_actor := NULL;
    END IF;
    IF TG_OP = 'DELETE' THEN
        v_changes := to_jsonb(OLD) - 'document_number';
        INSERT INTO public.audit_logs (performed_by, action, entity, entity_id, changes)
        VALUES (v_actor, 'DELETE', v_entity, OLD.id, v_changes);
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        v_changes := jsonb_build_object(
            'old', to_jsonb(OLD) - 'document_number',
            'new', to_jsonb(NEW) - 'document_number'
        );
        INSERT INTO public.audit_logs (performed_by, action, entity, entity_id, changes)
        VALUES (v_actor, 'UPDATE', v_entity, NEW.id, v_changes);
        RETURN NEW;
    ELSE
        v_changes := to_jsonb(NEW) - 'document_number';
        INSERT INTO public.audit_logs (performed_by, action, entity, entity_id, changes)
        VALUES (v_actor, 'INSERT', v_entity, NEW.id, v_changes);
        RETURN NEW;
    END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION log_audit_event() FROM PUBLIC;

DROP TRIGGER IF EXISTS profiles_audit ON profiles;
CREATE TRIGGER profiles_audit AFTER INSERT OR UPDATE OR DELETE ON profiles
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS properties_audit ON properties;
CREATE TRIGGER properties_audit AFTER INSERT OR UPDATE OR DELETE ON properties
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS user_documents_audit ON user_documents;
CREATE TRIGGER user_documents_audit AFTER INSERT OR UPDATE OR DELETE ON user_documents
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS applications_audit ON rental_applications;
CREATE TRIGGER applications_audit AFTER INSERT OR UPDATE OR DELETE ON rental_applications
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS leases_audit ON leases;
CREATE TRIGGER leases_audit AFTER INSERT OR UPDATE OR DELETE ON leases
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS payments_audit ON payments;
CREATE TRIGGER payments_audit AFTER INSERT OR UPDATE OR DELETE ON payments
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();
DROP TRIGGER IF EXISTS maintenance_audit ON maintenance_requests;
CREATE TRIGGER maintenance_audit AFTER INSERT OR UPDATE OR DELETE ON maintenance_requests
  FOR EACH ROW EXECUTE FUNCTION log_audit_event();

-- Role helpers, guard triggers, table policies and storage policies
-- below mirror rls-policies.sql + storage-policies.sql.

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

CREATE OR REPLACE FUNCTION public.profile_has_role(p_profile_id UUID, p_role public.user_role)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$ SELECT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_profile_id AND role = p_role) $$;

CREATE OR REPLACE FUNCTION public.can_view_profile(p_target UUID)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT auth.uid() IS NOT NULL AND (
    p_target = auth.uid()
    OR public.is_admin()
    OR EXISTS (SELECT 1 FROM public.leases l
               WHERE (l.tenant_id = p_target AND (l.landlord_id = auth.uid() OR l.manager_id = auth.uid()))
                  OR (l.tenant_id = auth.uid() AND (l.landlord_id = p_target OR l.manager_id = p_target)))
    OR EXISTS (SELECT 1 FROM public.rental_applications a
               JOIN public.properties p ON p.id = a.property_id
               WHERE (a.tenant_id = p_target AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid()))
                  OR (a.tenant_id = auth.uid() AND (p.landlord_id = p_target OR p.assigned_manager_id = p_target)))
    OR EXISTS (SELECT 1 FROM public.properties p
               WHERE (p.landlord_id = p_target AND p.assigned_manager_id = auth.uid())
                  OR (p.landlord_id = auth.uid() AND p.assigned_manager_id = p_target))
  )
$$;

CREATE OR REPLACE FUNCTION public.is_privileged_actor()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = public, pg_temp
AS $$ SELECT COALESCE(auth.role() = 'service_role', false)
          OR current_user IN ('postgres', 'supabase_admin', 'service_role') $$;

REVOKE EXECUTE ON FUNCTION public.current_user_role() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.is_admin() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.profile_has_role(UUID, public.user_role) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.can_view_profile(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.is_privileged_actor() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.profile_has_role(UUID, public.user_role) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.can_view_profile(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_privileged_actor() TO authenticated, service_role;

ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE properties ENABLE ROW LEVEL SECURITY;
ALTER TABLE properties_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE rental_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE leases ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE maintenance_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.guard_profiles()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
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
  ELSE
    IF NOT public.is_admin() THEN
      RAISE EXCEPTION 'document review is admin-only' USING ERRCODE = '42501';
    END IF;
    IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
      RAISE EXCEPTION 'document owner is immutable' USING ERRCODE = '42501';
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
DECLARE v_landlord UUID;
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.tenant_id <> auth.uid()
       OR NEW.payment_status <> 'pending'
       OR NEW.paid_at IS NOT NULL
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
  IF NEW.assigned_manager_id IS NOT NULL
     AND NOT public.profile_has_role(NEW.assigned_manager_id, 'property_manager') THEN
    RAISE EXCEPTION 'assigned manager must have property_manager role' USING ERRCODE = '42501';
  END IF;
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.tenant_id <> auth.uid() OR NEW.status <> 'open'
       OR NEW.assigned_manager_id IS NOT NULL THEN
      RAISE EXCEPTION 'requests start open and unassigned' USING ERRCODE = '42501';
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

DROP TRIGGER IF EXISTS profiles_guard ON profiles;
CREATE TRIGGER profiles_guard BEFORE INSERT OR UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION public.guard_profiles();
DROP TRIGGER IF EXISTS properties_guard ON properties;
CREATE TRIGGER properties_guard BEFORE INSERT OR UPDATE ON properties
  FOR EACH ROW EXECUTE FUNCTION public.guard_properties();
DROP TRIGGER IF EXISTS user_documents_guard ON user_documents;
CREATE TRIGGER user_documents_guard BEFORE INSERT OR UPDATE ON user_documents
  FOR EACH ROW EXECUTE FUNCTION public.guard_user_documents();
DROP TRIGGER IF EXISTS rental_applications_guard ON rental_applications;
CREATE TRIGGER rental_applications_guard BEFORE INSERT OR UPDATE ON rental_applications
  FOR EACH ROW EXECUTE FUNCTION public.guard_rental_applications();
DROP TRIGGER IF EXISTS leases_guard ON leases;
CREATE TRIGGER leases_guard BEFORE INSERT OR UPDATE ON leases
  FOR EACH ROW EXECUTE FUNCTION public.guard_leases();
DROP TRIGGER IF EXISTS payments_guard ON payments;
CREATE TRIGGER payments_guard BEFORE INSERT OR UPDATE ON payments
  FOR EACH ROW EXECUTE FUNCTION public.guard_payments();
DROP TRIGGER IF EXISTS maintenance_requests_guard ON maintenance_requests;
CREATE TRIGGER maintenance_requests_guard BEFORE INSERT OR UPDATE ON maintenance_requests
  FOR EACH ROW EXECUTE FUNCTION public.guard_maintenance_requests();

DROP POLICY IF EXISTS "Users can view all profiles" ON profiles;
DROP POLICY IF EXISTS "Users can update own profile" ON profiles;
DROP POLICY IF EXISTS "Admin can update any profile" ON profiles;
DROP POLICY IF EXISTS "profiles_select_related" ON profiles;
DROP POLICY IF EXISTS "profiles_insert_own_non_admin" ON profiles;
DROP POLICY IF EXISTS "profiles_update_own" ON profiles;
DROP POLICY IF EXISTS "profiles_admin_all" ON profiles;
CREATE POLICY "profiles_select_related" ON profiles FOR SELECT TO authenticated
  USING (public.can_view_profile(id));
CREATE POLICY "profiles_insert_own_non_admin" ON profiles FOR INSERT TO authenticated
  WITH CHECK (id = auth.uid() AND role <> 'admin'
              AND verification_status = 'not_submitted' AND account_status = 'active');
CREATE POLICY "profiles_update_own" ON profiles FOR UPDATE TO authenticated
  USING (id = auth.uid()) WITH CHECK (id = auth.uid());
CREATE POLICY "profiles_admin_all" ON profiles FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Anyone can view available properties" ON properties;
DROP POLICY IF EXISTS "Landlords can insert own properties" ON properties;
DROP POLICY IF EXISTS "Landlords can update own properties" ON properties;
DROP POLICY IF EXISTS "Landlords can delete own properties" ON properties;
DROP POLICY IF EXISTS "Managers can update managed properties" ON properties;
DROP POLICY IF EXISTS "Admins can manage all properties" ON properties;
DROP POLICY IF EXISTS "properties_select" ON properties;
DROP POLICY IF EXISTS "properties_insert_landlord" ON properties;
DROP POLICY IF EXISTS "properties_update_landlord" ON properties;
DROP POLICY IF EXISTS "properties_update_manager" ON properties;
DROP POLICY IF EXISTS "properties_delete_landlord" ON properties;
DROP POLICY IF EXISTS "properties_admin_all" ON properties;
CREATE POLICY "properties_select" ON properties FOR SELECT TO authenticated
  USING (verification_status = 'approved' OR landlord_id = auth.uid()
         OR assigned_manager_id = auth.uid() OR public.is_admin());
CREATE POLICY "properties_insert_landlord" ON properties FOR INSERT TO authenticated
  WITH CHECK (landlord_id = auth.uid() AND public.current_user_role() = 'landlord'
              AND verification_status = 'pending' AND rejection_reason IS NULL
              AND (assigned_manager_id IS NULL
                   OR public.profile_has_role(assigned_manager_id, 'property_manager')));
CREATE POLICY "properties_update_landlord" ON properties FOR UPDATE TO authenticated
  USING (landlord_id = auth.uid()) WITH CHECK (landlord_id = auth.uid());
CREATE POLICY "properties_update_manager" ON properties FOR UPDATE TO authenticated
  USING (assigned_manager_id = auth.uid()) WITH CHECK (assigned_manager_id = auth.uid());
CREATE POLICY "properties_delete_landlord" ON properties FOR DELETE TO authenticated
  USING (landlord_id = auth.uid());
CREATE POLICY "properties_admin_all" ON properties FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Anyone can view property images" ON properties_images;
DROP POLICY IF EXISTS "Property owners can insert images" ON properties_images;
DROP POLICY IF EXISTS "Property owners can delete images" ON properties_images;
DROP POLICY IF EXISTS "properties_images_select" ON properties_images;
DROP POLICY IF EXISTS "properties_images_insert_party" ON properties_images;
DROP POLICY IF EXISTS "properties_images_update_party" ON properties_images;
DROP POLICY IF EXISTS "properties_images_delete_party" ON properties_images;
DROP POLICY IF EXISTS "properties_images_admin_all" ON properties_images;
CREATE POLICY "properties_images_select" ON properties_images FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM properties p WHERE p.id = properties_images.property_id
                 AND (p.verification_status = 'approved' OR p.landlord_id = auth.uid()
                      OR p.assigned_manager_id = auth.uid()))
         OR public.is_admin());
CREATE POLICY "properties_images_insert_party" ON properties_images FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM properties p WHERE p.id = properties_images.property_id
                      AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "properties_images_update_party" ON properties_images FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM properties p WHERE p.id = properties_images.property_id
                 AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())))
  WITH CHECK (EXISTS (SELECT 1 FROM properties p WHERE p.id = properties_images.property_id
                      AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "properties_images_delete_party" ON properties_images FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM properties p WHERE p.id = properties_images.property_id
                 AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "properties_images_admin_all" ON properties_images FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Users can view own documents" ON user_documents;
DROP POLICY IF EXISTS "Users can insert own documents" ON user_documents;
DROP POLICY IF EXISTS "Admins can update verification status" ON user_documents;
DROP POLICY IF EXISTS "user_documents_select_own" ON user_documents;
DROP POLICY IF EXISTS "user_documents_insert_own_pending" ON user_documents;
DROP POLICY IF EXISTS "user_documents_delete_own_pending" ON user_documents;
DROP POLICY IF EXISTS "user_documents_admin_all" ON user_documents;
CREATE POLICY "user_documents_select_own" ON user_documents FOR SELECT TO authenticated
  USING (user_id = auth.uid());
CREATE POLICY "user_documents_insert_own_pending" ON user_documents FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND verification_status = 'pending'
              AND rejection_reason IS NULL AND reviewed_by IS NULL AND reviewed_at IS NULL);
CREATE POLICY "user_documents_delete_own_pending" ON user_documents FOR DELETE TO authenticated
  USING (user_id = auth.uid() AND verification_status = 'pending');
CREATE POLICY "user_documents_admin_all" ON user_documents FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Tenants can view own applications" ON rental_applications;
DROP POLICY IF EXISTS "Tenants can insert applications" ON rental_applications;
DROP POLICY IF EXISTS "Landlords can update their property applications" ON rental_applications;
DROP POLICY IF EXISTS "applications_select_parties" ON rental_applications;
DROP POLICY IF EXISTS "applications_insert_tenant_pending" ON rental_applications;
DROP POLICY IF EXISTS "applications_update_tenant" ON rental_applications;
DROP POLICY IF EXISTS "applications_update_property_party" ON rental_applications;
DROP POLICY IF EXISTS "applications_delete_tenant_open" ON rental_applications;
DROP POLICY IF EXISTS "applications_admin_all" ON rental_applications;
CREATE POLICY "applications_select_parties" ON rental_applications FOR SELECT TO authenticated
  USING (tenant_id = auth.uid()
         OR EXISTS (SELECT 1 FROM properties p WHERE p.id = rental_applications.property_id
                    AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "applications_insert_tenant_pending" ON rental_applications FOR INSERT TO authenticated
  WITH CHECK (tenant_id = auth.uid() AND public.current_user_role() = 'tenant'
              AND status = 'pending' AND reviewed_by IS NULL AND reviewed_at IS NULL
              AND EXISTS (SELECT 1 FROM properties p WHERE p.id = rental_applications.property_id
                          AND p.verification_status = 'approved'));
CREATE POLICY "applications_update_tenant" ON rental_applications FOR UPDATE TO authenticated
  USING (tenant_id = auth.uid()) WITH CHECK (tenant_id = auth.uid());
CREATE POLICY "applications_update_property_party" ON rental_applications FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM properties p WHERE p.id = rental_applications.property_id
                 AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())))
  WITH CHECK (EXISTS (SELECT 1 FROM properties p WHERE p.id = rental_applications.property_id
                      AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "applications_delete_tenant_open" ON rental_applications FOR DELETE TO authenticated
  USING (tenant_id = auth.uid() AND status IN ('pending', 'withdrawn'));
CREATE POLICY "applications_admin_all" ON rental_applications FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Users can view relevant leases" ON leases;
DROP POLICY IF EXISTS "Landlords can create leases" ON leases;
DROP POLICY IF EXISTS "Landlords can update leases" ON leases;
DROP POLICY IF EXISTS "leases_select_parties" ON leases;
DROP POLICY IF EXISTS "leases_insert_landlord" ON leases;
DROP POLICY IF EXISTS "leases_update_landlord" ON leases;
DROP POLICY IF EXISTS "leases_update_manager" ON leases;
DROP POLICY IF EXISTS "leases_delete_landlord_draft" ON leases;
DROP POLICY IF EXISTS "leases_admin_all" ON leases;
CREATE POLICY "leases_select_parties" ON leases FOR SELECT TO authenticated
  USING (tenant_id = auth.uid() OR landlord_id = auth.uid() OR manager_id = auth.uid());
CREATE POLICY "leases_insert_landlord" ON leases FOR INSERT TO authenticated
  WITH CHECK (landlord_id = auth.uid()
              AND EXISTS (SELECT 1 FROM properties p WHERE p.id = leases.property_id
                          AND p.landlord_id = auth.uid())
              AND (manager_id IS NULL OR public.profile_has_role(manager_id, 'property_manager')));
CREATE POLICY "leases_update_landlord" ON leases FOR UPDATE TO authenticated
  USING (landlord_id = auth.uid()) WITH CHECK (landlord_id = auth.uid());
CREATE POLICY "leases_update_manager" ON leases FOR UPDATE TO authenticated
  USING (manager_id = auth.uid()) WITH CHECK (manager_id = auth.uid());
CREATE POLICY "leases_delete_landlord_draft" ON leases FOR DELETE TO authenticated
  USING (landlord_id = auth.uid() AND status = 'draft');
CREATE POLICY "leases_admin_all" ON leases FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Users can view their payments" ON payments;
DROP POLICY IF EXISTS "Tenants can insert payments" ON payments;
DROP POLICY IF EXISTS "payments_select_parties" ON payments;
DROP POLICY IF EXISTS "payments_insert_tenant_pending" ON payments;
DROP POLICY IF EXISTS "payments_update_tenant_pending" ON payments;
DROP POLICY IF EXISTS "payments_update_landlord" ON payments;
DROP POLICY IF EXISTS "payments_delete_tenant_pending" ON payments;
DROP POLICY IF EXISTS "payments_admin_all" ON payments;
CREATE POLICY "payments_select_parties" ON payments FOR SELECT TO authenticated
  USING (tenant_id = auth.uid()
         OR EXISTS (SELECT 1 FROM leases l WHERE l.id = payments.lease_id
                    AND (l.landlord_id = auth.uid() OR l.manager_id = auth.uid())));
CREATE POLICY "payments_insert_tenant_pending" ON payments FOR INSERT TO authenticated
  WITH CHECK (tenant_id = auth.uid() AND payment_status = 'pending' AND paid_at IS NULL
              AND EXISTS (SELECT 1 FROM leases l WHERE l.id = payments.lease_id
                          AND l.tenant_id = auth.uid() AND l.status <> 'terminated'));
CREATE POLICY "payments_update_tenant_pending" ON payments FOR UPDATE TO authenticated
  USING (tenant_id = auth.uid() AND payment_status = 'pending')
  WITH CHECK (tenant_id = auth.uid());
CREATE POLICY "payments_update_landlord" ON payments FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM leases l WHERE l.id = payments.lease_id AND l.landlord_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM leases l WHERE l.id = payments.lease_id AND l.landlord_id = auth.uid()));
CREATE POLICY "payments_delete_tenant_pending" ON payments FOR DELETE TO authenticated
  USING (tenant_id = auth.uid() AND payment_status = 'pending');
CREATE POLICY "payments_admin_all" ON payments FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Users can view relevant requests" ON maintenance_requests;
DROP POLICY IF EXISTS "Tenants can create requests" ON maintenance_requests;
DROP POLICY IF EXISTS "Owners/managers can update requests" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_select_parties" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_insert_tenant_open" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_update_tenant" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_update_party" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_delete_tenant_open" ON maintenance_requests;
DROP POLICY IF EXISTS "maintenance_admin_all" ON maintenance_requests;
CREATE POLICY "maintenance_select_parties" ON maintenance_requests FOR SELECT TO authenticated
  USING (tenant_id = auth.uid() OR assigned_manager_id = auth.uid()
         OR EXISTS (SELECT 1 FROM properties p WHERE p.id = maintenance_requests.property_id
                    AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "maintenance_insert_tenant_open" ON maintenance_requests FOR INSERT TO authenticated
  WITH CHECK (tenant_id = auth.uid() AND status = 'open' AND assigned_manager_id IS NULL);
CREATE POLICY "maintenance_update_tenant" ON maintenance_requests FOR UPDATE TO authenticated
  USING (tenant_id = auth.uid()) WITH CHECK (tenant_id = auth.uid());
CREATE POLICY "maintenance_update_party" ON maintenance_requests FOR UPDATE TO authenticated
  USING (assigned_manager_id = auth.uid()
         OR EXISTS (SELECT 1 FROM properties p WHERE p.id = maintenance_requests.property_id
                    AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())))
  WITH CHECK (assigned_manager_id = auth.uid()
              OR EXISTS (SELECT 1 FROM properties p WHERE p.id = maintenance_requests.property_id
                         AND (p.landlord_id = auth.uid() OR p.assigned_manager_id = auth.uid())));
CREATE POLICY "maintenance_delete_tenant_open" ON maintenance_requests FOR DELETE TO authenticated
  USING (tenant_id = auth.uid() AND status = 'open');
CREATE POLICY "maintenance_admin_all" ON maintenance_requests FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Admins can view audit logs" ON audit_logs;
DROP POLICY IF EXISTS "audit_logs_select_admin" ON audit_logs;
CREATE POLICY "audit_logs_select_admin" ON audit_logs FOR SELECT TO authenticated
  USING (public.is_admin());

-- Storage (mirrors storage-policies.sql) ---------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES
  ('user-documents', 'user-documents', false, 10485760,
   ARRAY['application/pdf', 'image/jpeg', 'image/png']),
  ('property-images', 'property-images', true, 5242880,
   ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('user-avatars', 'user-avatars', false, 2097152,
   ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE
  SET public = EXCLUDED.public,
      file_size_limit = EXCLUDED.file_size_limit,
      allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Allow authenticated users to upload own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to read their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to update their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to delete their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow admins to read all documents" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_insert_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_select_own_or_admin" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_update_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_delete_own" ON storage.objects;
CREATE POLICY "storage_user_documents_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_documents_select_own_or_admin" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'user-documents'
         AND ((storage.foldername(name))[1] = auth.uid()::text OR public.is_admin()));
CREATE POLICY "storage_user_documents_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_documents_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "Anyone can view property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can upload their property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can update their property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can delete their property images" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_select_public" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_insert_owner" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_update_owner" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_delete_owner" ON storage.objects;
CREATE POLICY "storage_property_images_select_public" ON storage.objects FOR SELECT TO public
  USING (bucket_id = 'property-images');
CREATE POLICY "storage_property_images_insert_owner" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'property-images'
              AND ((storage.foldername(name))[1] = auth.uid()::text
                   AND public.current_user_role() IN ('landlord', 'property_manager')
                   OR public.is_admin()));
CREATE POLICY "storage_property_images_update_owner" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'property-images'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() IN ('landlord', 'property_manager')
              OR public.is_admin()))
  WITH CHECK (bucket_id = 'property-images'
              AND ((storage.foldername(name))[1] = auth.uid()::text
                   AND public.current_user_role() IN ('landlord', 'property_manager')
                   OR public.is_admin()));
CREATE POLICY "storage_property_images_delete_owner" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'property-images'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() IN ('landlord', 'property_manager')
              OR public.is_admin()));

DROP POLICY IF EXISTS "Allow users to upload avatars" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to read their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to update their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to delete their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_insert_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_select_related" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_update_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_delete_own" ON storage.objects;
CREATE POLICY "storage_user_avatars_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_avatars_select_related" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'user-avatars'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              OR ((storage.foldername(name))[1] ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
                  AND public.can_view_profile((storage.foldername(name))[1]::uuid))));
CREATE POLICY "storage_user_avatars_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_avatars_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

-- Create profile on signup (works even when email confirmation defers session).
-- Role comes from signup metadata but can never be admin.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name, phone, role, verification_status, account_status)
  VALUES (
    NEW.id,
    coalesce(NEW.raw_user_meta_data->>'full_name', ''),
    NEW.raw_user_meta_data->>'phone',
    CASE WHEN NEW.raw_user_meta_data->>'role' IN ('tenant','landlord','property_manager')
         THEN (NEW.raw_user_meta_data->>'role')::public.user_role ELSE 'tenant'::public.user_role END,
    'not_submitted', 'active')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- =====================================================
-- NOTIFICATIONS TABLE + RLS
-- (same block as PART 4 of supabase/SETUP-ALL-IN-ONE.sql, so existing
--  projects get the table via this security-migration path)
-- Owner can read own notifications and mark them read; only an admin
-- (or the service_role / SQL editor, which bypass RLS) can insert.
-- No DELETE policy: notifications cannot be deleted via the API.
-- =====================================================

CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (char_length(btrim(title)) > 0),
    body TEXT NOT NULL DEFAULT '',
    is_read BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_notifications_user_unread
  ON public.notifications(user_id) WHERE is_read = false;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

-- Owner updates may only flip is_read: RLS cannot reference OLD, so a
-- guard trigger stops an owner rewriting title/body/recipient.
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
