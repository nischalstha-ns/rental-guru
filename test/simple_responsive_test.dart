import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/app/theme/app_theme.dart';
import 'package:rental_management_system/core/i18n/app_language.dart';
import 'package:rental_management_system/features/applications/presentation/screens/manage_tenants_screen.dart';
import 'package:rental_management_system/features/auth/presentation/screens/login_screen.dart';
import 'package:rental_management_system/features/demo/demo_dashboard_screen.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/features/payments/presentation/screens/payment_tracking_screen.dart';
import 'package:rental_management_system/features/reports/report_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child) => ProviderScope(
      child: MaterialApp(theme: AppTheme.lightTheme, home: child),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('simple labels switch English/Nepali', () {
    expect(AppLanguage.en.t('Add Tenant'), 'Add Tenant');
    expect(AppLanguage.ne.t('Add Tenant'), 'भाडावाल थप्नुहोस्');
    expect(AppLanguage.ne.t('Rent'), 'भाडा');
  });

  test('receipt + CSV export text', () {
    final p = PaymentModel(
      id: 'p1', leaseId: 'l1', tenantId: 't1', amount: 18000,
      paymentType: 'rent', dueDate: DateTime(2026, 1, 5),
      paidAt: DateTime(2026, 1, 4), paymentStatus: 'paid',
      transactionReference: 'TXN1', createdAt: DateTime(2026, 1, 1),
    );
    expect(paymentReceiptText(p), contains('Rs 18000'));
    expect(paymentReceiptText(p), contains('TXN1'));
    expect(paymentsCsv([p]), contains('18000'));
    expect(paymentsCsv([p]).split('\n').length, 2);
  });

  for (final width in [360.0, 768.0, 1024.0, 1440.0]) {
    testWidgets('responsive no overflow at ${width.toInt()}px',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final screen in <Widget>[
        const LoginScreen(),
        const DemoDashboardScreen(role: DemoRole.landlord),
        const InviteTenantFormScreen(),
        const ReportScreen(),
      ]) {
        await tester.pumpWidget(_app(screen));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull,
            reason: '$screen overflowed at $width');
      }
    });
  }

  testWidgets('add tenant simple form shows 5 things + big save',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const InviteTenantFormScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Only 5 things'), findsOneWidget);
    expect(find.textContaining('Save + Invite'), findsOneWidget);
    expect(find.textContaining('More (optional)'), findsOneWidget);
  });
}
