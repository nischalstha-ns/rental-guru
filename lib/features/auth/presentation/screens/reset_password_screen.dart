import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../domain/providers/auth_provider.dart';

/// Set a new password from a password-recovery session (the link in the
/// reset email lands here via `/#/reset-password` and Supabase emits a
/// passwordRecovery auth event). Without a session there is nothing to
/// update, so we say so plainly instead of failing on submit.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});
  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;
  bool _success = false;
  bool _invalidLinkToastShown = false;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!_form.currentState!.validate()) {
      context.toastWarning('Please fix the highlighted fields and try again.',
          title: 'Check your details');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result =
          await ref.read(authRepositoryProvider).updatePassword(_passCtrl.text);
      if (!mounted) return;
      if (result.isFailure) {
        final message = result.getFailure().message;
        setState(() => _error = message);
        context.toastError(message, title: 'Password update failed');
        return;
      }
      // End the recovery session so the user signs in fresh with the new
      // password (and the router stops forcing this screen).
      try {
        await ref.read(authRepositoryProvider).signOut();
      } catch (_) {
        // Password was still updated; signing in again will sort it out.
      }
      if (!mounted) return;
      setState(() => _success = true);
      context.toastSuccess('Sign in with your new password.',
          title: 'Password updated');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authAsync = ref.watch(authStateProvider);
    final authState = authAsync.valueOrNull;

    Widget body;
    if (_success) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.check_circle, size: 64, color: theme.colorScheme.primary),
        const SizedBox(height: 16),
        Text('Password updated!', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('Sign in with your new password.',
            style: theme.textTheme.bodyMedium),
        const SizedBox(height: 32),
        SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
                onPressed: () => context.go(RouteName.login),
                child: const Text('Sign In'))),
      ]);
    } else if (authState == null && !authAsync.hasError) {
      body = const Center(child: CircularProgressIndicator());
    } else if (authState?.user == null) {
      // Popup once (guarded, so rebuilds cannot spam it); the inline
      // explanation below stays as well.
      if (!_invalidLinkToastShown) {
        _invalidLinkToastShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            AppToast.warning(
                'This reset link is invalid or has expired. Request a new '
                'password reset link and try again.',
                title: 'Reset link expired');
          }
        });
      }
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.link_off, size: 64, color: theme.colorScheme.error),
        const SizedBox(height: 16),
        Text('This reset link is invalid or has expired.',
            textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('Request a new password reset link and try again.',
            textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 32),
        SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
                onPressed: () => context.go(RouteName.forgotPassword),
                child: const Text('Request New Link'))),
        const SizedBox(height: 12),
        TextButton(
            onPressed: () => context.go(RouteName.login),
            child: const Text('Back to Sign In')),
      ]);
    } else {
      body = Form(
          key: _form,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (_error != null)
              Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8)),
                  child: Text(_error!, style: theme.textTheme.bodySmall)),
            TextFormField(
                controller: _passCtrl,
                obscureText: _obscure,
                decoration: InputDecoration(
                    labelText: 'New Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                        icon: Icon(
                            _obscure ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _obscure = !_obscure))),
                validator: (v) =>
                    (v == null || v.length < 8) ? 'Min 8 characters' : null),
            const SizedBox(height: 16),
            TextFormField(
                controller: _confirmCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'Confirm New Password',
                    prefixIcon: Icon(Icons.lock_outline)),
                validator: (v) =>
                    v != _passCtrl.text ? 'Passwords do not match' : null),
            const SizedBox(height: 32),
            SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                    onPressed: _loading ? null : _handleSubmit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Update Password'))),
          ]));
    }

    return Scaffold(
      // No back button: during password recovery the router keeps the
      // user here until the password is reset or they sign out.
      appBar: AppBar(
          title: const Text('New Password'), automaticallyImplyLeading: false),
      body: SafeArea(
          child: Padding(padding: const EdgeInsets.all(24), child: body)),
    );
  }
}
