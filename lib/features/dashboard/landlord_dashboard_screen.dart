import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/i18n/app_language.dart';
import '../../../../core/widgets/stitch.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../maintenance/domain/providers/maintenance_provider.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/domain/providers/property_provider.dart';

/// Landlord home: real KPI cards (properties, occupancy, collections,
/// pending, maintenance) on top, quick actions below. Works in both
/// light and dark via the theme colour scheme.
class LandlordDashboardScreen extends ConsumerWidget {
  const LandlordDashboardScreen({super.key});

  static String _money(num v) =>
      'Rs ${NumberFormat.decimalPattern('en_IN').format(v.round())}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(myPropertiesProvider);
    final payments = ref.watch(paymentListProvider);
    final maintenance = ref.watch(maintenanceRequestsProvider);
    final leases = ref.watch(myLeasesProvider);
    final theme = Theme.of(context);
    final lang = ref.watch(appLanguageProvider);

    String count<T>(AsyncValue<List<T>> v) => v.when(
        data: (l) => '${l.length}', loading: () => '…', error: (_, __) => '—');

    final occupied = properties.valueOrNull
            ?.where((p) =>
                p.availabilityStatus.toLowerCase().contains('occup') ||
                p.availabilityStatus.toLowerCase().contains('rented'))
            .length ??
        0;
    final totalProps = properties.valueOrNull?.length ?? 0;
    final occupancy = totalProps == 0
        ? 'No listings yet'
        : '$occupied of $totalProps occupied';
    final collected = payments.valueOrNull
            ?.where((p) => p.paymentStatus.toLowerCase() == 'paid')
            .fold<num>(0, (sum, p) => sum + p.amount) ??
        0;
    final pendingPayments = payments.valueOrNull
            ?.where((p) => p.paymentStatus.toLowerCase() != 'paid')
            .toList() ??
        const [];
    final pendingAmount =
        pendingPayments.fold<num>(0, (sum, p) => sum + p.amount);
    final openMaintenance = maintenance.valueOrNull
            ?.where((m) => !['completed', 'closed', 'cancelled']
                .contains(m.status.toLowerCase()))
            .length ??
        0;
    final activeLeases = leases.valueOrNull
            ?.where((l) => l.status.toLowerCase() == 'active')
            .length ??
        0;

    return Scaffold(
      appBar: AppBar(title: const Text('Landlord Dashboard')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myPropertiesProvider);
          ref.invalidate(paymentListProvider);
          ref.invalidate(maintenanceRequestsProvider);
          ref.invalidate(myLeasesProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(lang.t('Home'), style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text(
                lang == AppLanguage.ne
                    ? 'घर, भाडावाल र भाडा — सबै एकै ठाउँमा।'
                    : 'Your homes, tenants and rent — all in one place.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            // Big, plain buttons: the four things a landlord does most.
            LayoutBuilder(builder: (c, con) {
              final cols = con.maxWidth >= 720 ? 4 : 2;
              final actions = <(IconData, String, String)>[
                (
                  Icons.person_add_alt_outlined,
                  lang.t('Add Tenant'),
                  RouteName.tenantList
                ),
                (
                  Icons.add_home_outlined,
                  lang.t('Add Property'),
                  RouteName.addProperty
                ),
                (
                  Icons.payments_outlined,
                  lang.t('Rent'),
                  RouteName.paymentTracking
                ),
                (
                  Icons.bar_chart_outlined,
                  lang.t('Reports'),
                  RouteName.reports
                ),
              ];
              return GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: 84,
                ),
                children: [
                  for (final (icon, label, route) in actions)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          textStyle: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                      onPressed: () => context.push(route),
                      icon: Icon(icon, size: 26),
                      label: Text(label, textAlign: TextAlign.center),
                    ),
                ],
              );
            }),
            const SizedBox(height: 18),
            LayoutBuilder(builder: (c, con) {
              final cols = con.maxWidth >= 900
                  ? 4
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
                  mainAxisExtent: 152,
                ),
                children: [
                  KpiCard(
                      label: 'My properties — $occupancy',
                      value: count(properties),
                      icon: Icons.home_work_outlined,
                      trend: totalProps == 0
                          ? null
                          : '${(occupied * 100 / totalProps).round()}% occupied',
                      onTap: () => context.push(RouteName.myProperties)),
                  KpiCard(
                      label: 'Active leases',
                      value: leases.hasValue ? '$activeLeases' : count(leases),
                      icon: Icons.description_outlined,
                      onTap: () => context.push(RouteName.leaseManagement)),
                  KpiCard(
                      label: 'Collected (paid rent)',
                      value: payments.hasValue ? _money(collected) : '…',
                      icon: Icons.payments_outlined,
                      trend: pendingPayments.isEmpty
                          ? 'All clear'
                          : '${pendingPayments.length} pending',
                      positive: pendingPayments.isEmpty,
                      onTap: () => context.push(RouteName.paymentTracking)),
                  KpiCard(
                      label: 'Pending amount',
                      value: payments.hasValue ? _money(pendingAmount) : '…',
                      icon: Icons.pending_actions_outlined,
                      trend: openMaintenance == 0
                          ? null
                          : '$openMaintenance repairs open',
                      positive: pendingAmount == 0,
                      onTap: () => context.push(RouteName.paymentTracking)),
                ],
              );
            }),
            const SizedBox(height: 22),
            Text(lang.t('More'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              FilledButton.icon(
                  onPressed: () => context.push(RouteName.addProperty),
                  icon: const Icon(Icons.add_home_outlined),
                  label: const Text('Add Property')),
              OutlinedButton.icon(
                  onPressed: () => context.push(RouteName.tenantList),
                  icon: const Icon(Icons.person_add_alt_outlined),
                  label: const Text('Add / Invite Tenant')),
              OutlinedButton.icon(
                  onPressed: () => context.push(RouteName.landlordApplications),
                  icon: const Icon(Icons.assignment_outlined),
                  label: const Text('Applications')),
              OutlinedButton.icon(
                  onPressed: () => context.push(RouteName.messages),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Messages')),
              OutlinedButton.icon(
                  onPressed: () =>
                      context.push(RouteName.maintenanceManagement),
                  icon: const Icon(Icons.build_outlined),
                  label: Text('Maintenance ($openMaintenance open)')),
              OutlinedButton.icon(
                  onPressed: () => context.push(RouteName.leaseManagement),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Leases')),
            ]),
            if (totalProps == 0 && properties.hasValue) ...[
              const SizedBox(height: 22),
              Card(
                child: ListTile(
                  leading: Icon(Icons.home_work_outlined,
                      color: theme.colorScheme.primary),
                  title: const Text('List your first property'),
                  subtitle: const Text(
                      'Add a home, then invite your tenant with a code.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(RouteName.addProperty),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
