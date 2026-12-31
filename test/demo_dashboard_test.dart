import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:rental_management_system/app/router/route_names.dart';
import 'package:rental_management_system/features/demo/demo_dashboard_screen.dart';

void main() {
  testWidgets('demo dashboard is labelled and uses sample data',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = GoRouter(
      initialLocation: RouteName.demoTenant,
      routes: [
        GoRoute(
          path: RouteName.demoTenant,
          builder: (_, __) => const DemoDashboardScreen(role: DemoRole.tenant),
        ),
        GoRoute(
          path: RouteName.demoLandlord,
          builder: (_, __) =>
              const DemoDashboardScreen(role: DemoRole.landlord),
        ),
        GoRoute(
          path: RouteName.demoAdmin,
          builder: (_, __) => const DemoDashboardScreen(role: DemoRole.admin),
        ),
        GoRoute(
          path: RouteName.login,
          builder: (_, __) => const Scaffold(body: Text('Login')),
        ),
      ],
    );

    await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)));
    await tester.pumpAndSettle();

    expect(find.text('DEMO'), findsOneWidget);
    expect(find.textContaining('sample data only'), findsOneWidget);
    expect(find.text('Namaste, Demo Tenant'), findsOneWidget);
    expect(find.text('NEXT RENT DUE'), findsOneWidget);
    expect(find.text('05 Days'), findsOneWidget);
    expect(find.text('Rs. 45,000'), findsOneWidget);
    expect(find.text('Pay Rent'), findsOneWidget);
    expect(find.text('Current Bills'), findsOneWidget);
    expect(find.text('Electricity'), findsOneWidget);

    await tester.tap(find.text('Landlord demo'));
    await tester.pumpAndSettle();
    expect(find.text('Namaste, Demo Landlord'), findsOneWidget);
    expect(find.text('Owner Console'), findsOneWidget);
    expect(find.text('Rs 1,24,000'), findsOneWidget);
    expect(find.textContaining('RG-T-ASHA42'), findsWidgets);
    expect(find.text('Pay Rent'), findsNothing);

    await tester.tap(find.text('Admin demo'));
    await tester.pumpAndSettle();
    expect(find.text('Rental Guru Admin'), findsOneWidget);
    expect(find.text('19 pending'), findsOneWidget);
  });
}
