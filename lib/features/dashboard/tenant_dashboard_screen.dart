import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/stitch.dart';
import '../auth/domain/providers/auth_provider.dart';

class TenantDashboardScreen extends ConsumerWidget {
  const TenantDashboardScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider);
    final name = state.value?.user?.email?.split('@').first ?? 'there';
    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard'), actions: [
        IconButton(
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => context.push(RouteName.notifications)),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Namaste, $name',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text('Your home, rent and requests at a glance.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 18),
        if (state.hasValue && state.value?.verificationStatus != 'approved')
          Card(
              child: ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Complete identity verification'),
            subtitle: const Text('Access all features after approval'),
            trailing: const StatusPill('Pending'),
            onTap: () => context.push(RouteName.verificationStatus),
          )),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (c, con) {
          final cols = con.maxWidth >= 900
              ? 4
              : con.maxWidth >= 560
                  ? 2
                  : 1;
          final cards = [
            KpiCard(
                label: 'Browse homes',
                value: 'Properties',
                icon: Icons.home_work_outlined,
                onTap: () => context.push(RouteName.propertyListing)),
            KpiCard(
                label: 'Track requests',
                value: 'Applications',
                icon: Icons.assignment_outlined,
                onTap: () => context.push(RouteName.myApplications)),
            KpiCard(
                label: 'Rent history',
                value: 'Payments',
                icon: Icons.payments_outlined,
                onTap: () => context.push(RouteName.paymentHistory)),
            KpiCard(
                label: 'Landlord invite code',
                value: 'Accept Invite',
                icon: Icons.mark_email_read_outlined,
                onTap: () => context.push(RouteName.acceptInvite)),
            KpiCard(
                label: 'Landlord messages',
                value: 'Messages',
                icon: Icons.chat_bubble_outline,
                onTap: () => context.push(RouteName.messages)),
            KpiCard(
                label: 'Repairs',
                value: 'Maintenance',
                icon: Icons.build_outlined,
                onTap: () => context.push(RouteName.maintenanceList)),
          ];
          return GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              mainAxisExtent: 150,
              children: cards);
        }),
      ]),
    );
  }
}
