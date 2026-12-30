# Rent Guru — Advanced Guide

Rental management for Nepal: tenants, landlords, managers, admin. Flutter + Supabase, live web on Vercel: https://rental-guru-weld.vercel.app

## 1. Setup (developer)
```bash
git clone https://github.com/nischalstha-ns/rental-guru.git
cd rental-guru
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```
Only publishable/anon key in app. Never service-role key. Missing config shows setup screen, not crash.

## 2. Database SQL order (Supabase SQL Editor)
Fresh project: run `supabase/SETUP-ALL-IN-ONE.sql` once (schema, RLS, storage, notifications, tenant alerts).
Existing project, in order:
1. `supabase/migrations/20261230000000_security_fixes.sql`
2. `supabase/migrations/20261230010000_tenant_alerts.sql`
3. `supabase/migrations/20261230020000_security_hardening.sql` (staging first)
4. `supabase/migrations/20261230030000_realtime_payments_maintenance.sql`
5. `supabase/migrations/20261230040000_advanced_fixes.sql`
6. `supabase/migrations/20261230050000_ecosystem.sql` (Manage hub: buildings/rooms, utilities, ledger, deposits, billing/VAT, agreements, activity log)
All idempotent. Then Authentication: Email ON, Confirm email ON, Site URL `https://rental-guru-weld.vercel.app`, redirects `/#/login`, `/#/reset-password`. Enable CAPTCHA + rate limits, admin MFA.

Make yourself admin after registering (SQL Editor):
```sql
update public.profiles set role='admin' where email='you@example.com';
```

## 3. Roles
- Tenant: find homes, apply, lease, pay rent, repairs, messages, alerts.
- Landlord: add property, add/invite tenant (5 fields), approve applications, confirm payments, reminders, reports.
- Manager: assigned properties, applications, maintenance.
- Admin: approve properties/identity, users, suspended, audit log.

## 4. Workflows
Tenant: Register → verify identity → Homes search/filter → Apply → approved lease → Pay Now → receipt copy/print PDF → Repairs request → alerts/messages.
Landlord: Add Property → admin approval → Add Tenant Save+Invite (share code/link) or approve application (lease created) → Rent reminders → confirm payment paid → Reports CSV/JSON.
Admin: Verification queue approve/reject, property approval, user suspend/activate, audit.

## 5. Features
Simple plain UI, Nepali/English, dark/light/system, responsive mobile/tablet/desktop, popup success/error/info, tenant invite, alerts (rent due, overdue, application, maintenance, lease expiry), messages, rent reminders, receipt print/PDF, reports monthly/occupancy/overdue, CSV + JSON backup export, property search/filter/sort + areas (no fake map), offline cache with stale banner, realtime updates, PWA installable, accessibility labels/text size, demo mode sample data.

**Manage hub (`/manage`)**: multi-property overview + financial reports (net, per-property, expense categories), buildings & rooms with occupancy, utility bills (units × rate + fixed, partial payments), income/expense ledger, deposits & refunds with deductions, billing cycle (monthly/quarterly/half-yearly/yearly) + grace days + late fee (flat/percent/cap) + VAT calculation setting (rate, inclusive/exclusive, PAN/VAT number — calculation only, not tax filing or IRD approval), agreement documents with expiry buckets, your activity audit (database-written, cannot be faked in-app), full JSON backup + CSV exports and backup preview. Needs migration `20261230050000_ecosystem.sql`; before that the screen shows a setup banner and rent/property figures still report.

## 6. Deploy Vercel
Project linked GitHub main, auto-deploy on push. Build: clone Flutter stable, `flutter build web --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...`, output `build/web`. Env vars in Vercel settings, never in repo.

## 7. Security
RLS every table, role from profiles (never client), suspended blocked, invite tokens, upload magic-byte checks, private documents, friendly errors, audit log. Owner: confirm-email, CAPTCHA, MFA, release keystore for Android, rotate any key pasted in chat.

## 8. Backup
Supabase dashboard Database > Backups (enable PITR on paid). App Settings/Reports export JSON/CSV for records. Test restore on staging.

## 9. Troubleshooting
- Login bounce: hard refresh, check Site URL/redirects, profiles table exists.
- Setup screen: env dart-defines missing in build.
- Data empty/error: SQL migrations not run in order; check Table Editor.
- No realtime: run realtime migration; check publication.
- Popup blocked receipt: allow popups or use Download HTML.
- Old UI: service worker update banner / hard refresh.
