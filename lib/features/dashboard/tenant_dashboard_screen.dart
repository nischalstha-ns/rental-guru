import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/i18n/app_language.dart';
import '../../../../core/widgets/stitch.dart';
import '../auth/domain/providers/auth_provider.dart';
import '../ecosystem/ecosystem_repository.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../maintenance/domain/providers/maintenance_provider.dart';
import '../payments/domain/providers/payment_provider.dart';
import 'tenant_smart_dashboard.dart';

class TenantDashboardScreen extends ConsumerWidget {
  const TenantDashboardScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider);
    final name = state.value?.user?.email?.split('@').first ?? 'there';
    final lang = ref.watch(appLanguageProvider);
    final leases = ref.watch(myLeasesProvider).valueOrNull ?? const [];
    final payments = ref.watch(paymentListProvider).valueOrNull ?? const [];
    final repairs =
        ref.watch(maintenanceRequestsProvider).valueOrNull ?? const [];
    final eco = ref.watch(ecosystemDataProvider).valueOrNull;
    final lease = leases.where((l) => l.status == 'active').firstOrNull ??
        leases.firstOrNull;
    final unpaid = payments.where((x) => x.paymentStatus != 'paid').toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    final due = unpaid.firstOrNull?.dueDate ??
        (lease?.startDate == null
            ? null
            : DateTime(DateTime.now().year, DateTime.now().month,
                lease!.startDate!.day));
    final dueDate =
        due != null && unpaid.isEmpty && due.isBefore(DateTime.now())
            ? DateTime(due.year, due.month + 1, due.day)
            : due;
    final now = DateTime.now();
    final smart = TenantSmartData(
      daysLeft: dueDate == null
          ? 0
          : DateTime(dueDate.year, dueDate.month, dueDate.day)
              .difference(DateTime(now.year, now.month, now.day))
              .inDays,
      rentAmount: unpaid.firstOrNull?.amount ?? lease?.monthlyRent ?? 0,
      dueDate: dueDate,
      leaseId: lease?.id,
      bills: [
        for (final b in (eco?.utilityBills ?? const [])
            .where((b) => b.status != 'paid')
            .take(5))
          TenantBill(
            b.utilityType[0].toUpperCase() + b.utilityType.substring(1),
            b.units > 0
                ? 'Meter Reading: ${b.units.toStringAsFixed(0)} units'
                : (b.periodLabel ?? 'Monthly bill'),
            b.balance,
            switch (b.utilityType) {
              'electricity' => Icons.electric_bolt,
              'water' => Icons.water_drop,
              'internet' => Icons.wifi,
              _ => Icons.receipt_long,
            },
            switch (b.utilityType) {
              'electricity' => const Color(0xFFD97706),
              'water' => const Color(0xFF2563EB),
              'internet' => const Color(0xFF4F46E5),
              _ => const Color(0xFF006C49),
            },
          ),
      ],
      repairs: [
        for (final r in repairs.take(4))
          TenantRepair(
              r.title,
              'Requested on ${r.createdAt.day}/${r.createdAt.month}/${r.createdAt.year}',
              r.status == 'completed'
                  ? 'Completed'
                  : r.status == 'in_progress'
                      ? 'In progress'
                      : 'Pending'),
      ],
      unitLabel: lease == null ? 'No active lease yet' : 'Verified Unit',
      leaseTerm: lease?.startDate != null && lease?.endDate != null
          ? '${((lease!.endDate!.difference(lease.startDate!).inDays) / 30).round()} Months'
          : '—',
      leaseEnds: lease?.endDate == null
          ? '—'
          : '${lease!.endDate!.day}/${lease.endDate!.month}/${lease.endDate!.year}',
    );
    return Scaffold(
      appBar: AppBar(title: Text(lang.t('Home')), actions: [
        IconButton(
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => context.push(RouteName.notifications)),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Namaste, $name',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text(
            lang == AppLanguage.ne
                ? 'तपाईंको घर, भाडा र मर्मत।'
                : 'Your home, rent and repairs.',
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
        TenantSmartDashboard(data: smart),
        const SizedBox(height: 24),
        LayoutBuilder(builder: (c, con) {
          final cols = con.maxWidth >= 900
              ? 4
              : con.maxWidth >= 560
                  ? 2
                  : 1;
          final cards = [
            KpiCard(
                label: 'Find a home',
                value: lang.t('Homes'),
                icon: Icons.home_work_outlined,
                onTap: () => context.push(RouteName.propertyListing)),
            KpiCard(
                label: 'My requests',
                value: lang.t('Requests'),
                icon: Icons.assignment_outlined,
                onTap: () => context.push(RouteName.myApplications)),
            KpiCard(
                label: 'Pay / see rent',
                value: lang.t('Rent'),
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
                label: 'Something broken?',
                value: lang.t('Repairs'),
                icon: Icons.build_outlined,
                onTap: () => context.push(RouteName.maintenanceList)),
          ];
          return GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                mainAxisExtent: 150,
              ),
              children: cards);
        }),
      ]),
    );
  }
}
