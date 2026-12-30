# Advanced features — 2026-12-30

Implemented locally, **not pushed**. `flutter analyze` clean,
`flutter test` 59/59 (15 new in `test/advanced_features_test.dart`),
`flutter build web` passes. No new dependencies.

## 1. Rent reminders (`/reminders`, nav "Reminders")
- Overdue / due today / due in next 7 days from unpaid payments,
  plus active leases ending within 30 days. KPI cards, tenant names
  (best-effort from profiles), property titles.
- Actions: **Copy reminder** (ready WhatsApp/SMS message — the app
  cannot insert into another user's notifications under RLS, and the
  screen says so), **Mark reminded** (personal checklist in
  shared_preferences, per user, hide-reminded-today toggle),
  **Pay now** for tenants, **refresh server alerts**
  (`generate_due_alerts` RPC).
- Files: `lib/features/reminders/reminders_logic.dart`,
  `lib/features/reminders/rent_reminders_screen.dart`, route + nav +
  notification safe-route + Nepali nav label.

## 2. Receipt print / PDF / share
- Tap any payment: Copy text, **Download** printable HTML,
  **Print / PDF** (web: new tab + browser print dialog → print or
  Save as PDF; popup-blocked/non-web falls back to copying the HTML,
  with a toast explaining). HTML is self-contained, escaped, shows
  only real payment fields (+ home title when already loaded).
- Files: `lib/features/payments/receipt.dart`,
  `lib/core/utils/text_file{,_stub,_web}.dart`,
  payment tracking card updated (history screen reuses it).

## 3. Reports (`/reports`)
- Monthly collected-vs-due bars (last 6 months), occupancy
  (occupied/total homes from active leases; honest "no homes to
  measure" for tenants), overdue follow-up list linking to
  reminders, CSV export (download on web, copy elsewhere) and
  **JSON backup** export (payments/leases/homes/repairs; labelled
  copy-only, no import/restore).
- Files: `lib/features/reports/report_logic.dart`,
  `lib/features/reports/report_screen.dart` (CSV formula-injection
  guard kept).

## 4. Property search / filter / sort + areas (no fake map)
- Search name/city/area/address/type; quick chips (existing) + type
  chips from data, 1/2/3+ beds, furnished; sort newest / rent low /
  rent high / beds / area; result count; clear-filters.
- **Areas view**: honest placeholder — "Map is not available yet",
  real area groups (city→district→province) with home counts and
  rent ranges, tap to filter. Shows how many homes actually have
  coordinates instead of inventing pins.
- Files: `lib/features/properties/property_search.dart`,
  property listing screen.

## 5. Offline cache + stale banner
- Last successful payments, leases, my homes, property listing,
  repairs and notifications cached in shared_preferences, **scoped
  per user id**, size/row capped, cleared on sign-out.
- Used only when the live fetch fails; shell-wide banner names the
  stale sources and their age, with Retry. Never shown as live.
- Files: `lib/core/offline/offline_cache.dart`, providers wired
  (payments/leases/properties/maintenance/notifications), model
  `toJson` added (payment/lease/maintenance), shell banner.

## 6. Realtime subscriptions
- One channel per user: payments, maintenance_requests, leases and
  notifications (all events) → debounced invalidation of the
  matching providers; notification insert still pops a toast
  (respecting notification prefs). RLS still filters rows.
- Files: `lib/core/realtime/realtime_sync.dart`, shell uses it.
- **Owner step**: apply
  `supabase/migrations/20261230030000_realtime_payments_maintenance.sql`
  (adds payments/maintenance_requests/leases to the
  `supabase_realtime` publication; guarded/idempotent). Until then
  those subscriptions simply never fire — NOT TESTED live.

## Not tested
- Live Supabase realtime events, browser print/popup behaviour and
  offline fallback against the real backend (no live session here);
  logic is unit-tested and the web build compiles.
