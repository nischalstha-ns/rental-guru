# Rental Guru — Bug Analysis (2026-12-30)

Scope: code in `~/workspace/rental-guru-fix`, live https://rental-guru-weld.vercel.app.
No code changed in this analysis. User report: login not working, functions improper, many bugs, glitching.

## Root cause in one line

Login itself can succeed at Supabase Auth, but the app then (1) queries the missing
`public.profiles` table, (2) reads a stale cached auth state that still says
"logged out", and (3) the router bounces the user back to login — so it looks
like login does nothing / flickers. Most other screens then fail the same way
because the database tables were never applied.

## P0 — blocks login / whole app

1. **Database tables not applied (known, re-confirmed).** Live Supabase project
   returns `PGRST205 Could not find the table 'public.properties'`; `profiles`
   likewise absent. Auth (login/register) is a separate service and can work,
   but every data screen errors. Fix: owner runs SQL in Supabase SQL Editor in
   order `initial.sql` → `rls-policies.sql` → `storage-policies.sql`
   (or the security-fixes migration on an existing DB). Cannot be done from
   the app/publishable key.
2. **Stale cached auth state — login bounce loop (glitch).**
   `authStateProvider` is a one-shot `FutureProvider`
   (`lib/features/auth/domain/providers/auth_provider.dart:19`). Nothing ever
   invalidates it and there is no `onAuthStateChange` listener anywhere.
   Splash reads it first (user = null, cached). After a successful
   `signInWithPassword`, login reads the same cached value, navigates to the
   dashboard, and the router redirect (`app_router.dart:54`) still sees
   `user == null` and bounces back to `/login`. Flicker dashboard→login.
   Same bug after register and sign-out (sign-out can leave the app thinking
   you are still logged in). Fix: make auth a `StreamProvider` over
   `auth.onAuthStateChange`, or invalidate `authStateProvider` after
   sign-in/up/out; add `refreshListenable` to GoRouter.
3. **Profile fetch throws uncaught — stuck splash / silent login failure.**
   `authStateProvider` does `.from('profiles')...single()` with no try/catch.
   Missing table (PGRST205), missing profile row (PGRST116), or RLS denial all
   throw. Splash `await ref.read(authStateProvider.future)` then never
   navigates (stuck splash). In login, the success callback is async inside
   `result.fold(...)` and is not awaited, so the throw is unhandled, no error
   message shows, spinner stops — "login does nothing". Fix: catch, treat
   missing profile as create-on-first-login / default tenant, surface a plain
   error, await the fold.
4. **New router created on every rebuild — navigation resets (glitch).**
   `RentalApp.build` calls `AppRouter.router(ref)` inline
   (`lib/app/app.dart:18`), constructing a brand-new `GoRouter` with
   `initialLocation: splash` whenever the root rebuilds (theme/system change,
   hot reload, parent rebuild). Screen state and location reset → visible
   flicker/jump. Fix: create router once (provider/`late final`), keep
   `SystemChrome.setPreferredOrientations` out of `build`.
5. **Register goes to dashboard even when email confirmation is pending.**
   `signUp` returns success with `session == null` when confirmation is
   required; profile upsert is skipped, register still does
   `context.go(dashboard)`, router bounces to login with no "check your email"
   message. Later login then hits bug 3 (no profile row) unless the signup
   trigger SQL was applied. Fix: branch on `session == null` → show
   verify-email screen; rely on DB trigger for profile creation; configure
   Supabase Auth site URL / redirect URLs for the Vercel domain.
6. **Password reset cannot complete on web.** `resetPasswordForEmail(email)`
   passes no `redirectTo`; recovery link lands on site root (hash routing,
   splash), no recovery-session handling, reset screen calls `updateUser`
   without a session and fails. Fix: `redirectTo` to `/#/reset-password`,
   handle `AuthChangeEvent.passwordRecovery`, add domain to Supabase Auth
   redirect allow-list.

## P1 — broken / improper functions

7. **Role ignored after login/splash.** Both always go to tenant
   `RouteName.dashboard`; landlord/manager/admin land on the tenant dashboard
   (router only bounces public routes, so they stay there). Fix: route by
   `state.role` like `homeForRole()` in the router.
8. **Login validator rejects short existing passwords.** Login uses the
   register validator (min 8 chars); an account created with a shorter
   password (e.g. via Supabase dashboard) can never sign in from the UI.
   Fix: login password validator = required only.
9. **Raw error objects shown to users.** Login/register show
   `l.toString()` of a freezed `Failure` (e.g. `AuthFailure(message: ...)`);
   14 screens show `Text('Error: $e')` with raw Postgrest exceptions. Fix:
   map to `failure.message`, plain-language error states with retry.
10. **Stale data after mutations.** 10 `FutureProvider`s, almost no
    invalidation after create/update/delete (only pull-to-refresh on some
    lists). Add property/payment/maintenance → list still shows old data
    until manual refresh/restart. Fix: invalidate/refresh providers after
    mutations, or stream providers.
11. **Dead controls.** Header search field has no controller/`onSubmitted`
    (typing does nothing); profile Security, settings
    Security/Notifications/Language/About/Help, verification intro Continue,
    property favourite, my-properties action are `onPressed: () {}`.
    Fix: wire or remove/hide.
12. **Notifications are fake.** Screen always says "No new notifications"
    when logged in; no table/query. Fix: real notifications table or hide.
13. **Web-incompatible code in verification flow.** `dart:io` +
    `Image.file(File(...))` in document upload screen throws on web;
    `error_mapper.dart` imports `dart:io` (SocketException check unreliable
    on web). Camera/permission_handler also behave differently on web.
    Fix: `Image.memory`/XFile bytes, conditional imports.
14. **Demo vs real confusion.** Demo dashboards show rich sample data while
    real dashboards (tables missing) show errors/empty — user perceives
    "functions not proper". Fix: after SQL applied, seed/empty-states with
    clear "no data yet + Add" actions; keep DEMO labelling (already present).

## P2 — glitch / polish / performance

15. **Slow white-screen start.** Live `main.dart.js` 3.4 MB + CanvasKit wasm
    7.3 MB, `Cache-Control: max-age=0, must-revalidate`, no loading indicator
    in `index.html`, tab title still `rental_management_system`. On slow
    network = long blank/glitchy start. Fix: loading splash in index.html,
    title/meta, consider `--wasm`/deferred loading, cache headers via
    `vercel.json`.
16. **Font flash (FOUT).** Manrope/Inter fetched at runtime via
    `google_fonts`; text re-renders when fonts arrive, offline it falls back.
    Fix: bundle fonts as assets.
17. **Double SafeArea / shell padding.** Root wraps router in `SafeArea` and
    screens add their own; can cause odd top gaps on web. Fix: SafeArea only
    where needed.
18. **Overflow risk areas.** Fixed sidebar 248px + search 340px in shell,
    KPI/chart fixed heights; narrow laptop/tablet widths can squeeze/overflow
    (demo test already caught one KpiCard overflow). Fix: responsive
    breakpoints + widget tests at 360/768/1024/1440 widths.
19. **No error boundary / crash reporting.** Unhandled async errors (bug 3)
    vanish silently. Fix: `FlutterError.onError` + zone guard with a plain
    error screen.
20. **Thin test coverage.** 4 tests, none for auth/router/profile-missing
    paths — exactly where P0s live. Fix: auth-state stream tests, router
    redirect tests, missing-profile test.

## Fix order (plan)

1. Owner: apply SQL (initial → RLS → storage) + set Supabase Auth site URL /
   redirect URLs to the Vercel domain; decide email-confirmation on/off.
2. Auth state as stream + router refreshListenable + router created once.
3. Profile fetch: catch + auto-create/default role + plain errors; await
   login fold; role-based landing; register verify-email branch; reset
   redirect.
4. Error-message mapping everywhere; provider invalidation after mutations.
5. Wire/remove dead controls; real notifications or hide; web-safe image
   handling.
6. Loading splash/title/fonts/cache; responsive overflow pass; auth/router
   tests; recheck analyze/test/build, push, Vercel screenshot login→dashboard
   with a real test account.

NOT TESTED in this analysis: live login with a real account (no credentials
used), Supabase dashboard settings (email confirmation, redirect URLs) —
owner-side checks.
