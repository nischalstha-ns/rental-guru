import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/app/router/route_names.dart';
import 'package:rental_management_system/core/codes/user_code.dart';
import 'package:rental_management_system/core/widgets/stitch.dart';
import 'package:rental_management_system/features/dashboard/landlord_owner_console.dart';

void main() {
  group('unique codes', () {
    test('role prefixes and stable derivation', () {
      expect(UserCode.forUser('abc-123', role: 'tenant'), startsWith('RG-T-'));
      expect(
          UserCode.forUser('abc-123', role: 'landlord'), startsWith('RG-L-'));
      expect(UserCode.forUser('abc-123', role: 'property_manager'),
          startsWith('RG-M-'));
      expect(UserCode.forProperty('prop-1'), startsWith('RG-P-'));
      expect(UserCode.forUser('same-id'), UserCode.forUser('same-id'));
      expect(UserCode.forUser('id-1'), isNot(UserCode.forUser('id-2')));
    });

    test('stored code wins and normalises', () {
      expect(UserCode.forUser('x', stored: 'rg-t-asha42'), 'RG-T-ASHA42');
      expect(UserCode.normalize('rg t asha42'), 'RG-T-ASHA42');
      expect(UserCode.normalize('RGTASHA42'), 'RG-T-ASHA42');
      expect(UserCode.normalize('hello'), isNull);
      expect(UserCode.isValid('RG-P-SUN284'), isTrue);
    });
  });

  group('role-wise navigation', () {
    test('landlord nav is owner tools, never tenant dashboard', () {
      final routes = landlordNav.map((n) => n.route).toList();
      expect(routes, contains(RouteName.landlordDashboard));
      expect(routes, contains(RouteName.tenantList));
      expect(routes, contains(RouteName.paymentTracking));
      expect(routes, isNot(contains(RouteName.dashboard)));
      expect(routes, isNot(contains(RouteName.propertyListing)));
    });

    test('navForRole maps roles and demo routes', () {
      expect(navForRole('landlord', '/landlord/dashboard'), landlordNav);
      expect(navForRole('property_manager', '/manager/dashboard'), managerNav);
      expect(navForRole('tenant', '/dashboard'), shellNav);
      expect(navForRole(null, RouteName.demoLandlord), landlordNav);
      expect(navForRole(null, RouteName.demoTenant), shellNav);
      expect(navForRole(null, RouteName.demoAdmin), adminNav);
    });
  });

  testWidgets('owner console shows codes, pricing and suspend control',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LandlordOwnerConsole(
            sample: true,
            ownerName: 'Demo Landlord',
            ownerCode: 'RG-L-DEMO42',
            collected: 124000,
            pendingAmount: 14500,
            pendingCount: 1,
            openRepairs: 2,
            tenants: [
              OwnerTenantRow(
                  name: 'Asha Sharma',
                  code: 'RG-T-ASHA42',
                  propertyTitle: 'Sunrise 2BHK',
                  propertyCode: 'RG-P-SUN284',
                  rent: 28000),
            ],
            properties: [
              OwnerPropertyRow(
                  title: 'Sunrise 2BHK',
                  code: 'RG-P-SUN284',
                  rent: 28000,
                  deposit: 56000,
                  occupied: true),
            ],
          ),
        ),
      ),
    ));
    expect(find.text('Owner Console'), findsOneWidget);
    expect(find.textContaining('RG-L-DEMO42'), findsWidgets);
    expect(find.textContaining('RG-T-ASHA42'), findsWidgets);
    expect(find.text('Set rent / pricing'), findsOneWidget);
    expect(find.text('Suspend'), findsOneWidget);
    expect(find.text('Connect tenant by code'), findsWidgets);
    // Tenant Stitch elements must not leak into the owner console.
    expect(find.textContaining('Next Rent Due'), findsNothing);
    expect(find.text('Pay Rent'), findsNothing);
  });
}
