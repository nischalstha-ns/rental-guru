import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/stitch.dart';
import '../../domain/providers/application_provider.dart';

/// Open applications for landlord / assigned manager / admin
/// (`/landlord/applications`, `/manager/applications`). RLS scopes rows
/// to properties the caller owns or manages.
class ApplicationReviewScreen extends ConsumerWidget {
  const ApplicationReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apps = ref.watch(reviewApplicationsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Applications to Review')),
      body: apps.when(
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.refresh(reviewApplicationsProvider.future),
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.assignment_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No applications waiting for review.',
                        textAlign: TextAlign.center),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final a = items[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.assignment_outlined),
                        title: Text('Tenant ${a.tenantId}'),
                        subtitle: Text('Property ${a.propertyId}\n'
                            'Move-in: ${a.preferredMoveInDate?.toLocal().toString().split(' ').first ?? 'Not set'}'
                            '${a.message != null && a.message!.isNotEmpty ? '\n${a.message}' : ''}'),
                        isThreeLine: true,
                        trailing: StatusPill(a.status),
                        onTap: () => context.push(RouteName.applicationReview
                            .replaceFirst(':id', a.id)),
                      ),
                    );
                  },
                ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(reviewApplicationsProvider)),
      ),
    );
  }
}
