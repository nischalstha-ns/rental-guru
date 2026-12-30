import 'package:flutter/material.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../data/models/application_model.dart';
import '../../../applications/domain/providers/application_provider.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../admin/presentation/screens/admin_common.dart';
import '../../../leases/domain/providers/lease_provider.dart';
import '../../../properties/domain/providers/property_provider.dart';

class ApplicationDetailScreen extends ConsumerWidget {
  final String applicationId;
  const ApplicationDetailScreen({super.key, required this.applicationId});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(applicationDetailProvider(applicationId));
    final state = ref.watch(authStateProvider);
    return Scaffold(
        appBar: AppBar(title: const Text('Application Details')),
        body: app.when(
          data: (d) => state.when(
              data: (a) {
                // Landlord (property owner), assigned manager and admin
                // may review — RLS/guard allow all three (audit §3.5:
                // previously only managers saw Approve/Reject, and
                // managers could never be assigned, so review was
                // impossible in-app). The tenant sees the read-only view.
                if (a.role == AppConstants.rolePropertyManager ||
                    a.role == AppConstants.roleLandlord ||
                    a.role == AppConstants.roleAdmin) {
                  return _managerView(context, d, ref);
                }
                return _tenantView(context, d);
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView.fromError(e,
                  onRetry: () => ref.invalidate(authStateProvider))),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView.fromError(e,
              onRetry: () =>
                  ref.invalidate(applicationDetailProvider(applicationId))),
        ));
  }

  Widget _managerView(
      BuildContext ctx, RentalApplicationModel app, WidgetRef ref) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.person,
                          color: Theme.of(ctx).colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(app.tenantId,
                          style: Theme.of(ctx).textTheme.titleMedium)
                    ]),
                    const Divider(),
                    Row(children: [
                      Icon(Icons.calendar_today,
                          color: Theme.of(ctx).colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(
                              'Move-in: ${app.preferredMoveInDate?.toLocal().toString().split(' ').first ?? 'Not set'}'))
                    ]),
                    if (app.message != null && app.message!.isNotEmpty) ...[
                      const Divider(),
                      Text(app.message!)
                    ],
                  ]))),
      if (app.status == 'pending' || app.status == 'under_review')
        Row(children: [
          Expanded(
              child: OutlinedButton(
                  onPressed: () => _updateStatus(
                      ctx, ref, app, AppConstants.applicationStatusRejected),
                  child: const Text('Reject'))),
          const SizedBox(width: 16),
          Expanded(
              child: FilledButton(
                  onPressed: () => _updateStatus(
                      ctx, ref, app, AppConstants.applicationStatusApproved),
                  child: const Text('Approve + create lease')))
        ])
      else
        Text('Status: ${app.status}'
            '${app.rejectionReason != null ? '\nReason: ${app.rejectionReason}' : ''}'),
    ]);
  }

  Future<void> _updateStatus(BuildContext ctx, WidgetRef ref,
      RentalApplicationModel app, String status) async {
    String? reason;
    if (status == AppConstants.applicationStatusRejected) {
      reason = await askRejectionReason(ctx, 'this application');
      if (reason == null || !ctx.mounted) return;
    }
    final result = await ref.read(applicationRepositoryProvider).updateStatus(
        applicationId: app.id, status: status, rejectionReason: reason);
    if (!ctx.mounted) return;
    result.fold(
      (l) => ctx.toastError(ErrorMapper.friendly(l),
          title: 'Could not update application'),
      (_) {
        ref.invalidate(myApplicationsProvider);
        ref.invalidate(approvedApplicationsProvider);
        ref.invalidate(reviewApplicationsProvider);
        ref.invalidate(myLeasesProvider);
        ref.invalidate(myPropertiesProvider);
        ref.invalidate(propertyListProvider);
        ref.invalidate(applicationDetailProvider(app.id));
        if (status == AppConstants.applicationStatusRejected) {
          ctx.toastInfo('Application rejected.', title: 'Application updated');
        } else {
          ctx.toastSuccess(
              status == AppConstants.applicationStatusApproved
                  ? 'Application approved. Lease created and property marked rented.'
                  : 'Application $status successfully.',
              title: 'Application updated');
        }
        Navigator.pop(ctx);
      },
    );
  }

  Widget _tenantView(BuildContext ctx, RentalApplicationModel app) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Application ID: ${app.id}',
                        style: Theme.of(ctx).textTheme.bodySmall),
                    Text('Property ID: ${app.propertyId}',
                        style: Theme.of(ctx).textTheme.titleMedium),
                    Text('Status: ', style: Theme.of(ctx).textTheme.bodyMedium),
                    if (app.rejectionReason != null &&
                        app.rejectionReason!.isNotEmpty)
                      Text('Reason: ${app.rejectionReason}'),
                    Text(app.status,
                        style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                            color: app.status ==
                                    AppConstants.applicationStatusPending
                                ? AppColors.amber
                                : app.status ==
                                        AppConstants.applicationStatusApproved
                                    ? AppColors.green
                                    : AppColors.red)),
                  ]))),
    ]);
  }
}
