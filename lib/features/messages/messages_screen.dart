import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router/route_names.dart';
import '../../app/theme/app_theme.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/error_view.dart';

/// One row of the `messages` table:
/// (sender_id, recipient_id, body, is_read, created_at) plus `id`.
/// [otherPartyName] is filled in best-effort from `profiles.full_name`.
class AppMessage {
  final String? id;
  final String senderId;
  final String recipientId;
  final String body;
  final bool isRead;
  final DateTime? createdAt;
  final String? otherPartyName;

  const AppMessage({
    this.id,
    required this.senderId,
    required this.recipientId,
    required this.body,
    required this.isRead,
    this.createdAt,
    this.otherPartyName,
  });

  factory AppMessage.fromJson(Map<String, dynamic> j) => AppMessage(
        id: j['id']?.toString(),
        senderId: (j['sender_id'] ?? '').toString(),
        recipientId: (j['recipient_id'] ?? '').toString(),
        body: (j['body'] as String?) ?? '',
        isRead: j['is_read'] == true,
        createdAt: j['created_at'] == null
            ? null
            : DateTime.tryParse(j['created_at'].toString()),
      );

  AppMessage copyWith({bool? isRead, String? otherPartyName}) => AppMessage(
        id: id,
        senderId: senderId,
        recipientId: recipientId,
        body: body,
        isRead: isRead ?? this.isRead,
        createdAt: createdAt,
        otherPartyName: otherPartyName ?? this.otherPartyName,
      );

  bool isIncomingFor(String uid) => recipientId == uid;
  String otherPartyIdFor(String uid) =>
      isIncomingFor(uid) ? senderId : recipientId;
  bool isUnreadFor(String uid) => isIncomingFor(uid) && !isRead;
}

class MessagesResult {
  final List<AppMessage> items;

  /// True when `messages` does not exist yet: show the setup message
  /// instead of an error (same pattern as notifications).
  final bool setupIncomplete;

  const MessagesResult(this.items, {this.setupIncomplete = false});
}

/// Messages sent or received by the signed-in user, newest first, with
/// the other party's name resolved best-effort from `profiles`.
final messagesProvider =
    FutureProvider.autoDispose<MessagesResult>((ref) async {
  final uid = SupabaseService.currentUser?.id;
  if (uid == null) return const MessagesResult([]);
  try {
    final data = await SupabaseService.client
        .from('messages')
        .select()
        .or('sender_id.eq.$uid,recipient_id.eq.$uid')
        .order('created_at', ascending: false)
        .limit(100);
    var items = (data as List)
        .map((j) => AppMessage.fromJson(Map<String, dynamic>.from(j as Map)))
        .toList();
    // Best-effort names; RLS may hide other profiles, then short ids show.
    try {
      final ids = items.map((m) => m.otherPartyIdFor(uid)).toSet().toList();
      if (ids.isNotEmpty) {
        final profiles = await SupabaseService.client
            .from('profiles')
            .select('id, full_name')
            .inFilter('id', ids);
        final names = <String, String>{};
        for (final row in profiles as List) {
          final map = Map<String, dynamic>.from(row as Map);
          final name = (map['full_name'] as String?)?.trim() ?? '';
          if (name.isNotEmpty) names[map['id'].toString()] = name;
        }
        items = [
          for (final m in items)
            m.copyWith(otherPartyName: names[m.otherPartyIdFor(uid)]),
        ];
      }
    } catch (_) {
      // Names are optional decoration; the messages still show.
    }
    return MessagesResult(items);
  } catch (e) {
    if (ErrorMapper.isMissingTable(e)) {
      return const MessagesResult([], setupIncomplete: true);
    }
    rethrow;
  }
});

String _shortId(String id) => id.length <= 8 ? id : '${id.substring(0, 8)}…';

String _when(DateTime? d) {
  if (d == null) return '';
  final local = d.toLocal();
  final date = '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
  final time = '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
  return '$date $time';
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

/// In-app messages between landlord and tenant: list, mark read, reply
/// to the other party.
class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  Future<void> _markRead(
    WidgetRef ref, {
    AppMessage? message,
    bool silent = false,
  }) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) return;
    try {
      var query = SupabaseService.client
          .from('messages')
          .update({'is_read': true})
          .eq('recipient_id', uid)
          .eq('is_read', false);
      if (message?.id != null) {
        query = query.eq('id', message!.id!);
      }
      await query;
      ref.invalidate(messagesProvider);
      if (!silent) {
        AppToast.success(
          message == null
              ? 'All messages marked as read.'
              : 'Message marked as read.',
          title: 'Marked as read',
        );
      }
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: 'Could not mark as read');
    }
  }

  Future<void> _reply(
    BuildContext context,
    WidgetRef ref, {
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
              hintText: 'Write your reply…',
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
                        ref.invalidate(messagesProvider);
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = SupabaseService.currentUser?.id;
    final messages = ref.watch(messagesProvider);
    final unreadCount = uid == null
        ? 0
        : (messages.valueOrNull?.items
                .where((m) => m.isUnreadFor(uid))
                .length ??
            0);

    return Scaffold(
      appBar: AppBar(
        title:
            Text(unreadCount > 0 ? 'Messages ($unreadCount new)' : 'Messages'),
        actions: [
          TextButton(
            onPressed:
                uid == null || unreadCount == 0 ? null : () => _markRead(ref),
            child: const Text('Mark all read'),
          ),
        ],
      ),
      body: uid == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.message_outlined, size: 48),
                  const SizedBox(height: 16),
                  const Text('Sign in to view your messages'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => context.go(RouteName.login),
                    child: const Text('Sign In'),
                  ),
                ],
              ),
            )
          : messages.when(
              data: (result) {
                if (result.items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async => ref.refresh(messagesProvider.future),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 120),
                        const Icon(Icons.message_outlined, size: 48),
                        const SizedBox(height: 16),
                        const Text('No messages yet',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            'Messages between you and your landlord or '
                            'tenant will appear here.',
                            textAlign: TextAlign.center,
                          ),
                        ),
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
                  onRefresh: () async => ref.refresh(messagesProvider.future),
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: result.items.length,
                    itemBuilder: (_, i) {
                      final message = result.items[i];
                      final incoming = message.isIncomingFor(uid);
                      final unread = message.isUnreadFor(uid);
                      final otherId = message.otherPartyIdFor(uid);
                      final otherName =
                          message.otherPartyName ?? 'User ${_shortId(otherId)}';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    child: Text(otherName.isEmpty
                                        ? '?'
                                        : otherName[0].toUpperCase()),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          incoming
                                              ? otherName
                                              : 'To $otherName',
                                          style: TextStyle(
                                            fontWeight: unread
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          [
                                            incoming ? 'Received' : 'Sent',
                                            if (message.createdAt != null)
                                              _when(message.createdAt),
                                          ].join(' · '),
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (unread)
                                    const Icon(Icons.circle,
                                        size: 10, color: AppColors.navy),
                                ],
                              ),
                              const SizedBox(height: 10),
                              SelectableText(
                                message.body,
                                style: TextStyle(
                                    fontWeight: unread
                                        ? FontWeight.w600
                                        : FontWeight.normal),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (unread)
                                    TextButton.icon(
                                      onPressed: () =>
                                          _markRead(ref, message: message),
                                      icon: const Icon(
                                          Icons.mark_email_read_outlined),
                                      label: const Text('Mark read'),
                                    ),
                                  TextButton.icon(
                                    onPressed: () async {
                                      // Replying implies it was read.
                                      if (unread) {
                                        await _markRead(ref,
                                            message: message, silent: true);
                                      }
                                      if (context.mounted) {
                                        await _reply(
                                          context,
                                          ref,
                                          recipientId: otherId,
                                          recipientName: otherName,
                                        );
                                      }
                                    },
                                    icon: const Icon(Icons.reply_outlined),
                                    label: const Text('Reply'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView.fromError(e,
                  onRetry: () => ref.invalidate(messagesProvider)),
            ),
    );
  }
}
