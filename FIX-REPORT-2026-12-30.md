# Rental Guru fix report — 2026-12-30

Approved by Nischal ("Go ahead — code edit garera analyze/test/build chalau").
Nothing pushed; parent pushes.

## Fixed
- **RLS/security**: role helpers from profiles (JWT role claim was dead),
  no self role/verification/account escalation (guard triggers), profile
  privacy (own/admin/related), payments tenant pending-only + landlord
  confirmation transitions, property no self-approval, lease parties-only,
  applications/documents/maintenance state guards, WITH CHECK everywhere,
  audit trigger entity mapping + auth.uid() actor + DELETE + redaction,
  storage owner-folder + bucket limits, signup profile trigger (never admin).
  Existing DB: `supabase/migrations/20261230000000_security_fixes.sql`.
  Fresh: initial.sql → rls-policies.sql → storage-policies.sql.
- **Face-verify**: JWT required, identity from token (client userId ignored),
  CORS allowlist, size/magic-byte validation, real AWS SigV4, fail-closed.
- **Router/RoleGuard**: deep screens reachable, only public→home bounce,
  suspended gate, admin/landlord/manager areas role-gated, extra routes wired
  (profile, my properties, add property, application review, tenants,
  leases, payment tracking, pay-now).
- **Repositories**: payments, maintenance, applications, property
  detail/list/my, leases — real Supabase queries, no UnimplementedError.
- **Pay Now**: amount prefilled from lease monthly rent, editable, note/
  reference, recorded pending verification (not self-paid).
- **Maintenance**: title field, priority enum fixed, property from active lease.
- **Missing env**: fresh clone builds; setup screen instead of crash;
  config via --dart-define (README run guide).
- **Analyze/test**: 75 issues → 0; template counter test replaced (3 tests).
- **Junk removed locally**: `0`, `lib_tmp_b64.txt`, `build_all.py`,
  `fix_files.py` (deletions — snapshot push may not support, delete in UI if needed).

## Verification evidence
- `flutter analyze`: No issues found.
- `flutter test`: 3/3 passed.
- `flutter build web` (dummy defines): Built build/web.
- `flutter build apk --debug`: FAILED in this VM — Gradle wrapper download
  network error (broken pipe), not a code error. Retry on shop machine.
- SQL/Deno NOT executed against live Supabase (project paused): apply
  migration to staging first, test tenant/landlord/manager/admin flows.
- Historical rows under old policies not rewritten; review stray admins/
  self-approved listings/paid payments; set real admin via SQL editor.

## Run (short)
1. Unpause/create Supabase, run SQL order above, enable Email auth.
2. `flutter run --dart-define=SUPABASE_URL=https://YOUR.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=...`
3. Register, then SQL: update profiles set role='admin' where id=...;
Full guide in README.md.
