import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../data/models/maintenance_request_model.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../maintenance/domain/providers/maintenance_provider.dart';

class MaintenanceListScreen extends ConsumerWidget {
  const MaintenanceListScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(maintenanceRequestsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Maintenance Requests')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(RouteName.createMaintenance),
        icon: const Icon(Icons.add),
        label: const Text('New Request'),
      ),
      body: requests.when(
        data: (d) => d.isEmpty
            ? RefreshIndicator(
                onRefresh: () async =>
                    ref.refresh(maintenanceRequestsProvider.future),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 100),
                    const Icon(Icons.build_outlined, size: 48),
                    const SizedBox(height: 16),
                    const Text('No maintenance requests yet.',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    Center(
                      child: FilledButton.icon(
                        onPressed: () =>
                            context.push(RouteName.createMaintenance),
                        icon: const Icon(Icons.add),
                        label: const Text('New Request'),
                      ),
                    ),
                  ],
                ),
              )
            : RefreshIndicator(
                onRefresh: () async =>
                    ref.refresh(maintenanceRequestsProvider.future),
                child: ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: d.length,
                    itemBuilder: (_, i) => MaintenanceCard(request: d[i])),
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(maintenanceRequestsProvider)),
      ),
    );
  }
}

class MaintenanceCard extends ConsumerWidget {
  final MaintenanceRequestModel request;
  const MaintenanceCard({super.key, required this.request});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = switch (request.priority) {
      AppConstants.maintenancePriorityLow => AppColors.navy,
      AppConstants.maintenancePriorityMedium => AppColors.amber,
      AppConstants.maintenancePriorityHigh => AppColors.red,
      AppConstants.maintenancePriorityEmergency => AppColors.red,
      _ => Theme.of(context).colorScheme.onSurfaceVariant
    };
    return Card(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: ListTile(
            leading: CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.2),
                child: Icon(_priorityIcon(request.priority), color: color)),
            title: Text(
                request.title.isEmpty ? request.description : request.title),
            subtitle: Text(
                'Priority: ${request.priority.capitalize()} | Status: ${request.status.replaceAll('_', ' ').capitalize()}'),
            // Status changes are landlord/manager/admin only; tenants
            // previously got a popup whose update always failed (§3.6).
            trailing: !['landlord', 'property_manager', 'admin']
                    .contains(ref.watch(authStateProvider).valueOrNull?.role)
                ? null
                : PopupMenuButton<String>(
                    tooltip: 'Update status',
                    onSelected: (status) async {
                      final result = await ref
                          .read(maintenanceRepositoryProvider)
                          .updateStatus(request.id, status);
                      result.fold(
                        (l) => AppToast.error(ErrorMapper.friendly(l),
                            title: 'Status update failed'),
                        (_) {
                          ref.invalidate(maintenanceRequestsProvider);
                          AppToast.success(
                              'Maintenance marked ${status.replaceAll('_', ' ')}. '
                              'The tenant has been notified.',
                              title: 'Maintenance updated');
                        },
                      );
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'open', child: Text('Open')),
                      PopupMenuItem(
                          value: 'in_progress', child: Text('In progress')),
                      PopupMenuItem(
                          value: 'completed', child: Text('Completed')),
                      PopupMenuItem(
                          value: 'cancelled', child: Text('Cancelled')),
                    ],
                  )));
  }

  IconData _priorityIcon(String priority) => switch (priority) {
        AppConstants.maintenancePriorityLow => Icons.info_outline,
        AppConstants.maintenancePriorityMedium => Icons.warning_amber_outlined,
        AppConstants.maintenancePriorityHigh => Icons.error_outline,
        AppConstants.maintenancePriorityEmergency => Icons.error_outline,
        _ => Icons.help_outline
      };
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
