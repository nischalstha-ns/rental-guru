import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/stitch.dart';
import '../../../profile/data/models/profile_model.dart';
import '../../domain/admin_repository.dart';

/// Admin user management, role assignment (`/admin/roles`) and suspended
/// accounts (`/admin/suspended`) — real profile rows with working
/// suspend/reactivate and role changes (audit §3.1).
class UserManagementScreen extends ConsumerWidget {
  const UserManagementScreen({super.key, this.suspendedOnly = false});
  final bool suspendedOnly;

  Future<void> _setStatus(BuildContext context, WidgetRef ref,
      ProfileModel user, String status) async {
    final result = await ref
        .read(adminRepositoryProvider)
        .setAccountStatus(user.id, status);
    if (!context.mounted) return;
    result.fold(
      (l) => context.toastError(ErrorMapper.friendly(l),
          title: 'Could not update account'),
      (_) {
        ref.invalidate(adminUsersProvider);
        ref.invalidate(suspendedUsersProvider);
        context.toastSuccess(
            status == 'active'
                ? '${user.fullName} reactivated.'
                : '${user.fullName} marked $status.',
            title: 'Account updated');
      },
    );
  }

  Future<void> _setRole(BuildContext context, WidgetRef ref, ProfileModel user,
      String role) async {
    final result =
        await ref.read(adminRepositoryProvider).setRole(user.id, role);
    if (!context.mounted) return;
    result.fold(
      (l) => context.toastError(ErrorMapper.friendly(l),
          title: 'Role not changed'),
      (_) {
        ref.invalidate(adminUsersProvider);
        context.toastSuccess('${user.fullName} is now $role.',
            title: 'Role updated');
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = suspendedOnly
        ? ref.watch(suspendedUsersProvider)
        : ref.watch(adminUsersProvider);
    return Scaffold(
      appBar: AppBar(
          title:
              Text(suspendedOnly ? 'Suspended Accounts' : 'User Management')),
      body: users.when(
        data: (items) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(adminUsersProvider);
            ref.invalidate(suspendedUsersProvider);
          },
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 100),
                    const Icon(Icons.people_outline, size: 48),
                    const SizedBox(height: 16),
                    Text(
                        suspendedOnly
                            ? 'No suspended accounts.'
                            : 'No users found.',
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
                                StatusPill(u.accountStatus),
                              ]),
                              Text(
                                  'Role: ${u.role} · Identity: ${u.verificationStatus} · Phone: ${u.phone ?? '—'}'),
                              const SizedBox(height: 8),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                if (u.accountStatus != 'active')
                                  FilledButton(
                                      onPressed: () =>
                                          _setStatus(context, ref, u, 'active'),
                                      child: const Text('Reactivate'))
                                else
                                  OutlinedButton(
                                      onPressed: () => _setStatus(
                                          context, ref, u, 'suspended'),
                                      child: const Text('Suspend')),
                                PopupMenuButton<String>(
                                  tooltip: 'Change role',
                                  onSelected: (role) =>
                                      _setRole(context, ref, u, role),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                        value: 'tenant', child: Text('Tenant')),
                                    PopupMenuItem(
                                        value: 'landlord',
                                        child: Text('Landlord')),
                                    PopupMenuItem(
                                        value: 'property_manager',
                                        child: Text('Property manager')),
                                    PopupMenuItem(
                                        value: 'admin', child: Text('Admin')),
                                  ],
                                  child: const Chip(
                                      avatar:
                                          Icon(Icons.badge_outlined, size: 18),
                                      label: Text('Change role')),
                                ),
                              ]),
                            ]),
                      ),
                    );
                  },
                ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e, onRetry: () {
          ref.invalidate(adminUsersProvider);
          ref.invalidate(suspendedUsersProvider);
        }),
      ),
    );
  }
}
