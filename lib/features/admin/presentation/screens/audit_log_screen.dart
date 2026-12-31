import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/text_file.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../better/better_logic.dart';
import '../../domain/admin_repository.dart';

/// Admin audit log viewer: real `audit_logs` rows (metadata only — the
/// `changes` payload is deliberately not selected/shown), with search,
/// CSV export and a metadata backup export. Full database backup is
/// Supabase Dashboard → Database → Backups (owner step).
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  String _query = '';

  Future<void> _download(String filename, String content, String label) async {
    final ok = await downloadTextFile(filename, content,
        mimeType: filename.endsWith('.csv') ? 'text/csv' : 'application/json');
    if (!mounted) return;
    if (ok) {
      AppToast.success('$label downloaded.', title: 'Export ready');
    } else {
      AppToast.warning('Download is available in the web app.',
          title: 'Export');
    }
  }

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(auditLogsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Audit Logs')),
      body: logs.when(
        data: (items) {
          final q = _query.trim().toLowerCase();
          final visible = q.isEmpty
              ? items
              : items
                  .where((log) => '${log['action']} ${log['entity']} '
                          '${log['performed_by']} ${log['entity_id']}'
                      .toLowerCase()
                      .contains(q))
                  .toList();
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(auditLogsProvider.future),
            child: ListView(
              padding: const EdgeInsets.all(12),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    labelText: 'Search action, entity or user',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.icon(
                    onPressed: visible.isEmpty
                        ? null
                        : () => _download('rent-guru-audit.csv',
                            auditCsv(visible), 'Audit CSV'),
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('Export audit CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _download('rent-guru-admin-backup.json',
                        adminBackupJson(items), 'Backup JSON'),
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('Backup export (JSON)'),
                  ),
                ]),
                const Padding(
                  padding: EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    'Backup export is audit metadata + counts only. '
                    'Full database backup: Supabase Dashboard → '
                    'Database → Backups.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                if (visible.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Column(children: [
                      Icon(Icons.fact_check_outlined, size: 48),
                      SizedBox(height: 16),
                      Text('No audit entries match.',
                          textAlign: TextAlign.center),
                    ]),
                  )
                else
                  for (final log in visible)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.fact_check_outlined),
                        title: Text('${log['action']} · ${log['entity']}'),
                        subtitle:
                            Text('By: ${log['performed_by'] ?? 'system'}\n'
                                'Entity: ${log['entity_id'] ?? '—'}\n'
                                '${log['created_at'] ?? ''}'),
                        isThreeLine: true,
                      ),
                    ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(auditLogsProvider)),
      ),
    );
  }
}
