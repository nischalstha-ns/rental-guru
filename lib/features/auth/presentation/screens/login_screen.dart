import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/utils/validators.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/theme_mode_provider.dart';
import '../../../../core/widgets/stitch.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../domain/providers/auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _errorMsg;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_form.currentState!.validate()) {
      context.toastWarning('Please fix the highlighted fields and try again.',
          title: 'Check your details');
      return;
    }
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .signIn(_emailCtrl.text.trim(), _passCtrl.text);
      if (!mounted) return;
      if (result.isFailure) {
        final message = result.getFailure().message;
        setState(() => _errorMsg = message);
        context.toastError(message, title: 'Login failed');
        return;
      }
      // Wait for the auth stream to publish the signed-in state (profile
      // included) instead of reading a possibly stale cached value, then
      // land on the dashboard for the user's role. The router redirect
      // does the same on refresh, so navigating here is idempotent.
      final state = await _waitForSignedIn();
      if (!mounted) return;
      if (state == null) {
        const message = 'You are signed in, but we could not load your '
            'account. Please try again.';
        setState(() => _errorMsg = message);
        context.toastError(message, title: 'Account load failed');
        return;
      }
      context.toastSuccess('Welcome back! You are signed in.',
          title: 'Login successful');
      context.go(state.homeRoute);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<AuthState?> _waitForSignedIn() async {
    final current = ref.read(authStateProvider).valueOrNull;
    if (current?.user != null) return current;
    final completer = Completer<AuthState?>();
    final subscription = ref.listenManual(authStateProvider, (_, next) {
      final state = next.valueOrNull;
      if (state?.user != null && !completer.isCompleted) {
        completer.complete(state);
      }
    });
    try {
      return await completer.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => null,
      );
    } finally {
      subscription.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final form = SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                  child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Align(
                                alignment: Alignment.centerRight,
                                child: ThemeModeMenuButton()),
                            Icon(Icons.home_rounded,
                                size: 72, color: theme.colorScheme.primary),
                            const SizedBox(height: 8),
                            Text('Welcome back',
                                style: theme.textTheme.displaySmall
                                    ?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            Text('Your trusted rental platform',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 48),
                            if (_errorMsg != null)
                              Container(
                                  margin: const EdgeInsets.only(bottom: 16),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                      color: theme.colorScheme.errorContainer,
                                      borderRadius: BorderRadius.circular(8)),
                                  child: Text(_errorMsg!,
                                      style: theme.textTheme.bodySmall)),
                            Form(
                                key: _form,
                                child: Column(children: [
                                  TextFormField(
                                      controller: _emailCtrl,
                                      keyboardType: TextInputType.emailAddress,
                                      decoration: const InputDecoration(
                                          labelText: 'Email',
                                          prefixIcon:
                                              Icon(Icons.email_outlined)),
                                      validator: Validators.email),
                                  const SizedBox(height: 16),
                                  TextFormField(
                                      controller: _passCtrl,
                                      obscureText: _obscure,
                                      decoration: InputDecoration(
                                          labelText: 'Password',
                                          prefixIcon:
                                              const Icon(Icons.lock_outline),
                                          suffixIcon: IconButton(
                                              icon: Icon(_obscure
                                                  ? Icons.visibility_off
                                                  : Icons.visibility),
                                              onPressed: () => setState(
                                                  () => _obscure = !_obscure))),
                                      // Required only on login: the
                                      // min-length rule is for new
                                      // passwords (register/reset), and
                                      // must not lock out existing
                                      // accounts with shorter ones.
                                      validator: (v) => (v == null || v.isEmpty)
                                          ? 'Password is required'
                                          : null),
                                ])),
                            const SizedBox(height: 8),
                            Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                    onPressed: () =>
                                        context.push(RouteName.forgotPassword),
                                    child: const Text('Forgot Password?'))),
                            const SizedBox(height: 24),
                            SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: ElevatedButton(
                                    onPressed: _loading ? null : _handleLogin,
                                    child: _loading
                                        ? const SizedBox(
                                            height: 20,
                                            width: 20,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : const Text('Sign In'))),
                            const SizedBox(height: 12),
                            SizedBox(
                                width: double.infinity,
                                height: 50,
                                child: OutlinedButton.icon(
                                  onPressed: _loading
                                      ? null
                                      : () => context.go(RouteName.demoTenant),
                                  icon: const Icon(
                                      Icons.dashboard_customize_outlined),
                                  label: const Text('View Demo Dashboard'),
                                )),
                            const SizedBox(height: 8),
                            Text('Sample data only — no account needed',
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 16),
                            Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text("Don't have an account? "),
                                  TextButton(
                                      onPressed: () =>
                                          context.push(RouteName.register),
                                      child: const Text('Sign Up')),
                                ]),
                          ]))))),
    );
    if (!wide) return Scaffold(body: SafeArea(child: form));
    return Scaffold(
        body: Row(children: [
      Expanded(
          child: Container(
              color: AppColors.navy,
              padding: const EdgeInsets.all(48),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Wordmark(onDark: true),
                    const SizedBox(height: 32),
                    Text('Find home.\nManage rent.\nLive easy.',
                        style: theme.textTheme.displaySmall
                            ?.copyWith(color: Colors.white, height: 1.15)),
                    const SizedBox(height: 16),
                    const Text(
                        'Properties, leases, payments and maintenance for Nepal — one dashboard.',
                        style: TextStyle(
                            color: Color(0xFFBFDBFE),
                            fontSize: 16,
                            height: 1.5)),
                  ]))),
      Expanded(child: SafeArea(child: form)),
    ]));
  }
}
