import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/features/better/better_logic.dart';
import 'package:rental_management_system/features/maintenance/data/models/maintenance_request_model.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/features/properties/data/models/property_model.dart';
import 'package:rental_management_system/features/properties/property_search.dart';

PaymentModel payment({
  String id = 'p1',
  num amount = 20000,
  String status = 'paid',
  required DateTime due,
  DateTime? paidAt,
}) =>
    PaymentModel(
      id: id,
      leaseId: 'lease-1',
      tenantId: 'tenant-1',
      amount: amount,
      paymentType: 'rent',
      dueDate: due,
      paidAt: paidAt,
      paymentStatus: status,
      createdAt: due,
    );

PropertyModel property({
  String id = 'prop-1',
  num rent = 25000,
  double? lat,
  double? lng,
  String? city = 'Baneshwor',
}) =>
    PropertyModel(
      id: id,
      landlordId: 'landlord-1',
      title: 'Home $id',
      addressLine: 'Street 1',
      city: city,
      latitude: lat,
      longitude: lng,
      monthlyRent: rent,
      securityDeposit: 50000,
      availabilityStatus: 'available',
      verificationStatus: 'approved',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('BS calendar', () {
    test('31 Dec 2026 is 16 Poush 2083 BS', () {
      expect(adToBs(DateTime(2026, 12, 31)), const BsDate(2083, 9, 16));
      expect(
          adBsLabel(DateTime(2026, 12, 31)), '31 Dec 2026 · 16 Poush 2083 BS');
    });

    test('new year boundaries', () {
      expect(adToBs(DateTime(2026, 4, 14)), const BsDate(2083, 1, 1));
      expect(adToBs(DateTime(2026, 4, 13)), const BsDate(2082, 12, 30));
      expect(adToBs(DateTime(2027, 4, 14)), const BsDate(2084, 1, 1));
    });

    test('outside table returns null, AD-only label', () {
      expect(adToBs(DateTime(2020, 1, 1)), isNull);
      expect(adBsLabel(DateTime(2020, 1, 1)), '1 Jan 2020');
      expect(adToBs(DateTime(2035, 6, 1)), isNull);
    });
  });

  group('payment methods and links', () {
    test('method codes round-trip, unknown becomes other', () {
      expect(PayMethod.fromCode('esewa'), PayMethod.esewa);
      expect(PayMethod.fromCode('FonePay'), PayMethod.fonepay);
      expect(PayMethod.fromCode('upi'), PayMethod.other);
      expect(PayMethod.esewa.needsQr, isTrue);
      expect(PayMethod.cash.needsQr, isFalse);
    });

    test('Nepal phone normalisation', () {
      expect(normalizeNepalPhone('9812345678'), '9779812345678');
      expect(normalizeNepalPhone('+977 981-234-5678'), '9779812345678');
      expect(normalizeNepalPhone('009779812345678'), '9779812345678');
      expect(normalizeNepalPhone('01-4234567'), isNull);
      expect(normalizeNepalPhone(''), isNull);
      expect(normalizeNepalPhone(null), isNull);
    });

    test('WhatsApp link encodes message, null without valid phone', () {
      final link = whatsappLink('9812345678', 'Rent due Rs 20,000');
      expect(link, startsWith('https://wa.me/9779812345678?text='));
      expect(link, contains('Rent%20due'));
      expect(whatsappLink('123', 'hi'), isNull);
    });

    test('map link prefers coordinates, falls back to address', () {
      expect(mapLink(property(lat: 27.6915, lng: 85.337)),
          contains('query=27.6915,85.337'));
      expect(mapLink(property()), contains('Baneshwor'));
      final bare = PropertyModel(
        id: 'x',
        landlordId: 'l',
        title: 'Bare',
        monthlyRent: 10000,
        securityDeposit: 0,
        availabilityStatus: 'available',
        verificationStatus: 'approved',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(mapLink(bare), isNull);
    });

    test('haversine Baneshwor to Thamel is a few km', () {
      final km = haversineKm(27.6915, 85.3370, 27.7150, 85.3123);
      expect(km, greaterThan(2));
      expect(km, lessThan(6));
      expect(haversineKm(27.7, 85.3, 27.7, 85.3), 0);
    });
  });

  group('meter maths', () {
    test('units and total from readings', () {
      final r = meterCalculation(
          previousReading: 1200,
          currentReading: 1240,
          ratePerUnit: 12,
          fixedCharge: 100);
      expect(r.isValid, isTrue);
      expect(r.units, 40);
      expect(r.total, 580);
    });

    test('current below previous is an error, never negative', () {
      final r = meterCalculation(
          previousReading: 1240, currentReading: 1200, ratePerUnit: 12);
      expect(r.isValid, isFalse);
      expect(r.error, isNotNull);
    });

    test('negative rate rejected', () {
      final r = meterCalculation(
          previousReading: 0, currentReading: 10, ratePerUnit: -1);
      expect(r.isValid, isFalse);
    });
  });

  group('income and overdue', () {
    test('monthly totals count paid only, last 6 months', () {
      final now = DateTime(2026, 12, 31);
      final totals = monthlyPaidTotals([
        payment(id: 'a', amount: 20000, due: DateTime(2026, 12, 5)),
        payment(id: 'b', amount: 5000, due: DateTime(2026, 12, 6)),
        payment(
            id: 'c',
            amount: 99999,
            status: 'pending',
            due: DateTime(2026, 12, 7)),
        payment(id: 'd', amount: 18000, due: DateTime(2026, 11, 5)),
      ], now: now);
      expect(totals.length, 6);
      expect(totals.last.total, 25000);
      expect(totals.last.count, 2);
      expect(totals[4].total, 18000);
    });

    test('overdue excludes paid and future', () {
      final now = DateTime(2026, 12, 31);
      final list = [
        payment(id: 'late', status: 'pending', due: DateTime(2026, 12, 1)),
        payment(id: 'paid', status: 'paid', due: DateTime(2026, 12, 1)),
        payment(id: 'future', status: 'pending', due: DateTime(2027, 1, 5)),
      ];
      final overdue = overduePayments(list, now: now);
      expect(overdue.map((p) => p.id), ['late']);
      expect(isOverduePayment(list.first, now: now), isTrue);
    });
  });

  group('generated alerts', () {
    test('rent overdue + repair alerts, sorted by severity', () {
      final now = DateTime(2026, 12, 31);
      final alerts = generatedAlerts(
        payments: [
          payment(id: 'late', status: 'pending', due: DateTime(2026, 12, 1)),
          payment(id: 'soon', status: 'pending', due: DateTime(2027, 1, 3)),
        ],
        maintenance: [
          MaintenanceRequestModel(
            id: 'm1',
            propertyId: 'prop-1',
            tenantId: 'tenant-1',
            title: 'Tap leak',
            description: 'Kitchen tap leaking',
            priority: 'high',
            status: 'open',
            createdAt: now,
            updatedAt: now,
          ),
        ],
        isTenant: true,
        now: now,
      );
      expect(alerts, isNotEmpty);
      expect(alerts.first.severity, 2);
      expect(alerts.any((a) => a.body.contains('Tap leak')), isTrue);
    });
  });

  group('agreement and exports', () {
    test('agreement HTML has parties, BS date, signature placeholder', () {
      final html = agreementHtml(
        landlordName: 'Landlord <One>',
        tenantName: 'Tenant Two',
        propertyTitle: 'Sunrise 2BHK',
        propertyAddress: 'Baneshwor',
        monthlyRent: 28000,
        securityDeposit: 56000,
        startDate: DateTime(2026, 12, 31),
        endDate: DateTime(2027, 12, 31),
      );
      expect(html, contains('Sunrise 2BHK'));
      expect(html, contains('16 Poush 2083 BS'));
      expect(html, contains('Landlord &lt;One&gt;'));
      expect(html, isNot(contains('Landlord <One>')));
      expect(html.toLowerCase(), contains('signature'));
    });

    test('signature SVG from strokes, empty strokes safe', () {
      expect(signatureSvg(const []), isEmpty);
      final svg = signatureSvg([
        [(0.1, 0.2), (0.5, 0.6), (0.9, 0.3)],
      ]);
      expect(svg, contains('<svg'));
      expect(svg, contains('<polyline'));
    });

    test('audit CSV escapes commas and quotes', () {
      final csv = auditCsv([
        {
          'created_at': '2026-12-31',
          'action': 'update, "x"',
          'entity': 'payments',
          'entity_id': 'p1',
          'performed_by': 'admin',
        },
      ]);
      expect(csv, contains('created_at,action,entity'));
      expect(csv, contains('"update, ""x"""'));
    });

    test('admin backup JSON is metadata only', () {
      final json = adminBackupJson([
        {'id': 'a1', 'action': 'update', 'entity': 'payments'},
      ], now: DateTime(2026, 12, 31));
      expect(json, contains('admin_audit_backup'));
      expect(json, contains('"audit_logs": 1'));
    });
  });

  group('nearby and price filter', () {
    test('max rent filter', () {
      final out = filterAndSortProperties(
        [property(id: 'cheap', rent: 15000), property(id: 'dear', rent: 45000)],
        const PropertyFilter(maxRent: 20000),
      );
      expect(out.map((p) => p.id), ['cheap']);
    });

    test('radius filter excludes far and coordinate-less homes', () {
      final baneshwor = areaCentres.firstWhere((c) => c.name == 'Baneshwor');
      final out = filterAndSortProperties(
        [
          property(id: 'near', lat: 27.692, lng: 85.338),
          property(id: 'far', lat: 28.2096, lng: 83.9856),
          property(id: 'nopin'),
        ],
        PropertyFilter(
            nearLat: baneshwor.lat, nearLng: baneshwor.lng, radiusKm: 5),
      );
      expect(out.map((p) => p.id), ['near']);
    });

    test('nearest sort puts closest first, no-pin last', () {
      final baneshwor = areaCentres.firstWhere((c) => c.name == 'Baneshwor');
      final out = filterAndSortProperties(
        [
          property(id: 'nopin'),
          property(id: 'far', lat: 27.75, lng: 85.40),
          property(id: 'near', lat: 27.692, lng: 85.338),
        ],
        PropertyFilter(
            nearLat: baneshwor.lat,
            nearLng: baneshwor.lng,
            sort: PropertySort.nearest),
      );
      expect(out.map((p) => p.id), ['near', 'far', 'nopin']);
      expect(distanceLabel(out.first, baneshwor), contains('km from'));
      expect(distanceLabel(out.last, baneshwor), isNull);
    });
  });
}
