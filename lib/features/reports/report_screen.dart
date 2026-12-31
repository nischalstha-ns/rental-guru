import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../app/router/route_names.dart';
import '../../core/utils/text_file.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/stitch.dart';
import '../leases/data/models/lease_model.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../maintenance/data/models/maintenance_request_model.dart';
import '../maintenance/domain/providers/maintenance_provider.dart';
import '../payments/data/models/payment_model.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/data/models/property_model.dart';
import '../properties/domain/providers/property_provider.dart';
import 'report_logic.dart';

export 'report_logic.dart' show paymentsCsv;

/// Money report: collected / pending / overdue, monthly breakdown,
/// occupancy, overdue follow-up list, and CSV + JSON backup export
/// (download on web, copy to clipboard elsewhere).
class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key});
  static String _money(num v) =>
      'Rs ${NumberFormat.decimalPattern('en_IN').format(v.round())}';

  Future<void> _export(BuildContext context,
      {required String filename,
      required String content,
      required String mimeType,
      required String label}) async {
    final downloaded =
        await downloadTextFile(filename, content, mimeType: mimeType);
    if (downloaded) {
      AppToast.success('$label downloaded as $filename.',
          title: 'Export ready');
    } else {
      await Clipboard.setData(ClipboardData(text: content));
      AppToast.success('$label copied. Paste it where you need it.',
          title: 'Export ready');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(paymentListProvider);
    final properties = ref.watch(myPropertiesProvider);
    final leases = ref.watch(myLeasesProvider);
    final maintenance = ref.watch(maintenanceRequestsProvider);
    final list = payments.valueOrNull ?? const <PaymentModel>[];
    final propertyList = properties.valueOrNull ?? const <PropertyModel>[];
    final leaseList = leases.valueOrNull ?? const <LeaseModel>[];
    final maintenanceList =
        maintenance.valueOrNull ?? const <MaintenanceRequestModel>[];
    final now = DateTime.now();
    num sumWhere(bool Function(PaymentModel) test) =>
        list.where(test).fold<num>(0, (s, p) => s + p.amount);
    final collected = sumWhere((p) => p.paymentStatus.toLowerCase() == 'paid');
    final pending = sumWhere((p) => p.paymentStatus.toLowerCase() != 'paid');
    final overdue = sumWhere((p) =>
        p.paymentStatus.toLowerCase() != 'paid' && p.dueDate.isBefore(now));
    final openRepairs = maintenanceList
        .where((m) => !['completed', 'closed', 'cancelled']
            .contains(m.status.toLowerCase()))
        .length;
    final months = monthlySummaries(list, now: now);
    final maxCollected =
        months.fold<num>(0, (m, s) => s.collected > m ? s.collected : m);
    final occupancy = occupancyOf(propertyList, leaseList);
    final overdueItems = overduePayments(list, now: now);
    final hasAnyData = list.isNotEmpty ||
        propertyList.isNotEmpty ||
        leaseList.isNotEmpty ||
        maintenanceList.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Report / रिपोर्ट')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(paymentListProvider);
          ref.invalidate(myPropertiesProvider);
          ref.invalidate(myLeasesProvider);
          ref.invalidate(maintenanceRequestsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text('Money at a glance',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Collected, pending and overdue rent, month by '
                'month. Export a CSV for Excel or a full JSON backup '
                'for your records.'),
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
                      label: 'Collected rent',
                      value: _money(collected),
                      icon: Icons.payments_outlined,
                      trend: 'Paid'),
                  KpiCard(
                      label: 'Pending rent',
                      value: _money(pending),
                      icon: Icons.pending_actions_outlined,
                      positive: pending == 0),
                  KpiCard(
                      label: 'Overdue rent',
                      value: _money(overdue),
                      icon: Icons.warning_amber_outlined,
                      positive: overdue == 0,
                      trend: overdue == 0 ? 'All clear' : 'Follow up',
                      onTap: () => context.go(RouteName.reminders)),
                  KpiCard(
                      label: 'Homes · leases · repairs',
                      value:
                          '${propertyList.length} · ${leaseList.length} · $openRepairs',
                      icon: Icons.home_work_outlined),
                ],
              );
            }),
            const SizedBox(height: 22),
            SectionCard(
              title: 'Monthly collected rent (last 6 months)',
              child: list.isEmpty
                  ? const Text('No payments yet, so there is no monthly '
                      'history to show.')
                  : Column(children: [
                      for (final m in months)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(children: [
                            SizedBox(
                              width: 86,
                              child:
                                  Text(DateFormat('MMM yyyy').format(m.month)),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  minHeight: 14,
                                  value: maxCollected == 0
                                      ? 0
                                      : (m.collected / maxCollected)
                                          .clamp(0, 1)
                                          .toDouble(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 150,
                              child: Text(
                                '${_money(m.collected)}'
                                '${m.due > 0 ? ' of ${_money(m.due)} due' : ''}',
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ]),
                        ),
                      const SizedBox(height: 6),
                      const Text(
                          'Collected is counted in the month it was paid; '
                          '"due" is rent due that month.'),
                    ]),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Occupancy',
              child: occupancy.rate == null
                  ? Text('No homes of your own to measure yet. '
                      'Active leases: ${occupancy.activeLeases}. '
                      'Occupancy appears once you add homes as a landlord.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${occupancy.occupiedHomes} of '
                          '${occupancy.totalHomes} homes occupied '
                          '(${(occupancy.rate! * 100).round()}%)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            minHeight: 14,
                            value: occupancy.rate!.clamp(0, 1),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text('${occupancy.availableHomes} marked available · '
                            '${occupancy.activeLeases} active lease'
                            '${occupancy.activeLeases == 1 ? '' : 's'}'),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Overdue follow-up',
              action: TextButton(
                onPressed: () => context.go(RouteName.reminders),
                child: const Text('Open reminders'),
              ),
              child: overdueItems.isEmpty
                  ? const Text('Nothing overdue. All clear.')
                  : Column(children: [
                      for (final item in overdueItems)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.warning_amber_outlined),
                          title: Text(_money(item.payment.amount)),
                          subtitle: Text(
                              'Due ${item.payment.dueDate.toLocal().toString().split(' ').first}'),
                          trailing: StatusPill('${item.daysOverdue}d overdue'),
                          onTap: () => context.go(RouteName.reminders),
                        ),
                    ]),
            ),
            const SizedBox(height: 22),
            Wrap(spacing: 12, runSpacing: 12, children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(260, 56)),
                onPressed: list.isEmpty
                    ? null
                    : () => _export(context,
                        filename: 'rent-guru-payments.csv',
                        content: paymentsCsv(list),
                        mimeType: 'text/csv',
                        label: 'Payments CSV (${list.length} rows)'),
                icon: const Icon(Icons.download_outlined),
                label: Text(list.isEmpty
                    ? 'No payments to export yet'
                    : 'Export payments CSV (${list.length} rows)'),
              ),
              OutlinedButton.icon(
                style:
                    OutlinedButton.styleFrom(minimumSize: const Size(260, 56)),
                onPressed: !hasAnyData
                    ? null
                    : () => _export(context,
                        filename: 'rent-guru-backup.json',
                        content: backupJson(
                          payments: list,
                          leases: leaseList,
                          properties: propertyList,
                          maintenance: maintenanceList,
                        ),
                        mimeType: 'application/json',
                        label: 'JSON backup'),
                icon: const Icon(Icons.backup_outlined),
                label: const Text('Export JSON backup'),
              ),
            ]),
            const SizedBox(height: 12),
            const Text('The JSON backup is a copy of your payments, '
                'leases, homes and repair requests for your own records. '
                'There is no import/restore — keep it somewhere safe. '
                'Receipt: open Rent / Payments and tap any payment to '
                'print, save as PDF, download or copy its receipt.'),
          ],
        ),
      ),
    );
  }
}
