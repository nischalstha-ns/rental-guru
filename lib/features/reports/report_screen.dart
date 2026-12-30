import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/widgets/app_toast.dart';
import '../../core/widgets/stitch.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../maintenance/domain/providers/maintenance_provider.dart';
import '../payments/data/models/payment_model.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/domain/providers/property_provider.dart';

String paymentsCsv(List<PaymentModel> payments) {
  // Quote every text cell and neutralise spreadsheet formula injection:
  // a reference starting with = + - @ (or tab/CR) would otherwise run as
  // a formula when pasted into Excel/Sheets.
  String esc(Object? v) {
    var s = (v ?? '').toString();
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final rows = <String>[
    'date_due,amount_rs,type,status,paid_at,reference',
    for (final p in payments)
      [
        p.dueDate.toIso8601String().split('T').first,
        p.amount,
        esc(p.paymentType),
        esc(p.paymentStatus),
        p.paidAt?.toIso8601String().split('T').first ?? '',
        esc(p.transactionReference ?? ''),
      ].join(','),
  ];
  return rows.join('\n');
}

/// Simple money report: collected / pending / overdue, counts, and a
/// one-tap CSV export (copied, paste into Excel/Sheets).
class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key});
  static String _money(num v) =>
      'Rs ${NumberFormat.decimalPattern('en_IN').format(v.round())}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(paymentListProvider);
    final properties = ref.watch(myPropertiesProvider);
    final leases = ref.watch(myLeasesProvider);
    final maintenance = ref.watch(maintenanceRequestsProvider);
    final list = payments.valueOrNull ?? const <PaymentModel>[];
    final now = DateTime.now();
    num sumWhere(bool Function(PaymentModel) test) =>
        list.where(test).fold<num>(0, (s, p) => s + p.amount);
    final collected = sumWhere((p) => p.paymentStatus.toLowerCase() == 'paid');
    final pending = sumWhere((p) => p.paymentStatus.toLowerCase() != 'paid');
    final overdue = sumWhere((p) =>
        p.paymentStatus.toLowerCase() != 'paid' && p.dueDate.isBefore(now));
    final openRepairs = maintenance.valueOrNull
            ?.where((m) => !['completed', 'closed', 'cancelled']
                .contains(m.status.toLowerCase()))
            .length ??
        0;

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
            const Text('Collected, pending and overdue rent. '
                'Tap Export to copy a CSV for Excel.'),
            const SizedBox(height: 18),
            LayoutBuilder(builder: (c, con) {
              final cols = con.maxWidth >= 900
                  ? 4
                  : con.maxWidth >= 560
                      ? 2
                      : 1;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
                mainAxisExtent: 152,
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
                      trend: overdue == 0 ? 'All clear' : 'Follow up'),
                  KpiCard(
                      label: 'Homes · leases · repairs',
                      value:
                          '${properties.valueOrNull?.length ?? 0} · ${leases.valueOrNull?.length ?? 0} · $openRepairs',
                      icon: Icons.home_work_outlined),
                ],
              );
            }),
            const SizedBox(height: 22),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56)),
              onPressed: list.isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(
                          ClipboardData(text: paymentsCsv(list)));
                      AppToast.success(
                          'CSV copied. Paste it into Excel or Google Sheets.',
                          title: 'Export ready');
                    },
              icon: const Icon(Icons.download_outlined),
              label: Text(list.isEmpty
                  ? 'No payments to export yet'
                  : 'Export payments CSV (${list.length} rows)'),
            ),
            const SizedBox(height: 12),
            const Text('Receipt: open Rent / Payments and tap any payment '
                'to see and copy its receipt.'),
          ],
        ),
      ),
    );
  }
}
