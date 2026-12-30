import 'package:flutter/material.dart';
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

class PaymentCard extends StatelessWidget {
  final PaymentModel payment;
  const PaymentCard({super.key, required this.payment});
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
            title: Text('Rs. ${payment.amount.toStringAsFixed(2)}'),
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
