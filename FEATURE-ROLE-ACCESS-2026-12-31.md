# Rental Guru — Role-wise Access, Unique Codes, Landlord Control
Date: 2026-12-31 · Analysis first, then implemented.

## Analysis (what was wrong)
1. **Same dashboard feel for landlord & tenant.** Role home routes existed
   (`/dashboard` tenant, `/landlord/dashboard`, `/manager/dashboard`,
   `/admin/dashboard`), but the app shell used ONE tenant-shaped nav
   (`shellNav`: Home→tenant dashboard, Homes, Rent…) for every non-admin
   role. A landlord's sidebar/bottom-nav pointed at tenant pages, and the
   landlord home was generic KPI cards. The new Stitch UI is a *tenant*
   design — correct for tenants, wrong as the owner's home.
2. **No unique code per user/property.** Only UUIDs and invite tokens
   existed. A landlord could not connect a tenant by a short code.
3. **Landlord control was partial.** Pricing existed (property rent,
   invite rent, lease rent) but no per-tenant pricing control on the
   landlord home, and no landlord activate/suspend of own tenants
   (admin-only). RLS/guards already blocked managers from changing money.

## Feature list — existing vs missing (before → now)
### Existing (kept, verified in code)
- Roles: tenant / landlord / property_manager / admin; self-selectable
  roles exclude admin; suspended/pending_review accounts gated.
- Router role areas: `/admin/*`, `/landlord/*`, `/manager/*` redirect
  wrong roles home; RoleGuard widget; RLS is the real boundary.
- Tenant Stitch dashboard (countdown, bills, maintenance, agreement),
  demo tenant/landlord/admin, invite link+code, accept-invite.
- Properties, applications approve→lease, payments + landlord Confirm
  Paid, maintenance, messages, notifications, reports, ecosystem
  Manage hub, reminders/receipts, offline cache, realtime, PWA.
- Admin: user management, suspend/role, verification + property queues,
  audit log.

### Missing → implemented now
| Feature | Implementation |
|---|---|
| Role-wise shell nav | `landlordNav` (Owner Home/My Properties/Tenants/Rent & Pricing/…), `managerNav`, tenant `shellNav`, `adminNav`; demo routes map to demo role. Mobile bottom nav per role (landlord: Owner Home/Properties/Tenants/Rent + More). |
| Tenant-only route guard | `/dashboard`, my-applications, application form, payment history, create-maintenance redirect landlord/manager to their own console. |
| Distinct landlord dashboard | **Owner Console** (navy header, not tenant indigo glass): portfolio KPIs, occupancy, collected/pending, rent roll, tenant control list, property pricing list. Tenant keeps Stitch UI unchanged. |
| Unique code every user | `RG-T-XXXXXX` tenant, `RG-L-` landlord, `RG-M-` manager, `RG-A-` admin. DB column + trigger + backfill + unique index; client derives stable code pre-migration. Shown+copyable in Profile, Owner Console, tenant rows, Manage Tenants. |
| Unique property code | `RG-P-XXXXXX`, same mechanism; shown in pricing/tenant rows. |
| Connect tenant by code | Landlord enters tenant's RG-T code + property + rent → RPC `connect_tenant_by_code` verifies landlord ownership + tenant role, creates/updates active lease, marks property rented, notifies tenant. |
| Landlord pricing per tenant | "Set rent / pricing" on each tenant row → updates that tenant's `leases.monthly_rent`. |
| Landlord pricing per property | Edit rent + deposit per property → `properties.monthly_rent/security_deposit`. |
| Landlord activate/suspend users | Per-tenant Suspend/Activate → RPC `landlord_set_tenant_status`, allowed only for tenants on the landlord's own leases (admin unrestricted). Suspended tenant hits account-status screen. |
| Demo landlord distinct | Sample Owner Console with tenant codes (RG-T-ASHA42…), pricing, suspended sample; taps show demo popup, nothing saved. |

### Still missing / owner steps (honest)
- **SQL migration must be applied by owner** (staging first):
  `supabase/migrations/20261231060000_role_codes_pricing.sql`.
  Until then codes display via stable derivation, pricing edits work
  (existing columns), but connect-by-code and landlord suspend show a
  plain "database update needed" message.
- Live real-account verification NOT TESTED (landlord/tenant accounts,
  RLS, RPCs) — needs migration + real sign-in.
- Email sender for invites still absent (link/code only).
- Manager pricing intentionally blocked (existing guard) — owner only.

## Role access matrix (after)
| Area | Tenant | Landlord | Manager | Admin |
|---|---|---|---|---|
| Tenant Stitch dashboard | ✅ | → Owner Console | → Manager | ✅ |
| Owner Console / pricing / suspend own tenants | ❌ | ✅ | ❌ | ✅ |
| Connect tenant by RG-T code | ❌ | ✅ own property | ❌ | ✅ |
| Assigned properties/tenants/leases | ❌ | own | assigned | ✅ |
| Admin queues/users/audit | ❌ | ❌ | ❌ | ✅ |
| Profile + own unique code | ✅ | ✅ | ✅ | ✅ |

## Recheck
- `flutter analyze` — No issues found.
- `flutter test` — see push report (new `test/role_codes_test.dart`).
- `flutter build web --release` — see push report.
