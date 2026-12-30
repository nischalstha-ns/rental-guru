import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/domain/providers/auth_provider.dart';

/// Auth-keying for user-scoped providers (audit §4.1 cross-user leak).
///
/// Every provider that returns rows belonging to the signed-in user must
/// call this at the top of its body and be `autoDispose`. Watching only
/// the user id means sign-out / sign-in as a different user rebuilds the
/// provider and drops the previous user's cached rows, instead of
/// serving them to the next account in the same app session.
String? watchAuthUid(Ref ref) =>
    ref.watch(authStateProvider.select((a) => a.valueOrNull?.user?.id));

/// True when a PostgREST `.select()` after update/delete returned rows.
/// RLS-filtered writes affect 0 rows without erroring, so callers must
/// check this before reporting success (audit §3.6 false-success).
bool affectedRows(dynamic result) => result is List && result.isNotEmpty;

/// True when [e] means an RPC function does not exist yet (migration
/// 20261230040000 not applied), so a client-side fallback may run.
bool isMissingFunction(Object e) {
  final text = e.toString();
  return text.contains('PGRST202') ||
      text.contains('42883') ||
      text.contains('Could not find the function');
}

/// True when [e] means a column does not exist yet (migration pending).
bool isMissingColumn(Object e) {
  final text = e.toString();
  return text.contains('PGRST204') ||
      text.contains('42703') ||
      text.contains('Could not find') && text.contains('column');
}
