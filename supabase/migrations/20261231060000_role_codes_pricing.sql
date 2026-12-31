-- =====================================================
-- Rental Guru: unique user/property codes + landlord control
-- 2026-12-31. Idempotent; safe to re-run. Apply AFTER
-- 20261230050000_ecosystem.sql (staging first).
--
-- * profiles.user_code     RG-T/L/M/A-XXXXXX (unique, immutable)
-- * properties.property_code RG-P-XXXXXX    (unique, immutable)
-- * connect_tenant_by_code(code, property, rent): landlord connects
--   a tenant by their RG-T code -> creates active lease.
-- * landlord_set_tenant_status(tenant, status): landlord activates /
--   suspends only tenants on their own leases.
-- * find_profile_by_user_code(code): minimal lookup for connect UI.
-- Pricing itself needs no new columns: properties.monthly_rent /
-- security_deposit (listed price) and leases.monthly_rent (this
-- tenant's price) already exist and are landlord-writable under RLS
-- (managers are blocked from changing money by existing guards).
-- =====================================================

ALTER TABLE public.profiles   ADD COLUMN IF NOT EXISTS user_code TEXT;
ALTER TABLE public.properties ADD COLUMN IF NOT EXISTS property_code TEXT;

-- 6-char unambiguous suffix (no 0/O/1/I/L confusion in the alphabet).
CREATE OR REPLACE FUNCTION public.rg_code_suffix()
RETURNS TEXT LANGUAGE plpgsql VOLATILE SET search_path = public, pg_temp AS $$
DECLARE
  alphabet CONSTANT TEXT := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  out TEXT := '';
  i INT;
BEGIN
  FOR i IN 1..6 LOOP
    out := out || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
  END LOOP;
  RETURN out;
END $$;

CREATE OR REPLACE FUNCTION public.rg_assign_user_code()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE
  prefix TEXT;
  candidate TEXT;
  tries INT := 0;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- Immutable once assigned; backfill only when still NULL.
    IF OLD.user_code IS NOT NULL THEN
      NEW.user_code := OLD.user_code;
      RETURN NEW;
    END IF;
  END IF;
  IF NEW.user_code IS NOT NULL AND btrim(NEW.user_code) <> '' THEN
    NEW.user_code := upper(btrim(NEW.user_code));
    RETURN NEW;
  END IF;
  prefix := CASE NEW.role
    WHEN 'landlord' THEN 'RG-L-'
    WHEN 'property_manager' THEN 'RG-M-'
    WHEN 'admin' THEN 'RG-A-'
    ELSE 'RG-T-' END;
  LOOP
    candidate := prefix || public.rg_code_suffix();
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.profiles WHERE user_code = candidate);
    tries := tries + 1;
    IF tries > 50 THEN RAISE EXCEPTION 'could not allocate user_code'; END IF;
  END LOOP;
  NEW.user_code := candidate;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.rg_assign_property_code()
RETURNS TRIGGER LANGUAGE plpgsql SET search_path = public, pg_temp AS $$
DECLARE
  candidate TEXT;
  tries INT := 0;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.property_code IS NOT NULL THEN
    NEW.property_code := OLD.property_code;
    RETURN NEW;
  END IF;
  IF NEW.property_code IS NOT NULL AND btrim(NEW.property_code) <> '' THEN
    NEW.property_code := upper(btrim(NEW.property_code));
    RETURN NEW;
  END IF;
  LOOP
    candidate := 'RG-P-' || public.rg_code_suffix();
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.properties WHERE property_code = candidate);
    tries := tries + 1;
    IF tries > 50 THEN RAISE EXCEPTION 'could not allocate property_code'; END IF;
  END LOOP;
  NEW.property_code := candidate;
  RETURN NEW;
END $$;

-- Trigger names sort before profiles_guard/properties_guard so the code
-- is assigned before the privilege guards inspect the row.
DROP TRIGGER IF EXISTS aaa_assign_user_code ON public.profiles;
CREATE TRIGGER aaa_assign_user_code BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.rg_assign_user_code();
DROP TRIGGER IF EXISTS aaa_assign_property_code ON public.properties;
CREATE TRIGGER aaa_assign_property_code BEFORE INSERT OR UPDATE ON public.properties
  FOR EACH ROW EXECUTE FUNCTION public.rg_assign_property_code();

-- Backfill existing rows (trigger assigns on UPDATE when NULL).
UPDATE public.profiles   SET user_code = NULL     WHERE user_code IS NULL;
UPDATE public.properties SET property_code = NULL WHERE property_code IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS profiles_user_code_unique
  ON public.profiles (user_code) WHERE user_code IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS properties_property_code_unique
  ON public.properties (property_code) WHERE property_code IS NOT NULL;

-- Minimal lookup so a landlord can preview who a code belongs to.
-- Returns name/role/code only — no phone/email.
CREATE OR REPLACE FUNCTION public.find_profile_by_user_code(p_user_code TEXT)
RETURNS TABLE (id UUID, full_name TEXT, role public.user_role, user_code TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
  SELECT p.id, p.full_name, p.role, p.user_code
  FROM public.profiles p
  WHERE p.user_code = upper(btrim(p_user_code))
    AND auth.uid() IS NOT NULL
    AND public.current_user_role() IN ('landlord', 'admin')
$$;

-- Landlord connects a tenant by RG-T code to their own property.
-- Creates (or returns the existing) active lease at the landlord-set rent.
CREATE OR REPLACE FUNCTION public.connect_tenant_by_code(
  p_user_code TEXT,
  p_property_id UUID,
  p_monthly_rent NUMERIC,
  p_security_deposit NUMERIC DEFAULT NULL,
  p_start_date DATE DEFAULT CURRENT_DATE,
  p_end_date DATE DEFAULT NULL
)
RETURNS UUID LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_tenant public.profiles%ROWTYPE;
  v_property public.properties%ROWTYPE;
  v_lease_id UUID;
BEGIN
  IF auth.uid() IS NULL OR public.current_user_role() NOT IN ('landlord', 'admin') THEN
    RAISE EXCEPTION 'only landlords can connect tenants' USING ERRCODE = '42501';
  END IF;
  IF p_monthly_rent IS NULL OR p_monthly_rent <= 0 THEN
    RAISE EXCEPTION 'monthly rent must be above zero' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_tenant FROM public.profiles
   WHERE user_code = upper(btrim(p_user_code));
  IF NOT FOUND OR v_tenant.role <> 'tenant' THEN
    RAISE EXCEPTION 'no tenant found with that code' USING ERRCODE = 'P0002';
  END IF;
  IF v_tenant.account_status = 'suspended' THEN
    RAISE EXCEPTION 'that tenant account is suspended' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_property FROM public.properties WHERE id = p_property_id;
  IF NOT FOUND OR (v_property.landlord_id <> auth.uid() AND NOT public.is_admin()) THEN
    RAISE EXCEPTION 'property not found or not yours' USING ERRCODE = '42501';
  END IF;
  SELECT id INTO v_lease_id FROM public.leases
   WHERE property_id = p_property_id AND tenant_id = v_tenant.id
     AND status IN ('draft', 'active')
   ORDER BY created_at DESC LIMIT 1;
  IF v_lease_id IS NOT NULL THEN
    UPDATE public.leases SET monthly_rent = p_monthly_rent, status = 'active'
     WHERE id = v_lease_id;
    RETURN v_lease_id;
  END IF;
  INSERT INTO public.leases (
    property_id, tenant_id, landlord_id, start_date, end_date,
    monthly_rent, security_deposit, status)
  VALUES (
    p_property_id, v_tenant.id, v_property.landlord_id,
    COALESCE(p_start_date, CURRENT_DATE), p_end_date,
    p_monthly_rent,
    COALESCE(p_security_deposit, v_property.security_deposit, 0),
    'active')
  RETURNING id INTO v_lease_id;
  UPDATE public.properties SET availability_status = 'rented'
   WHERE id = p_property_id;
  INSERT INTO public.notifications (user_id, title, body)
  VALUES (v_tenant.id, 'Connected to your home',
          'Your landlord connected you (' || v_tenant.user_code ||
          ') to ' || v_property.title || ' at Rs ' ||
          trim(to_char(p_monthly_rent, 'FM999,999,999')) || '/month.')
  ON CONFLICT DO NOTHING;
  RETURN v_lease_id;
END $$;

-- Landlord activates/suspends only tenants on their own leases.
CREATE OR REPLACE FUNCTION public.landlord_set_tenant_status(
  p_tenant_id UUID,
  p_status TEXT
)
RETURNS VOID LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF p_status NOT IN ('active', 'suspended') THEN
    RAISE EXCEPTION 'status must be active or suspended' USING ERRCODE = '22023';
  END IF;
  IF NOT public.is_admin() AND NOT EXISTS (
    SELECT 1 FROM public.leases l
     WHERE l.tenant_id = p_tenant_id AND l.landlord_id = auth.uid()
       AND l.status IN ('draft', 'active', 'renewed')
  ) THEN
    RAISE EXCEPTION 'you can only manage tenants on your own leases'
      USING ERRCODE = '42501';
  END IF;
  UPDATE public.profiles
     SET account_status = p_status::public.account_status
   WHERE id = p_tenant_id AND role = 'tenant';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'tenant not found' USING ERRCODE = 'P0002';
  END IF;
END $$;

REVOKE EXECUTE ON FUNCTION public.rg_code_suffix() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.find_profile_by_user_code(TEXT) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.connect_tenant_by_code(TEXT, UUID, NUMERIC, NUMERIC, DATE, DATE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.landlord_set_tenant_status(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_profile_by_user_code(TEXT) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.connect_tenant_by_code(TEXT, UUID, NUMERIC, NUMERIC, DATE, DATE) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.landlord_set_tenant_status(UUID, TEXT) TO authenticated, service_role;
