import 'package:flutter/material.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/codes/user_code.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile'), actions: [
        IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(RouteName.settings)),
      ]),
      body: state.when(
        data: (d) {
          if (d.user == null) {
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Sign in to view your profile'),
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: () => context.go(RouteName.login),
                  child: const Text('Sign In'))
            ]));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  CircleAvatar(
                      radius: 32,
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      child: Icon(Icons.person,
                          size: 32,
                          color: Theme.of(context)
                              .colorScheme
                              .onPrimaryContainer)),
                  const SizedBox(width: 16),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(d.role?.capitalize() ?? 'User',
                            style: Theme.of(context).textTheme.titleLarge),
                        Text(d.user!.email ?? '',
                            style: Theme.of(context).textTheme.bodyMedium),
                        _statusChip(
                            context,
                            d.verificationStatus ??
                                AppConstants.verificationStatusNotSubmitted),
                      ])),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.qr_code_2),
                title: const Text('My unique code'),
                subtitle:
                    Text('Share this code so your landlord can connect you.\n'
                        '${d.userCode ?? ''}'),
                isThreeLine: true,
                trailing: d.userCode == null ? null : CodeChip(d.userCode!),
              ),
            ),
            ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit Profile'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(RouteName.editProfile)),
            ListTile(
                leading: const Icon(Icons.verified_user),
                title: const Text('Verification Status'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(RouteName.verificationStatus)),
            ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Security'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showDialog(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                            title: const Text('Security'),
                            content: const Text(
                                'To change your password, we will email you a secure reset link.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dialogContext),
                                  child: const Text('Cancel')),
                              FilledButton(
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    context.push(RouteName.forgotPassword);
                                  },
                                  child: const Text('Email reset link'))
                            ]))),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                try {
                  await ref.read(authRepositoryProvider).signOut();
                  AppToast.success('You have been signed out.',
                      title: 'Signed out');
                  if (context.mounted) context.go(RouteName.login);
                } catch (e) {
                  AppToast.error(ErrorMapper.friendly(e),
                      title: 'Sign out failed');
                }
              },
              icon: const Icon(Icons.logout),
              label: const Text('Sign Out'),
              style: FilledButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                  backgroundColor:
                      Theme.of(context).colorScheme.errorContainer),
            ),
          ]);
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(authStateProvider)),
      ),
    );
  }

  Widget _statusChip(BuildContext ctx, String status) {
    final color = switch (status) {
      AppConstants.verificationStatusApproved => AppColors.green,
      AppConstants.verificationStatusPending => AppColors.amber,
      _ => Theme.of(ctx).colorScheme.onSurfaceVariant,
    };
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12)),
      child: Text(status.replaceAll('_', ' ').capitalize(),
          style: TextStyle(color: color, fontSize: 12)),
    );
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
