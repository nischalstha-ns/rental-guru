import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/app/router/route_names.dart';
import 'package:rental_management_system/core/auth_scope.dart';
import 'package:rental_management_system/core/constants/app_constants.dart';
import 'package:rental_management_system/core/utils/validators.dart';
import 'package:rental_management_system/features/applications/data/models/application_model.dart';
import 'package:rental_management_system/features/auth/domain/providers/auth_provider.dart';
import 'package:rental_management_system/features/notifications_screen.dart';
import 'package:rental_management_system/features/properties/data/models/property_model.dart';
import 'package:rental_management_system/features/properties/domain/providers/property_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

String _read(String path) => File(path).readAsStringSync();

PropertyModel _property({
  String title = 'Home',
  num rent = 10000,
  num deposit = 10000,
  double? lat,
  int? bedrooms,
}) =>
    PropertyModel(
      id: '',
      landlordId: 'x',
      title: title,
      monthlyRent: rent,
      securityDeposit: deposit,
      latitude: lat,
      bedrooms: bedrooms,
      availabilityStatus: 'available',
      verificationStatus: 'pending',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  test('bounds validators mirror DB caps', () {
    expect(Validators.rentAmount('0'), isNotNull);
    expect(Validators.rentAmount('-5'), isNotNull);
    expect(Validators.rentAmount('100000001'), isNotNull);
    expect(Validators.rentAmount('25000'), isNull);
    expect(Validators.depositAmount('-1'), isNotNull);
    expect(Validators.depositAmount(''), isNull);
    expect(Validators.depositAmount('100000001'), isNotNull);
    expect(Validators.boundedText(255, 'Name')('x' * 256), isNotNull);
    expect(Validators.boundedText(255, 'Name')('Home'), isNull);
  });

  test('property bounds validation', () {
    expect(validatePropertyBounds(_property()), isNull);
    expect(validatePropertyBounds(_property(title: 'x' * 256)), isNotNull);
    expect(validatePropertyBounds(_property(rent: 0)), isNotNull);
    expect(validatePropertyBounds(_property(rent: 100000001)), isNotNull);
    expect(validatePropertyBounds(_property(deposit: -1)), isNotNull);
    expect(validatePropertyBounds(_property(lat: 91)), isNotNull);
    expect(validatePropertyBounds(_property(bedrooms: 101)), isNotNull);
  });

  test('constants match DB enums/buckets', () {
    expect(AppConstants.accountStatusPendingReview, 'pending_review');
    expect(AppConstants.paymentStatusPartial, 'partial');
    expect(AppConstants.bucketUserAvatars, 'user-avatars');
    final constants = _read('lib/core/constants/app_constants.dart');
    for (final dead in [
      "'deleted'",
      "'profile_photo'",
      "'face-verification'",
      "'lease-documents'",
    ]) {
      expect(constants, isNot(contains(dead)), reason: dead);
    }
  });

  test('affectedRows / missing function detection', () {
    expect(affectedRows([]), isFalse);
    expect(
        affectedRows([
          {'id': '1'}
        ]),
        isTrue);
    expect(affectedRows(null), isFalse);
    expect(isMissingFunction(Exception('PGRST202 function')), isTrue);
    expect(isMissingColumn(Exception('PGRST204 column')), isTrue);
  });

  test('application model carries rejection reason', () {
    final app = RentalApplicationModel.fromJson({
      'id': 'a',
      'property_id': 'p',
      'tenant_id': 't',
      'status': 'rejected',
      'rejection_reason': 'Already rented',
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });
    expect(app.rejectionReason, 'Already rented');
  });

  test('pending_review lands on account status', () {
    final user = User.fromJson({
      'id': '00000000-0000-0000-0000-000000000001',
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'test@example.com',
      'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
    })!;
    expect(AuthState(user: user, accountStatus: 'pending_review').homeRoute,
        RouteName.accountStatus);
  });

  test('manager notification routes are followable', () {
    expect(isSafeNotificationRoute(RouteName.managerApplicationManagement),
        isTrue);
    expect(isSafeNotificationRoute(RouteName.managerMaintenanceManagement),
        isTrue);
    expect(isSafeNotificationRoute('/admin/users'), isFalse);
    expect(isSafeNotificationRoute('https://example.com'), isFalse);
  });

  test('every named route has a GoRoute (no routeless links)', () {
    final router = _read('lib/app/router/app_router.dart');
    final names = _read('lib/app/router/route_names.dart');
    final constants = RegExp(r'static const String (\w+) =').allMatches(names);
    for (final m in constants) {
      final name = m.group(1)!;
      expect(router, contains('RouteName.$name'),
          reason: 'RouteName.$name has no GoRoute');
    }
  });

  test('user providers are autoDispose + auth-keyed (no cross-user leak)', () {
    final files = [
      'lib/features/applications/domain/providers/application_provider.dart',
      'lib/features/leases/domain/providers/lease_provider.dart',
      'lib/features/maintenance/domain/providers/maintenance_provider.dart',
      'lib/features/payments/domain/providers/payment_provider.dart',
      'lib/features/properties/domain/providers/property_provider.dart',
      'lib/features/notifications_screen.dart',
      'lib/features/messages/messages_screen.dart',
      'lib/features/applications/presentation/screens/manage_tenants_screen.dart',
      'lib/features/admin/domain/admin_repository.dart',
    ];
    for (final f in files) {
      final src = _read(f);
      expect(src, isNot(contains('= FutureProvider<')), reason: f);
      expect(src, isNot(contains('FutureProvider.family')), reason: f);
      expect(src, contains('watchAuthUid(ref)'), reason: f);
    }
    final stitch = _read('lib/core/widgets/stitch.dart');
    expect(stitch, contains('ref.invalidate(myApplicationsProvider)'));
    expect(stitch, contains('ref.invalidate(paymentListProvider)'));
  });

  test('core workflow writers exist (admin/lease/payment/pending)', () {
    final admin = _read('lib/features/admin/domain/admin_repository.dart');
    expect(admin, contains("rpc('admin_review_property'"));
    expect(admin, contains("rpc('admin_review_identity'"));
    final apps = _read(
        'lib/features/applications/domain/providers/application_provider.dart');
    expect(apps, contains("rpc('approve_rental_application'"));
    expect(apps, contains("'availability_status': 'rented'"));
    expect(apps, contains("from('leases').insert"));
    final payments =
        _read('lib/features/payments/domain/providers/payment_provider.dart');
    expect(payments, contains('confirmPaid'));
    expect(payments, contains("'payment_status': 'paid'"));
    final verification = _read(
        'lib/features/verification/domain/providers/verification_provider.dart');
    expect(verification, contains('verificationStatusPending'));
    expect(verification, contains("from('profiles')"));
    // Landlord (not only manager) can review applications.
    final detail = _read(
        'lib/features/applications/presentation/screens/application_detail_screen.dart');
    expect(detail, contains('roleLandlord'));
    // Admin screens are not stubs.
    for (final f in [
      'property_approval_screen.dart',
      'verification_queue_screen.dart',
      'user_management_screen.dart',
      'audit_log_screen.dart',
    ]) {
      final src = _read('lib/features/admin/presentation/screens/$f');
      expect(src.length, greaterThan(1000), reason: f);
    }
  });

  test('migration 20261230040000 is idempotent and complete', () {
    final sql = _read('supabase/migrations/20261230040000_advanced_fixes.sql');
    for (final needle in [
      "ADD VALUE IF NOT EXISTS 'citizenship_back'",
      "ADD VALUE IF NOT EXISTS 'live_face_photo'",
      'ADD COLUMN IF NOT EXISTS rejection_reason',
      'CREATE OR REPLACE FUNCTION public.approve_rental_application',
      'CREATE OR REPLACE FUNCTION public.admin_review_property',
      'CREATE OR REPLACE FUNCTION public.admin_review_identity',
      'mark_profile_pending_on_document',
      'idx_leases_one_active_per_property',
      'CREATE INDEX IF NOT EXISTS idx_properties_listing',
      'payments_update_landlord',
    ]) {
      expect(sql, contains(needle), reason: needle);
    }
    expect(sql, isNot(contains('DROP TABLE')));
    expect(sql, isNot(contains('DELETE FROM')));
  });
}
