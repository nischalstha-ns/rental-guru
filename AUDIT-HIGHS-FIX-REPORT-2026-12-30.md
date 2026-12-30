# Rental Guru — Audit Highs Fix Report (2026-12-30)

Fixes for `AUDIT-ADVANCED-2026-12-30.md` highs. Not pushed. Live Supabase
NOT TESTED (no live queries run); owner must apply
`supabase/migrations/20261230040000_advanced_fixes.sql` (staging first,
after 20261230020000 hardening; do not re-run older files after it).
Fresh projects: `supabase/SETUP-ALL-IN-ONE.sql` now includes it as
PART 8 (realtime 20261230030000 added as PART 7).

## What was fixed

1. **Admin property/identity approval real (§3.1)** — new
   `lib/features/admin/domain/admin_repository.dart` + real screens:
   property queue + `/admin/properties/:id`, identity queue +
   `/admin/verifications/:id` (documents list), user management with
   suspend/reactivate + role change, `/admin/suspended`,
   `/admin/roles`, audit logs (metadata only, no `changes` payload).
   Approve/reject with required rejection reason. RPC-first
   (`admin_review_property`, `admin_review_identity`), direct-update
   fallback with 0-row check if migration not applied yet.
2. **Landlord approve → lease + rented (§3.4)** —
   `approve_rental_application` RPC (landlord/manager/admin; refuses
   non-approved/non-available property, already-decided application,
   second active lease; lease rent/deposit from property, start =
   preferred move-in or today, 1-year term; property → `rented`).
   Client fallback does the same steps with revert-on-failure.
   `rental_applications.rejection_reason` column + model + reason
   dialog; tenant sees the reason.
3. **Payment confirm paid (§3.3)** — `confirmPaid()` (landlord/admin
   button on payment card; pending/partial/overdue → paid + paid_at,
   0-row = honest failure). `makePayment` now checks lease is
   `active` and amount ≤ 12×rent + deposit (DB cap).
4. **Verification pending on upload (§3.2)** — Dart updates
   `profiles.verification_status='pending'` (0-row checked, approved
   left approved) + SQL trigger on `user_documents` insert +
   `guard_profiles` relaxation for exactly that own-user transition.
   Auth state invalidated after upload so status screens refresh.
5. **Cross-user cache leak (§4.1)** — all user providers
   `autoDispose` + auth-keyed via `watchAuthUid(ref)`
   (`lib/core/auth_scope.dart`): applications, leases, maintenance,
   payments, properties, notifications, messages, invites, admin.
   Sign-out in app shell invalidates every user-scoped provider and
   clears the offline-cache scope (already per-user).
6. **Manager/landlord routing + missing routes (§3.5/§3.1)** —
   landlord/manager/admin all see Approve/Reject; new review queue
   `/landlord/applications` + `/manager/applications`; manager cards
   go to `/manager/*` (properties = assigned, leases, payments,
   maintenance, tenants, inspections); routes added for
   `/admin/suspended`, `/admin/roles`, `/admin/verifications/:id`,
   `/admin/properties/:id`, assign-manager (real writer +
   `assignManager()`), edit-property, property images/documents
   (honest not-available screen, no fake data). Manager invite
   creation / add-property / delete hidden (RLS landlord-only);
   `myPropertiesProvider` = owned OR assigned. `pending_review`
   accounts route to account-status screen (§2.7). Manager
   notification routes added to allowlist (§3.7).
7. **False-success 0-row checks (§3.6)** — application, maintenance,
   property update/delete, profile update/avatar, admin actions,
   payment confirm, single notification/message mark-read all
   `.select('id')` + `affectedRows()` check. Property update sends
   explicit nulls so nullable fields can be cleared. Maintenance
   status popup hidden from tenants.
8. **Bounds validation (§2.6/§2.3/§2.4)** — property title/address/
   description/city/district/province lengths, rent (0, 100M],
   deposit [0, 100M], lat/long, bedrooms/bathrooms, area, furnishing
   (`validatePropertyBounds` + form validators); invite rent/deposit
   caps; message body ≤2000 both composers; dead constants removed
   (`deleted`, `draft`, `profile_photo`, `other`, nonexistent
   buckets), `paymentStatusPartial`, `bucketUserAvatars` used.

## SQL migration `20261230040000_advanced_fixes.sql` (idempotent)

Enum ensure (`citizenship_back`, `live_face_photo`),
`rejection_reason` column + length check, helpers ensure,
`guard_profiles` pending transition, document→pending trigger,
3 RPCs above (SECURITY DEFINER, execute revoked from anon/public),
admin approval + landlord payment policies ensured, composite
indexes (§5.2), guarded one-active-lease-per-property unique index
(NOTICE-skip if duplicates exist; no data deleted).

## Verification

- `flutter analyze` — No issues found.
- `flutter test` — 70/70 passed (59 existing + 11 new
  `test/audit_highs_test.dart`: bounds, constants, 0-row helpers,
  rejection reason model, pending_review routing, notification
  routes, every RouteName has a GoRoute, providers autoDispose +
  auth-keyed, workflow writers present, migration completeness).
- `flutter build web --release` — ✓ Built build/web (main.dart.js 3,948,547 bytes).
- NOT TESTED: live DB (migration apply, RPCs, RLS), real
  admin/landlord/manager accounts, device/browser runtime.
  Until the migration is applied: manager approve and identity
  pending rely on fallbacks (manager lease creation will fail
  honestly with a message to apply the migration); admin approval
  and landlord approve work via direct updates.

## Owner steps

1. Apply `20261230040000_advanced_fixes.sql` in Supabase SQL editor
   (staging first), after confirming `20261230020000` hardening.
2. Test with real admin + landlord + manager + tenant accounts:
   approve property → apply → approve (lease + rented) → pay →
   landlord Confirm paid; upload documents → pending → admin approve.
