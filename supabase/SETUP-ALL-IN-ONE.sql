-- =====================================================
-- RENT GURU - SETUP ALL IN ONE (FRESH Supabase project)
-- =====================================================
-- One paste-and-run file combining, in dependency order:
--   PART 1  supabase/migrations/initial.sql  (schema, indexes, audit)
--   PART 2  supabase/rls-policies.sql        (role helpers, guards, RLS,
--                                             profile-on-signup trigger)
--   PART 3  supabase/storage-policies.sql    (buckets + storage RLS;
--                                             needs the helpers from PART 2)
--   PART 4  notifications table + RLS        (needs profiles from PART 1
--                                             and is_admin() from PART 2)
--   PART 5  tenant alerts (invites/messages/notifications)
--   PART 6  security hardening 20261230020000 (suspended-account
--           lockout, invite/message/maintenance rules, bounds)
--   PART 7  realtime 20261230030000 (payments/maintenance/leases)
--   PART 8  advanced fixes 20261230040000 (admin approval RPCs,
--           approve-application -> lease, verification pending,
--           rejection_reason, composite indexes)
--
-- OWNER STEPS - do these in order:
--   1. Create (or unpause) a project at supabase.com and wait until it
--      is ready.
--   2. Open Dashboard -> SQL Editor -> New query, paste this ENTIRE
--      file, and click Run ONCE. Do not run the parts separately.
--   3. Authentication -> URL Configuration:
--        Site URL:      https://rental-guru-weld.vercel.app
--        Redirect URLs: add exactly
--                       https://rental-guru-weld.vercel.app/#/reset-password
--      (Password-reset emails only return to allow-listed URLs. If the
--      app later moves to a custom domain, update both values.)
--   4. Authentication -> Providers -> Email: make sure Email is enabled,
--      then choose the email-confirmation setting:
--        * "Confirm email" ON (recommended before real users): a new
--          user must click the confirmation link in their inbox before
--          they can sign in. Their profile row is still created by the
--          signup trigger in PART 2.
--        * "Confirm email" OFF (first testing only): registration signs
--          the user in immediately, but anyone can register with an
--          email address they do not own. Turn it back ON before
--          inviting real users.
--   5. Settings -> API: copy the Project URL and the publishable/anon
--      key for the app build (see README.md). NEVER put the
--      service_role key in the app or in the Vercel frontend.
--   6. Register once in the app, then make yourself admin here in the
--      SQL Editor (replace the email), and sign out/in again:
--        update public.profiles set role = 'admin'
--        where id = (select id from auth.users
--                    where email = 'you@example.com');
--
-- IMPORTANT - EXISTING PROJECT / DO NOT RE-RUN:
--   PART 1 creates enum types and tables and is NOT idempotent: a
--   second run of this whole file will fail. If initial.sql (or this
--   file) was already applied to the project - i.e. the tables already
--   exist - STOP, do not run this file. Run the rerunnable security
--   migration instead:
--        supabase/migrations/20261230000000_security_fixes.sql
--   It applies the same RLS/storage logic plus the notifications table
--   from PART 4, without recreating the schema.
--   PARTS 2-4 on their own are rerunnable (CREATE OR REPLACE
--   functions, DROP POLICY/TRIGGER IF EXISTS before CREATE,
--   CREATE TABLE/INDEX IF NOT EXISTS for notifications).
-- =====================================================


-- =====================================================
-- PART 1: supabase/migrations/initial.sql (verbatim)
-- =====================================================

-- =====================================================
-- RENT GURU - INITIAL SCHEMA MIGRATION
-- =====================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ENUM TYPES
CREATE TYPE user_role AS ENUM ('tenant', 'landlord', 'property_manager', 'admin');
CREATE TYPE account_status AS ENUM ('active', 'suspended', 'pending_review');
CREATE TYPE verification_status AS ENUM ('not_submitted', 'pending', 'approved', 'rejected');
CREATE TYPE document_type AS ENUM ('national_id', 'citizenship_front', 'passport', 'landlord_identity', 'property_manager_identity');
CREATE TYPE property_type AS ENUM ('apartment', 'house', 'condo', 'studio', 'townhouse', 'commercial');
CREATE TYPE availability_status AS ENUM ('available', 'rented', 'maintenance', 'off_market');
CREATE TYPE application_status AS ENUM ('pending', 'under_review', 'approved', 'rejected', 'withdrawn');
CREATE TYPE lease_status AS ENUM ('draft', 'active', 'expired', 'terminated', 'renewed');
CREATE TYPE payment_status AS ENUM ('pending', 'paid', 'partial', 'overdue', 'refunded');
CREATE TYPE payment_type AS ENUM ('rent', 'security_deposit', 'utility', 'late_fee', 'other');
CREATE TYPE maintenance_priority AS ENUM ('low', 'medium', 'high', 'urgent');
CREATE TYPE maintenance_status AS ENUM ('open', 'in_progress', 'completed', 'cancelled');
CREATE TYPE audit_action AS ENUM ('INSERT', 'UPDATE', 'DELETE', 'SELECT', 'LOGIN', 'LOGOUT');
CREATE TYPE audit_entity AS ENUM ('profile', 'property', 'application', 'lease', 'payment', 'maintenance_request', 'user_document');

-- TABLES
CREATE TABLE profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name VARCHAR(255) NOT NULL DEFAULT '',
    phone VARCHAR(20),
    avatar_path TEXT,
    role user_role NOT NULL DEFAULT 'tenant',
    verification_status verification_status NOT NULL DEFAULT 'not_submitted',
    account_status account_status NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE properties (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    landlord_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    assigned_manager_id UUID REFERENCES profiles(id) ON DELETE SET NULL,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    property_type property_type,
    address_line TEXT,
    city VARCHAR(100),
    district VARCHAR(100),
    province VARCHAR(100),
    latitude DECIMAL(10, 8),
    longitude DECIMAL(11, 8),
    monthly_rent NUMERIC(12, 2) NOT NULL CHECK (monthly_rent > 0),
    security_deposit NUMERIC(12, 2) NOT NULL CHECK (security_deposit >= 0),
    bedrooms INTEGER CHECK (bedrooms >= 0),
    bathrooms INTEGER CHECK (bathrooms >= 0),
    area_sq_ft NUMERIC(10, 2),
    furnishing_status VARCHAR(50),
    availability_status availability_status NOT NULL DEFAULT 'available',
    verification_status verification_status NOT NULL DEFAULT 'pending',
    rejection_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE properties_images (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    property_id UUID NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    mime_type VARCHAR(100) NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_primary BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE user_documents (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    document_type document_type NOT NULL,
    document_number VARCHAR(100),
    file_path TEXT NOT NULL,
    mime_type VARCHAR(100) NOT NULL,
    file_size INTEGER NOT NULL DEFAULT 0,
    verification_status verification_status NOT NULL DEFAULT 'pending',
    rejection_reason TEXT,
    reviewed_by UUID REFERENCES profiles(id),
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE rental_applications (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    property_id UUID NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    message TEXT,
    preferred_move_in_date DATE,
    status application_status NOT NULL DEFAULT 'pending',
    reviewed_by UUID REFERENCES profiles(id),
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(property_id, tenant_id)
);

CREATE TABLE leases (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    property_id UUID NOT NULL REFERENCES properties(id) ON DELETE RESTRICT,
    tenant_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    landlord_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    manager_id UUID REFERENCES profiles(id) ON DELETE SET NULL,
    start_date DATE,
    end_date DATE,
    monthly_rent NUMERIC(12, 2) NOT NULL CHECK (monthly_rent > 0),
    security_deposit NUMERIC(12, 2) NOT NULL CHECK (security_deposit >= 0),
    status lease_status NOT NULL DEFAULT 'draft',
    lease_document_path TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE payments (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    lease_id UUID NOT NULL REFERENCES leases(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
    amount NUMERIC(12, 2) NOT NULL CHECK (amount > 0),
    payment_type payment_type NOT NULL DEFAULT 'rent',
    due_date DATE NOT NULL,
    paid_at TIMESTAMPTZ,
    payment_status payment_status NOT NULL DEFAULT 'pending',
    transaction_reference VARCHAR(255),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE maintenance_requests (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    property_id UUID NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
    tenant_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
    assigned_manager_id UUID REFERENCES profiles(id) ON DELETE SET NULL,
    title VARCHAR(255) NOT NULL,
    description TEXT NOT NULL,
    priority maintenance_priority NOT NULL DEFAULT 'medium',
    status maintenance_status NOT NULL DEFAULT 'open',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE audit_logs (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    performed_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
    action audit_action NOT NULL,
    entity audit_entity NOT NULL,
    entity_id UUID,
    changes JSONB,
    ip_address INET,
    user_agent TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- INDEXES
CREATE INDEX idx_properties_landlord ON properties(landlord_id);
CREATE INDEX idx_properties_status ON properties(availability_status);
CREATE INDEX idx_properties_verification ON properties(verification_status);
CREATE INDEX idx_user_docs_user ON user_documents(user_id);
CREATE INDEX idx_user_docs_doc_type ON user_documents(document_type);
CREATE INDEX idx_user_docs_status ON user_documents(verification_status);
CREATE INDEX idx_applications_property ON rental_applications(property_id);
CREATE INDEX idx_applications_tenant ON rental_applications(tenant_id);
CREATE INDEX idx_leases_property ON leases(property_id);
CREATE INDEX idx_leases_tenant ON leases(tenant_id);
CREATE INDEX idx_leases_landlord ON leases(landlord_id);
CREATE INDEX idx_payments_lease ON payments(lease_id);
CREATE INDEX idx_payments_tenant ON payments(tenant_id);
CREATE INDEX idx_maintenance_property ON maintenance_requests(property_id);
CREATE INDEX idx_maintenance_tenant ON maintenance_requests(tenant_id);
CREATE INDEX idx_audit_logs_performed_by ON audit_logs(performed_by);
CREATE INDEX idx_audit_logs_created ON audit_logs(created_at DESC);
CREATE INDEX idx_properties_manager ON properties(assigned_manager_id);
CREATE INDEX idx_leases_manager ON leases(manager_id);
CREATE INDEX idx_payments_status ON payments(payment_status);
CREATE INDEX idx_applications_status ON rental_applications(status);
CREATE INDEX idx_maintenance_manager ON maintenance_requests(assigned_manager_id);
CREATE INDEX idx_audit_logs_entity ON audit_logs(entity, entity_id);

-- TRIGGER FUNCTION
CREATE OR REPLACE FUNCTION handle_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER profiles_updated_at BEFORE UPDATE ON profiles FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER properties_updated_at BEFORE UPDATE ON properties FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER user_documents_updated_at BEFORE UPDATE ON user_documents FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER rental_applications_updated_at BEFORE UPDATE ON rental_applications FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER leases_updated_at BEFORE UPDATE ON leases FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER payments_updated_at BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION handle_updated_at();
CREATE TRIGGER maintenance_requests_updated_at BEFORE UPDATE ON maintenance_requests FOR EACH ROW EXECUTE FUNCTION handle_updated_at();

-- REALTIME
ALTER PUBLICATION supabase_realtime ADD TABLE properties;
ALTER PUBLICATION supabase_realtime ADD TABLE rental_applications;
ALTER PUBLICATION supabase_realtime ADD TABLE maintenance_requests;

-- AUDIT LOG TRIGGERS
-- SECURITY DEFINER so the insert bypasses audit_logs RLS (authenticated users
-- get no INSERT policy on audit_logs, so they cannot forge entries).
-- performed_by is the authenticated actor (auth.uid()), never the row id;
-- it is NULL for service-role/system actions or when the actor has no
-- profile row (e.g. during profile deletion), avoiding FK failures.
-- Table names are mapped explicitly: TG_TABLE_NAME values such as
-- 'rental_applications' are not valid audit_entity labels.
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

    -- Redact the most sensitive fields from the audit copy.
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

CREATE TRIGGER profiles_audit AFTER INSERT OR UPDATE OR DELETE ON profiles FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER properties_audit AFTER INSERT OR UPDATE OR DELETE ON properties FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER user_documents_audit AFTER INSERT OR UPDATE OR DELETE ON user_documents FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER applications_audit AFTER INSERT OR UPDATE OR DELETE ON rental_applications FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER leases_audit AFTER INSERT OR UPDATE OR DELETE ON leases FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER payments_audit AFTER INSERT OR UPDATE OR DELETE ON payments FOR EACH ROW EXECUTE FUNCTION log_audit_event();
CREATE TRIGGER maintenance_audit AFTER INSERT OR UPDATE OR DELETE ON maintenance_requests FOR EACH ROW EXECUTE FUNCTION log_audit_event();

-- Apply order for a fresh setup:
--   1. migrations/initial.sql   (this file: schema + audit)
--   2. rls-policies.sql         (role helpers, guard triggers, table RLS)
--   3. storage-policies.sql     (buckets + storage RLS; needs helpers from 2)
-- Existing databases: apply migrations/20261230000000_security_fixes.sql instead.

-- =====================================================
-- PART 2: supabase/rls-policies.sql (verbatim)
-- =====================================================

-- =====================================================
-- RLS POLICIES + GUARD TRIGGERS (fresh setup step 2 of 3)
-- Apply after migrations/initial.sql, before storage-policies.sql.
-- Existing databases: use migrations/20261230000000_security_fixes.sql,
-- which contains this same logic plus the audit/schema fixes.
--
-- Key fixes vs. the original file:
--  * App role comes from public.profiles via SECURITY DEFINER helpers.
--    auth.jwt() ->> 'role' is the Postgres role ('authenticated'), never
--    the app role, so every original admin check was dead code.
--  * Profiles are no longer world-readable: own / admin / related party
--    (lease, application, or landlord<->assigned-manager) only. RLS is
--    row-level, so exposing a landlord row to all browsers would also
--    expose phone; public listings must not join profiles directly.
--  * WITH CHECK on every UPDATE policy (originals had none, so a row
--    could be moved to another owner).
--  * Protected columns (role, verification, status fields, parties,
--    amounts) are enforced by BEFORE triggers, because RLS policies
--    cannot reference OLD. Triggers are defence-in-depth behind the
--    policies, so a future policy edit cannot reopen escalation.
--  * First admin must be created with the service_role key or the SQL
--    editor (postgres role); no authenticated user can self-promote.
-- =====================================================

-- -----------------------------------------------------
-- Role helpers (SECURITY DEFINER: read profiles without
-- triggering profiles RLS -> no policy recursion)
-- -----------------------------------------------------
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

-- Own profile, admin, or a counterparty the viewer already deals with:
-- lease tenant<->landlord/manager, application tenant<->property
-- landlord/manager, property landlord<->assigned manager.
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

-- Invoker (NOT security definer) so current_user reflects the caller:
-- service_role API calls and direct postgres/SQL-editor sessions may
-- perform privileged changes (create first admin, correct parties).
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

-- -----------------------------------------------------
-- Guard triggers (protected columns / state transitions)
-- -----------------------------------------------------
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
    -- Landlord cannot self-approve verification.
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
    -- Assigned manager: listing upkeep only, no money/assignment changes.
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
    -- Tenant may edit while open, or withdraw; never self-approve.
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
    -- Landlord may only lease out a property they own.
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
  -- Assigned manager: dates/document only, no money/status/assignment.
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
    -- Tenant records a payment as pending verification only; the lease
    -- must be theirs. There is no invoice/schedule table, so the exact
    -- amount cannot be matched here -- landlord confirmation is the
    -- control, which is why tenant rows can never start paid/refunded.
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
    -- Tenant may only fix the transaction reference while pending.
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
    -- Landlord/manager: status and assignment only, not tenant's text.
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

-- -----------------------------------------------------
-- Policies (drop original + current names first: rerunnable)
-- -----------------------------------------------------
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

-- Leases: original manager clause COALESCE(manager_id, auth.uid()) made
-- every lease visible to everyone whenever manager_id was NULL.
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

-- Audit logs: admin read-only via API. Writes happen only through the
-- SECURITY DEFINER audit trigger; no INSERT/UPDATE/DELETE policy exists,
-- so entries cannot be forged or tampered with by authenticated users.
DROP POLICY IF EXISTS "Admins can view audit logs" ON audit_logs;
DROP POLICY IF EXISTS "audit_logs_select_admin" ON audit_logs;
CREATE POLICY "audit_logs_select_admin" ON audit_logs FOR SELECT TO authenticated
  USING (public.is_admin());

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
-- PART 3: supabase/storage-policies.sql (verbatim)
-- =====================================================

-- =====================================================
-- STORAGE BUCKETS & POLICIES (fresh setup step 3 of 3)
-- Apply after rls-policies.sql: admin/role checks use the
-- public.is_admin() / public.current_user_role() /
-- public.can_view_profile() helpers defined there. Storage policies
-- live on storage.objects but may call public-schema helpers.
-- Original file checked auth.jwt() ->> 'role', which is the Postgres
-- role ('authenticated'), so landlord/admin storage checks never matched.
--
-- Path convention (enforced): every object lives under a folder named
-- by its owner's auth uid:  <uid>/<file>.  Property images are in a
-- public bucket for listings, so reads are public; writes are limited
-- to the owner's own folder and to landlord/manager/admin app roles.
-- Note: because property-images is public, an unapproved property's
-- image is readable by anyone who knows its URL; keep unapproved
-- uploads out of this bucket or switch it private + signed URLs.
-- =====================================================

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

-- USER DOCUMENTS: own folder only; admin may read all.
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

-- PROPERTY IMAGES: public read; write only in own folder, only for
-- landlord/property_manager app roles (admin may manage any folder).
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

-- USER AVATARS: own folder write; read own, admin, or a related party's
-- avatar (same relation rules as profile visibility). The folder name
-- is cast to UUID only after a format check so malformed paths cannot
-- raise cast errors.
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

-- =====================================================
-- PART 4 - NOTIFICATIONS TABLE + RLS
-- (new in this file; also appended to
--  migrations/20261230000000_security_fixes.sql so existing projects
--  get it via the security-migration path)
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

-- =====================================================
-- PART 5 - TENANT ALERTS (verbatim copy of
-- migrations/20261230010000_tenant_alerts.sql; idempotent,
-- needs PARTS 1-4 above: schema, helpers, notifications)
-- =====================================================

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


-- =====================================================
-- PART 6 - SECURITY HARDENING (verbatim copy of
-- migrations/20261230020000_security_hardening.sql; idempotent,
-- needs PARTS 1-5 above)
-- =====================================================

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


-- =====================================================
-- PART 7: realtime (20261230030000)
-- =====================================================
-- ============================================================
-- REALTIME: payments, maintenance_requests, leases
-- ------------------------------------------------------------
-- The app subscribes to postgres_changes on these tables and
-- invalidates the matching Riverpod providers, so open screens
-- refresh live. notifications/messages/tenant_invites were added
-- to the publication in 20261230010000_tenant_alerts.sql; this
-- adds the remaining tables the app now listens to.
--
-- Safe to re-run: guarded, missing publication/tables are skipped.
-- RLS still applies to realtime: users only receive events for
-- rows their policies let them SELECT.
-- ============================================================
DO $$
DECLARE v_table TEXT;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    RAISE NOTICE 'supabase_realtime publication not found; skipping realtime setup';
    RETURN;
  END IF;
  FOREACH v_table IN ARRAY ARRAY['payments', 'maintenance_requests', 'leases'] LOOP
    IF to_regclass('public.' || v_table) IS NULL THEN
      RAISE NOTICE 'table public.% not found; skipping', v_table;
      CONTINUE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                    WHERE pubname = 'supabase_realtime'
                      AND schemaname = 'public' AND tablename = v_table) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
    END IF;
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'realtime setup skipped: %', SQLERRM;
END $$;


-- =====================================================
-- PART 8: advanced fixes (20261230040000)
-- =====================================================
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
