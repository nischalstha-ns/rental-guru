import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/features/ecosystem/ecosystem_logic.dart';
import 'package:rental_management_system/features/ecosystem/ecosystem_models.dart';
import 'package:rental_management_system/features/leases/data/models/lease_model.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/features/properties/data/models/property_model.dart';

BillingConfig cfg({
  String cycle = 'monthly',
  int dueDay = 1,
  int grace = 5,
  String lateType = 'percent',
  num lateValue = 10,
  num? cap,
  bool vat = false,
  num vatRate = 13,
  bool vatInclusive = false,
}) =>
    BillingConfig(
        id: 'c1',
        landlordId: 'u1',
        cycle: cycle,
        dueDay: dueDay,
        graceDays: grace,
        lateFeeType: lateType,
        lateFeeValue: lateValue,
        lateFeeCap: cap,
        vatEnabled: vat,
        vatRatePercent: vatRate,
        vatInclusive: vatInclusive);

void main() {
  group('late fee', () {
    test('inside grace = 0, after grace = percent', () {
      final due = DateTime(2026, 12, 1);
      expect(
          lateFee(
                  amountDue: 20000,
                  dueDate: due,
                  config: cfg(),
                  asOf: DateTime(2026, 12, 5))
              .fee,
          0);
      final late = lateFee(
          amountDue: 20000,
          dueDate: due,
          config: cfg(),
          asOf: DateTime(2026, 12, 20));
      expect(late.fee, 2000);
      expect(late.daysLate, 14);
    });
    test('flat fee with cap, none type, zero due', () {
      final due = DateTime(2026, 12, 1);
      expect(
          lateFee(
                  amountDue: 20000,
                  dueDate: due,
                  config: cfg(lateType: 'flat', lateValue: 5000, cap: 1000),
                  asOf: DateTime(2026, 12, 20))
              .fee,
          1000);
      expect(
          lateFee(
                  amountDue: 20000,
                  dueDate: due,
                  config: cfg(lateType: 'none'),
                  asOf: DateTime(2027, 2, 1))
              .fee,
          0);
      expect(
          lateFee(
                  amountDue: 0,
                  dueDate: due,
                  config: cfg(),
                  asOf: DateTime(2027, 2, 1))
              .fee,
          0);
    });
  });

  group('VAT', () {
    test('disabled and exclusive/inclusive splits', () {
      expect(vatSplit(20000, cfg()).vat, 0);
      final ex = vatSplit(20000, cfg(vat: true));
      expect(ex.net, 20000);
      expect(ex.vat, 2600);
      expect(ex.gross, 22600);
      final inc = vatSplit(22600, cfg(vat: true, vatInclusive: true));
      expect(inc.net, 20000);
      expect(inc.vat, 2600);
      expect(inc.gross, 22600);
    });
  });

  group('billing cycles', () {
    test('due dates step by cycle and clamp day', () {
      final dates = upcomingDueDates(cfg(cycle: 'quarterly', dueDay: 28),
          from: DateTime(2026, 12, 30), count: 3);
      expect(dates, [
        DateTime(2027, 1, 28),
        DateTime(2027, 4, 28),
        DateTime(2027, 7, 28),
      ]);
      expect(cycleAmount(20000, cfg(cycle: 'yearly')), 240000);
      expect(cycleMonths('half_yearly'), 6);
    });
  });

  group('utility + deposits', () {
    test('bill total/balance and equal split sums exactly', () {
      const bill = UtilityBill(
          id: 'b1',
          landlordId: 'u1',
          utilityType: 'electricity',
          units: 100,
          ratePerUnit: 12,
          fixedCharge: 50,
          amountPaid: 1000);
      expect(bill.total, 1250);
      expect(bill.balance, 250);
      final parts = splitEqually(100, 3);
      expect(parts.fold<num>(0, (a, b) => a + b), 100);
      expect(splitEqually(100, 0), isEmpty);
    });
    test('deposit refundable never negative', () {
      const d = DepositRecord(
          id: 'd1',
          landlordId: 'u1',
          amountHeld: 20000,
          deductions: 3000,
          amountRefunded: 15000);
      expect(d.refundable, 2000);
    });
  });

  group('financial reports', () {
    final property = PropertyModel(
        id: 'p1',
        landlordId: 'u1',
        title: 'Sunrise Flat',
        monthlyRent: 20000,
        securityDeposit: 20000,
        availabilityStatus: 'rented',
        verificationStatus: 'approved',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));
    final lease = LeaseModel(
        id: 'l1',
        propertyId: 'p1',
        tenantId: 't1',
        landlordId: 'u1',
        monthlyRent: 20000,
        securityDeposit: 20000,
        status: 'active',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));
    PaymentModel pay(num amt, String status) => PaymentModel(
        id: 'pay$amt$status',
        leaseId: 'l1',
        tenantId: 't1',
        amount: amt,
        paymentType: 'rent',
        dueDate: DateTime(2026, 12, 1),
        paymentStatus: status,
        createdAt: DateTime(2026, 12, 1));
    LedgerEntry entry(String kind, String cat, num amt, {String? pid}) =>
        LedgerEntry(
            id: '$kind$cat$amt',
            landlordId: 'u1',
            kind: kind,
            category: cat,
            amount: amt,
            entryDate: DateTime(2026, 12, 2),
            propertyId: pid);

    test('summary net, occupancy, per-property rollup', () {
      final ledger = [
        entry('income', 'parking', 2000, pid: 'p1'),
        entry('expense', 'repair', 5000, pid: 'p1'),
        entry('expense', 'tax', 1000),
      ];
      final summary = financialSummary(
        payments: [pay(20000, 'paid'), pay(20000, 'pending')],
        ledger: ledger,
        utilityBills: const [
          UtilityBill(
              id: 'b',
              landlordId: 'u1',
              utilityType: 'water',
              fixedCharge: 500,
              amountPaid: 200)
        ],
        deposits: const [
          DepositRecord(id: 'd', landlordId: 'u1', amountHeld: 20000)
        ],
        properties: [property],
        rooms: const [
          RoomUnit(id: 'r1', landlordId: 'u1', name: '1A', status: 'occupied'),
          RoomUnit(id: 'r2', landlordId: 'u1', name: '1B'),
        ],
      );
      expect(summary.rentCollected, 20000);
      expect(summary.totalIncome, 22200);
      expect(summary.expenses, 6000);
      expect(summary.net, 16200);
      expect(summary.utilityOutstanding, 300);
      expect(summary.roomOccupancyRate, 0.5);

      final per = perPropertyFinance(
          properties: [property],
          leases: [lease],
          payments: [pay(20000, 'paid')],
          ledger: ledger);
      expect(per.single.income, 22000);
      expect(per.single.expenses, 5000);
      expect(per.single.net, 17000);
      expect(per.single.activeLeases, 1);
      expect(ledgerByCategory(ledger, income: false).keys.first, 'repair');
    });
  });

  group('agreements + audit', () {
    test('expiry buckets and sorting, nulls last', () {
      final now = DateTime(2026, 12, 30);
      expect(
          expiryBucket(DateTime(2026, 12, 1), now: now), ExpiryBucket.expired);
      expect(
          expiryBucket(DateTime(2027, 1, 15), now: now), ExpiryBucket.within30);
      expect(
          expiryBucket(DateTime(2027, 3, 1), now: now), ExpiryBucket.within90);
      expect(expiryBucket(null, now: now), ExpiryBucket.noDate);
      final sorted = agreementsByExpiry([
        const AgreementDoc(id: 'a', landlordId: 'u', title: 'No date'),
        AgreementDoc(
            id: 'b',
            landlordId: 'u',
            title: 'Soon',
            expiryDate: DateTime(2027, 1, 1)),
      ]);
      expect(sorted.first.id, 'b');
    });
    test('activity filter by query and entity', () {
      final items = [
        const ActivityEntry(id: '1', action: 'INSERT', entity: 'buildings'),
        const ActivityEntry(
            id: '2', action: 'UPDATE', entity: 'ledger_entries'),
      ];
      expect(filterActivity(items, query: 'insert').length, 1);
      expect(filterActivity(items, entity: 'ledger_entries').length, 1);
      expect(filterActivity(items).length, 2);
    });
  });

  group('export / backup', () {
    test('CSV guards formula injection, backup round-trips preview', () {
      final csv = ledgerCsv([
        LedgerEntry(
            id: 'e',
            landlordId: 'u',
            kind: 'expense',
            category: '=cmd',
            amount: 100,
            entryDate: DateTime(2026, 12, 1),
            note: 'a"b'),
      ]);
      expect(csv, contains('"\'=cmd"'));
      expect(csv, contains('"a""b"'));

      const data = EcosystemData(
        buildings: [Building(id: 'b', landlordId: 'u', name: 'Himal')],
        rooms: [RoomUnit(id: 'r', landlordId: 'u', name: '1A')],
      );
      final backup = ecosystemBackupJson(data, now: DateTime(2026, 12, 30));
      final preview = previewBackup(backup);
      expect(preview.isValid, isTrue);
      expect(preview.total, 2);
      expect(previewBackup('not json').isValid, isFalse);
      expect(previewBackup('{"app":"Other"}').isValid, isFalse);
      expect(previewBackup('{"app":"Rent Guru","rooms":{}}').isValid, isFalse);
    });
    test('models parse tolerant JSON', () {
      final bill = UtilityBill.fromJson({
        'id': 'b',
        'landlord_id': 'u',
        'utility_type': 'water',
        'units': '10',
        'rate_per_unit': 5,
      });
      expect(bill.total, 50);
      expect(BillingConfig.fromJson({'due_day': 99}).dueDay, 28);
    });
  });

  test('ecosystem migration is idempotent with RLS (no destructive SQL)', () {
    final sql = File('supabase/migrations/20261230050000_ecosystem.sql')
        .readAsStringSync();
    for (final needle in [
      'CREATE TABLE IF NOT EXISTS public.buildings',
      'CREATE TABLE IF NOT EXISTS public.room_units',
      'CREATE TABLE IF NOT EXISTS public.utility_bills',
      'CREATE TABLE IF NOT EXISTS public.ledger_entries',
      'CREATE TABLE IF NOT EXISTS public.deposit_records',
      'CREATE TABLE IF NOT EXISTS public.billing_configs',
      'CREATE TABLE IF NOT EXISTS public.agreement_documents',
      'CREATE TABLE IF NOT EXISTS public.activity_logs',
      'ENABLE ROW LEVEL SECURITY',
      'activity_logs_select_own',
      'log_ecosystem_activity',
      'guard_ecosystem_owner',
      'ADD COLUMN IF NOT EXISTS building_id',
      'ADD COLUMN IF NOT EXISTS room_unit_id',
      'deposit_records_refund_within_held',
    ]) {
      expect(sql, contains(needle), reason: needle);
    }
    expect(sql, isNot(contains('DROP TABLE')));
    expect(sql, isNot(contains('DELETE FROM')));
    // No client insert policy for the audit log (trigger-only).
    expect(sql, isNot(contains('activity_logs_insert')));
  });

  test('ecosystem provider is autoDispose + auth-keyed, route wired', () {
    final repo = File('lib/features/ecosystem/ecosystem_repository.dart')
        .readAsStringSync();
    expect(repo, contains('FutureProvider.autoDispose<EcosystemData>'));
    expect(repo, contains('watchAuthUid(ref)'));
    final router = File('lib/app/router/app_router.dart').readAsStringSync();
    expect(router, contains('RouteName.ecosystem'));
    expect(router, contains('EcosystemScreen'));
  });
}
