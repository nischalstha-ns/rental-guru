import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/router/route_names.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/stitch.dart';
import '../auth/domain/providers/auth_provider.dart';
import '../leases/domain/providers/lease_provider.dart';
import '../payments/domain/providers/payment_provider.dart';
import '../properties/domain/providers/property_provider.dart';
import 'reminders_logic.dart';
import '../better/better_logic.dart';
import '../better/better_widgets.dart';

/// Locally remembered "I already reminded them" marks, per user.
/// (There is no server table for this; it is a personal checklist,
/// so shared_preferences is the right home and it is labelled as such.)
final remindedMarksProvider =
    FutureProvider.autoDispose<Map<String, DateTime>>((ref) async {
  final uid = SupabaseService.currentUser?.id ?? 'anon';
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString('rg_reminded_$uid');
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    return {
      for (final e in decoded.entries)
        if (DateTime.tryParse(e.value.toString()) != null)
          e.key: DateTime.parse(e.value.toString()),
    };
  } catch (_) {
    return const {};
  }
});

Future<void> _markReminded(WidgetRef ref, String paymentId) async {
  final uid = SupabaseService.currentUser?.id ?? 'anon';
  final prefs = await SharedPreferences.getInstance();
  final current = await ref.read(remindedMarksProvider.future);
  final next = {...current, paymentId: DateTime.now()};
  // Keep the checklist small: drop marks older than 60 days.
  next.removeWhere((_, at) => DateTime.now().difference(at).inDays > 60);
  await prefs.setString(
    'rg_reminded_$uid',
    jsonEncode(
        {for (final e in next.entries) e.key: e.value.toIso8601String()}),
  );
  ref.invalidate(remindedMarksProvider);
}

/// Best-effort tenant names for reminder cards (RLS may hide some).
final _tenantNamesProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, idsCsv) async {
  final ids = idsCsv.split(',').where((s) => s.isNotEmpty).toList();
  if (ids.isEmpty) return const {};
  try {
    final data = await SupabaseService.client
        .from('profiles')
        .select('id, full_name, phone')
        .inFilter('id', ids);
    return {
      for (final row in (data as List))
        if ((row as Map)['full_name']?.toString().trim().isNotEmpty ?? false)
          row['id'].toString(): row['full_name'].toString().trim(),
    };
  } catch (_) {
    return const {};
  }
});

final _tenantPhonesProvider = FutureProvider.autoDispose
    .family<Map<String, String>, String>((ref, idsCsv) async {
  final ids = idsCsv.split(',').where((s) => s.isNotEmpty).toList();
  if (ids.isEmpty) return const {};
  try {
    final data = await SupabaseService.client
        .from('profiles')
        .select('id, phone')
        .inFilter('id', ids);
    return {
      for (final row in (data as List))
        if ((row as Map)['phone']?.toString().trim().isNotEmpty ?? false)
          row['id'].toString(): row['phone'].toString().trim(),
    };
  } catch (_) {
    return const {};
  }
});

/// Rent reminders: overdue / due today / due in the next 7 days, plus
/// leases ending soon. Actions are honest about what the app can do:
/// copy a ready message to send from WhatsApp/SMS, mark as reminded
/// (personal checklist), refresh server alerts, or pay now (tenant).
class RentRemindersScreen extends ConsumerStatefulWidget {
  const RentRemindersScreen({super.key});
  @override
  ConsumerState<RentRemindersScreen> createState() =>
      _RentRemindersScreenState();
}

class _RentRemindersScreenState extends ConsumerState<RentRemindersScreen> {
  bool _hideRemindedToday = false;
  bool _refreshingAlerts = false;

  Future<void> _refreshServerAlerts() async {
    setState(() => _refreshingAlerts = true);
    try {
      final created = await SupabaseService.client.rpc('generate_due_alerts');
      final count = created is num ? created.toInt() : 0;
      AppToast.success(
        count == 0
            ? 'Alerts are up to date. Nothing new was created.'
            : '$count new alert${count == 1 ? '' : 's'} created. '
                'See Notifications.',
        title: 'Rent alerts',
      );
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e),
          title: 'Could not refresh alerts');
    } finally {
      if (mounted) setState(() => _refreshingAlerts = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payments = ref.watch(paymentListProvider);
    final leases = ref.watch(myLeasesProvider);
    final properties = ref.watch(myPropertiesProvider);
    final marks = ref.watch(remindedMarksProvider).valueOrNull ?? const {};
    final role = ref.watch(authStateProvider).valueOrNull?.role;
    final isTenant = role == null || role == 'tenant';

    final reminders = buildRentReminders(
      payments: payments.valueOrNull ?? const [],
      leases: leases.valueOrNull ?? const [],
      properties: properties.valueOrNull ?? const [],
    );
    final expiries = buildLeaseExpiryReminders(
      leases: leases.valueOrNull ?? const [],
      properties: properties.valueOrNull ?? const [],
    );
    bool remindedToday(RentReminder r) {
      final at = marks[r.payment.id];
      if (at == null) return false;
      final now = DateTime.now();
      return at.year == now.year && at.month == now.month && at.day == now.day;
    }

    final visible = _hideRemindedToday
        ? reminders.where((r) => !remindedToday(r)).toList()
        : reminders;
    final tenantIds = visible.map((r) => r.payment.tenantId).toSet().toList()
      ..sort();
    final names =
        ref.watch(_tenantNamesProvider(tenantIds.join(','))).valueOrNull ??
            const {};
    final phones =
        ref.watch(_tenantPhonesProvider(tenantIds.join(','))).valueOrNull ??
            const {};
    final overdueCount =
        reminders.where((r) => r.bucket == ReminderBucket.overdue).length;
    final overdueTotal = reminders
        .where((r) => r.bucket == ReminderBucket.overdue)
        .fold<num>(0, (s, r) => s + r.payment.amount);
    final loading = payments.isLoading && !payments.hasValue;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rent Reminders / सम्झना'),
        actions: [
          IconButton(
            tooltip: 'Refresh server alerts',
            onPressed: _refreshingAlerts ? null : _refreshServerAlerts,
            icon: _refreshingAlerts
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.notifications_active_outlined),
          ),
        ],
      ),
      body: payments.hasError && !payments.hasValue
          ? ErrorView.fromError(payments.error!,
              onRetry: () => ref.invalidate(paymentListProvider))
          : RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(paymentListProvider);
                ref.invalidate(myLeasesProvider);
                ref.invalidate(myPropertiesProvider);
              },
              child: ListView(
                padding: const EdgeInsets.all(20),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Text('Who needs a reminder?',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  const Text('Unpaid rent that is overdue or due in the next '
                      '7 days. Copy a ready message and send it from '
                      'WhatsApp (direct link when a mobile number is saved) '
                      'or SMS.'),
                  const SizedBox(height: 16),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    SizedBox(
                      width: 220,
                      child: KpiCard(
                        label: 'Overdue payments',
                        value: '$overdueCount',
                        icon: Icons.warning_amber_outlined,
                        positive: overdueCount == 0,
                        trend: overdueCount == 0
                            ? 'All clear'
                            : 'Rs ${overdueTotal.toStringAsFixed(0)}',
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: KpiCard(
                        label: 'Due in next 7 days',
                        value: '${reminders.length - overdueCount}',
                        icon: Icons.schedule_outlined,
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: KpiCard(
                        label: 'Leases ending in 30 days',
                        value: '${expiries.length}',
                        icon: Icons.event_busy_outlined,
                        positive: expiries.isEmpty,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hide reminded today'),
                    subtitle: const Text(
                        'Your personal checklist, saved on this device.'),
                    value: _hideRemindedToday,
                    onChanged: (v) => setState(() => _hideRemindedToday = v),
                  ),
                  const SizedBox(height: 8),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Column(children: [
                        Icon(Icons.celebration_outlined, size: 48),
                        SizedBox(height: 12),
                        Text(
                            'No rent reminders. Everything is paid '
                            'or not due yet.',
                            textAlign: TextAlign.center),
                      ]),
                    )
                  else
                    for (final bucket in ReminderBucket.values) ...[
                      if (visible.any((r) => r.bucket == bucket)) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 6),
                          child: Text(
                            switch (bucket) {
                              ReminderBucket.overdue => 'Overdue',
                              ReminderBucket.dueToday => 'Due today',
                              ReminderBucket.dueSoon => 'Due soon',
                            },
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        for (final r
                            in visible.where((r) => r.bucket == bucket))
                          _ReminderCard(
                            reminder: r,
                            tenantName: names[r.payment.tenantId],
                            tenantPhone: phones[r.payment.tenantId],
                            remindedAt: marks[r.payment.id],
                            isTenant: isTenant,
                            onMarkReminded: () async {
                              await _markReminded(ref, r.payment.id);
                              AppToast.success(
                                  'Marked as reminded on this device.');
                            },
                          ),
                      ],
                    ],
                  if (expiries.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 22, bottom: 6),
                      child: Text('Leases ending soon',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    for (final e in expiries)
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.event_busy_outlined),
                          title: Text(e.propertyTitle ?? 'Lease'),
                          subtitle: Text(
                              'Ends in ${e.daysUntilEnd} day${e.daysUntilEnd == 1 ? '' : 's'}'
                              ' · Rs ${e.lease.monthlyRent.toStringAsFixed(0)}/month'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.go('/leases/${e.lease.id}'),
                        ),
                      ),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => context.go(RouteName.notifications),
                    icon: const Icon(Icons.notifications_outlined),
                    label: const Text('Open notifications'),
                  ),
                ],
              ),
            ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  final RentReminder reminder;
  final String? tenantName;
  final String? tenantPhone;
  final DateTime? remindedAt;
  final bool isTenant;
  final VoidCallback onMarkReminded;
  const _ReminderCard({
    required this.reminder,
    required this.tenantName,
    this.tenantPhone,
    required this.remindedAt,
    required this.isTenant,
    required this.onMarkReminded,
  });

  @override
  Widget build(BuildContext context) {
    final p = reminder.payment;
    final due = adBsLabel(p.dueDate.toLocal());
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                reminder.propertyTitle ?? tenantName ?? 'Rent payment',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            StatusPill(reminder.whenLabel),
          ]),
          const SizedBox(height: 4),
          Text(
              'Rs ${p.amount.toStringAsFixed(0)} · due $due · ${p.paymentStatus}'
              '${tenantName != null && reminder.propertyTitle != null ? ' · $tenantName' : ''}'),
          if (remindedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Reminded ${remindedAt!.toLocal().toString().split('.').first}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(
                    text: reminderMessage(reminder, tenantName: tenantName)));
                AppToast.success(
                    'Reminder message copied. Paste it in WhatsApp or SMS.',
                    title: 'Copied');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy reminder'),
            ),
            if (!isTenant)
              OutlinedButton.icon(
                onPressed: () {
                  final link = whatsappLink(tenantPhone,
                      reminderMessage(reminder, tenantName: tenantName));
                  if (link == null) {
                    AppToast.warning(
                        'No valid mobile number saved for this '
                        'tenant. Copy the reminder instead.',
                        title: 'WhatsApp');
                  } else {
                    openOrCopyLink(context, link, label: 'WhatsApp');
                  }
                },
                icon: const Icon(Icons.chat_outlined),
                label: const Text('WhatsApp'),
              ),
            OutlinedButton.icon(
              onPressed: onMarkReminded,
              icon: const Icon(Icons.done_all_outlined),
              label: const Text('Mark reminded'),
            ),
            if (isTenant)
              OutlinedButton.icon(
                onPressed: () => context.go('/payments/pay/${p.leaseId}'),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Pay now'),
              ),
          ]),
        ]),
      ),
    );
  }
}
