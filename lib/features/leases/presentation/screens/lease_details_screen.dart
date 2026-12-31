import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/services/supabase_service.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../better/better_logic.dart';
import '../../../better/better_widgets.dart';
import '../../../leases/domain/providers/lease_provider.dart';
import '../../../properties/domain/providers/property_provider.dart';

final _leasePartyNamesProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, idsCsv) async {
  final ids = idsCsv.split(',').where((s) => s.isNotEmpty).toList();
  if (ids.isEmpty) return const {};
  try {
    final data = await SupabaseService.client
        .from('profiles')
        .select('id, full_name')
        .inFilter('id', ids);
    return {
      for (final row in data as List)
        (row as Map)['id'].toString():
            (row['full_name']?.toString().trim().isNotEmpty ?? false)
                ? row['full_name'].toString().trim()
                : 'Rent Guru user',
    };
  } catch (_) {
    return const {};
  }
});

class LeaseDetailsScreen extends ConsumerWidget {
  final String id;
  const LeaseDetailsScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lease = ref.watch(leaseDetailProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('Lease Details')),
      body: lease.when(
        data: (d) {
          final property =
              ref.watch(propertyDetailProvider(d.propertyId)).valueOrNull;
          final names = ref
                  .watch(
                      _leasePartyNamesProvider('${d.landlordId},${d.tenantId}'))
                  .valueOrNull ??
              const {};
          final landlordName = names[d.landlordId] ?? 'Landlord';
          final tenantName = names[d.tenantId] ?? 'Tenant';
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(property?.title ?? 'Leased home',
                          style: Theme.of(context).textTheme.titleLarge),
                      if (property != null)
                        Text(
                            '${property.addressLine ?? ''} ${property.city ?? ''}'
                                .trim()),
                      const SizedBox(height: 8),
                      Text('Rs. ${d.monthlyRent.toStringAsFixed(0)}/month',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text('Status: ${d.status}'),
                      Text('Landlord: $landlordName'),
                      Text('Tenant: $tenantName'),
                      Text(
                          'Start: ${d.startDate == null ? 'Not set' : adBsLabel(d.startDate!)}'),
                      Text(
                          'End: ${d.endDate == null ? 'Not set' : adBsLabel(d.endDate!)}'),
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
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => showAgreementDialog(
                context,
                landlordName: landlordName,
                tenantName: tenantName,
                propertyTitle: property?.title ?? 'Leased home',
                propertyAddress:
                    '${property?.addressLine ?? ''} ${property?.city ?? ''}'
                        .trim(),
                monthlyRent: d.monthlyRent,
                securityDeposit: d.securityDeposit,
                startDate: d.startDate,
                endDate: d.endDate,
              ),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Generate agreement (PDF)'),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Agreement opens with signature pads for both sides. '
                'Download it, or Print → Save as PDF. It is a plain '
                'written record, not a certified digital signature.',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ]);
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(leaseDetailProvider(id))),
      ),
    );
  }
}
