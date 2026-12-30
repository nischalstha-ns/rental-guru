# Rental Guru — Advanced Audit (2026-12-30)

## Section: Dart Supabase queries vs SQL schema (tables / columns / enums / workflows / security / performance)

**Scope (audit only, no code edited):** every `.from()` / `.select()` / `.insert()` /
`.update()` / `.upsert()` / `.delete()` / `.rpc()` / storage / realtime call in `lib/**/*.dart`
(43 `.from()` calls, 2 RPCs, 2 storage buckets actually used, 1 realtime channel) compared
against `supabase/migrations/initial.sql`, `supabase/rls-policies.sql`,
`supabase/storage-policies.sql`, `supabase/migrations/20261230000000_security_fixes.sql`,
`supabase/migrations/20261230010000_tenant_alerts.sql`,
`supabase/migrations/20261230020000_security_hardening.sql`, and
`supabase/SETUP-ALL-IN-ONE.sql`.

**Method note:** `SETUP-ALL-IN-ONE.sql` was diffed part-by-part and is verbatim
initial + rls-policies + storage-policies + notifications block + tenant_alerts + hardening
(Parts 1–6, `SETUP-ALL-IN-ONE.sql:5-14`). So "final repo schema" below = SETUP Parts 1–6,
equivalently initial → security_fixes → tenant_alerts → hardening on an existing DB.
Live DB is known to have at least `profiles, properties, payments, notifications, messages,
leases, maintenance_requests, rental_applications` (+ others); whether
`20261230020000_security_hardening.sql` has been applied live was **NOT TESTED** in this
audit, so every finding that depends on it is marked **[hardening-dependent]**.

**Headline verdict:** column names are in good shape — no Dart insert/select references a
column that does not exist in the final repo schema. The real damage is one layer up:
(1) two document-type enum values exist only if hardening ran, (2) several status
lifecycles have a DB state machine but **no Dart writer** (property approval, identity
approval, payment confirmation, lease creation/termination, availability), so core
workflows dead-end in the app, (3) role routing sends managers/landlords to screens they
cannot use, and (4) cached providers can leak one signed-in user's rows to the next user
in the same app session.

---

### 1. Inventory: Dart vs SQL

| Table (SQL) | Defined | Dart use | Notes |
|---|---|---|---|
| `profiles` (9 cols) | `initial.sql:24-34` | select/insert/upsert/update ×10 | OK, see §2 |
| `properties` (23 cols) | `initial.sql:36-60` | select/insert/update/delete ×7 | 11 cols never populated by UI (§3.8) |
| `properties_images` (7 cols) | `initial.sql:62-70` | **none** | Dead table + public bucket; UI shows stock asset (§3.8) |
| `user_documents` (13 cols) | `initial.sql:72-86` | insert/select ×2 | Enum risk §2.1; `document_number` never written |
| `rental_applications` (10 cols) | `initial.sql:88-100` | select/insert/update ×5 | No `rejection_reason` column (§2.2) |
| `leases` (13 cols) | `initial.sql:102-116` | select only ×5 | No Dart insert/update at all (§3.4) |
| `payments` (11 cols) | `initial.sql:118-130` | select/insert ×2 | No Dart update → never `paid` (§3.3) |
| `maintenance_requests` (10 cols) | `initial.sql:132-143` | select/insert/update ×3 | OK columns; role UI issue §3.6 |
| `audit_logs` (9 cols) | `initial.sql:145-155` | **none** | Admin screen is a stub (§3.1) |
| `notifications` (9 cols) | `security_fixes.sql:808-815` + `tenant_alerts.sql:65-68` | select/update ×2 + realtime | `type/link_route` read, `dedupe_key` never read (fine) |
| `tenant_invites` (17 cols) | `tenant_alerts.sql:129-152` | select/insert/update ×3 | `accepted_at` never read by Dart (fine) |
| `messages` (7 cols) | `tenant_alerts.sql:248-257` | select/insert/update ×4 | `read_at` never read (fine) |

RPCs: `accept_tenant_invite(p_token)` — Dart `accept_invite_screen.dart:190`, SQL
`tenant_alerts.sql:698` / hardened `security_hardening.sql:703` — signature matches.
`generate_due_alerts()` — Dart `stitch.dart:297`, SQL `tenant_alerts.sql:810` /
hardened `security_hardening.sql:809` — signature/return (`integer`) matches.
Storage: Dart writes `user-documents` (`verification_provider.dart:64-68`) and
`user-avatars` (`profile_provider.dart:91-94`); SQL defines those plus public
`property-images` (`storage-policies.sql:19-25`). Realtime: Dart subscribes only to
`notifications` (`stitch.dart:324-358`).

### 2. Table / column / enum mismatches

**2.1 [High, hardening-dependent] `document_type` enum: `citizenship_back` and
`live_face_photo` do not exist in the base schema.**
Base enum is `('national_id','citizenship_front','passport','landlord_identity',
'property_manager_identity')` (`initial.sql:11`, `SETUP-ALL-IN-ONE.sql:75`). The two extra
values are added only by hardening (`security_hardening.sql:47-48`,
`SETUP-ALL-IN-ONE.sql:2177-2178`). Dart already uploads both:
back-of-document always as `citizenship_back`
(`document_front_screen.dart:96-98`, allowlist `verification_provider.dart:15-23`) and the
face photo as `live_face_photo` (`face_capture_screen.dart:93-95`). If hardening has not
run on the live DB, the storage upload succeeds, the `user_documents` insert then fails
with invalid-enum `22P02`, the orphan-cleanup deletes the object
(`verification_provider.dart:79-86`), and the user sees only the generic
"Please check the details…" (`error_mapper.dart:140-143`). I.e. the whole verification
flow past the front photo is broken until hardening is applied — and nothing in the app
detects or reports that specific cause.

**2.2 [Medium] `rental_applications.rejection_reason` does not exist; Dart silently
discards the reason.** The table has no such column (`initial.sql:88-100`) and the model
has no such field (`application_model.dart:1-39`). The detail screen passes
`rejectionReason: 'Not suitable'` (`application_detail_screen.dart:90-92`) into
`updateStatus(...)` (`application_provider.dart:91-94`), whose update map
(`application_provider.dart:105-109`) simply never writes it. Rejected tenants can never
be told why, and the parameter is a trap for future callers.

**2.3 [Low] Dead/invalid enum constants in Dart.** `accountStatusDeleted = 'deleted'`
(`app_constants.dart:47`) is not in `account_status` (`initial.sql:9`);
`propertyVerificationDraft = 'draft'` (`app_constants.dart:55`) is not in
`verification_status` (`initial.sql:10`); `docTypeProfilePhoto = 'profile_photo'` and
`docTypeOther = 'other'` (`app_constants.dart:101,105`) are not in `document_type` even
after hardening. None is currently sent to the DB (grep: definitions only), but each is a
one-line future `22P02`. Conversely `paymentStatusFailed = 'partial'`
(`app_constants.dart:74`) is a valid enum value with a misleading name, and
`maintenancePriorityEmergency = 'urgent'` (`app_constants.dart:80`) plus the
`'emergency'` alias mapped at `maintenance_provider.dart:40,70` are handled correctly.

**2.4 [Low] Storage bucket constants that do not exist.** `face-verification`,
`property-documents`, `lease-documents`, `maintenance-attachments`
(`app_constants.dart:11-15`) have no bucket or policy in `storage-policies.sql:19-25`
(only `user-documents`, `property-images`, `user-avatars` exist). Unused today; first use
fails with bucket-not-found. `user-avatars` is hardcoded at `profile_provider.dart:91`
instead of being a constant, the inverse inconsistency.

**2.5 [Low] Repository interface drift.** `ProfileRepository.uploadAvatar(String, String
filePath)` (`profile_repository.dart:7`) does not match the implementation
`uploadAvatar(String, List<int>)` (`profile_provider.dart:73-74`), and the impl does not
declare `implements ProfileRepository`, so the compiler never checks it. The avatar upload
is also never called from any screen (grep: definition only), so `profiles.avatar_path`
can never be set in-app. `PropertyRepository.getAll(page, pageSize, search)`
(`property_repository.dart:6`, impl `property_provider.dart:9-33`, the only server-side
`ilike('title', …)` search) is likewise never called; the listing screen searches
client-side over the newest 100 rows only (§5).

**2.6 [Medium] Dart validation bounds ≠ DB bounds (valid-in-app, rejected-by-DB, generic
error).** Examples, all surfacing as the generic permission/validation toast rather than a
field error:
- Property title: no length check (`add_property_screen.dart:104-110`) vs
  `title VARCHAR(255)` (`initial.sql:40`); deposit validator accepts negatives
  (`add_property_screen.dart:142-146`) vs `CHECK (security_deposit >= 0)`
  (`initial.sql:49`); rent has no upper bound vs `NUMERIC(12,2)` (`initial.sql:48`) and
  the hardening cap `monthly_rent > 100000000` (`security_hardening.sql:201`).
- Invite rent/deposit: only `> 0` / `>= 0` checked
  (`manage_tenants_screen.dart:1052-1096`) vs `NUMERIC(12,2)`
  (`tenant_alerts.sql:139-140`) and, worse, the lease guard cap of 100,000,000 applied at
  **accept** time (`security_hardening.sql:328`) — an invite can be created successfully
  and then be un-acceptable forever. Tenant name/phone lengths are unchecked in Dart vs
  hardening caps 255/20 (`security_hardening.sql:588-590`).
- Payment amount: Dart allows up to Rs 1,00,00,000 (`payment_provider.dart:34-37`) vs
  hardening cap `12 × monthly_rent + security_deposit` (`security_hardening.sql:380`) —
  for a Rs 10k/month lease the app accepts amounts the DB then rejects.
- Message body: no length cap in either composer (`messages_screen.dart:199-218`,
  `manage_tenants_screen.dart:216-235`) vs hardening 2000 chars
  (`security_hardening.sql:536,568`). **[hardening-dependent]**
- Signup metadata: `handle_new_user()` copies raw `full_name`/`phone` metadata into
  `VARCHAR(255)`/`VARCHAR(20)` columns (`security_fixes.sql:781-792`,
  `initial.sql:26-27`); a direct-API signup with over-long metadata makes the trigger
  throw and rolls back the auth-user creation. Hardening's phone regex
  (`security_hardening.sql:163-167`) runs before the privileged-actor bypass, so an
  unusual-but-real phone format in metadata also breaks signup. The app's own register
  form validates, so this is an API-robustness issue, not an in-app one.

**2.7 [Medium] `pending_review` account status is a DB state the app does not know.**
`account_status` includes `pending_review` (`initial.sql:9`); the router and auth state
only special-case `suspended` (`app_router.dart:117-119`, `auth_provider.dart:51`).
Pre-hardening, a `pending_review` user keeps full API access (UI-only blocking was the
known gap); post-hardening, `is_active_account()` requires exactly `'active'`
(`security_hardening.sql:53-59`) and restrictive policies block every table except
own-profile SELECT (`security_hardening.sql:91-124`) — so the same user now sees a normal
dashboard where every list is empty/errors, with no account-status screen.
**[hardening-dependent]**

**2.8 Columns that match (verified, no action):** all explicit `.select('…')` lists
(`profiles.id, full_name` ×2, `leases.property_id`, `leases.tenant_id,status`,
`leases.monthly_rent`), every insert/update map key, every `.eq/.order/.inFilter` column,
and every model `fromJson` key exist in the final schema with compatible types
(`NUMERIC → num`, `DATE/TIMESTAMPTZ → DateTime.parse`, enums → `String`). The one
fragile cast is `latitude/longitude as double?` (`property_model.dart:24`) against
`DECIMAL(10,8)/(11,8)` (`initial.sql:46-47`) — safe only while PostgREST keeps emitting a
decimal point for the scaled value; `as num?` + `toDouble()` would remove the assumption.
`payments.updated_at` exists in `initial.sql:129` and is backfilled for old DBs at
`security_fixes.sql:19`; Dart's `PaymentModel` ignores it (harmless).

### 3. Broken / dead-end workflows (DB supports it, Dart never drives it — or vice versa)

**3.1 [High] Admin is a façade: property approval, identity approval, user management and
audit logs have no queries at all.** All four admin screens are 8-line stubs with a centred
label (`property_approval_screen.dart:7`, `verification_queue_screen.dart:7`,
`user_management_screen.dart:7`, `audit_log_screen.dart:7`). Consequences chain through
the schema: properties are created `verification_status='pending'`
(`property_provider.dart:63`) and only an admin may change that
(`security_fixes.sql:248-254`), while the public list requires `'approved'` +
`'available'` (`property_provider.dart:124-125`) and applications require an approved
property (`security_fixes.sql:592-596`, hardening adds available,
`security_hardening.sql:638-647`). **A landlord's new property can therefore never be
listed or applied to from inside the app** — only by hand-editing the DB. Same shape for
identity: documents upload as `pending` (`verification_provider.dart:77`), only an admin
may review (`security_fixes.sql:279-289`), and there is no admin UI. The admin dashboard
and nav also link to `/admin/suspended` (`admin_dashboard_screen.dart:53-57`,
`stitch.dart:215`, `route_names.dart:79`) for which **no `GoRoute` exists**
(router admin routes end at `app_router.dart:251-263`) — tapping it is a router error.
`/admin/verifications/:id`, `/admin/properties/:id`, `/admin/roles`
(`route_names.dart:75-78`) are likewise routeless.

**3.2 [High] Identity verification status never moves.** Uploading documents writes only
`user_documents` rows (`verification_provider.dart:70-78`); nothing updates
`profiles.verification_status` to `'pending'`, and no SQL trigger does it either (the
profile trigger only *notifies on* a status change, `tenant_alerts.sql:612-631`). The
status screen reads the profile value (`status_screen.dart:20-21`), so after a complete
front+back+face submission the user still sees "not submitted", the tenant dashboard keeps
showing "Complete identity verification" (`tenant_dashboard_screen.dart:32-40`), and the
"Start Verification" button stays (`status_screen.dart:43-49`) — inviting duplicate
uploads. There is also no unique constraint on `user_documents(user_id, document_type)`
(`initial.sql:72-86`), so duplicates accumulate silently, and `getUserDocuments`
(`verification_provider.dart:93-112`) is never called, so users cannot see what they
submitted. Bonus semantic bug: the back upload is always recorded as `citizenship_back`
even when the front was a passport / national ID / landlord identity
(`document_front_screen.dart:96-98`).

**3.3 [High] Payments can never become `paid` in-app.** Dart only inserts
`payment_status='pending'` (`payment_provider.dart:51-59`); there is no
`.from('payments').update(...)` anywhere, and the landlord tracking screen is read-only
(`payment_tracking_screen.dart:17-56`). The DB state machine for landlord confirmation
exists and is unused (`security_fixes.sql:411-423`). Every dashboard/report figure that
keys on `'paid'` (`landlord_dashboard_screen.dart:45-54`, `report_screen.dart:56-59`)
therefore stays at Rs 0 collected / everything pending forever, and
`generate_due_alerts` keeps treating confirmed-in-real-life rent as overdue
(`tenant_alerts.sql:841-871`). Related: `makePayment` fetches `leases.status`
(`payment_provider.dart:43-46`) but never checks it, and the DB guard only excludes
`'terminated'` (`security_fixes.sql:389-391`) — payments can be recorded against
`draft`/`expired`/`renewed` leases. `due_date` is always today
(`payment_provider.dart:56`), there is no rent-schedule/invoice table, no uniqueness on
`(lease_id, due_date)` or `transaction_reference`, so duplicate/double payments are
indistinguishable from real ones.

**3.4 [High] Leases have exactly one creation path and no lifecycle.** No Dart code
inserts or updates `leases`; the only writer is `accept_tenant_invite`
(`tenant_alerts.sql:760-769`). Approving a rental application creates **no lease** and
does not mark the property `rented` (`application_provider.dart:105-109` updates only the
application), so the application funnel and the lease funnel are disconnected — an
approved tenant still has no lease, no Pay Rent, no maintenance (which requires an active
lease, `maintenance_provider.dart:47-59`). Nothing ever sets
`properties.availability_status='rented'` (edit screen changes only title/address,
`edit_property_screen.dart:44-49`), terminates/renews/expires a lease, or assigns a
manager (`assigned_manager_id`/`manager_id` are never written; `/landlord/properties/:id/assign-manager`
at `route_names.dart:59` has no route). The entire property-manager role is therefore
unreachable in practice: no property can ever have a manager. Invite acceptance also does
not check the property is still available/approved, does not prevent a second active
lease on the same property (no unique/exclusion constraint on `leases`,
`initial.sql:102-116`), and happily creates an `'active'` lease whose `end_date` is
already past (`tenant_alerts.sql:760-769`; table check only requires
`end_date >= start_date`, `tenant_alerts.sql:150`).

**3.5 [High] Landlord cannot review applications; manager is routed into walls.**
`ApplicationDetailScreen` shows Approve/Reject only when `role == 'property_manager'`;
everyone else — including the landlord who owns the property — gets the read-only tenant
view (`application_detail_screen.dart:24-27,69-82`), even though RLS + guard explicitly
allow the landlord (`security_fixes.sql:320-338,599-603`). Since managers can never be
assigned (§3.4), application review is effectively impossible in-app. The manager
dashboard links to `/landlord/tenants`, `/landlord/maintenance`, `/landlord/payments`
(`manager_dashboard_screen.dart:42,52,57`), but the router bounces any non-landlord out
of `/landlord/*` (`app_router.dart:130-133`) — three of five manager cards bounce home.
The one manager route that exists, `/manager/tenants` → `ManageTenantsScreen`
(`app_router.dart:201-203`), queries invites/properties by `landlord_id = uid`
(`manage_tenants_screen.dart:116-120`, `property_provider.dart:110-114`), so a manager
sees an empty screen and invite creation would fail the own-property policy
(`tenant_alerts.sql:220-226`; hardening also requires landlord/admin role,
`security_hardening.sql:624-632`). `/manager/applications`, `/manager/leases`,
`/manager/payments`, `/manager/maintenance`, `/manager/properties`,
`/manager/inspections` (`route_names.dart:63-69`) have no routes at all — which also
breaks notification deep links (§3.7).

**3.6 [Medium] False-success writes (RLS-filtered 0-row updates reported as success).**
PostgREST does not error when RLS filters an UPDATE/DELETE to zero rows. These callers
never check affected rows and toast success unconditionally: application status
(`application_provider.dart:105-109` → toast `application_detail_screen.dart:97-108`),
maintenance status (`maintenance_provider.dart:86-88`; the status popup is also shown to
tenants, `maintenance_list_screen.dart:89-112`, whose update the guard rejects with an
error — or, if the row is not theirs, silently no-ops), property update/delete
(`property_provider.dart:86,95` → "Property deleted successfully"
`my_properties_screen.dart:129-135`), profile update (`profile_provider.dart:66`),
mark-read for notifications/messages (`notifications_screen.dart:110-120`,
`messages_screen.dart:144-165`). The invite-cancel path does this correctly
(`.select()` + empty check, `manage_tenants_screen.dart:367-382`) and is the pattern to
copy. Property update additionally strips nulls (`property_provider.dart:84`), so
nullable fields (description, city, …) can never be cleared once set.

**3.7 [Medium] Notification `link_route` values the app cannot follow.** SQL writes
`/manager/applications` (`tenant_alerts.sql:398`) and `/manager/maintenance`
(`tenant_alerts.sql:496-497`); neither is in the Dart allowlist
(`notifications_screen.dart:49-72`) and neither has a `GoRoute` (§3.5), so manager
notifications are tap-dead (they only mark read). Message notifications link to
`/notifications` instead of `/messages` (`tenant_alerts.sql:673-677`), and invite
notifications link to `/notifications` with no token in the body
(`tenant_alerts.sql:649-655`) — the invited user is told to "open your invites" but the
app has no invites-for-me screen and the notification does not carry the code, so the
only working path remains the out-of-band code/link from the landlord.

**3.8 [Medium] Schema surface the UI never populates (filters/search over empty data).**
Add-property collects only title/address/rent/deposit
(`add_property_screen.dart:48-61`); `description, property_type, city, district,
province, latitude, longitude, bedrooms, bathrooms, area_sq_ft, furnishing_status,
assigned_manager_id` are always NULL for app-created rows, yet the listing filters/searches
on city/description/bedrooms (`property_listing_screen.dart:92-107`) and cards render
"0 Beds / 0 Baths / 0 sqft" (`property_listing_screen.dart:210-217`). Property photos are
a bundled stock image (`property_listing_screen.dart:178-188`,
`property_detail_screen.dart:62-72`) because `properties_images` + the public
`property-images` bucket are never used. Favourites are local-only state that resets on
navigation (`property_detail_screen.dart:21-22`). Re-applying after rejection/withdrawal
is impossible: `UNIQUE(property_id, tenant_id)` (`initial.sql:99`) plus no withdraw/delete
UI means a rejected tenant's second application dies on `23505` with "This already
exists" (`error_mapper.dart:134-136`).

**3.9 [Low] Invite acceptance UX vs RPC rules.** The accept screen tells users to sign in
"with the email your landlord invited" (`accept_invite_screen.dart:176-183,263-268`), but
phone-only invites (`email IS NULL`, allowed by `tenant_alerts.sql:151` and the form,
`manage_tenants_screen.dart:833-837,858-863`) skip the email check entirely in the RPC
(`tenant_alerts.sql:744-751`) — anyone holding the token with any tenant account can
accept, and the phone number is never verified against the account. Post-hardening the
acceptor must also be an active **tenant-role** account with a confirmed email
(`security_hardening.sql:722-757`); a landlord/manager-role user following the link gets
only the RPC's raised message. **[partly hardening-dependent]**

### 4. Security issues

**4.1 [High] Cross-user data leak via unscoped Riverpod cache.** `myApplicationsProvider`,
`approvedApplicationsProvider`, `applicationDetailProvider`
(`application_provider.dart:118-134`), `myLeasesProvider`, `leaseDetailProvider`
(`lease_provider.dart:5-25`), `maintenanceRequestsProvider`
(`maintenance_provider.dart:98-102`), `paymentListProvider`
(`payment_provider.dart:69-72`), `myPropertiesProvider`, `propertyListProvider`,
`propertyDetailProvider` (`property_provider.dart:106-137`) are plain `FutureProvider`s:
not `autoDispose`, not keyed on the auth user, and sign-out invalidates none of them
(`stitch.dart:384-392`, `auth_provider.dart:368`). On a shared device/browser, user B
signing in after user A in the same app session is served A's cached leases, payments,
maintenance requests, applications and properties until a manual refresh. RLS is correct;
the leak is purely client cache. (Notifications/messages/invites correctly use
`autoDispose`: `notifications_screen.dart:84-85`, `messages_screen.dart:73-74`,
`manage_tenants_screen.dart:110-111`.)

**4.2 [High if hardening not applied live] Pre-hardening API exposure the Dart code
assumes away.** Each is fixed by `20261230020000` but live status is NOT TESTED:
suspended accounts keep full API access (only UI blocks them, `app_router.dart:117-119`;
fix `security_hardening.sql:88-147`); any authenticated user can message any profile with
an unbounded body (`tenant_alerts.sql:303-305`; fix `security_hardening.sql:564-569`);
maintenance requests can target any property (`security_fixes.sql:674-675` has no lease
check; fix `security_hardening.sql:649-657` — note Dart already requires an active lease
client-side, `maintenance_provider.dart:47-59`, so this is direct-API only);
`generate_due_alerts()` callable by every signed-in user scans/notifies **all** users
(`tenant_alerts.sql:907-912`, and the app calls it on every sign-in, `stitch.dart:293-312`;
fix scopes to caller, `security_hardening.sql:808-825`); invite tokens/expiry/terms are
client-chosen and landlord-editable after sending (`tenant_alerts.sql:170-196`; fix
`security_hardening.sql:572-632`); `citizenship_back`/`live_face_photo` inserts fail
(§2.1). **Applying/verifying hardening live is the single highest-value owner step in
this section.**

**4.3 [Medium] Migration order is load-bearing and unenforced; re-running an older file
silently regresses security.** There is no migration ledger in the SQL, `initial.sql` has
no timestamp prefix and `rls-policies.sql`/`storage-policies.sql` live outside
`supabase/migrations/`, so the Supabase CLI would not apply the base schema at all — the
only supported paths are the manual SETUP paste or the documented existing-DB sequence.
Worse, the files are individually "rerunnable" but not order-safe: re-running
`20261230000000_security_fixes.sql` after tenant_alerts/hardening replaces
`guard_notifications()` with the pre-`type/link_route/dedupe_key` version
(`security_fixes.sql:826-841` vs `tenant_alerts.sql:84-102`), letting owners rewrite
notification link routes, and reverts every hardening guard/policy it touches
(applications-available, maintenance-lease, input bounds). Re-running
`20261230010000_tenant_alerts.sql` after hardening similarly reverts
`accept_tenant_invite`, `generate_due_alerts`, the messages insert policy and the invite
guard to their weaker forms. Nothing warns about this in the file headers
(`security_fixes.sql:1-16` says "self-contained and rerunnable").

**4.4 [Medium] Over-broad row payloads (`select()` = `select *`) and exact-location
exposure.** Nearly every list query selects all columns (e.g.
`property_provider.dart:15,38-41,110-114,122-127`, `lease_provider.dart:8-11`,
`payment_provider.dart:12-15`, `maintenance_provider.dart:12-15`,
`application_provider.dart:21-25`, `profile_provider.dart:15-18`). Within RLS this still
means: any authenticated user reading an approved property receives `landlord_id`,
`assigned_manager_id`, exact `address_line`, `latitude/longitude` and `rejection_reason`
(policy `security_fixes.sql:518-520`); a related party reading a profile receives
`phone`, `avatar_path`, role and both statuses (policy `security_fixes.sql:496-497`),
even though the two name-lookup call sites correctly select only `id, full_name`
(`messages_screen.dart:92-94`, `manage_tenants_screen.dart:141-143`). Column-level
grants or explicit select lists are the fix; row RLS alone does not minimise fields.

**4.5 [Medium] Audit log copies sensitive payloads, grows unbounded, and misses the new
tables.** `log_audit_event()` stores full old+new row JSON for every insert/update/delete
on 7 tables, redacting only `document_number` (`initial.sql:213-265`) — so profile phone
numbers, application messages, payment transaction references, property addresses and
coordinates are duplicated into `audit_logs.changes` forever (no retention/partitioning;
admin-read-only policy `security_fixes.sql:690-693`). Conversely `notifications`,
`messages` and `tenant_invites` are not audited at all (`audit_entity` enum has no values
for them, `initial.sql:21`), so invite creation/revocation and message traffic — the
token-bearing operations — leave no audit trail. The audit UI is a stub anyway (§3.1).

**4.6 [Low] Invite token handling.** Tokens are 80-bit and generated with
`Random.secure()` (`manage_tenants_screen.dart:806-813`) — good — but stored in plaintext
(`tenant_invites.token`, `tenant_alerts.sql:136-138`), returned by `select()` to the
landlord and to the invited-email account (policy `tenant_alerts.sql:214-219`), shown
selectable and put in a shareable URL query string (`manage_tenants_screen.dart:93-97,
304-311`), so they persist in browser history/clipboard/chat logs. No rate-limiting or
attempt logging exists on `accept_tenant_invite` beyond token entropy. Phone-only invites
are pure bearer tokens (§3.9).

**4.7 [Low] Public property-images bucket.** `property-images` is `public=true` with
public read (`storage-policies.sql:22-23,62-63`); the header itself notes an unapproved
property's image is world-readable by URL (`storage-policies.sql:14-16`). Currently moot
because Dart never uploads property images (§3.8), but it becomes a privacy issue the day
that feature is wired up without switching to private + signed URLs. Also note the base
tables get no explicit `GRANT`s in `initial.sql`/`rls-policies.sql` (only
notifications/invites/messages grant explicitly, e.g. `tenant_alerts.sql:122-124`) — the
setup relies on Supabase default privileges for `authenticated`; hardening revokes `anon`
(`security_hardening.sql:105-126`). If default privileges were ever tightened on the
project, every Dart query fails with permission-denied despite correct RLS.

**Checked and OK (security):** role cannot be self-escalated to admin from Dart or
metadata (`auth_provider.dart:56-61,326-354`; guard `security_fixes.sql:213-218`);
profile/property/document/application/payment protected columns are guard-trigger
enforced, not just RLS; upload type is sniffed from magic bytes and object paths are
server-shaped (`verification_provider.dart:58-68`, `upload_validation.dart:13-32`);
notification routes are allowlisted before navigation
(`notifications_screen.dart:49-72`); CSV export neutralises formula injection
(`report_screen.dart:14-22`); property search escapes LIKE wildcards
(`property_provider.dart:18-24`, albeit in the unused `getAll`).

### 5. Performance issues

**5.1 [Medium] Silent truncation corrupts every aggregate.** Lists are hard-capped with no
pagination UI and no "showing first N" signal: payments 500 ordered by `due_date DESC`
(`payment_provider.dart:12-15`), leases/maintenance/applications/properties 200
(`lease_provider.dart:8-11`, `maintenance_provider.dart:12-15`,
`application_provider.dart:21-25,37-41`, `property_provider.dart:110-114`), public
properties 100 (`property_provider.dart:122-127`), messages/invites 100
(`messages_screen.dart:79-83`, `manage_tenants_screen.dart:116-120`), notifications 50
(`notifications_screen.dart:90-94`). Dashboard and report totals are computed client-side
over those truncated lists (`landlord_dashboard_screen.dart:35-63`,
`report_screen.dart:52-64`), so beyond the caps the money figures are simply wrong, and
property search/filter/sort only ever sees the newest 100 approved+available rows
(`property_listing_screen.dart:37,91-112`) — older listings are unfindable. For an admin
(RLS sees everything) the caps bite immediately.

**5.2 [Medium] Missing composite indexes for the actual query shapes.** Existing indexes
are single-column (`initial.sql:159-181`). The hot queries need composites that do not
exist: properties `(verification_status, availability_status, created_at DESC)` for the
listing (`property_provider.dart:122-127`) and a trigram index if title `ilike '%…%'`
(`property_provider.dart:24`) is ever used; payments `(tenant_id, due_date DESC)` /
lease-join equivalent for `payment_provider.dart:12-15`; leases/maintenance/applications
`(party_id, created_at DESC)`; applications `(status, created_at DESC)` for
`approvedApplications` (`application_provider.dart:37-41`);
payments `(payment_type, payment_status, due_date)` and leases `(status, end_date)` for
`generate_due_alerts` (`tenant_alerts.sql:821-902`). Messages/notifications/invites
already have the right composites (`tenant_alerts.sql:70-78,154-161,259-264`), though
the messages `sender_id = uid OR recipient_id = uid … ORDER BY created_at` shape
(`messages_screen.dart:79-83`) still forces a bitmap-OR + sort.

**5.3 [Low] RLS helper cost per row.** Policies call `is_admin()` /
`current_user_role()` / `can_view_profile()` (`security_fixes.sql:140-195`) inside
row predicates; `can_view_profile` alone runs up to three `EXISTS` joins per candidate
profile row, which is paid on every profiles select including the name lookups
(`messages_screen.dart:92-94`). Fine at current scale; it is the first thing to profile
(with `EXPLAIN`) once tables grow, ideally by wrapping calls as `(select public.is_admin())`
init-plan style. The audit trigger (§4.5) also adds a JSONB copy + insert to every write
on 7 tables.

**5.4 [Low] `generate_due_alerts` is row-by-row and called from every client.**
Three cursor loops call `notify_user()` per row, each re-checking profile existence and
inserting individually (`tenant_alerts.sql:821-902`; hardened version
`security_hardening.sql:827-910`), and the app triggers it once per sign-in per session
(`stitch.dart:293-312`) on top of the daily pg_cron job (`tenant_alerts.sql:942-963`).
Dedupe keys make it correct, not cheap; set-based `INSERT … SELECT … ON CONFLICT DO
NOTHING` would replace hundreds of round-trips inside the function. Pre-hardening this is
also the §4.2 global-scan issue.

**5.5 [Low] Realtime publication wider than the client.** `properties`,
`rental_applications`, `maintenance_requests` (`initial.sql:201-204`) and `messages`,
`tenant_invites` (`tenant_alerts.sql:918-934`) are in the `supabase_realtime`
publication, but Dart subscribes only to `notifications` (`stitch.dart:324-358`). The
extra tables cost WAL decoding + RLS evaluation per change for no consumer, and widen the
surface a future client bug could subscribe to. Either subscribe (live application/
maintenance updates would be genuinely useful) or trim the publication.

**5.6 [Low] Duplicate fetching.** Landlord dashboard and report screen each watch the
same four providers (`landlord_dashboard_screen.dart:25-28`, `report_screen.dart:48-51`)
— Riverpod caching makes this cheap after first load, but combined with §4.1 the cache is
also the leak. `approvedApplicationsProvider` + names + invites + properties are four
separate round-trips for Manage Tenants (`manage_tenants_screen.dart:390-398`) where one
joined query/RPC would do; acceptable now, noted for scale.

### 6. Recommended fix order (for the parent agent / owner — not done here)

1. **Verify/apply `20261230020000_security_hardening.sql` on the live DB** (staging
   first) — closes §2.1, §4.2 in one step; then re-test document back + face upload.
2. **Scope cached providers to the auth user** (watch `authStateProvider` or
   `autoDispose` + invalidate on sign-out) — closes the §4.1 cross-user leak.
3. **Build the missing writers:** admin property/identity approval (or an explicit
   owner-only SQL runbook), landlord payment confirmation, application-approve → lease
   creation + availability flip, profile `verification_status → pending` on document
   upload. Without these the app cannot complete its own core funnel (§3.1–3.4).
4. **Fix role routing:** landlord review view on application detail; manager routes/
   screens or remove manager cards; add or remove `/admin/suspended` (§3.5, §3.1).
5. **Check affected rows on every update/delete** (copy the invite-cancel pattern) and
   add `rental_applications.rejection_reason` or delete the parameter (§3.6, §2.2).
6. **Align Dart bounds with DB bounds** (§2.6) and delete/repair the invalid constants
   and bucket names (§2.3–2.4).
7. **Pagination or server aggregates** before any real data volume (§5.1), composite
   indexes (§5.2), explicit select column lists (§4.4), audit retention + audit the
   invite/message tables (§4.5), and a written migration-order rule (§4.3).

### 7. NOT TESTED

- Live DB state: which of security_fixes / tenant_alerts / hardening have actually been
  applied, live enum values, live RLS/grants, realtime publication contents, pg_cron
  presence — no live queries were run in this audit.
- Runtime behaviour of the cited Dart paths (cache leak, router bounce, false-success
  toasts) — established by code inspection only, not by running the app.
- Whether `SETUP-ALL-IN-ONE.sql` runs cleanly end-to-end in one paste on a fresh project
  (in particular `ALTER TYPE … ADD VALUE` in Part 6 after enum creation in Part 1).
- Query plans / actual index usage — §5 is schema-and-query-shape analysis, no `EXPLAIN`.
