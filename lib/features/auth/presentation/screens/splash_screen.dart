import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../domain/providers/auth_provider.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});
  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: const Duration(seconds: 2));
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _controller.forward();
    unawaited(_navigate());
  }

  Future<void> _navigate() async {
    // Wait for both the splash animation and the first auth state
    // (initial session + profile). The auth stream never throws —
    // profile problems arrive as AuthState.profileError — and the
    // timeout guarantees we never sit on the splash screen forever.
    final results = await Future.wait<Object?>([
      Future<void>.delayed(const Duration(milliseconds: 1800)),
      ref
          .read(authStateProvider.future)
          .then<AuthState?>((state) => state)
          .timeout(const Duration(seconds: 15), onTimeout: () => null)
          .then<Object?>((state) => state, onError: (_) => null),
    ]);
    if (!mounted) return;
    final state = results[1] as AuthState?;
    // homeRoute covers signed-out (login), password recovery
    // (reset-password), suspended (account-status) and role dashboards.
    // If auth somehow did not resolve, go to login; the router redirect
    // will bounce to the right home once the auth state arrives.
    context.go(state?.homeRoute ?? RouteName.login);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FadeTransition(
        opacity: _fade,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.home_rounded,
                  size: 80, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text('Rent Guru',
                  style: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }
}
