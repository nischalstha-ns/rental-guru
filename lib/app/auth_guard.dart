import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/domain/providers/auth_provider.dart';

/// Client-side role gate. Server RLS remains the real security boundary.
class RoleGuard extends ConsumerWidget {
  final String requiredRole;
  final Widget child;
  const RoleGuard({super.key, required this.requiredRole, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(authStateProvider).when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, __) => const Scaffold(
              body: Center(
                  child: Text('Could not verify your account. '
                      'Please sign in again.'))),
          data: (state) {
            if (state.user == null) {
              return const Scaffold(
                  body: Center(child: Text('Please sign in.')));
            }
            if (state.role == requiredRole || state.role == 'admin') {
              return child;
            }
            // If the profile could not be loaded, say so plainly instead
            // of implying the user's role is wrong.
            final message = state.profileError ??
                'This area is not available for your account role.';
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(message, textAlign: TextAlign.center),
                ),
              ),
            );
          },
        );
  }
}
