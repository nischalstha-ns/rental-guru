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
          return GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              mainAxisExtent: 150,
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
                    onTap: () => context.push(RouteName.tenantList)),
                KpiCard(
                    label: 'Identity',
                    value: 'Verifications',
                    icon: Icons.verified_user_outlined,
                    onTap: () => context.push(RouteName.verificationStatus)),
                KpiCard(
                    label: 'Repairs',
                    value: 'Maintenance',
                    icon: Icons.build_outlined,
                    onTap: () => context.push(RouteName.maintenanceManagement)),
                KpiCard(
                    label: 'Collections',
                    value: 'Payments',
                    icon: Icons.payments_outlined,
                    onTap: () => context.push(RouteName.paymentTracking)),
              ]);
        }),
      ]),
    );
  }
}
