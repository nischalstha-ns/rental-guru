import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/core/offline/offline_cache.dart';
import 'package:rental_management_system/features/leases/data/models/lease_model.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/features/payments/receipt.dart';
import 'package:rental_management_system/features/properties/data/models/property_model.dart';
import 'package:rental_management_system/features/properties/property_search.dart';
import 'package:rental_management_system/features/reminders/reminders_logic.dart';
import 'package:rental_management_system/features/reports/report_logic.dart';
import 'package:shared_preferences/shared_preferences.dart';

PaymentModel pay({
  String id = 'p1',
  num amount = 18000,
  String status = 'pending',
  required DateTime due,
  DateTime? paidAt,
  String? ref,
}) =>
    PaymentModel(
      id: id,
      leaseId: 'l1',
      tenantId: 't1',
      amount: amount,
      paymentType: 'rent',
      dueDate: due,
      paidAt: paidAt,
      paymentStatus: status,
      transactionReference: ref,
      createdAt: DateTime(2026, 12, 1),
    );

LeaseModel lease({String id = 'l1', String propertyId = 'h1', DateTime? end}) =>
    LeaseModel(
      id: id,
      propertyId: propertyId,
      tenantId: 't1',
      landlordId: 'u1',
      startDate: DateTime(2026, 1, 1),
      endDate: end,
      monthlyRent: 18000,
      securityDeposit: 18000,
      status: 'active',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

PropertyModel home({
  String id = 'h1',
  String title = 'Sunrise Flat',
  String? city = 'Kathmandu',
  num rent = 18000,
  int beds = 2,
  String? type = 'flat',
  String furnishing = 'furnished',
}) =>
    PropertyModel(
      id: id,
      landlordId: 'u1',
      title: title,
      propertyType: type,
      city: city,
      monthlyRent: rent,
      securityDeposit: rent,
      bedrooms: beds,
      bathrooms: 1,
      areaSqFt: 800,
      furnishingStatus: furnishing,
      availabilityStatus: 'available',
      verificationStatus: 'approved',
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
    );

void main() {
  final now = DateTime(2026, 12, 30, 10);

  group('rent reminders', () {
    test('buckets overdue / today / soon and skips paid + far future', () {
      final reminders = buildRentReminders(
        payments: [
          pay(id: 'over', due: DateTime(2026, 12, 25)),
          pay(id: 'today', due: DateTime(2026, 12, 30)),
          pay(id: 'soon', due: DateTime(2027, 1, 5)),
          pay(id: 'far', due: DateTime(2027, 2, 1)),
          pay(id: 'paid', status: 'paid', due: DateTime(2026, 12, 20)),
        ],
        leases: [lease()],
        properties: [home()],
        now: now,
      );
      expect(reminders.map((r) => r.payment.id), ['over', 'today', 'soon']);
      expect(reminders[0].bucket, ReminderBucket.overdue);
      expect(reminders[0].daysUntilDue, -5);
      expect(reminders[0].propertyTitle, 'Sunrise Flat');
      expect(reminders[1].bucket, ReminderBucket.dueToday);
      expect(reminders[2].bucket, ReminderBucket.dueSoon);
    });

    test('message names amount, home and overdue timing', () {
      final r = buildRentReminders(
        payments: [pay(due: DateTime(2026, 12, 25))],
        leases: [lease()],
        properties: [home()],
        now: now,
      ).single;
      final msg = reminderMessage(r, tenantName: 'Ram');
      expect(msg, contains('Ram'));
      expect(msg, contains('Rs 18000'));
      expect(msg, contains('Sunrise Flat'));
      expect(msg, contains('overdue'));
    });

    test('lease expiry within 30 days only', () {
      final out = buildLeaseExpiryReminders(
        leases: [
          lease(id: 'a', end: DateTime(2027, 1, 20)),
          lease(id: 'b', end: DateTime(2027, 6, 1)),
          lease(id: 'c', end: DateTime(2026, 12, 1)),
        ],
        properties: [home()],
        now: now,
      );
      expect(out.map((e) => e.lease.id), ['a']);
      expect(out.single.daysUntilEnd, 21);
    });
  });

  group('reports', () {
    test('monthly collected counts paid month, due counts due month', () {
      final months = monthlySummaries([
        pay(
            id: 'a',
            status: 'paid',
            due: DateTime(2026, 11, 5),
            paidAt: DateTime(2026, 12, 2)),
        pay(id: 'b', due: DateTime(2026, 12, 5), amount: 10000),
      ], now: now);
      expect(months.length, 6);
      final dec = months.last;
      expect(dec.month, DateTime(2026, 12, 1));
      expect(dec.collected, 18000);
      expect(dec.due, 10000);
      expect(dec.unpaid, 10000);
      final nov = months[months.length - 2];
      expect(nov.due, 18000);
      expect(nov.collected, 0);
    });

    test('occupancy needs homes; rate null for tenant view', () {
      final occ = occupancyOf(
        [home(id: 'h1'), home(id: 'h2', title: 'Other')],
        [lease(propertyId: 'h1')],
      );
      expect(occ.occupiedHomes, 1);
      expect(occ.rate, 0.5);
      expect(occupancyOf(const [], [lease()]).rate, isNull);
    });

    test('overdue sorted most overdue first', () {
      final items = overduePayments([
        pay(id: 'a', due: DateTime(2026, 12, 29)),
        pay(id: 'b', due: DateTime(2026, 12, 1)),
        pay(id: 'c', status: 'paid', due: DateTime(2026, 11, 1)),
      ], now: now);
      expect(items.map((i) => i.payment.id), ['b', 'a']);
      expect(items.first.daysOverdue, 29);
    });

    test('backup JSON carries counts and rows', () {
      final json = backupJson(
        payments: [pay(due: DateTime(2026, 12, 5))],
        leases: [lease()],
        properties: [home()],
        maintenance: const [],
        now: now,
      );
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['backup_version'], 1);
      expect((decoded['counts'] as Map)['payments'], 1);
      expect((decoded['properties'] as List).single['title'], 'Sunrise Flat');
    });
  });

  group('receipt', () {
    test('html escapes injected markup in reference and title', () {
      final html = paymentReceiptHtml(
        pay(
            due: DateTime(2026, 12, 5),
            status: 'paid',
            paidAt: DateTime(2026, 12, 6),
            ref: '<script>alert(1)</script>'),
        propertyTitle: 'Flat <b>X</b>',
      );
      expect(html, isNot(contains('<script>')));
      expect(html, contains('&lt;script&gt;'));
      expect(html, contains('PAID'));
      expect(html, contains('@media print'));
    });

    test('text receipt keeps amount and reference', () {
      final text =
          paymentReceiptText(pay(due: DateTime(2026, 12, 5), ref: 'TXN1'));
      expect(text, contains('Rs 18000'));
      expect(text, contains('TXN1'));
    });
  });

  group('property search', () {
    final homes = [
      home(id: 'a', title: 'Alpha', city: 'Kathmandu', rent: 30000, beds: 3),
      home(
          id: 'b',
          title: 'Beta',
          city: 'Pokhara',
          rent: 12000,
          beds: 1,
          type: 'room',
          furnishing: 'unfurnished'),
      home(id: 'c', title: 'Gamma', city: 'Kathmandu', rent: 20000, beds: 2),
    ];

    test('query + area + type + beds + furnished filters combine', () {
      expect(
        filterAndSortProperties(homes, const PropertyFilter(area: 'Kathmandu'))
            .map((p) => p.id),
        containsAll(['a', 'c']),
      );
      expect(
        filterAndSortProperties(
                homes, const PropertyFilter(type: 'room', minBeds: 1))
            .single
            .id,
        'b',
      );
      expect(
        filterAndSortProperties(
                homes, const PropertyFilter(furnishedOnly: true))
            .map((p) => p.id),
        isNot(contains('b')),
      );
      expect(
        filterAndSortProperties(homes, const PropertyFilter(query: 'pokhara'))
            .single
            .id,
        'b',
      );
    });

    test('sorts by rent both ways', () {
      expect(
        filterAndSortProperties(
                homes, const PropertyFilter(sort: PropertySort.rentLow))
            .map((p) => p.id),
        ['b', 'c', 'a'],
      );
      expect(
        filterAndSortProperties(
                homes, const PropertyFilter(sort: PropertySort.rentHigh))
            .map((p) => p.id),
        ['a', 'c', 'b'],
      );
    });

    test('area groups are real counts with rent range', () {
      final groups = groupByArea(homes);
      expect(groups.first.area, 'Kathmandu');
      expect(groups.first.homes.length, 2);
      expect(groups.first.minRent, 20000);
      expect(groups.first.maxRent, 30000);
      expect(propertyArea(home(city: null)), 'Area not set');
    });
  });

  group('offline cache', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('round-trips rows with a saved-at stamp', () async {
      SharedPreferences.setMockInitialValues({});
      await OfflineCache.saveList('payments', [
        pay(due: DateTime(2026, 12, 5)).toJson(),
      ]);
      final cached = await OfflineCache.readList('payments');
      expect(cached, isNotNull);
      expect(cached!.rows.single['id'], 'p1');
      expect(PaymentModel.fromJson(cached.rows.single).amount, 18000);
      expect(cached.age.inMinutes, lessThan(1));
    });

    test('missing entry reads as null, stale age labels are plain', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await OfflineCache.readList('nope'), isNull);
      expect(staleAgeLabel(now.subtract(const Duration(hours: 3)), now: now),
          '3h ago');
      expect(staleAgeLabel(now.subtract(const Duration(days: 2)), now: now),
          '2d ago');
    });

    test('model json round-trips (cache + backup share the shape)', () {
      final p = pay(due: DateTime(2026, 12, 5), ref: 'TXN1');
      expect(PaymentModel.fromJson(p.toJson()).transactionReference, 'TXN1');
      final l = lease(end: DateTime(2027, 1, 1));
      expect(LeaseModel.fromJson(l.toJson()).endDate, DateTime(2027, 1, 1));
      final h = home();
      expect(PropertyModel.fromJson(h.toJson()).title, 'Sunrise Flat');
    });
  });
}
