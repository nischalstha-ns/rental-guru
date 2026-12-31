import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/stitch.dart';

class ManagerDashboardScreen extends StatelessWidget {
  const ManagerDashboardScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manager Dashboard')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Manager Dashboard',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('Assigned properties and operations at a glance.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (c, con) {
          final cols = con.maxWidth >= 900
              ? 3
              : con.maxWidth >= 560
                  ? 2
                  : 1;
          return GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                mainAxisExtent: 150,
              ),
              children: [
                KpiCard(
                    label: 'Browse',
                    value: 'All Properties',
                    icon: Icons.home_work_outlined,
                    onTap: () => context.push(RouteName.propertyListing)),
                KpiCard(
                    label: 'Review tenants',
                    value: 'Applications',
                    icon: Icons.assignment_outlined,
                    onTap: () =>
                        context.push(RouteName.managerApplicationManagement)),
                KpiCard(
                    label: 'Identity',
                    value: 'Verifications',
                    icon: Icons.verified_user_outlined,
                    onTap: () => context.push(RouteName.verificationStatus)),
                KpiCard(
                    label: 'Repairs',
                    value: 'Maintenance',
                    icon: Icons.build_outlined,
                    onTap: () =>
                        context.push(RouteName.managerMaintenanceManagement)),
                KpiCard(
                    label: 'Collections',
                    value: 'Payments',
                    icon: Icons.payments_outlined,
                    onTap: () =>
                        context.push(RouteName.managerPaymentTracking)),
                KpiCard(
                    label: 'Assigned homes',
                    value: 'My Properties',
                    icon: Icons.home_outlined,
                    onTap: () => context.push(RouteName.assignedProperties)),
                KpiCard(
                    label: 'Tenants',
                    value: 'Manage Tenants',
                    icon: Icons.people_outline,
                    onTap: () =>
                        context.push(RouteName.managerTenantManagement)),
                KpiCard(
                    label: 'Contracts',
                    value: 'Leases',
                    icon: Icons.description_outlined,
                    onTap: () =>
                        context.push(RouteName.managerLeaseManagement)),
              ]);
        }),
      ]),
    );
  }
}
