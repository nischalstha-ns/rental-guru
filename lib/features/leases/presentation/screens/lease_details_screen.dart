import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/error_view.dart';
import '../../../leases/domain/providers/lease_provider.dart';

class LeaseDetailsScreen extends ConsumerWidget {
  final String id;
  const LeaseDetailsScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lease = ref.watch(leaseDetailProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('Lease Details')),
      body: lease.when(
        data: (d) => ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rs. ${d.monthlyRent.toStringAsFixed(0)}/month',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text('Status: ${d.status}'),
                    Text(
                        'Start: ${d.startDate?.toString().split(' ').first ?? 'Not set'}'),
                    Text(
                        'End: ${d.endDate?.toString().split(' ').first ?? 'Not set'}'),
                    Text(
                        'Security deposit: Rs. ${d.securityDeposit.toStringAsFixed(0)}'),
                  ]),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.push('/payments/pay/${d.id}'),
            icon: const Icon(Icons.payment),
            label: const Text('Pay Rent'),
          ),
        ]),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(leaseDetailProvider(id))),
      ),
    );
  }
}
