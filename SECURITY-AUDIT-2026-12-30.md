# Rental Guru — Security Audit + Fix Report (2026-12-30, round 2)

Scope: local `~/workspace/rental-guru-fix` only (Flutter + Supabase SQL +
face-verify Edge Function + Vercel/Android/iOS config). No live DB changes,
no credentials read or exposed, nothing pushed. This round builds on the
same-day `20261230000000_security_fixes.sql` / tenant-alerts work, which
already fixed role-from-JWT, profile visibility, protected columns,
payment self-confirmation and storage folder rules — those were re-checked
and left intact.

## Fixed — High

1. **Suspended accounts kept full API access.** Only the app router blocked
   `suspended`/`pending_review` users; direct PostgREST/Storage calls with
   their JWT still worked. New migration adds restrictive RLS policies
   (`is_active_account()`) on every table and on private storage
   reads/writes. Own-profile SELECT remains so the account-status screen
   loads; service_role/SQL editor can still restore an admin.
   `accept_tenant_invite` and `generate_due_alerts` (SECURITY DEFINER, so
   RLS does not apply) check active status explicitly. face-verify now
   requires `account_status = 'active'` (was: only rejected `suspended`).
2. **Invite theft via unconfirmed email.** Email invites were visible to,
   and acceptable by, any account registered with that email — with
   "Confirm email" off, an attacker could register a victim's email and
   steal the lease. Select policy + accept RPC now require
   `email_confirmed_at`. Accept also requires an active tenant-role
   account (landlord/manager/admin can no longer accept into a lease).
3. **Invite terms mutable after sending + weak tokens.** Landlord could
   change rent/property/email/expiry after sharing a code
   (bait-and-switch), set a guessable token, or a far-future expiry.
   Guard now enforces token ≥16 alphanumerics, expiry ≤30 days, and all
   terms immutable (only revoke/expire). Client token length 10 → 16
   chars (80 bits). Existing pending 10-char invites still accept, but
   cannot be edited; reissue for the stronger code.
4. **Maintenance requests against any property.** Insert policy only
   checked `tenant_id = auth.uid()`, so any tenant could spam any
   landlord with fake requests. Active lease for that property now
   required in policy + guard + (client already derived it from a lease).
5. **Messages to anyone.** Any signed-in user could message any profile
   (spam/harassment, plus a notification). Insert now requires a related
   party (`can_message`: lease/application/manager relation or admin)
   with an active account, body ≤2000 chars. Client-side direct
   `notifications` inserts removed (DB trigger already creates them;
   client insert was RLS-blocked and would be a spam vector if allowed).
6. **`generate_due_alerts()` global for every user.** Any authenticated
   user triggered a full scan notifying all tenants/landlords. Now
   scoped to the caller; cron/service_role/SQL editor remain global.
   (Note: inside SECURITY DEFINER, `current_user` is the owner, so the
   scope check uses `auth.uid()`/`auth.role()`, not `is_privileged_actor()`.)

## Fixed — Medium

7. **Upload type confusion / path injection.** Document upload trusted
   caller file name for extension (could contain `/`), caller MIME and
   size, any document type; avatar had no validation at all. Both now
   sniff magic bytes (JPEG/PNG/PDF documents, JPEG/PNG/WebP avatar),
   enforce size (10 MB / 2 MB), own-uid check, server-shaped object
   path, and delete the storage object if the metadata insert fails
   (orphaned identity documents). DB guard mirrors path/mime/size rules.
   `citizenship_back` + `live_face_photo` added to the document_type
   enum — the app already uploaded both, so back-of-document inserts
   previously failed after upload.
8. **Face capture discarded the photo** while claiming success. It now
   uploads to the private `user-documents` bucket as `live_face_photo`
   for admin review and only reports success after upload. It still does
   not claim automated matching/liveness (see Remaining).
9. **Service-role key could ship in the client.** `EnvironmentConfig`
   accepted any https URL + any key. It now refuses `sb_secret_…` keys
   and JWTs whose role claim is `service_role`, and requires a bare
   https origin (no credentials/path/query).
10. **CSV formula injection** in the payments export: a transaction
    reference starting with `= + - @` ran as a spreadsheet formula.
    Such cells are now apostrophe-prefixed; quoting retained.
11. **Notification deep-link injection.** Any `link_route` starting with
    `/` was navigated to (incl. `/accept-invite?code=…`, admin routes).
    Client now follows an exact allowlist; DB guard + `notify_user`
    enforce a plain in-app path shape and length caps.
12. **face-verify DoS/abuse:** request body was fully buffered before the
    size check (now streamed with a hard cap + Content-Length pre-check),
    no AWS fetch timeout (now 15 s), unvalidated region interpolated into
    the host (now shape-checked), no rate limit (now best-effort
    10/hour/user per isolate — see Remaining for the real control).
13. **Mass-assignment / unbounded input (client + DB):** property
    create/update strip verification/rejection fields and force
    `landlord_id = caller`; profile update allowlist + avatar-path
    ownership + phone/name validation; application message ≤2000 and
    only to approved+available properties; payment amount cap
    (≤12×rent+deposit in DB, finite/≤Rs 1 crore in client) and due-date
    window; guard bounds for text lengths, lat/long, rooms, money caps,
    lease dates/document path, property-image metadata; list queries
    capped; property search escapes LIKE wildcards and clamps paging.
14. **Account enumeration** in auth error mapping ("User not found" /
    "already registered") replaced with generic messages. Password
    policy 8 → 10–128 chars for register/reset (existing passwords still
    sign in). Sign-up profile write is insert-only
    (`ignoreDuplicates`) so it can never overwrite an admin-set status.
15. **Platform/web hardening:** Android `allowBackup=false` (session
    tokens in shared prefs), `usesCleartextTraffic=false`, explicit
    INTERNET + CAMERA permissions (release build previously had no
    INTERNET permission in the main manifest); iOS camera/photo usage
    strings (previously missing → crash/rejection); Vercel security
    headers (CSP allowing Flutter/CanvasKit + Supabase, frame-ancestors
    none, nosniff, no-referrer, Permissions-Policy with camera=self for
    face capture, HSTS, COOP); `.gitignore` covers `.env*`, keystores,
    service-account JSON.
16. **Defence in depth (SQL):** `anon` table grants revoked,
    `audit_logs` read-only for authenticated, trigger functions lose
    client EXECUTE.

## Checked, already OK

- No secrets in worktree or tracked files (pattern scan: JWTs,
  `sb_secret_`, AWS keys, private keys — only the new guard's prefix
  string and a fake test value). Only publishable/anon key via
  `--dart-define`; `assets/.env` gitignored and not bundled.
- Role cannot self-escalate to admin (client sanitiser + profile guard +
  signup trigger); payments cannot self-confirm; profiles/documents not
  world-readable; storage buckets private except property-images
  (public-read caveat already documented in storage-policies.sql:
  unapproved property images are URL-readable — keep sensitive images
  out of that bucket).
- No XSS surface in Flutter UI (no HTML rendering); user text renders as
  `Text`. SQL injection: all queries parameterised via PostgREST; the
  one `.or()` uses the server-issued uid; search `ilike` now escaped.
- Demo dashboards are sample data, no Supabase access.
- Error mapping does not leak raw PostgREST/Storage errors to UI.

## Remaining / owner steps (NOT done here)

1. **Apply the migration** (owner, Supabase SQL Editor):
   `supabase/migrations/20261230020000_security_hardening.sql` after the
   two earlier 20261230 migrations. Fresh projects get it as PART 6 of
   `SETUP-ALL-IN-ONE.sql`. Until applied, fixes 1–6 and DB-side bounds
   are not live. **NOT TESTED against a live/staging DB** (no Postgres
   available locally; SQL reviewed + dollar-quote/paren balance checked,
   SETUP copy verified verbatim). Test on a staging project first,
   especially: suspended user blocked, invite accept (confirmed email),
   message to related tenant, maintenance create, due-alerts RPC.
2. **Supabase Auth settings:** "Confirm email" ON, password policy
   (min length + leaked-password protection), rate limits/CAPTCHA,
   redirect allowlist exactly `https://rental-guru-weld.vercel.app/#/reset-password`
   (+ email-confirmation URL if used). Enable MFA for admin accounts.
3. **face-verify:** no liveness/anti-spoofing (a photo of a photo can
   enroll/verify), no consent record, duplicate-face check is
   search-then-index (race possible), rate limit is isolate-local.
   Set AWS budget alarm + least-privilege Rekognition IAM, function
   `ALLOWED_ORIGINS=https://rental-guru-weld.vercel.app`, and decide
   whether automated matching is relied on at all vs admin review.
   NOT TESTED (no Deno/AWS locally); code reviewed only.
4. **Android release signing** still uses debug keys (existing TODO in
   `android/app/build.gradle.kts`) — owner keystore required before
   distribution. Session tokens on web live in localStorage (Supabase
   default); CSP reduces XSS risk but any XSS would expose them.
5. Phone-only invites are bearer-token only (no phone verification);
   share codes over a trusted channel. Invite tokens are stored in
   plaintext in `tenant_invites` (visible to landlord + confirmed
   invitee) — hashing tokens at rest is a future improvement.
6. Dependency vulnerability scan (`flutter pub outdated`/advisories)
   NOT TESTED in this pass.

## Verification

- `flutter analyze` — No issues found.
- `flutter test` — 34/34 passed (incl. 8 new tests in
  `test/security_test.dart`: key guard, URL shape, upload sniffing,
  password/confirm validators, notification route allowlist, CSV
  formula injection).
- `flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co
  --dart-define=SUPABASE_PUBLISHABLE_KEY=test` — succeeded.
- Secret pattern scan — clean (no credential values).
- Live site / live DB — NOT TESTED (no live changes authorised).

Build web result: **✓ Built build/web** (470.5s compile, wasm dry run succeeded).
