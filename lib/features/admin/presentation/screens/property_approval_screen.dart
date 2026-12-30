import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/stitch.dart';
import '../../../properties/data/models/property_model.dart';
import '../../domain/admin_repository.dart';
import 'admin_common.dart';

Future<void> reviewPropertyAction(BuildContext context, WidgetRef ref,
    PropertyModel property, bool approve) async {
  String? reason;
  if (!approve) {
    reason = await askRejectionReason(context, 'this property');
    if (reason == null || !context.mounted) return;
  }
  final result = await ref.read(adminRepositoryProvider).reviewProperty(
      propertyId: property.id, approve: approve, rejectionReason: reason);
  if (!context.mounted) return;
  result.fold(
    (l) => context.toastError(ErrorMapper.friendly(l),
        title: 'Could not update property'),
    (_) {
      ref.invalidate(pendingPropertiesProvider);
      ref.invalidate(propertyReviewProvider(property.id));
      context.toastSuccess(
          approve
              ? 'Property approved. It can now be listed and applied to.'
              : 'Property rejected. The landlord can see the reason.',
          title: 'Property ${approve ? 'approved' : 'rejected'}');
    },
  );
}

/// Admin property approval queue: real pending properties with working
/// Approve/Reject (audit §3.1 — previously a stub, so no landlord
/// property could ever be listed from inside the app).
class PropertyApprovalScreen extends ConsumerWidget {
  const PropertyApprovalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingPropertiesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Property Approval Queue')),
      body: pending.when(
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.refresh(pendingPropertiesProvider.future),
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.home_work_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No properties waiting for approval.',
                        textAlign: TextAlign.center),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final p = items[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(p.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium)),
                                StatusPill(p.verificationStatus),
                              ]),
                              const SizedBox(height: 4),
                              Text(
                                  '${p.addressLine ?? 'No address'} · Rs ${p.monthlyRent.toStringAsFixed(0)}/month · deposit Rs ${p.securityDeposit.toStringAsFixed(0)}'),
                              Text('Landlord: ${p.landlordId}',
                                  style: Theme.of(context).textTheme.bodySmall),
                              const SizedBox(height: 12),
                              ApproveRejectButtons(
                                onApprove: () =>
                                    reviewPropertyAction(context, ref, p, true),
                                onReject: () => reviewPropertyAction(
                                    context, ref, p, false),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => context.push(RouteName
                                      .propertyReview
                                      .replaceFirst(':id', p.id)),
                                  child: const Text('Details'),
                                ),
                              ),
                            ]),
                      ),
                    );
                  },
                ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(pendingPropertiesProvider)),
      ),
    );
  }
}

/// Single-property admin review (`/admin/properties/:id`).
class PropertyReviewScreen extends ConsumerWidget {
  const PropertyReviewScreen({super.key, required this.propertyId});
  final String propertyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final property = ref.watch(propertyReviewProvider(propertyId));
    return Scaffold(
      appBar: AppBar(title: const Text('Property Review')),
      body: property.when(
        data: (p) {
          if (p == null) {
            return const Center(
                child: Text('Property not found, or no admin access.'));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(p.title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            StatusPill(p.verificationStatus),
            const SizedBox(height: 12),
            Text('Address: ${p.addressLine ?? '—'}'),
            Text('Rent: Rs ${p.monthlyRent.toStringAsFixed(0)}/month'),
            Text('Deposit: Rs ${p.securityDeposit.toStringAsFixed(0)}'),
            Text('Availability: ${p.availabilityStatus}'),
            Text('Landlord: ${p.landlordId}'),
            if (p.rejectionReason != null)
              Text('Rejection reason: ${p.rejectionReason}'),
            const SizedBox(height: 20),
            ApproveRejectButtons(
              onApprove: () => reviewPropertyAction(context, ref, p, true),
              onReject: () => reviewPropertyAction(context, ref, p, false),
            ),
          ]);
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(propertyReviewProvider(propertyId))),
      ),
    );
  }
}
