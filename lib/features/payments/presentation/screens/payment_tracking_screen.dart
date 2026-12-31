import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/payment_model.dart';
import '../../../leases/domain/providers/lease_provider.dart';
import '../../../payments/domain/providers/payment_provider.dart';
import '../../../properties/domain/providers/property_provider.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../receipt.dart';
import '../../../better/better_logic.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';

export '../../receipt.dart' show paymentReceiptText;

class PaymentTrackingScreen extends ConsumerWidget {
  const PaymentTrackingScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(paymentListProvider, (previous, next) {
      if (next is AsyncError && previous is! AsyncError) {
        context.toastError(ErrorMapper.friendly(next.error),
            title: 'Could not load payments');
      }
    });
    final payments = ref.watch(paymentListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Payments')),
      body: payments.when(
        data: (d) => d.isEmpty
            ? RefreshIndicator(
                onRefresh: () async => ref.refresh(paymentListProvider.future),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.payments_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No payments yet.', textAlign: TextAlign.center),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: () async => ref.refresh(paymentListProvider.future),
                child: ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    MonthlyTotalsChart(
                        title: 'Monthly income (paid rent)',
                        totals: monthlyPaidTotals(d)),
                    if (overduePayments(d).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                        child: Text(
                            'Overdue (${overduePayments(d).length}) — '
                            '${betterMoney(overduePayments(d).fold<num>(0, (s, p) => s + p.amount))}',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      for (final p in overduePayments(d))
                        PaymentCard(payment: p),
                      const Divider(height: 28),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('All payments',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                    for (final p in d) PaymentCard(payment: p),
                  ],
                ),
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(paymentListProvider)),
      ),
    );
  }
}

class PaymentCard extends ConsumerWidget {
  final PaymentModel payment;
  const PaymentCard({super.key, required this.payment});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPaid = payment.paymentStatus == AppConstants.paymentStatusPaid;
    final isPending =
        payment.paymentStatus == AppConstants.paymentStatusPending;
    final color = isPaid
        ? AppColors.green
        : (isPending ? AppColors.amber : AppColors.red);
    return Card(
        margin: const EdgeInsets.all(8),
        child: ListTile(
            onTap: () {
              // Best-effort home name from data already loaded; the
              // receipt is complete without it.
              final leases = ref.read(myLeasesProvider).valueOrNull ?? const [];
              final props =
                  ref.read(myPropertiesProvider).valueOrNull ?? const [];
              String? propertyTitle;
              for (final lease in leases) {
                if (lease.id != payment.leaseId) continue;
                for (final prop in props) {
                  if (prop.id == lease.propertyId) propertyTitle = prop.title;
                }
              }
              showReceiptDialog(context, payment, propertyTitle: propertyTitle);
            },
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text('Rs. ${payment.amount.toStringAsFixed(0)}'),
            subtitle:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  '${adBsLabel(payment.dueDate)} | ${payment.paymentType.capitalize()}'
                  '${payment.paymentMethod != null ? ' · ${PayMethod.fromCode(payment.paymentMethod).label}' : ''}'
                  ' · tap for receipt'),
              if (payment.paymentProofPath != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('View payment proof'),
                    onPressed: () => openOrCopyLink(
                        context,
                        ref
                            .read(betterRepositoryProvider)
                            .publicImageUrl(payment.paymentProofPath!),
                        label: 'Payment proof'),
                  ),
                ),
              // Landlord/admin only: confirm a pending payment as
              // paid (tenant cannot self-confirm; DB enforces too).
              if (!isPaid &&
                  ['landlord', 'admin']
                      .contains(ref.watch(authStateProvider).valueOrNull?.role))
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Confirm paid'),
                    onPressed: () async {
                      final result = await ref
                          .read(paymentRepositoryProvider)
                          .confirmPaid(payment.id);
                      if (!context.mounted) return;
                      result.fold(
                        (l) => context.toastError(ErrorMapper.friendly(l),
                            title: 'Could not confirm payment'),
                        (_) {
                          ref.invalidate(paymentListProvider);
                          context.toastSuccess('Payment confirmed as paid.',
                              title: 'Payment paid');
                        },
                      );
                    },
                  ),
                ),
            ]),
            trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12)),
                child: Text(payment.paymentStatus.capitalize(),
                    style: TextStyle(color: color, fontSize: 12)))));
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
