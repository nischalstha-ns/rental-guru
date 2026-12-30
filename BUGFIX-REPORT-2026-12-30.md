# Rental Guru bugfix 2026-12-30
All 20 items in BUG-ANALYSIS-2026-12-30.md addressed in code except owner SQL/Auth URL step.
Auth stream + router once + refreshListenable, profile auto-create/plain setup banner, register check-email, reset redirect/recovery, role landing, login validator, friendly errors, refresh after mutations, dead buttons wired, real notifications query+table SQL, web-safe verification bytes, loading splash/title/cache headers, bundled Inter (google_fonts removed), SafeArea, responsive shell breakpoints, error boundary, auth/router/responsive tests.
Recheck: flutter analyze No issues; flutter test 12/12; flutter build web --release pass, title Rent Guru.
Owner step: run supabase/SETUP-ALL-IN-ONE.sql once in Supabase SQL Editor (fresh DB; existing DB run security migration instead), set Auth Site URL https://rental-guru-weld.vercel.app and redirect https://rental-guru-weld.vercel.app/#/reset-password (+/#/login).
NOT TESTED: live login with real account, SQL on live Supabase, Vercel deploy after push.
