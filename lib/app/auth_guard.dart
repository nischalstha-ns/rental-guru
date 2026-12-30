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
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, __) => const Scaffold(body: Center(child: Text('Could not verify your account.'))),
          data: (state) {
            if (state.user == null) return const Scaffold(body: Center(child: Text('Please sign in.')));
            if (state.role == requiredRole || state.role == 'admin') return child;
            return const Scaffold(body: Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This area is not available for your account role.'))));
          },
        );
  }
}
