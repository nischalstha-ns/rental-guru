import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../payments/domain/providers/payment_provider.dart';
import 'payment_tracking_screen.dart';

/// Tenant payment history: same real payments query as landlord tracking
/// (RLS limits rows to the signed-in user's own payments).
class PaymentHistoryScreen extends ConsumerWidget {
  const PaymentHistoryScreen({super.key});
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
      appBar: AppBar(title: const Text('Payment History')),
      body: payments.when(
        data: (d) => d.isEmpty
            ? RefreshIndicator(
                onRefresh: () async => ref.refresh(paymentListProvider.future),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.receipt_long_outlined, size: 48),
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
