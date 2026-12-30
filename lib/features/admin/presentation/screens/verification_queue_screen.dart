import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/stitch.dart';
import '../../../profile/data/models/profile_model.dart';
import '../../domain/admin_repository.dart';
import 'admin_common.dart';

Future<void> reviewIdentityAction(BuildContext context, WidgetRef ref,
    ProfileModel user, bool approve) async {
  String? reason;
  if (!approve) {
    reason = await askRejectionReason(context, 'this identity');
    if (reason == null || !context.mounted) return;
  }
  final result = await ref.read(adminRepositoryProvider).reviewIdentity(
      userId: user.id, approve: approve, rejectionReason: reason);
  if (!context.mounted) return;
  result.fold(
    (l) => context.toastError(ErrorMapper.friendly(l),
        title: 'Could not update identity'),
    (_) {
      ref.invalidate(pendingIdentitiesProvider);
      ref.invalidate(identityDocumentsProvider(user.id));
      ref.invalidate(adminUsersProvider);
      context.toastSuccess(
          approve
              ? 'Identity approved for ${user.fullName}.'
              : 'Identity rejected. The user can see the reason and re-upload.',
          title: 'Identity ${approve ? 'approved' : 'rejected'}');
    },
  );
}

/// Admin identity verification queue (audit §3.1/§3.2: previously a stub,
/// so uploaded documents could never be approved in-app).
class VerificationQueueScreen extends ConsumerWidget {
  const VerificationQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingIdentitiesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Verification Queue')),
      body: pending.when(
        data: (items) => RefreshIndicator(
          onRefresh: () async => ref.refresh(pendingIdentitiesProvider.future),
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.verified_user_outlined, size: 48),
                    SizedBox(height: 16),
                    Text('No identities waiting for review.',
                        textAlign: TextAlign.center),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final u = items[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(
                                        u.fullName.isEmpty ? u.id : u.fullName,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium)),
                                StatusPill(u.verificationStatus),
                              ]),
                              Text(
                                  'Role: ${u.role} · Phone: ${u.phone ?? '—'}'),
                              const SizedBox(height: 12),
                              ApproveRejectButtons(
                                onApprove: () =>
                                    reviewIdentityAction(context, ref, u, true),
                                onReject: () => reviewIdentityAction(
                                    context, ref, u, false),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => context.push(RouteName
                                      .verificationReview
                                      .replaceFirst(':id', u.id)),
                                  child: const Text('Documents'),
                                ),
                              ),
                            ]),
                      ),
                    );
                  },
                ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(pendingIdentitiesProvider)),
      ),
    );
  }
}

/// One user's submitted documents (`/admin/verifications/:id`, id = user).
class VerificationReviewScreen extends ConsumerWidget {
  const VerificationReviewScreen({super.key, required this.userId});
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docs = ref.watch(identityDocumentsProvider(userId));
    final user = ref.watch(identityProfileProvider(userId)).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Identity Review')),
      body: docs.when(
        data: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          Text(user?.fullName.isNotEmpty == true ? user!.fullName : userId,
              style: Theme.of(context).textTheme.headlineSmall),
          if (user != null) ...[
            const SizedBox(height: 8),
            StatusPill(user.verificationStatus),
            Text('Role: ${user.role} · Phone: ${user.phone ?? '—'}'),
          ],
          const SizedBox(height: 16),
          if (items.isEmpty)
            const Text('No documents uploaded by this user.')
          else
            for (final d in items)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(d.documentType.replaceAll('_', ' ')),
                  subtitle: Text(
                      '${d.verificationStatus} · ${d.mimeType} · ${(d.fileSize / 1024).toStringAsFixed(0)} KB\n${d.filePath}'),
                  isThreeLine: true,
                ),
              ),
          const SizedBox(height: 20),
          if (user != null)
            ApproveRejectButtons(
              onApprove: () => reviewIdentityAction(context, ref, user, true),
              onReject: () => reviewIdentityAction(context, ref, user, false),
            ),
        ]),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(identityDocumentsProvider(userId))),
      ),
    );
  }
}
