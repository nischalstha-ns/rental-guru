import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/router/route_names.dart';
import '../core/auth_scope.dart';
import '../core/offline/offline_cache.dart';
import '../core/services/supabase_service.dart';
import '../core/utils/error_mapper.dart';
import '../core/widgets/error_view.dart';
import '../core/widgets/app_toast.dart';
import 'auth/domain/providers/auth_provider.dart';
import 'better/better_logic.dart';
import 'better/better_widgets.dart';
import 'maintenance/domain/providers/maintenance_provider.dart';
import 'payments/domain/providers/payment_provider.dart';

/// One row of the `notifications` table
/// (id, user_id, title, body, is_read, created_at).
class AppNotification {
  final String id;
  final String title;
  final String body;
  final bool isRead;
  final DateTime? createdAt;
  final String? type;
  final String? linkRoute;

  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.isRead,
    this.createdAt,
    this.type,
    this.linkRoute,
  });

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'].toString(),
        title: (j['title'] as String?) ?? 'Notification',
        body: (j['body'] as String?) ?? '',
        isRead: j['is_read'] == true,
        createdAt: j['created_at'] != null
            ? DateTime.tryParse(j['created_at'].toString())
            : null,
        type: j['type'] as String?,
        linkRoute: j['link_route'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'is_read': isRead,
        'created_at': createdAt?.toIso8601String(),
        'type': type,
        'link_route': linkRoute,
      };
}

/// Only known in-app routes may be followed from a notification row.
/// Anything else (external URLs, //host, query strings such as an
/// invite code, admin routes) is ignored instead of navigated to.
bool isSafeNotificationRoute(String? route) {
  if (route == null) return false;
  const allowed = {
    RouteName.dashboard,
    RouteName.landlordDashboard,
    RouteName.managerDashboard,
    RouteName.notifications,
    RouteName.messages,
    RouteName.reports,
    RouteName.reminders,
    RouteName.propertyListing,
    RouteName.myApplications,
    RouteName.paymentHistory,
    RouteName.maintenanceList,
    RouteName.verificationStatus,
    RouteName.tenantList,
    RouteName.leaseManagement,
    RouteName.paymentTracking,
    RouteName.maintenanceManagement,
    RouteName.managerTenantManagement,
    RouteName.managerApplicationManagement,
    RouteName.managerLeaseManagement,
    RouteName.managerPaymentTracking,
    RouteName.managerMaintenanceManagement,
    RouteName.assignedProperties,
    RouteName.landlordApplications,
    RouteName.profile,
    RouteName.settings,
  };
  return allowed.contains(route);
}

class NotificationsResult {
  final List<AppNotification> items;

  /// True when the notifications table does not exist yet (PGRST205):
  /// show a graceful empty state instead of an error.
  final bool setupIncomplete;

  const NotificationsResult(this.items, {this.setupIncomplete = false});
}

final notificationsProvider =
    FutureProvider.autoDispose<NotificationsResult>((ref) async {
  final uid = watchAuthUid(ref);
  if (uid == null) return const NotificationsResult([]);
  try {
    final items = await cachedList<AppNotification>(
      ref: ref,
      name: 'notifications',
      label: 'notifications',
      fetch: () async {
        final data = await SupabaseService.client
            .from('notifications')
            .select('*')
            .eq('user_id', uid)
            .order('created_at', ascending: false)
            .limit(50);
        return (data as List)
            .map((j) =>
                AppNotification.fromJson(Map<String, dynamic>.from(j as Map)))
            .toList();
      },
      toJson: (n) => n.toJson(),
      fromJson: AppNotification.fromJson,
    );
    return NotificationsResult(items);
  } catch (e) {
    if (ErrorMapper.isMissingTable(e)) {
      return const NotificationsResult([], setupIncomplete: true);
    }
    rethrow;
  }
});

Future<void> _markRead(WidgetRef ref, {String? id}) async {
  final uid = SupabaseService.currentUser?.id;
  if (uid == null) return;
  var query = SupabaseService.client
      .from('notifications')
      .update({'is_read': true}).eq('user_id', uid);
  if (id != null) {
    query = query.eq('id', id).eq('is_read', false);
  } else {
    query = query.eq('is_read', false);
  }
  final updated = await query.select('id');
  ref.invalidate(notificationsProvider);
  // Single mark-read affecting 0 rows is not a success (audit §3.6);
  // mark-all with nothing unread legitimately affects 0 rows.
  if (id != null && !affectedRows(updated)) {
    throw StateError('Notification was already read or not found.');
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          TextButton(
            onPressed: () async {
              try {
                await _markRead(ref);
                AppToast.success('All notifications marked as read.');
              } catch (e) {
                AppToast.error(ErrorMapper.friendly(e),
                    title: 'Could not update notifications');
              }
            },
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: state.when(
        data: (d) {
          if (d.user == null) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Sign in to view notifications'),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: () => context.go(RouteName.login),
                    child: const Text('Sign In')),
              ]),
            );
          }
          final notifications = ref.watch(notificationsProvider);
          final generated = generatedAlerts(
            payments: ref.watch(paymentListProvider).valueOrNull ?? const [],
            maintenance:
                ref.watch(maintenanceRequestsProvider).valueOrNull ?? const [],
            isTenant: d.role == null || d.role == 'tenant',
          );
          return notifications.when(
            data: (result) {
              if (result.items.isEmpty) {
                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.refresh(notificationsProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      GeneratedAlertsSection(alerts: generated),
                      const SizedBox(height: 60),
                      const Icon(Icons.notifications_none, size: 48),
                      const SizedBox(height: 16),
                      const Text('No new notifications',
                          textAlign: TextAlign.center),
                      if (result.setupIncomplete) ...[
                        const SizedBox(height: 8),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            ErrorMapper.databaseSetupMessage,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async =>
                    ref.refresh(notificationsProvider.future),
                child: ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    GeneratedAlertsSection(alerts: generated),
                    for (final n in result.items)
                      Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: ListTile(
                          leading: Icon(
                            n.isRead
                                ? Icons.notifications_none
                                : Icons.notifications_active_outlined,
                          ),
                          title: Text(n.title,
                              style: TextStyle(
                                  fontWeight: n.isRead
                                      ? FontWeight.normal
                                      : FontWeight.w700)),
                          subtitle: Text([
                            if (n.body.isNotEmpty) n.body,
                            if (n.createdAt != null)
                              n.createdAt!
                                  .toLocal()
                                  .toString()
                                  .split('.')
                                  .first,
                          ].join('\n')),
                          trailing: n.isRead
                              ? null
                              : const Icon(Icons.circle, size: 10),
                          onTap: () async {
                            if (isSafeNotificationRoute(n.linkRoute)) {
                              context.go(n.linkRoute!);
                            }
                            if (n.isRead) return;
                            try {
                              await _markRead(ref, id: n.id);
                              AppToast.success('Notification marked as read.');
                            } catch (e) {
                              AppToast.error(ErrorMapper.friendly(e),
                                  title: 'Could not update notification');
                            }
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView.fromError(e,
                onRetry: () => ref.invalidate(notificationsProvider)),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(authStateProvider)),
      ),
    );
  }
}
