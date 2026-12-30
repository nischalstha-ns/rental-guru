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
