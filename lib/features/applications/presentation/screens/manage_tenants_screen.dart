import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/application_model.dart';
import '../../../applications/domain/providers/application_provider.dart';
import '../../../../core/widgets/error_view.dart';

class ManageTenantsScreen extends ConsumerWidget {
  const ManageTenantsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apps = ref.watch(approvedApplicationsProvider);
    return Scaffold(
        appBar: AppBar(title: const Text('Manage Tenants')),
        body: apps.when(
            data: (d) => d.isEmpty
                ? RefreshIndicator(
                    onRefresh: () async =>
                        ref.refresh(approvedApplicationsProvider.future),
                    child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 100),
                          Icon(Icons.people_outline, size: 48),
                          SizedBox(height: 16),
                          Text('No approved tenants yet.',
                              textAlign: TextAlign.center)
                        ]))
                : RefreshIndicator(
                    onRefresh: () async =>
                        ref.refresh(approvedApplicationsProvider.future),
                    child: ListView.builder(
                        padding: const EdgeInsets.all(8),
                        itemCount: d.length,
                        itemBuilder: (_, i) =>
                            ApplicationCard(application: d[i]))),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView.fromError(e,
                onRetry: () => ref.invalidate(approvedApplicationsProvider))));
  }
}

class ApplicationCard extends StatelessWidget {
  final RentalApplicationModel application;
  const ApplicationCard({super.key, required this.application});
  @override
  Widget build(BuildContext context) {
    return Card(
        margin: const EdgeInsets.all(8),
        child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(application.tenantId),
            subtitle: Text('Applied for ${application.propertyId}')));
  }
}
