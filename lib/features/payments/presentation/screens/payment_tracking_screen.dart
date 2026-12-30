import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/payment_model.dart';
import '../../../payments/domain/providers/payment_provider.dart';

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
                child: ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: d.length,
                    itemBuilder: (_, i) => PaymentCard(payment: d[i])),
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(paymentListProvider)),
      ),
    );
  }
}

String paymentReceiptText(PaymentModel p) => [
      'RENT GURU — Rent Receipt / भाडा रसिद',
      'Amount: Rs ${p.amount.toStringAsFixed(0)}',
      'Type: ${p.paymentType}',
      'Status: ${p.paymentStatus}',
      'Due date: ${p.dueDate.toString().split(' ').first}',
      if (p.paidAt != null) 'Paid on: ${p.paidAt!.toString().split(' ').first}',
      if (p.transactionReference != null && p.transactionReference!.isNotEmpty)
        'Reference: ${p.transactionReference}',
      'Receipt ID: ${p.id}',
    ].join('\n');

class PaymentCard extends StatelessWidget {
  final PaymentModel payment;
  const PaymentCard({super.key, required this.payment});

  void _showReceipt(BuildContext context) {
    final text = paymentReceiptText(payment);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.receipt_long_outlined, size: 36),
        title: const Text('Rent Receipt / भाडा रसिद'),
        content: SelectableText(text),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              AppToast.success('Receipt copied. Paste to share.',
                  title: 'Copied');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy receipt'),
          ),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPaid = payment.paymentStatus == AppConstants.paymentStatusPaid;
    final isPending =
        payment.paymentStatus == AppConstants.paymentStatusPending;
    final color = isPaid
        ? AppColors.green
        : (isPending ? AppColors.amber : AppColors.red);
    return Card(
        margin: const EdgeInsets.all(8),
        child: ListTile(
            onTap: () => _showReceipt(context),
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text('Rs. ${payment.amount.toStringAsFixed(0)}'),
            subtitle: Text(
                '${payment.dueDate.toString().split(' ').first} | ${payment.paymentType.capitalize()}'),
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
