# Rental Guru — Simple UI + Easy Tenant + All Features (2026-12-30)

## Simple UI
- Nav plain words: Home, Homes, Rent, Repairs, Requests, Alerts, Messages, Reports, Profile, Settings (mobile bottom: Home/Homes/Rent/Repairs/More)
- Landlord home: 4 big buttons first — Add Tenant, Add Property, Rent, Reports; KPI below
- Tenant home plain labels; English/नेपाली toggle in header (persisted), main labels bilingual
- Dark/light + popups kept

## Easy Add Tenant
- One form, 5 things: name, phone, home (auto-selected, rent/deposit autofill), rent, start date (today)
- Email/deposit/end date under "More (optional)"; phone OR email enough; deposit blank = 1 month rent; invite valid 14 days
- One big "Save + Invite / सेभ + निम्तो" button; success popup with code/link copy

## Feature audit
Already had: property add/edit/list/detail/search, tenant invite/accept, lease, payment/pay-now, maintenance, application, message, notification+popup, verification, admin, demo.
Added now: payment receipt (tap payment → receipt + copy), Report screen (collected/pending/overdue + CSV export copy), property filters (available/under 15k/25k/2+ beds) + rent sort.
Honest limits: CSV export copies to clipboard (paste Excel/Sheets), receipt copy-share (no PDF), Nepali labels main screens (not every string), email invite needs tenant accept code (no email sender).

## Responsive
- Header compact mobile: search icon, language icon-only; sidebar >=1024, rail 720-1023, bottom nav <720
- Fixed demo card + KPI overflow
- Tests: login/demo/add-tenant/report + app shell at 360/768/1024/1440 no overflow

## Recheck
flutter analyze No issues; flutter test 26/26; flutter build web --release pass.
NOT TESTED: live Vercel visual, real landlord account data.
