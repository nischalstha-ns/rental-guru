import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/maintenance_request_model.dart';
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

class MaintenanceCard extends StatelessWidget {
  final MaintenanceRequestModel request;
  const MaintenanceCard({super.key, required this.request});
  @override
  Widget build(BuildContext context) {
    final color = switch (request.priority) {
      AppConstants.maintenancePriorityLow => AppColors.navy,
      AppConstants.maintenancePriorityMedium => AppColors.amber,
      AppConstants.maintenancePriorityHigh => AppColors.red,
      AppConstants.maintenancePriorityEmergency => AppColors.red,
      _ => AppColors.slate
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
            trailing:
                Text(request.createdAt.toLocal().toString().split(' ').first)));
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
