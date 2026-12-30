# Ecosystem consolidation — 2026-12-30

Implemented locally, **not pushed**. Builds on the advanced set
(reminders, receipt, reports, search, offline, realtime — not redone).
`flutter analyze` clean, `flutter test` 83/83 (13 new in
`test/ecosystem_test.dart`; baseline was 70), `flutter build web`
passes. No new dependencies.

## New "Manage" hub (`/manage`, nav "Manage" / व्यवस्थापन)
One screen, 9 tabs: Overview, Buildings, Utilities, Money,
Deposits, Billing, Agreements, Activity, Export.
Files: `lib/features/ecosystem/ecosystem_{models,logic,repository,screen}.dart`,
route + nav + Nepali label + sign-out cache invalidation.

- **Multi-property + financial reports** (Overview): property/room
  counts, room occupancy, rent collected, other income, expenses,
  net, utility outstanding, deposits refundable, per-property
  income/expense/net/active leases, expense-by-category. Rent and
  property figures come from existing real data, so they show even
  before the SQL step.
- **Building/room**: add buildings (name/city/floors) and rooms/units
  (floor, rent, vacant/occupied/maintenance/off-market status tap).
  `properties.building_id` and `leases.room_unit_id` columns added.
- **Utility bills**: electricity/water/internet/gas/waste/other,
  units × rate + fixed charge, period, due date, partial/full
  payment recording, balance + overdue flag, equal-split helper.
- **Expenses/income**: ledger with category, amount, date, method,
  note, optional property tag (feeds per-property finance).
- **Deposits/refunds**: held amount, deductions, partial/full
  refund, derived status (held/partially_refunded/refunded/
  forfeited); refund + deductions can never exceed held (Dart + DB
  check constraint).
- **Late fee + billing cycles + VAT config** (Billing tab): cycle
  monthly/quarterly/half-yearly/yearly, due day 1–28, grace days,
  late fee none/flat/percent with cap, VAT on/off, rate (default
  13%), inclusive/exclusive, PAN/VAT number, live preview of cycle
  amount, VAT split and next due dates. **VAT is a calculation
  setting only — no tax filing, no IRD approval claimed.**
- **Agreement expiry/docs**: agreement/document records with start/
  expiry, expired / due-soon (30d) / within-90d buckets, plus lease
  end dates from existing leases.
- **Audit UI** (Activity tab): own activity from `activity_logs`,
  search + entity filter. Entries are written by a SECURITY DEFINER
  database trigger; there is no client INSERT policy, so the app
  cannot forge them. Admin global audit stays in Admin > Audit Logs.
- **Export/backup**: full JSON backup v2 (all ecosystem sections),
  ledger/utility/deposit CSVs (formula-injection guarded), download
  on web / copy elsewhere, and backup check/preview that validates
  and counts records — restore never writes silently.

## SQL migration (owner step)
`supabase/migrations/20261230050000_ecosystem.sql` — idempotent,
rerunnable, nothing destructive. Creates buildings, room_units,
utility_bills, ledger_entries, deposit_records, billing_configs,
agreement_documents, activity_logs; RLS on all (landlord owns,
admin all, named tenant read-only on utilities/deposits/
agreements); owner-immutability guard triggers; activity trigger;
indexes; guarded realtime publication.

**Owner must run it once in the Supabase SQL Editor after
`20261230040000_advanced_fixes.sql`.** Until then the Manage screen
shows a plain setup banner and writes return a clear setup error —
no crash, no fake rows.

## Not tested
- Live Supabase writes/RLS/realtime for the new tables (no live
  session here; SQL not yet applied by owner) — logic unit-tested,
  web build compiles. Apply the migration on staging first, then
  add one building/room/bill and confirm rows + activity entries.
- Restore-from-backup writes (preview/validation only, by design).
- File upload for agreement documents (`file_path` column exists;
  upload UI not built — title/dates/notes work now).
