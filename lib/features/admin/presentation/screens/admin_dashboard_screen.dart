import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/stitch.dart';

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Overview')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Admin Overview',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('Platform users, approvals and activity at a glance.',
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
                    label: 'Platform accounts',
                    value: 'Users',
                    icon: Icons.people_outline,
                    onTap: () => context.push(RouteName.userManagement)),
                KpiCard(
                    label: 'Identity queue',
                    value: 'Verifications',
                    icon: Icons.verified_user_outlined,
                    onTap: () => context.push(RouteName.verificationQueue)),
                KpiCard(
                    label: 'Listings queue',
                    value: 'Property Approvals',
                    icon: Icons.home_work_outlined,
                    onTap: () => context.push(RouteName.propertyApprovalQueue)),
                KpiCard(
                    label: 'Activity',
                    value: 'Audit Logs',
                    icon: Icons.fact_check_outlined,
                    onTap: () => context.push(RouteName.auditLogViewer)),
                KpiCard(
                    label: 'Restricted',
                    value: 'Suspended Accounts',
                    icon: Icons.block_outlined,
                    onTap: () => context.push(RouteName.suspendedAccounts)),
              ]);
        }),
      ]),
    );
  }
}
