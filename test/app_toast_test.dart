import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/core/widgets/app_toast.dart';

void main() {
  setUp(AppToast.clearForTest);
  tearDown(AppToast.clearForTest);

  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ToastHost(child: Scaffold(body: Text('Home'))),
      ),
    );
  }

  testWidgets('success error info warning popups show with icons',
      (tester) async {
    await pumpHost(tester);
    AppToast.success('Property added');
    AppToast.error('Payment failed');
    AppToast.info('New notification arrived');
    await tester.pump();
    expect(find.text('Property added'), findsOneWidget);
    expect(find.text('Payment failed'), findsOneWidget);
    expect(find.text('New notification arrived'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);

    // Fourth toast queues until a visible one is dismissed.
    AppToast.warning('Please verify your account');
    await tester.pump();
    expect(find.text('Please verify your account'), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pump();
    expect(find.text('Please verify your account'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('duplicate popup does not spam and auto-dismisses',
      (tester) async {
    await pumpHost(tester);
    AppToast.success('Saved');
    AppToast.success('Saved');
    await tester.pump();
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Saved'), findsNothing);
  });
}
