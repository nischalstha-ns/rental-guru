import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/route_names.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../domain/providers/auth_provider.dart';
import '../../domain/repositories/auth_repository.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _obscureConfirm = true;
  bool _loading = false;
  String? _errorMsg;
  String? _confirmationEmail;
  String _selectedRole = 'tenant';
  bool _termsAccepted = false;
  final roles = ['tenant', 'landlord', 'property_manager'];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (!_form.currentState!.validate()) {
      context.toastWarning('Please fix the highlighted fields and try again.',
          title: 'Check your details');
      return;
    }
    if (!_termsAccepted) {
      const message = 'Please accept the terms and privacy policy.';
      setState(() => _errorMsg = message);
      context.toastWarning(message, title: 'Terms not accepted');
      return;
    }
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final email = _emailCtrl.text.trim();
      final result = await ref.read(authRepositoryProvider).signUp(
          fullName: _nameCtrl.text.trim(),
          email: email,
          phone: _phoneCtrl.text.trim(),
          password: _passCtrl.text,
          confirmPassword: _confirmCtrl.text,
          role: _selectedRole);
      if (!mounted) return;
      if (result.isFailure) {
        final message = result.getFailure().message;
        setState(() => _errorMsg = message);
        context.toastError(message, title: 'Registration failed');
        return;
      }
      switch (result.getSuccess()) {
        case SignUpOutcome.confirmationRequired:
          // No session yet: show the check-your-email screen instead of
          // navigating to a dashboard the router would bounce off.
          setState(() => _confirmationEmail = email);
          context.toastInfo(
              'We sent a confirmation link to $email. Open it to confirm '
              'your account, then sign in.',
              title: 'Check your email');
        case SignUpOutcome.signedIn:
          // Wait for the auth stream, then land on this role's dashboard.
          // (The router redirect on refresh does the same.)
          final state = await _waitForSignedIn();
          if (!mounted) return;
          context.toastSuccess('Your account is ready. Welcome to Rent Guru!',
              title: 'Registration successful');
          context.go(state?.homeRoute ?? RouteName.dashboard);
      }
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
    if (_confirmationEmail != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Check Your Email')),
        body: SafeArea(
            child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.mark_email_read_outlined,
                    size: 72, color: theme.colorScheme.primary),
                const SizedBox(height: 24),
                Text('Check your email',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall),
                const SizedBox(height: 12),
                Text(
                  'We sent a confirmation link to $_confirmationEmail. '
                  'Open it to confirm your account, then sign in.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: () => context.go(RouteName.login),
                  child: const Text('Back to Sign In'),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => setState(() => _confirmationEmail = null),
                  child: const Text('Use a different email'),
                ),
              ]),
        )),
      );
    }
    return Scaffold(
        appBar:
            AppBar(title: const Text('Create Account'), leading: BackButton()),
        body: SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Form(
                  key: _form,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_errorMsg != null)
                          Container(
                              margin: const EdgeInsets.only(bottom: 16),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                  color: theme.colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(8)),
                              child: Text(_errorMsg!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onErrorContainer))),
                        TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Full Name',
                                prefixIcon: Icon(Icons.person_outline)),
                            validator: Validators.fullName),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined)),
                            validator: Validators.email),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                                labelText: 'Phone Number',
                                prefixIcon: Icon(Icons.phone_outlined)),
                            validator: Validators.phone),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: _passCtrl,
                            obscureText: _obscure,
                            decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                    icon: Icon(_obscure
                                        ? Icons.visibility_off
                                        : Icons.visibility),
                                    onPressed: () =>
                                        setState(() => _obscure = !_obscure))),
                            validator: Validators.password),
                        const SizedBox(height: 16),
                        TextFormField(
                            controller: _confirmCtrl,
                            obscureText: _obscureConfirm,
                            decoration: InputDecoration(
                                labelText: 'Confirm Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                    icon: Icon(_obscureConfirm
                                        ? Icons.visibility_off
                                        : Icons.visibility),
                                    onPressed: () => setState(() =>
                                        _obscureConfirm = !_obscureConfirm))),
                            validator: (v) => v != _passCtrl.text
                                ? 'Passwords do not match'
                                : null),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                            initialValue: _selectedRole,
                            decoration:
                                const InputDecoration(labelText: 'Role'),
                            items: roles
                                .map((r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(
                                        r.replaceAll('_', ' ').capitalize())))
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedRole = v!)),
                        const SizedBox(height: 16),
                        Row(children: [
                          Checkbox(
                              value: _termsAccepted,
                              onChanged: (v) =>
                                  setState(() => _termsAccepted = v ?? false)),
                          Expanded(
                              child: Text(
                                  'I agree to the Terms of Service and Privacy Policy',
                                  style: theme.textTheme.bodySmall))
                        ]),
                        const SizedBox(height: 24),
                        ElevatedButton(
                            onPressed: _loading ? null : _handleRegister,
                            child: _loading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : const Text('Create Account')),
                        const SizedBox(height: 16),
                        Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text('Already have an account? '),
                              TextButton(
                                  onPressed: () => context.canPop()
                                      ? context.pop()
                                      : context.go(RouteName.login),
                                  child: const Text('Sign In'))
                            ]),
                      ]))),
        ));
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
