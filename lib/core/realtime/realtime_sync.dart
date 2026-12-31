import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/leases/domain/providers/lease_provider.dart';
import '../../features/maintenance/domain/providers/maintenance_provider.dart';
import '../../features/notifications_screen.dart';
import '../../features/payments/domain/providers/payment_provider.dart';
import '../services/supabase_service.dart';

/// Live updates: one realtime channel per signed-in user subscribed to
/// payments, notifications and maintenance_requests. Any change
/// (insert/update/delete) invalidates the matching Riverpod provider,
/// so open screens refresh themselves instead of showing stale rows
/// until a manual pull-to-refresh.
///
/// Honest limits:
///  * Row Level Security still applies — a user only receives events
///    for rows they are allowed to see.
///  * The tables must be in the `supabase_realtime` publication
///    (migration 20261230030000 adds payments + maintenance_requests;
///    notifications was added earlier). Until that migration is
///    applied, those subscriptions simply never fire and the app
///    behaves as before.
///  * Events are debounced per table so a burst of changes causes one
///    refetch, not a storm.
class RealtimeSync {
  RealtimeSync(this._ref, {this.onNotificationInsert});

  final WidgetRef _ref;

  /// Called for a brand-new notification row (for the popup toast).
  final void Function(String title, String body)? onNotificationInsert;

  RealtimeChannel? _channel;
  String? _uid;
  final Map<String, Timer> _debounce = {};

  void _invalidateDebounced(String table, void Function() invalidate) {
    _debounce[table]?.cancel();
    _debounce[table] = Timer(const Duration(milliseconds: 350), invalidate);
  }

  /// (Re)subscribe for [uid]; pass null on sign-out to tear down.
  void syncForUser(String? uid, {void Function()? onChannelError}) {
    if (uid == _uid) return;
    _uid = uid;
    final old = _channel;
    _channel = null;
    if (old != null) {
      SupabaseService.client.removeChannel(old);
    }
    if (uid == null) return;
    try {
      var channel = SupabaseService.client.channel('live-sync-$uid');

      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'payments',
        callback: (_) => _invalidateDebounced(
            'payments', () => _ref.invalidate(paymentListProvider)),
      );
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'maintenance_requests',
        callback: (_) => _invalidateDebounced('maintenance_requests',
            () => _ref.invalidate(maintenanceRequestsProvider)),
      );
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'leases',
        callback: (_) => _invalidateDebounced(
            'leases', () => _ref.invalidate(myLeasesProvider)),
      );
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: uid,
        ),
        callback: (payload) {
          _invalidateDebounced(
              'notifications', () => _ref.invalidate(notificationsProvider));
          if (payload.eventType == PostgresChangeEvent.insert) {
            final row = payload.newRecord;
            final title = (row['title'] as String?)?.trim();
            final body = (row['body'] as String?)?.trim();
            onNotificationInsert?.call(
              (title == null || title.isEmpty) ? 'New notification' : title,
              (body == null || body.isEmpty)
                  ? 'You have a new notification.'
                  : body,
            );
          }
        },
      );

      _channel = channel.subscribe((status, error) {
        if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut) {
          onChannelError?.call();
        }
      });
    } catch (_) {
      // Realtime is best-effort; screens still load and refresh manually.
    }
  }

  void dispose() {
    for (final t in _debounce.values) {
      t.cancel();
    }
    _debounce.clear();
    final channel = _channel;
    _channel = null;
    _uid = null;
    if (channel != null) {
      SupabaseService.client.removeChannel(channel);
    }
  }
}
