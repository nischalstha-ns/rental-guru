import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/lease_model.dart';
import '../../../leases/domain/providers/lease_provider.dart';

class LeaseManagementScreen extends ConsumerWidget {
  const LeaseManagementScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leases = ref.watch(myLeasesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My Leases')),
      body: leases.when(
        data: (d) => d.isEmpty
            ? RefreshIndicator(
                onRefresh: () async => ref.refresh(myLeasesProvider.future),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.description_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No leases yet.', textAlign: TextAlign.center),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: () async => ref.refresh(myLeasesProvider.future),
                child: ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: d.length,
                    itemBuilder: (_, i) => LeaseCard(lease: d[i])),
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(myLeasesProvider)),
      ),
    );
  }
}

class LeaseCard extends StatelessWidget {
  final LeaseModel lease;
  const LeaseCard({super.key, required this.lease});
  @override
  Widget build(BuildContext context) {
    final isActive = lease.status == AppConstants.leaseStatusActive;
    return Card(
        margin: const EdgeInsets.all(8),
        child: ListTile(
            title: Text('Rs. ${lease.monthlyRent.toStringAsFixed(0)}/month'),
            subtitle: Text(
                'Ends: ${lease.endDate?.toString().split(' ').first ?? 'Not set'}'),
            trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                    color: isActive
                        ? AppColors.green.withValues(alpha: 0.12)
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12)),
                child: Text(isActive ? 'Active' : lease.status.capitalize(),
                    style: TextStyle(
                        color: isActive
                            ? Theme.of(context).colorScheme.secondary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12))),
            onTap: () => context
                .push(RouteName.leaseDetails.replaceFirst(':id', lease.id))));
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
