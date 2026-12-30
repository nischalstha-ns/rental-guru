# Rental Guru

Flutter + Supabase rental management app for Nepal: tenant, landlord,
property manager and admin roles; properties, applications, leases,
payments (pending landlord verification), maintenance and identity
verification.

## How to run

### 1. Supabase project (owner step)
1. Create or unpause a project at supabase.com.
2. **Fresh project:** open Dashboard → SQL Editor → New query, paste
   the whole of `supabase/SETUP-ALL-IN-ONE.sql`, and click Run **once**.
   It combines `supabase/migrations/initial.sql` →
   `supabase/rls-policies.sql` → `supabase/storage-policies.sql` →
   the `notifications` table + RLS, in that order. Do not re-run it:
   the initial-schema part creates types/tables and is not idempotent.
   **Existing project** (initial schema already applied): do not run
   the all-in-one file; run the rerunnable migrations in order instead:
   `20261230000000_security_fixes.sql`, then
   `20261230010000_tenant_alerts.sql`, then
   `20261230020000_security_hardening.sql` (suspended-account lockout,
   invite/message/maintenance rules, input bounds). Until the last one
   is applied, suspended accounts are blocked only by the app UI, not
   by the API.
3. Authentication → URL Configuration:
   - Site URL: `https://rental-guru-weld.vercel.app`
   - Redirect URLs: add exactly
     `https://rental-guru-weld.vercel.app/#/reset-password`
     (password-reset emails only return to allow-listed URLs; update
     both if the app moves to a custom domain).
4. Authentication → Providers → Email: enable Email, then choose
   "Confirm email": **on** before real users (new users must click the
   confirmation link before signing in; their profile is still created
   by trigger), or **off** for first testing only (instant sign-in,
   but anyone can register with an email they do not own).
5. Copy Project URL + publishable/anon key from Settings → API.
   **Never** put the service-role key in the app.
6. Make yourself admin after registering once (SQL Editor), then sign
   out/in:
   `update public.profiles set role='admin' where id = (select id from auth.users where email='you@example.com');`

### 2. Run the app
```bash
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```
Without the defines the app shows a setup screen instead of crashing.
`assets/.env.example` documents the same two values for reference;
the app reads `--dart-define`, not a bundled `.env` file.

Web: `flutter run -d chrome --dart-define=...`
Android debug APK: `flutter build apk --debug --dart-define=...`

### 3. Face verification (optional)
Deploy `supabase/functions/face-verify` and set function secrets
`AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
`FACE_COLLECTION_ID`, `ALLOWED_ORIGINS`. The function requires a
signed-in user and fails closed without AWS credentials. Manual admin
review works without it.

## Security notes
- RLS on every table; users cannot change their own role/verification/
  account status, cannot mark their own payment paid, and cannot read
  other users' profiles/documents (see security migrations).
- Suspended/pending-review accounts are locked out at the API by
  restrictive RLS policies (after the 20261230020000 migration), not
  just hidden by the UI. The app refuses to start with a service-role
  or secret key, uploads are type-sniffed from magic bytes, and invite
  codes are 16 characters with immutable terms.
- Payments recorded by tenants stay `pending` until landlord/admin
  confirms receipt.
- Release Android builds need your own keystore; debug signing is only
  for testing. Configure `android/key.properties` (not committed) and
  a release signingConfig before Play Store upload.

## Tests
```bash
flutter analyze
flutter test
flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=test
```
