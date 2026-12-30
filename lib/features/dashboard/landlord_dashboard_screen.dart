import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/stitch.dart';

class LandlordDashboardScreen extends StatelessWidget {
  const LandlordDashboardScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Landlord Dashboard')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Landlord Dashboard',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('Properties, tenants and collections at a glance.',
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
                    label: 'Your listings',
                    value: 'My Properties',
                    icon: Icons.home_work_outlined,
                    onTap: () => context.push(RouteName.myProperties)),
                KpiCard(
                    label: 'List a home',
                    value: 'Add Property',
                    icon: Icons.add_circle_outline,
                    onTap: () => context.push(RouteName.addProperty)),
                KpiCard(
                    label: 'Add / invite tenant',
                    value: 'Tenants',
                    icon: Icons.assignment_outlined,
                    onTap: () => context.push(RouteName.tenantList)),
                KpiCard(
                    label: 'Tenant messages',
                    value: 'Messages',
                    icon: Icons.chat_bubble_outline,
                    onTap: () => context.push(RouteName.messages)),
                KpiCard(
                    label: 'Agreements',
                    value: 'Leases',
                    icon: Icons.description_outlined,
                    onTap: () => context.push(RouteName.leaseManagement)),
                KpiCard(
                    label: 'Collections',
                    value: 'Payments',
                    icon: Icons.payments_outlined,
                    onTap: () => context.push(RouteName.paymentTracking)),
                KpiCard(
                    label: 'Repairs',
                    value: 'Maintenance',
                    icon: Icons.build_outlined,
                    onTap: () => context.push(RouteName.maintenanceManagement)),
              ]);
        }),
      ]),
    );
  }
}
