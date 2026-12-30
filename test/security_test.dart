import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/core/config/environment_config.dart';
import 'package:rental_management_system/core/utils/upload_validation.dart';
import 'package:rental_management_system/core/utils/validators.dart';
import 'package:rental_management_system/features/notifications_screen.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/features/reports/report_screen.dart';

String _jwt(String role) {
  String enc(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${enc({'alg': 'HS256'})}.${enc({'role': role})}.signature';
}

void main() {
  group('EnvironmentConfig key guard', () {
    test('rejects service-role JWT and secret keys', () {
      expect(EnvironmentConfig.isPublishableKey(_jwt('service_role')), isFalse);
      expect(EnvironmentConfig.isPublishableKey('sb_secret_abc123'), isFalse);
      expect(EnvironmentConfig.isPublishableKey(''), isFalse);
      expect(EnvironmentConfig.isPublishableKey('your_supabase_key'), isFalse);
    });
    test('accepts anon JWT and publishable key', () {
      expect(EnvironmentConfig.isPublishableKey(_jwt('anon')), isTrue);
      expect(EnvironmentConfig.isPublishableKey('sb_publishable_abc'), isTrue);
    });
    test('URL must be a bare https origin', () {
      expect(
          EnvironmentConfig.isValidSupabaseUrl('https://example.supabase.co'),
          isTrue);
      expect(EnvironmentConfig.isValidSupabaseUrl('http://example.supabase.co'),
          isFalse);
      expect(
          EnvironmentConfig.isValidSupabaseUrl(
              'https://user:pass@example.supabase.co'),
          isFalse);
      expect(
          EnvironmentConfig.isValidSupabaseUrl(
              'https://example.supabase.co/rest/v1'),
          isFalse);
    });
  });

  group('upload sniffing', () {
    test('magic bytes decide type, not the name', () {
      expect(sniffDocument([0xff, 0xd8, 0xff, 0xe0])?.mimeType, 'image/jpeg');
      expect(sniffDocument([0x89, 0x50, 0x4e, 0x47])?.extension, '.png');
      expect(sniffDocument('%PDF-1.7'.codeUnits)?.mimeType, 'application/pdf');
      // HTML payload renamed to .jpg is rejected.
      expect(sniffDocument('<html><script>'.codeUnits), isNull);
      expect(sniffImage('%PDF-1.7'.codeUnits), isNull);
    });
  });

  group('validators', () {
    test('password needs 10-128 chars', () {
      expect(Validators.password('short'), isNotNull);
      expect(Validators.password('long-enough-1'), isNull);
      expect(Validators.password('x' * 129), isNotNull);
    });
    test('confirm password must match', () {
      expect(Validators.confirmPasswordFor('abc')('abd'), isNotNull);
      expect(Validators.confirmPasswordFor('abc')('abc'), isNull);
    });
  });

  group('notification deep links', () {
    test('only allowlisted in-app routes', () {
      expect(isSafeNotificationRoute('/payments'), isTrue);
      expect(isSafeNotificationRoute('/admin/users'), isFalse);
      expect(isSafeNotificationRoute('//evil.example'), isFalse);
      expect(isSafeNotificationRoute('/accept-invite?code=SECRET'), isFalse);
      expect(isSafeNotificationRoute('https://evil.example'), isFalse);
      expect(isSafeNotificationRoute(null), isFalse);
    });
  });

  test('CSV export neutralises formula injection', () {
    final csv = paymentsCsv([
      PaymentModel(
        id: '1',
        leaseId: 'l',
        tenantId: 't',
        amount: 100,
        paymentType: 'rent',
        dueDate: DateTime(2026, 12, 30),
        paymentStatus: 'pending',
        transactionReference: '=HYPERLINK("https://evil.example")',
        createdAt: DateTime(2026, 12, 30),
      ),
    ]);
    expect(csv, contains('"\'=HYPERLINK'));
    expect(csv, isNot(contains('"=HYPERLINK')));
  });
}
