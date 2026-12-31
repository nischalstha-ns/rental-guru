# Rent Guru — Better Features (2026-12-31)

Owner asked: "Sabai better feature banau" — all better features.
Existing features were checked first and enhanced, not duplicated
(receipt download, rent reminders, property search, admin audit,
settings backup, utility bills, server notifications already existed).

## What was added / enhanced

1. **eSewa / FonePay QR payment** — Landlord uploads their own static
   eSewa + FonePay QR images and labels in Settings → Payment QR.
   Tenant Pay Rent shows the landlord's QR, picks method
   (eSewa/FonePay/Bank/Cash/Other), enters reference and optional
   payment-proof screenshot. Payment stays **pending** until the
   landlord confirms (Confirm Paid) — tenant cannot self-confirm.
   No payment gateway, no merchant secret stored.
2. **In-app notifications** — Notifications screen now has a
   "Needs attention" section generated from real payments +
   maintenance (rent overdue/due soon, repair status), on top of the
   existing server notifications. Honest note in UI: phone push
   notifications are not live yet; alerts show in-app.
3. **Property photos + map** — Real photo upload/gallery/delete
   (My Properties → Photos), cover photo on listing cards and detail
   gallery, "Open in Maps" button from saved coordinates or address.
   Add Property now takes city/district + latitude/longitude.
4. **Landlord income chart + overdue + WhatsApp** — Owner Console
   monthly income bar chart (paid rent, AD + BS labels), overdue
   tenants list, WhatsApp reminder button per tenant/overdue row
   (wa.me link with ready message; plain warning if no valid mobile
   saved). Rent Reminders screen also got direct WhatsApp buttons.
5. **Agreement PDF + signature** — Lease Details → Generate agreement:
   printable agreement with both parties, rent/deposit, AD + BS
   dates, tenant + landlord signature pads, Download HTML or
   Print → Save as PDF. Plain written record, not a certified
   digital signature / not legal advice (stated in UI).
6. **Utility meter photo + calculate** — Manage → Meter reading bill:
   previous + current reading + rate + fixed charge calculates units
   and total live; current < previous is an error, never a negative
   bill. Optional meter photo uploaded as proof; readings shown on
   the bill.
7. **Tenant receipt + history graph** — Payment History monthly
   graph at top; receipts now show BS date and payment method
   (download/print already existed). Landlord Payment Tracking got
   income chart, overdue section, method + proof-photo view.
8. **Maintenance photo + status** — Optional problem photo on new
   request, photo view on the card, Open → In progress → Completed
   status steps, BS reported date.
9. **Nearby search + price/area filter** — Listing filters: rent cap
   chips (≤ Rs 10k/20k/30k/50k), "Near <area>" centres (Baneshwor,
   Thamel, Patan, Bhaktapur, Pokhara, …) with 2/5/10/25 km radius,
   nearest-first sort, distance label on cards. Homes without saved
   coordinates are never given a made-up distance and are excluded
   only while a radius filter is on.
10. **Admin audit + backup + 2FA** — Audit Logs search, Export audit
    CSV, Backup export JSON (audit metadata + counts; full DB backup
    stays Supabase Dashboard → Database → Backups). Settings →
    Two-factor authentication: authenticator-app (TOTP) enrol,
    verify, remove via Supabase Auth MFA.
11. **BS calendar** — AD + BS dates across tenant dashboard due date,
    Pay Rent, receipts, payment cards, reminders, lease details,
    agreement, charts. Table BS 2079–2084 (2084 provisional);
    outside the table the UI shows AD only, never a guessed BS date.
    31 Dec 2026 = 16 Poush 2083 BS.
12. **Demo sample** — Tenant/landlord/admin demos show labelled
    samples: QR pay card, agreement + signature, generated alerts,
    income chart, overdue + WhatsApp, audit/backup/2FA tools, BS
    date. No Supabase writes from demo.

## Database (owner step)

Run `supabase/migrations/20261231070000_better_features.sql` in
Supabase (staging first), after the ecosystem and role-codes
migrations. Idempotent. Adds `landlord_payment_settings` (RLS:
landlord own write, tenant reads only their landlord's QR),
`payments.payment_method/payment_proof_path`,
`maintenance_requests.photo_path`, utility meter columns, guard
bounds (proof/photo must be in the owner's storage folder, tenant
still cannot change payment status), and tenant evidence-photo
storage policies. Until it runs, the app degrades honestly:
QR settings show "database update needed", payments/requests/bills
still save without the new fields.

Note: `property-images` is a public bucket (listing photos are
public), so evidence photos are reachable by anyone with the
unguessable URL. Do not upload ID documents there.

## Recheck (2026-12-31)

- `flutter analyze` — No issues found.
- `flutter test` — **109/109 passed** (21 new better-features tests:
  BS boundaries, phone/WhatsApp/map links, meter maths, monthly
  totals/overdue, generated alerts, agreement/signature, audit
  CSV/backup, nearby/price filter).
- `flutter build web --release` — ✓ Built build/web.

## NOT TESTED

- Live Supabase migration / RLS / storage policies (owner runs SQL).
- Real eSewa/FonePay payment and landlord confirmation on live data.
- WhatsApp / Maps opening on a real phone.
- Push notifications — not live (in-app alerts only, stated in UI).
- MFA enrolment on the live Supabase project (project MFA setting).
- Real device camera/photo upload, APK install of this build.
- Agreement legal validity.
