# Popup + Tenant Alerts — 2026-12-30

## Popup system (added)
Global toast above every screen: success green, error red, info navy,
warning amber; icon + title + message, slide/fade, auto-dismiss
(3.5s/6s/3.5s/5s), close button, max 3 visible + queue, identical
message dedupe 4s. Wired: auth login/register/logout/reset, property/
payment/maintenance/application/profile/settings/verification CRUD,
demo actions, every ErrorView problem, realtime new notification,
account/profile warnings, due-alert summary. No SnackBars left.

## Tenant / landlord alerts checklist
| Item | Before | Now |
|---|---|---|
| Add/invite tenant | Missing (approved list only) | Added: landlord Add/Invite Tenant form, invite code+link, cancel, list |
| Tenant accepts invite | Missing | Added: Accept Invite screen/code, RPC creates active lease |
| Tenant notified of invite | Missing | Trigger: existing account gets notification+popup; new user via shared link/code (no email sender) |
| Landlord: new application | Missing | DB trigger notification+realtime popup |
| Landlord: payment received | Missing | Trigger on payment insert |
| Landlord: payment overdue | Missing | Trigger + generate_due_alerts/cron |
| Landlord: maintenance request | Missing | Trigger |
| Landlord: lease expiry | Missing | generate_due_alerts 30/7 days + cron |
| Tenant: rent due | Missing | generate_due_alerts ≤3 days + cron |
| Tenant: payment confirmed | Missing | Trigger on paid status |
| Tenant: maintenance update | Missing (no status UI) | Status menu added + trigger |
| Tenant: application approved/rejected | Missing | Trigger |
| Tenant: lease created/status | Missing | Trigger |
| Tenant: new property | Missing | Trigger to prior applicants of landlord when available/approved |
| Tenant/landlord: message | Missing | Messages screen, send/reply, trigger notification+popup |
| Verification update | Missing | Trigger on profile verification change |
| Notifications list/mark read | Had | Kept + type/link_route tap navigation |
| Realtime popup | Missing | Supabase realtime channel in shell |

## Owner step (required for alerts/invite/messages)
Run `supabase/migrations/20261230010000_tenant_alerts.sql` once in
Supabase SQL Editor (idempotent). Fresh installs: SETUP-ALL-IN-ONE.sql
now includes it as PART 5. Until run, invite/messages/due-alerts show
setup message / silently skip; popups for app actions work regardless.

## Recheck
flutter analyze: No issues. flutter test: 14/14. flutter build web
--release: pass. SQL parsed (pglast), NOT TESTED live Supabase.
Admin approve/reject/suspend screens remain placeholders (no handler);
their DB status changes still trigger tenant notifications.
