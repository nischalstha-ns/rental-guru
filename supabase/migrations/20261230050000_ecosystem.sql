-- ============================================================
-- ECOSYSTEM CONSOLIDATION (2026-12-30)
-- Buildings/rooms, utility bills, expense/income ledger,
-- deposits/refunds, billing config (cycle + late fee + VAT),
-- agreement documents, activity audit log.
--
-- OWNER STEP: run this once in the Supabase SQL Editor AFTER
-- 20261230040000_advanced_fixes.sql. Idempotent / rerunnable:
-- CREATE TABLE IF NOT EXISTS, ADD COLUMN IF NOT EXISTS,
-- DROP POLICY IF EXISTS + CREATE POLICY, guarded triggers and
-- realtime publication. Nothing destructive; no user data removed.
-- Until applied, the app's Manage screen shows a setup banner
-- and existing rent/property reporting keeps working.
--
-- Security model (same as earlier migrations):
--  * RLS on every new table; landlord owns rows
--    (landlord_id = auth.uid()), admin sees all.
--  * Tenants may READ only utility bills / deposits / agreements
--    that name them as tenant_id; they cannot write these tables.
--  * activity_logs: written only by SECURITY DEFINER trigger
--    (no client INSERT policy => cannot be forged); owner reads
--    own, admin reads all. `changes` payload is stored but the
--    app selects metadata only.
--  * VAT columns are calculation settings only; nothing here
--    files tax or claims IRD approval.
-- ============================================================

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

CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$;

REVOKE EXECUTE ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_privileged_actor() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_privileged_actor() TO authenticated, service_role;

-- Tables ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.buildings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  name VARCHAR(255) NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 255),
  address_line TEXT CHECK (address_line IS NULL OR char_length(address_line) <= 1000),
  city VARCHAR(100),
  floors INTEGER NOT NULL DEFAULT 1 CHECK (floors BETWEEN 1 AND 200),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.room_units (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  building_id UUID REFERENCES public.buildings(id) ON DELETE SET NULL,
  property_id UUID REFERENCES public.properties(id) ON DELETE SET NULL,
  name VARCHAR(255) NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 255),
  floor INTEGER NOT NULL DEFAULT 0 CHECK (floor BETWEEN -5 AND 200),
  monthly_rent NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (monthly_rent BETWEEN 0 AND 100000000),
  status TEXT NOT NULL DEFAULT 'vacant'
    CHECK (status IN ('vacant','occupied','maintenance','off_market')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.utility_bills (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  property_id UUID REFERENCES public.properties(id) ON DELETE SET NULL,
  room_unit_id UUID REFERENCES public.room_units(id) ON DELETE SET NULL,
  lease_id UUID REFERENCES public.leases(id) ON DELETE SET NULL,
  tenant_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  utility_type TEXT NOT NULL DEFAULT 'other'
    CHECK (utility_type IN ('electricity','water','internet','gas','waste','other')),
  period_label VARCHAR(50),
  units NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (units BETWEEN 0 AND 100000000),
  rate_per_unit NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (rate_per_unit BETWEEN 0 AND 100000000),
  fixed_charge NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (fixed_charge BETWEEN 0 AND 100000000),
  amount_paid NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (amount_paid BETWEEN 0 AND 100000000),
  status TEXT NOT NULL DEFAULT 'unpaid' CHECK (status IN ('unpaid','partial','paid')),
  due_date DATE,
  paid_at TIMESTAMPTZ,
  note TEXT CHECK (note IS NULL OR char_length(note) <= 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.ledger_entries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  property_id UUID REFERENCES public.properties(id) ON DELETE SET NULL,
  building_id UUID REFERENCES public.buildings(id) ON DELETE SET NULL,
  kind TEXT NOT NULL CHECK (kind IN ('income','expense')),
  category VARCHAR(100) NOT NULL CHECK (char_length(btrim(category)) BETWEEN 1 AND 100),
  amount NUMERIC(12,2) NOT NULL CHECK (amount > 0 AND amount <= 100000000),
  entry_date DATE NOT NULL DEFAULT CURRENT_DATE,
  payment_method VARCHAR(50),
  note TEXT CHECK (note IS NULL OR char_length(note) <= 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.deposit_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  property_id UUID REFERENCES public.properties(id) ON DELETE SET NULL,
  lease_id UUID REFERENCES public.leases(id) ON DELETE SET NULL,
  tenant_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount_held NUMERIC(12,2) NOT NULL CHECK (amount_held > 0 AND amount_held <= 100000000),
  amount_refunded NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (amount_refunded BETWEEN 0 AND 100000000),
  deductions NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (deductions BETWEEN 0 AND 100000000),
  status TEXT NOT NULL DEFAULT 'held'
    CHECK (status IN ('held','partially_refunded','refunded','forfeited')),
  received_at TIMESTAMPTZ,
  refunded_at TIMESTAMPTZ,
  note TEXT CHECK (note IS NULL OR char_length(note) <= 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT deposit_records_refund_within_held
    CHECK (amount_refunded + deductions <= amount_held)
);

CREATE TABLE IF NOT EXISTS public.billing_configs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  property_id UUID REFERENCES public.properties(id) ON DELETE CASCADE,
  cycle TEXT NOT NULL DEFAULT 'monthly'
    CHECK (cycle IN ('monthly','quarterly','half_yearly','yearly')),
  due_day INTEGER NOT NULL DEFAULT 1 CHECK (due_day BETWEEN 1 AND 28),
  grace_days INTEGER NOT NULL DEFAULT 5 CHECK (grace_days BETWEEN 0 AND 90),
  late_fee_type TEXT NOT NULL DEFAULT 'none'
    CHECK (late_fee_type IN ('none','flat','percent')),
  late_fee_value NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (late_fee_value BETWEEN 0 AND 100000000),
  late_fee_cap NUMERIC(12,2) CHECK (late_fee_cap IS NULL OR late_fee_cap BETWEEN 0 AND 100000000),
  vat_enabled BOOLEAN NOT NULL DEFAULT false,
  vat_rate_percent NUMERIC(5,2) NOT NULL DEFAULT 13 CHECK (vat_rate_percent BETWEEN 0 AND 100),
  vat_inclusive BOOLEAN NOT NULL DEFAULT false,
  pan_vat_number VARCHAR(50),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT billing_configs_late_percent_cap
    CHECK (late_fee_type <> 'percent' OR late_fee_value <= 100)
);
-- One default (property-less) config per landlord; one per property.
CREATE UNIQUE INDEX IF NOT EXISTS idx_billing_configs_default
  ON public.billing_configs(landlord_id) WHERE property_id IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_billing_configs_property
  ON public.billing_configs(landlord_id, property_id) WHERE property_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.agreement_documents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  landlord_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  property_id UUID REFERENCES public.properties(id) ON DELETE SET NULL,
  lease_id UUID REFERENCES public.leases(id) ON DELETE SET NULL,
  tenant_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  title VARCHAR(255) NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 255),
  doc_type TEXT NOT NULL DEFAULT 'agreement'
    CHECK (doc_type IN ('agreement','id_copy','pan','other')),
  file_path TEXT CHECK (file_path IS NULL OR char_length(file_path) <= 1000),
  start_date DATE,
  expiry_date DATE,
  note TEXT CHECK (note IS NULL OR char_length(note) <= 2000),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT agreement_documents_dates
    CHECK (start_date IS NULL OR expiry_date IS NULL OR expiry_date >= start_date)
);

CREATE TABLE IF NOT EXISTS public.activity_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  landlord_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  action TEXT NOT NULL CHECK (action IN ('INSERT','UPDATE','DELETE')),
  entity TEXT NOT NULL,
  entity_id UUID,
  changes JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Link existing rows into the ecosystem (nullable, additive) -----
ALTER TABLE public.properties
  ADD COLUMN IF NOT EXISTS building_id UUID REFERENCES public.buildings(id) ON DELETE SET NULL;
ALTER TABLE public.leases
  ADD COLUMN IF NOT EXISTS room_unit_id UUID REFERENCES public.room_units(id) ON DELETE SET NULL;

-- Indexes ---------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_buildings_landlord ON public.buildings(landlord_id);
CREATE INDEX IF NOT EXISTS idx_room_units_landlord ON public.room_units(landlord_id);
CREATE INDEX IF NOT EXISTS idx_room_units_building ON public.room_units(building_id);
CREATE INDEX IF NOT EXISTS idx_utility_bills_landlord_due ON public.utility_bills(landlord_id, due_date);
CREATE INDEX IF NOT EXISTS idx_utility_bills_tenant ON public.utility_bills(tenant_id);
CREATE INDEX IF NOT EXISTS idx_ledger_landlord_date ON public.ledger_entries(landlord_id, entry_date DESC);
CREATE INDEX IF NOT EXISTS idx_ledger_property ON public.ledger_entries(property_id);
CREATE INDEX IF NOT EXISTS idx_deposits_landlord ON public.deposit_records(landlord_id);
CREATE INDEX IF NOT EXISTS idx_deposits_tenant ON public.deposit_records(tenant_id);
CREATE INDEX IF NOT EXISTS idx_agreements_landlord_expiry ON public.agreement_documents(landlord_id, expiry_date);
CREATE INDEX IF NOT EXISTS idx_activity_landlord_created ON public.activity_logs(landlord_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_activity_actor_created ON public.activity_logs(actor_id, created_at DESC);

-- updated_at + owner-immutability guard ----------------------------
CREATE OR REPLACE FUNCTION public.guard_ecosystem_owner()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
BEGIN
  IF public.is_privileged_actor() OR public.is_admin() THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.landlord_id <> auth.uid() THEN
      RAISE EXCEPTION 'landlord_id must be the signed-in user';
    END IF;
  ELSIF TG_OP = 'UPDATE' THEN
    IF NEW.landlord_id <> OLD.landlord_id THEN
      RAISE EXCEPTION 'landlord_id cannot be changed';
    END IF;
  END IF;
  RETURN NEW;
END; $$;
REVOKE EXECUTE ON FUNCTION public.guard_ecosystem_owner() FROM PUBLIC, anon;

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['buildings','room_units','utility_bills',
    'ledger_entries','deposit_records','billing_configs','agreement_documents']
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', t || '_updated_at', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON public.%I '
                   'FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at()',
                   t || '_updated_at', t);
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', t || '_guard_owner', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON public.%I '
                   'FOR EACH ROW EXECUTE FUNCTION public.guard_ecosystem_owner()',
                   t || '_guard_owner', t);
  END LOOP;
END $$;

-- Activity audit trigger (SECURITY DEFINER; clients cannot insert) -
CREATE OR REPLACE FUNCTION public.log_ecosystem_activity()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp AS $$
DECLARE
  v_actor UUID := auth.uid();
  v_row JSONB := to_jsonb(COALESCE(NEW, OLD));
BEGIN
  IF v_actor IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_actor) THEN
    v_actor := NULL;
  END IF;
  INSERT INTO public.activity_logs (actor_id, landlord_id, action, entity, entity_id, changes)
  VALUES (
    v_actor,
    NULLIF(v_row ->> 'landlord_id', '')::UUID,
    TG_OP,
    TG_TABLE_NAME,
    NULLIF(v_row ->> 'id', '')::UUID,
    CASE TG_OP WHEN 'UPDATE'
      THEN jsonb_build_object('old', to_jsonb(OLD), 'new', to_jsonb(NEW))
      ELSE v_row END
  );
  RETURN COALESCE(NEW, OLD);
END; $$;
REVOKE EXECUTE ON FUNCTION public.log_ecosystem_activity() FROM PUBLIC, anon;

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['buildings','room_units','utility_bills',
    'ledger_entries','deposit_records','billing_configs','agreement_documents']
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', t || '_activity', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I '
                   'FOR EACH ROW EXECUTE FUNCTION public.log_ecosystem_activity()',
                   t || '_activity', t);
  END LOOP;
END $$;

-- RLS ---------------------------------------------------------------
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['buildings','room_units','utility_bills',
    'ledger_entries','deposit_records','billing_configs',
    'agreement_documents','activity_logs']
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;
END $$;

-- Owner-full-access tables (landlord owns, admin all).
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['buildings','room_units','ledger_entries','billing_configs']
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_select_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated '
                   'USING (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_select_owner', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_insert_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated '
                   'WITH CHECK (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_insert_owner', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_update_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated '
                   'USING (landlord_id = auth.uid() OR public.is_admin()) '
                   'WITH CHECK (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_update_owner', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_delete_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO authenticated '
                   'USING (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_delete_owner', t);
  END LOOP;
END $$;

-- Tenant-readable tables: owner writes, named tenant reads own.
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['utility_bills','deposit_records','agreement_documents']
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_select_owner_tenant', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated '
                   'USING (landlord_id = auth.uid() OR tenant_id = auth.uid() '
                   'OR public.is_admin())',
                   t || '_select_owner_tenant', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_insert_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated '
                   'WITH CHECK (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_insert_owner', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_update_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated '
                   'USING (landlord_id = auth.uid() OR public.is_admin()) '
                   'WITH CHECK (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_update_owner', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_delete_owner', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR DELETE TO authenticated '
                   'USING (landlord_id = auth.uid() OR public.is_admin())',
                   t || '_delete_owner', t);
  END LOOP;
END $$;

-- Activity: read own (as landlord or actor) or admin; NO client
-- insert/update/delete policy at all (trigger-only writes).
DROP POLICY IF EXISTS activity_logs_select_own ON public.activity_logs;
CREATE POLICY activity_logs_select_own ON public.activity_logs
  FOR SELECT TO authenticated
  USING (landlord_id = auth.uid() OR actor_id = auth.uid() OR public.is_admin());

-- Realtime (guarded; RLS still filters rows) ----------------------
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['buildings','room_units','utility_bills',
    'ledger_entries','deposit_records','agreement_documents']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_publication_tables
                   WHERE pubname = 'supabase_realtime'
                     AND schemaname = 'public' AND tablename = t) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'realtime publication update skipped: %', SQLERRM;
END $$;
