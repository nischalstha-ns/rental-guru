import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/config/environment_config.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../properties/data/models/property_model.dart';
import '../../../properties/domain/providers/property_provider.dart';
import '../../data/models/application_model.dart';
import '../../domain/providers/application_provider.dart';

/// One row of the `tenant_invites` table:
/// (landlord_id, property_id, tenant_name, email, phone, token,
/// monthly_rent, security_deposit, start_date, end_date, status,
/// expires_at, accepted_by, created_at) plus the usual `id`.
class TenantInvite {
  final String? id;
  final String landlordId;
  final String propertyId;
  final String tenantName;
  final String email;
  final String? phone;
  final String token;
  final num? monthlyRent;
  final num? securityDeposit;
  final DateTime? startDate;
  final DateTime? endDate;
  final String status;
  final DateTime? expiresAt;
  final String? acceptedBy;
  final DateTime? createdAt;

  const TenantInvite({
    this.id,
    required this.landlordId,
    required this.propertyId,
    required this.tenantName,
    required this.email,
    this.phone,
    required this.token,
    this.monthlyRent,
    this.securityDeposit,
    this.startDate,
    this.endDate,
    required this.status,
    this.expiresAt,
    this.acceptedBy,
    this.createdAt,
  });

  factory TenantInvite.fromJson(Map<String, dynamic> j) => TenantInvite(
        id: j['id']?.toString(),
        landlordId: (j['landlord_id'] ?? '').toString(),
        propertyId: (j['property_id'] ?? '').toString(),
        tenantName: (j['tenant_name'] as String?) ?? 'Tenant',
        email: (j['email'] as String?) ?? '',
        phone: j['phone'] as String?,
        token: (j['token'] ?? '').toString(),
        monthlyRent: j['monthly_rent'] as num?,
        securityDeposit: j['security_deposit'] as num?,
        startDate: _parseDate(j['start_date']),
        endDate: _parseDate(j['end_date']),
        status: (j['status'] as String?) ?? 'pending',
        expiresAt: _parseDate(j['expires_at']),
        acceptedBy: j['accepted_by']?.toString(),
        createdAt: _parseDate(j['created_at']),
      );

  static DateTime? _parseDate(Object? value) =>
      value == null ? null : DateTime.tryParse(value.toString());

  bool get isPending => status == 'pending';
  bool get isExpired =>
      isPending && expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// A pending invite past its expiry reads as expired even before
  /// anything updates the row.
  String get displayStatus => isExpired ? 'expired' : status;
}

/// Shareable link a tenant opens to accept [token]. Hash routing means the
/// accept screen lives at `/#/accept-invite?code=...` on web; off web there
/// is no deep-link scheme yet, so the bare route + code is shown instead.
String tenantInviteLink(String token) {
  final origin = EnvironmentConfig.webOrigin;
  final path = '${RouteName.acceptInvite}?code=${Uri.encodeComponent(token)}';
  return origin == null ? path : '$origin/#$path';
}

class TenantInvitesResult {
  final List<TenantInvite> items;

  /// True when `tenant_invites` does not exist yet: show the setup message
  /// instead of an error (same pattern as notifications).
  final bool setupIncomplete;

  const TenantInvitesResult(this.items, {this.setupIncomplete = false});
}

/// Invites created by the signed-in landlord, newest first.
final tenantInvitesProvider =
    FutureProvider.autoDispose<TenantInvitesResult>((ref) async {
  final uid = SupabaseService.currentUser?.id;
  if (uid == null) return const TenantInvitesResult([]);
  try {
    final data = await SupabaseService.client
        .from('tenant_invites')
        .select()
        .eq('landlord_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    return TenantInvitesResult((data as List)
        .map((j) => TenantInvite.fromJson(Map<String, dynamic>.from(j as Map)))
        .toList());
  } catch (e) {
    if (ErrorMapper.isMissingTable(e)) {
      return const TenantInvitesResult([], setupIncomplete: true);
    }
    rethrow;
  }
});

/// Best-effort `profiles.full_name` lookup for approved tenants. RLS may
/// hide other users' profiles; any failure falls back to short ids.
final approvedTenantNamesProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) async {
  try {
    final apps = await ref.watch(approvedApplicationsProvider.future);
    final ids = apps.map((a) => a.tenantId).toSet().toList();
    if (ids.isEmpty) return const {};
    final data = await SupabaseService.client
        .from('profiles')
        .select('id, full_name')
        .inFilter('id', ids);
    final names = <String, String>{};
    for (final row in data as List) {
      final map = Map<String, dynamic>.from(row as Map);
      final name = (map['full_name'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) names[map['id'].toString()] = name;
    }
    return names;
  } catch (_) {
    return const {};
  }
});

String _shortId(String id) => id.length <= 8 ? id : '${id.substring(0, 8)}…';

String _date(DateTime? d) => d == null
    ? '—'
    : '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

String _money(num? value) {
  if (value == null) return '—';
  final grouped = value
      .round()
      .toString()
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return 'Rs $grouped';
}

Future<void> _copy(String label, String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    AppToast.success('$label copied to clipboard.', title: 'Copied');
  } catch (_) {
    AppToast.error('Could not copy. Please copy it manually: $text',
        title: 'Copy failed');
  }
}

/// Best-effort notification row for the recipient. The message itself is
/// already saved; a blocked/missing notifications insert (RLS, table not
/// migrated yet) must never report the message as failed.
Future<void> _notifyRecipient(String recipientId, String body) async {
  try {
    final preview = body.length <= 120 ? body : '${body.substring(0, 117)}…';
    await SupabaseService.client.from('notifications').insert({
      'user_id': recipientId,
      'title': 'New message',
      'body': preview,
      'type': 'message',
      'link_route': RouteName.messages,
    });
  } catch (_) {
    // Intentionally ignored — see doc comment above.
  }
}

/// Message dialog: inserts into `messages`
/// (sender_id, recipient_id, body, is_read) and notifies the recipient.
Future<void> showSendMessageDialog(
  BuildContext context, {
  required String recipientId,
  required String recipientName,
}) async {
  final controller = TextEditingController();
  var sending = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => AlertDialog(
        title: Text('Message $recipientName'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Message',
            hintText: 'Write your message…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: sending ? null : () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: sending
                ? null
                : () async {
                    final body = controller.text.trim();
                    if (body.isEmpty) {
                      AppToast.warning('Please write a message first.',
                          title: 'Empty message');
                      return;
                    }
                    final uid = SupabaseService.currentUser?.id;
                    if (uid == null) {
                      AppToast.error('Please sign in to send a message.',
                          title: 'Not signed in');
                      return;
                    }
                    setState(() => sending = true);
                    try {
                      await SupabaseService.client.from('messages').insert({
                        'sender_id': uid,
                        'recipient_id': recipientId,
                        'body': body,
                        'is_read': false,
                      });
                      await _notifyRecipient(recipientId, body);
                      AppToast.success('Message sent to $recipientName.',
                          title: 'Message sent');
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext);
                      }
                    } catch (e) {
                      setState(() => sending = false);
                      AppToast.error(ErrorMapper.friendly(e),
                          title: 'Could not send message');
                    }
                  },
            icon: sending
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: const Text('Send'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

/// Landlord tenant management: add/invite a tenant, track and cancel
/// invites, and message approved tenants.
class ManageTenantsScreen extends ConsumerWidget {
  const ManageTenantsScreen({super.key});

  Future<void> _openInviteForm(BuildContext context, WidgetRef ref) async {
    if (SupabaseService.currentUser == null) {
      AppToast.error('Please sign in to invite a tenant.',
          title: 'Not signed in');
      return;
    }
    final invite = await showDialog<TenantInvite>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Dialog.fullscreen(child: InviteTenantFormScreen()),
    );
    if (invite == null || !context.mounted) return;
    ref.invalidate(tenantInvitesProvider);
    AppToast.success(
        'Invite created for ${invite.tenantName}. Share the code or link '
        'with them so they can accept.',
        title: 'Tenant invited');
    await _showInviteSuccessDialog(context, invite);
  }

  Future<void> _showInviteSuccessDialog(
      BuildContext context, TenantInvite invite) {
    final link = tenantInviteLink(invite.token);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.mark_email_read_outlined,
            color: AppColors.green, size: 36),
        title: const Text('Invite created'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Share this code or link with ${invite.tenantName} '
                  '(${invite.email}). They sign in, open Accept Invite and '
                  'enter the code.'),
              const SizedBox(height: 16),
              const Text('Invite code',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              SelectableText(invite.token,
                  style: const TextStyle(fontSize: 20, letterSpacing: 2)),
              const SizedBox(height: 12),
              const Text('Invite link',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              SelectableText(link),
              if (invite.expiresAt != null) ...[
                const SizedBox(height: 12),
                Text('Expires on ${_date(invite.expiresAt)}.'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _copy('Invite code', invite.token),
            icon: const Icon(Icons.copy),
            label: const Text('Copy code'),
          ),
          TextButton.icon(
            onPressed: () => _copy('Invite link', link),
            icon: const Icon(Icons.link),
            label: const Text('Copy link'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _cancelInvite(
      BuildContext context, WidgetRef ref, TenantInvite invite) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel this invite?'),
        content: Text('${invite.tenantName} will no longer be able to '
            'accept invite code ${invite.token}.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep invite')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Cancel invite')),
        ],
      ),
    );
    if (confirmed != true) return;
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      AppToast.error('Please sign in to cancel an invite.',
          title: 'Not signed in');
      return;
    }
    try {
      // Keyed by token + landlord so this works whether or not the table
      // exposes an id, and only while still pending.
      final updated = await SupabaseService.client
          .from('tenant_invites')
          .update({'status': 'revoked'})
          .eq('token', invite.token)
          .eq('landlord_id', uid)
          .eq('status', 'pending')
          .select();
      ref.invalidate(tenantInvitesProvider);
      if ((updated as List).isEmpty) {
        AppToast.warning(
            'This invite was already accepted, cancelled or expired.',
            title: 'Invite not cancelled');
      } else {
        AppToast.success('Invite for ${invite.tenantName} cancelled.',
            title: 'Invite cancelled');
      }
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: 'Could not cancel invite');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invites = ref.watch(tenantInvitesProvider);
    final approved = ref.watch(approvedApplicationsProvider);
    final properties = ref.watch(myPropertiesProvider);
    final names =
        ref.watch(approvedTenantNamesProvider).valueOrNull ?? const {};
    final propertyTitles = <String, String>{
      for (final p in properties.valueOrNull ?? const <PropertyModel>[])
        p.id: p.title,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Tenants'),
        actions: [
          IconButton(
            tooltip: 'Add / Invite Tenant',
            icon: const Icon(Icons.person_add_alt_1),
            onPressed: () => _openInviteForm(context, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openInviteForm(context, ref),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add / Invite Tenant'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(tenantInvitesProvider);
          ref.invalidate(approvedApplicationsProvider);
          ref.invalidate(myPropertiesProvider);
          ref.invalidate(approvedTenantNamesProvider);
          try {
            await ref.read(tenantInvitesProvider.future);
          } catch (_) {
            // The section below surfaces the error with a retry button.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Text('Tenant invites',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            const Text('Invite a tenant with a code/link. Once they accept, '
                'their lease is created from the invite details.'),
            const SizedBox(height: 12),
            invites.when(
              data: (result) {
                if (result.setupIncomplete) {
                  return const _EmptyCard(
                    icon: Icons.cloud_off_outlined,
                    title: 'Invites are not set up yet',
                    message: ErrorMapper.databaseSetupMessage,
                  );
                }
                if (result.items.isEmpty) {
                  return _EmptyCard(
                    icon: Icons.mail_outline,
                    title: 'No invites yet',
                    message: 'Tap “Add / Invite Tenant” to invite your '
                        'first tenant.',
                    actionLabel: 'Add / Invite Tenant',
                    onAction: () => _openInviteForm(context, ref),
                  );
                }
                return Column(
                  children: [
                    for (final invite in result.items)
                      _InviteCard(
                        invite: invite,
                        propertyTitle: propertyTitles[invite.propertyId] ??
                            'Property ${_shortId(invite.propertyId)}',
                        onCopyCode: () => _copy('Invite code', invite.token),
                        onCopyLink: () => _copy(
                            'Invite link', tenantInviteLink(invite.token)),
                        onCancel: invite.isPending && !invite.isExpired
                            ? () => _cancelInvite(context, ref, invite)
                            : null,
                      ),
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => _SectionError(
                message: ErrorMapper.friendly(e),
                onRetry: () => ref.invalidate(tenantInvitesProvider),
              ),
            ),
            const SizedBox(height: 28),
            Text('Approved tenants',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            approved.when(
              data: (apps) {
                if (apps.isEmpty) {
                  return const _EmptyCard(
                    icon: Icons.people_outline,
                    title: 'No approved tenants yet',
                    message: 'Approved rental applications will appear '
                        'here. You can also invite a tenant directly above.',
                  );
                }
                return Column(
                  children: [
                    for (final app in apps)
                      _ApprovedTenantCard(
                        application: app,
                        tenantName: names[app.tenantId] ??
                            'Tenant ${_shortId(app.tenantId)}',
                        propertyTitle: propertyTitles[app.propertyId] ??
                            'Property ${_shortId(app.propertyId)}',
                        onMessage: () => showSendMessageDialog(
                          context,
                          recipientId: app.tenantId,
                          recipientName: names[app.tenantId] ?? 'tenant',
                        ),
                      ),
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => _SectionError(
                message: ErrorMapper.friendly(e),
                onRetry: () => ref.invalidate(approvedApplicationsProvider),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  final TenantInvite invite;
  final String propertyTitle;
  final VoidCallback onCopyCode;
  final VoidCallback onCopyLink;
  final VoidCallback? onCancel;

  const _InviteCard({
    required this.invite,
    required this.propertyTitle,
    required this.onCopyCode,
    required this.onCopyLink,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final status = invite.displayStatus;
    final (chipColor, chipIcon) = switch (status) {
      'accepted' => (AppColors.green, Icons.check_circle_outline),
      'revoked' => (
          Theme.of(context).colorScheme.onSurfaceVariant,
          Icons.cancel_outlined
        ),
      'expired' => (AppColors.red, Icons.timer_off_outlined),
      _ => (AppColors.amber, Icons.hourglass_top_outlined),
    };
    final details = <String>[
      propertyTitle,
      invite.email,
      if (invite.phone != null && invite.phone!.isNotEmpty) invite.phone!,
      'Rent ${_money(invite.monthlyRent)}/month · '
          'Deposit ${_money(invite.securityDeposit)}',
      'From ${_date(invite.startDate)}'
          '${invite.endDate != null ? ' to ${_date(invite.endDate)}' : ''}',
      if (invite.isPending && invite.expiresAt != null)
        'Invite expires ${_date(invite.expiresAt)}',
      if (status == 'accepted' && invite.acceptedBy != null)
        'Accepted by ${_shortId(invite.acceptedBy!)}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(child: Icon(Icons.person_outline)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(invite.tenantName,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                Chip(
                  avatar: Icon(chipIcon, size: 16, color: chipColor),
                  label: Text(status),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final line in details) Text(line),
            if (invite.isPending && !invite.isExpired) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SelectableText('Code: ${invite.token}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, letterSpacing: 1.5)),
                  ),
                  IconButton(
                    tooltip: 'Copy invite code',
                    icon: const Icon(Icons.copy),
                    onPressed: onCopyCode,
                  ),
                  IconButton(
                    tooltip: 'Copy invite link',
                    icon: const Icon(Icons.link),
                    onPressed: onCopyLink,
                  ),
                ],
              ),
            ],
            if (onCancel != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel invite'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Kept for compatibility with the previous screen's public card widget.
class ApplicationCard extends StatelessWidget {
  final RentalApplicationModel application;
  const ApplicationCard({super.key, required this.application});

  @override
  Widget build(BuildContext context) {
    return _ApprovedTenantCard(
      application: application,
      tenantName: 'Tenant ${_shortId(application.tenantId)}',
      propertyTitle: 'Property ${_shortId(application.propertyId)}',
      onMessage: () => showSendMessageDialog(
        context,
        recipientId: application.tenantId,
        recipientName: 'tenant',
      ),
    );
  }
}

class _ApprovedTenantCard extends StatelessWidget {
  final RentalApplicationModel application;
  final String tenantName;
  final String propertyTitle;
  final VoidCallback onMessage;

  const _ApprovedTenantCard({
    required this.application,
    required this.tenantName,
    required this.propertyTitle,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text(tenantName),
        subtitle: Text('$propertyTitle\n'
            'Approved · applied ${_date(application.createdAt)}'),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Message tenant',
          icon: const Icon(Icons.message_outlined),
          onPressed: onMessage,
        ),
        onTap: onMessage,
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon,
                size: 44,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.person_add_alt_1),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _SectionError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.error_outline, size: 40, color: AppColors.red),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Add / Invite Tenant form. Pops with the created [TenantInvite] on
/// success, or null when closed. Opened as a full-screen dialog from
/// [ManageTenantsScreen]; can also be pushed as a normal route.
class InviteTenantFormScreen extends ConsumerStatefulWidget {
  const InviteTenantFormScreen({super.key});

  @override
  ConsumerState<InviteTenantFormScreen> createState() =>
      _InviteTenantFormScreenState();
}

class _InviteTenantFormScreenState
    extends ConsumerState<InviteTenantFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _rentCtrl = TextEditingController();
  final _depositCtrl = TextEditingController();

  String? _propertyId;
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  int _validDays = 7;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _rentCtrl.dispose();
    _depositCtrl.dispose();
    super.dispose();
  }

  void _selectProperty(PropertyModel property) {
    setState(() {
      _propertyId = property.id;
      // Prefill from the property; the landlord can still edit both.
      _rentCtrl.text = property.monthlyRent.round().toString();
      _depositCtrl.text = property.securityDeposit.round().toString();
    });
  }

  String _generateToken() {
    // No 0/O/1/I so the code is easy to read out and type.
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return List.generate(10, (_) => alphabet[random.nextInt(alphabet.length)])
        .join();
  }

  Future<void> _submit(List<PropertyModel> properties) async {
    if (!_form.currentState!.validate()) {
      AppToast.warning('Please check the highlighted fields.',
          title: 'Check the form');
      return;
    }
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      AppToast.error('Please sign in to invite a tenant.',
          title: 'Not signed in');
      return;
    }
    final propertyId = _propertyId;
    if (propertyId == null || !properties.any((p) => p.id == propertyId)) {
      AppToast.warning('Please choose one of your properties.',
          title: 'No property selected');
      return;
    }
    if (_endDate != null && !_endDate!.isAfter(_startDate)) {
      AppToast.warning('End date must be after the start date.',
          title: 'Check the dates');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      TenantInvite? created;
      // Retry only on a token collision (unique violation).
      for (var attempt = 0; attempt < 3 && created == null; attempt++) {
        try {
          final row = await SupabaseService.client
              .from('tenant_invites')
              .insert({
                'landlord_id': uid,
                'property_id': propertyId,
                'tenant_name': _nameCtrl.text.trim(),
                'email': _emailCtrl.text.trim().toLowerCase(),
                'phone': _phoneCtrl.text.trim().isEmpty
                    ? null
                    : _phoneCtrl.text.trim(),
                'token': _generateToken(),
                'monthly_rent': num.parse(_rentCtrl.text.trim()),
                'security_deposit': num.parse(_depositCtrl.text.trim()),
                'start_date': _date(_startDate),
                'end_date': _endDate == null ? null : _date(_endDate),
                'status': 'pending',
                'expires_at': DateTime.now()
                    .add(Duration(days: _validDays))
                    .toUtc()
                    .toIso8601String(),
              })
              .select()
              .single();
          created = TenantInvite.fromJson(Map<String, dynamic>.from(row));
        } on PostgrestException catch (e) {
          if (e.code != '23505' || attempt == 2) rethrow;
        }
      }
      if (!mounted) return;
      Navigator.pop(context, created);
    } catch (e) {
      if (!mounted) return;
      final message = ErrorMapper.friendly(e);
      setState(() {
        _saving = false;
        _error = message;
      });
      AppToast.error(message, title: 'Could not create invite');
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : (_endDate ?? _startDate),
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final propertiesAsync = ref.watch(myPropertiesProvider);
    final properties = propertiesAsync.valueOrNull ?? const <PropertyModel>[];
    // Default to the first property (and its rent/deposit) once loaded.
    if (_propertyId == null && properties.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _propertyId == null) _selectProperty(properties.first);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add / Invite Tenant'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: _saving ? null : () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Create an invite code for your tenant. They '
                    'sign in with the invited email and accept the invite '
                    'to start their lease.'),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!),
                  ),
                  const SizedBox(height: 16),
                ],
                propertiesAsync.when(
                  data: (_) {
                    if (properties.isEmpty) {
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('You have no properties yet. Add a '
                                'property first, then invite a tenant to '
                                'it.'),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(context);
                                context.go(RouteName.addProperty);
                              },
                              icon: const Icon(Icons.add_home_outlined),
                              label: const Text('Add a property'),
                            ),
                          ],
                        ),
                      );
                    }
                    return InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Property *',
                        border: OutlineInputBorder(),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: properties.any((p) => p.id == _propertyId)
                              ? _propertyId
                              : null,
                          isExpanded: true,
                          hint: const Text('Choose a property'),
                          items: [
                            for (final p in properties)
                              DropdownMenuItem(
                                value: p.id,
                                child: Text(
                                  '${p.title} · '
                                  '${_money(p.monthlyRent)}/month',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (id) {
                                  if (id == null) return;
                                  _selectProperty(
                                      properties.firstWhere((p) => p.id == id));
                                },
                        ),
                      ),
                    );
                  },
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => _SectionError(
                    message: ErrorMapper.friendly(e),
                    onRetry: () => ref.invalidate(myPropertiesProvider),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Tenant full name *',
                      border: OutlineInputBorder()),
                  validator: Validators.fullName,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(
                      labelText: 'Tenant email *',
                      hintText: 'The email they will sign in with',
                      border: OutlineInputBorder()),
                  validator: Validators.email,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'Tenant phone (optional)',
                      border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? null
                      : Validators.phone(v),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _rentCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Monthly rent (Rs) *',
                            border: OutlineInputBorder()),
                        validator: (v) {
                          final amount = num.tryParse((v ?? '').trim());
                          if (amount == null || amount <= 0) {
                            return 'Enter rent above 0';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _depositCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Security deposit (Rs) *',
                            border: OutlineInputBorder()),
                        validator: (v) {
                          final amount = num.tryParse((v ?? '').trim());
                          if (amount == null || amount < 0) {
                            return 'Enter 0 or more';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _DateField(
                        label: 'Lease start date *',
                        value: _date(_startDate),
                        onTap: _saving ? null : () => _pickDate(isStart: true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _DateField(
                        label: 'Lease end date (optional)',
                        value:
                            _endDate == null ? 'Select date' : _date(_endDate),
                        onTap: _saving ? null : () => _pickDate(isStart: false),
                        onClear: _endDate == null || _saving
                            ? null
                            : () => setState(() => _endDate = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Invite valid for',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _validDays,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(value: 3, child: Text('3 days')),
                        DropdownMenuItem(value: 7, child: Text('7 days')),
                        DropdownMenuItem(value: 14, child: Text('14 days')),
                        DropdownMenuItem(value: 30, child: Text('30 days')),
                      ],
                      onChanged: _saving
                          ? null
                          : (days) => setState(() => _validDays = days ?? 7),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving || properties.isEmpty
                      ? null
                      : () => _submit(properties),
                  icon: _saving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_outlined),
                  label: Text(_saving ? 'Creating invite…' : 'Create invite'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        suffixIcon: onClear == null
            ? const Icon(Icons.calendar_month_outlined)
            : IconButton(
                tooltip: 'Clear end date',
                icon: const Icon(Icons.clear),
                onPressed: onClear,
              ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(value),
        ),
      ),
    );
  }
}
