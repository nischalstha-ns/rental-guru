import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/core/config/environment_config.dart';
import 'package:rental_management_system/features/payments/data/models/payment_model.dart';
import 'package:rental_management_system/main.dart';

void main() {
  testWidgets('missing Supabase config shows setup screen, not crash', (tester) async {
    await tester.pumpWidget(const ConfigMissingApp(missing: ['SUPABASE_URL']));
    expect(find.textContaining('Supabase is not configured'), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsWidgets);
  });

  test('environment is unconfigured in tests by default', () {
    expect(EnvironmentConfig.isConfigured, isFalse);
    expect(EnvironmentConfig.missing, contains('SUPABASE_URL'));
  });

  test('payment model parses pending payment', () {
    final p = PaymentModel.fromJson({
      'id': 'p1', 'lease_id': 'l1', 'tenant_id': 't1', 'amount': 15000,
      'payment_type': 'rent', 'due_date': '2026-01-01', 'paid_at': null,
      'payment_status': 'pending', 'transaction_reference': null,
      'created_at': '2026-01-01T00:00:00Z',
    });
    expect(p.amount, 15000);
    expect(p.paymentStatus, 'pending');
  });
}
