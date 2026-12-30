import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/error_view.dart';
import '../../domain/admin_repository.dart';

/// Admin audit log viewer: real `audit_logs` rows (metadata only — the
/// `changes` payload is deliberately not selected/shown, audit §4.5).
class AuditLogScreen extends ConsumerWidget {
  const AuditLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(auditLogsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Audit Logs')),
      body: logs.when(
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.refresh(auditLogsProvider.future),
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.fact_check_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No audit entries yet.', textAlign: TextAlign.center),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final log = items[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.fact_check_outlined),
                        title: Text('${log['action']} · ${log['entity']}'),
                        subtitle:
                            Text('By: ${log['performed_by'] ?? 'system'}\n'
                                'Entity: ${log['entity_id'] ?? '—'}\n'
                                '${log['created_at'] ?? ''}'),
                        isThreeLine: true,
                      ),
                    );
                  },
                ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(auditLogsProvider)),
      ),
    );
  }
}
