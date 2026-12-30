import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../domain/providers/auth_provider.dart';

class AccountStatusScreen extends ConsumerStatefulWidget {
  const AccountStatusScreen({super.key});
  @override
  ConsumerState<AccountStatusScreen> createState() =>
      _AccountStatusScreenState();
}

class _AccountStatusScreenState extends ConsumerState<AccountStatusScreen> {
  @override
  void initState() {
    super.initState();
    // Popup once on arrival; the inline explanation stays too.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppToast.warning(
            'Your account has been temporarily suspended. Please contact '
            'support for assistance.',
            title: 'Account suspended');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingReview =
        ref.watch(authStateProvider).valueOrNull?.accountStatus ==
            'pending_review';
    return Scaffold(
      appBar: AppBar(
          title: const Text('Account Status'),
          backgroundColor: theme.colorScheme.errorContainer),
      body: SafeArea(
          child: Center(
              child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.block, size: 72, color: theme.colorScheme.error),
                    const SizedBox(height: 16),
                    Text(
                        pendingReview
                            ? 'Account Under Review'
                            : 'Account Suspended',
                        style: theme.textTheme.headlineSmall
                            ?.copyWith(color: theme.colorScheme.error)),
                    const SizedBox(height: 8),
                    Text(
                        pendingReview
                            ? 'Your account is waiting for admin review. You will get full access once it is approved.'
                            : 'Your account has been temporarily suspended. Please contact support for assistance.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 32),
                    FilledButton(
                        onPressed: () async {
                          try {
                            await ref.read(authRepositoryProvider).signOut();
                            AppToast.success('You have been signed out.',
                                title: 'Signed out');
                          } catch (e) {
                            // Router still sends the user to login, as
                            // before; the popup says sign-out failed.
                            AppToast.error(ErrorMapper.friendly(e),
                                title: 'Sign out failed');
                          }
                          if (context.mounted) context.go(RouteName.login);
                        },
                        child: const Text('Sign Out')),
                  ])))),
    );
  }
}
