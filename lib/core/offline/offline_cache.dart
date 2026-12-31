import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/supabase_service.dart';

/// Offline cache of the *last successfully loaded* list data, kept in
/// shared_preferences (localStorage on web).
///
/// Rules that keep this honest and safe:
///  * Every entry is scoped to the signed-in user id, so one account's
///    rent/payments never show up for another account on a shared device.
///    Signing out clears that user's scope (see AppShell).
///  * Cached rows are only ever used when the live fetch fails. The UI
///    then shows a stale-data banner with the age of the copy — cached
///    data is never presented as live.
///  * Entries are size-capped; an oversized list is simply not cached
///    instead of blowing the localStorage quota.
class CachedList {
  final List<Map<String, dynamic>> rows;
  final DateTime savedAt;
  const CachedList(this.rows, this.savedAt);

  Duration get age => DateTime.now().difference(savedAt);
}

abstract final class OfflineCache {
  static const _prefix = 'rg_cache_v1_';
  static const _maxBytes = 800 * 1024;
  static const _maxRows = 200;

  static String get currentScope {
    try {
      return SupabaseService.currentUser?.id ?? 'anon';
    } catch (_) {
      // Supabase not initialized yet (tests / very early startup).
      return 'anon';
    }
  }

  static String _key(String scope, String name) => '$_prefix${scope}_$name';

  static Future<void> saveList(
      String name, List<Map<String, dynamic>> rows) async {
    try {
      final trimmed = rows.length > _maxRows ? rows.sublist(0, _maxRows) : rows;
      final encoded = jsonEncode({
        'saved_at': DateTime.now().toUtc().toIso8601String(),
        'rows': trimmed,
      });
      if (encoded.length > _maxBytes) return;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(currentScope, name), encoded);
    } catch (_) {
      // Cache is best-effort; a failed write must never break the screen.
    }
  }

  static Future<CachedList?> readList(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(currentScope, name));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final savedAt = DateTime.tryParse(decoded['saved_at']?.toString() ?? '');
      final rowsRaw = decoded['rows'];
      if (savedAt == null || rowsRaw is! List) return null;
      final rows = <Map<String, dynamic>>[];
      for (final r in rowsRaw) {
        if (r is Map) rows.add(Map<String, dynamic>.from(r));
      }
      return CachedList(rows, savedAt.toLocal());
    } catch (_) {
      return null;
    }
  }

  /// Remove every cached list for [scope] (called on sign-out).
  static Future<void> clearScope(String scope) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefix = '$_prefix${scope}_';
      for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Best-effort.
    }
  }
}

/// One stale (served-from-cache) data source, for the banner.
class StaleInfo {
  final String label;
  final DateTime savedAt;
  const StaleInfo(this.label, this.savedAt);
}

/// Registry of data sources currently showing cached copies.
/// Keyed by cache name; empty means everything on screen is live.
final staleDataProvider =
    StateProvider<Map<String, StaleInfo>>((ref) => const {});

void _markStale(Ref ref, String name, String label, DateTime savedAt) {
  // Deferred: providers must not modify other providers mid-build.
  Future.microtask(() {
    try {
      ref
          .read(staleDataProvider.notifier)
          .update((m) => {...m, name: StaleInfo(label, savedAt)});
    } catch (_) {
      // Provider container already disposed (sign-out / teardown).
    }
  });
}

void _markFresh(Ref ref, String name) {
  Future.microtask(() {
    try {
      ref.read(staleDataProvider.notifier).update((m) {
        if (!m.containsKey(name)) return m;
        return {...m}..remove(name);
      });
    } catch (_) {
      // Provider container already disposed.
    }
  });
}

/// Fetch a list live; cache it on success. On failure, fall back to the
/// last cached copy (and flag it stale for the banner). If there is no
/// cached copy, the original error is rethrown so screens show their
/// normal error/retry state.
Future<List<T>> cachedList<T>({
  required Ref ref,
  required String name,
  required String label,
  required Future<List<T>> Function() fetch,
  required Map<String, dynamic> Function(T item) toJson,
  required T Function(Map<String, dynamic> json) fromJson,
}) async {
  try {
    final live = await fetch();
    _markFresh(ref, name);
    await OfflineCache.saveList(name, live.map(toJson).toList());
    return live;
  } catch (e) {
    final cached = await OfflineCache.readList(name);
    if (cached == null) rethrow;
    try {
      final items = cached.rows.map(fromJson).toList();
      _markStale(ref, name, label, cached.savedAt);
      return items;
    } catch (_) {
      // Corrupt / schema-changed cache: surface the real fetch error.
      rethrow;
    }
  }
}

String staleAgeLabel(DateTime savedAt, {DateTime? now}) {
  final age = (now ?? DateTime.now()).difference(savedAt);
  if (age.inMinutes < 1) return 'just now';
  if (age.inMinutes < 60) return '${age.inMinutes} min ago';
  if (age.inHours < 24) return '${age.inHours}h ago';
  return '${age.inDays}d ago';
}

/// Banner shown (in the app shell, above every screen) whenever any
/// visible data came from the offline cache instead of the server.
class StaleDataBanner extends ConsumerWidget {
  final VoidCallback? onRetry;
  const StaleDataBanner({super.key, this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stale = ref.watch(staleDataProvider);
    if (stale.isEmpty) return const SizedBox.shrink();
    final entries = stale.values.toList()
      ..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    final oldest = entries.first;
    final labels = entries.map((e) => e.label).join(', ');
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.errorContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(Icons.cloud_off_outlined, size: 18, color: cs.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Offline copy shown for $labels (saved '
              '${staleAgeLabel(oldest.savedAt)}). It may be out of date.',
              style: TextStyle(fontSize: 13, color: cs.onErrorContainer),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ]),
      ),
    );
  }
}
