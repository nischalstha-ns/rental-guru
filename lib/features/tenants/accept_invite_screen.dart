import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../app/router/route_names.dart';
import '../../app/theme/app_theme.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import '../../core/widgets/app_toast.dart';
import '../auth/domain/providers/auth_provider.dart';

/// Extracts the invite code from raw input: a bare code, or a pasted
/// invite link (`.../#/accept-invite?code=XXXX`). Whitespace typed or
/// pasted around/inside the code is removed; case is preserved because
/// the token match is exact.
String extractInviteCode(String input) {
  var text = input.trim();
  if (text.contains('code=')) {
    final uri = Uri.tryParse(text);
    final fromQuery = uri?.queryParameters['code'];
    if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery.trim();
    // Hash-routed links keep the query inside the fragment.
    final fragment = uri?.fragment ?? '';
    final fragmentUri = Uri.tryParse(fragment);
    final fromFragment = fragmentUri?.queryParameters['code'];
    if (fromFragment != null && fromFragment.isNotEmpty) {
      return fromFragment.trim();
    }
    final match = RegExp(r'code=([^&\s]+)').firstMatch(text);
    if (match != null) text = Uri.decodeComponent(match.group(1)!);
  }
  return text.replaceAll(RegExp(r'\s+'), '');
}

/// Tenant screen to accept a landlord's invite: enter/paste the invite
/// code (or arrive via `/accept-invite?code=...`, passed as [initialCode]
/// by the router), call the `accept_tenant_invite(p_token)` RPC, then go
/// to the dashboard on success.
class AcceptInviteScreen extends ConsumerStatefulWidget {
  final String? initialCode;

  const AcceptInviteScreen({super.key, this.initialCode});

  @override
  ConsumerState<AcceptInviteScreen> createState() => _AcceptInviteScreenState();
}

class _AcceptInviteScreenState extends ConsumerState<AcceptInviteScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _codeCtrl;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController(
        text: widget.initialCode == null
            ? ''
            : extractInviteCode(widget.initialCode!));
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        AppToast.warning('Clipboard is empty. Copy the invite code first.',
            title: 'Nothing to paste');
        return;
      }
      setState(() => _codeCtrl.text = extractInviteCode(text));
      AppToast.success('Invite code pasted.', title: 'Pasted');
    } catch (_) {
      AppToast.error('Could not read the clipboard. Type the code instead.',
          title: 'Paste failed');
    }
  }

  /// Plain-language message for an RPC failure. The RPC is expected to
  /// RAISE plain messages such as "Invite expired" / "Invite not found",
  /// which are shown as-is; technical errors go through [ErrorMapper].
  String _friendlyRpcError(Object e) {
    if (e is PostgrestException) {
      if (e.code == 'PGRST202' || // function not in schema cache
          e.code == '42883' || // undefined_function
          ErrorMapper.isMissingTable(e)) {
        return ErrorMapper.databaseSetupMessage;
      }
      final message = e.message.trim();
      final lower = message.toLowerCase();
      const technical = [
        'postgrest',
        'relation "',
        'does not exist',
        'violates',
        'duplicate key',
        'null value',
        'invalid input syntax',
        'permission denied',
        'row-level security',
      ];
      if (message.isNotEmpty &&
          message.length <= 200 &&
          !technical.any(lower.contains)) {
        return message;
      }
    }
    return ErrorMapper.friendly(e);
  }

  /// Interprets the RPC result, which may be void/null, a bool, or a map
  /// such as `{success: true, ...}` / `{error: '...'}`.
  /// Returns an error message, or null on success.
  String? _resultError(Object? result) {
    if (result == null) return null;
    if (result is bool) {
      return result
          ? null
          : 'This invite could not be accepted. It may be expired, '
              'cancelled, or already used.';
    }
    if (result is Map) {
      final error = result['error'] ?? result['message'];
      if (result['success'] == false) {
        return error is String && error.trim().isNotEmpty
            ? error.trim()
            : 'This invite could not be accepted. It may be expired, '
                'cancelled, or already used.';
      }
      if (result['error'] is String &&
          (result['error'] as String).trim().isNotEmpty) {
        return (result['error'] as String).trim();
      }
      return null;
    }
    if (result is List && result.isNotEmpty) {
      return _resultError(result.first);
    }
    return null;
  }

  Future<void> _showErrorPopup(String message) {
    AppToast.error(message, title: 'Could not accept invite');
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.error_outline, color: AppColors.red, size: 36),
        title: const Text('Could not accept invite'),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      AppToast.warning('Please enter your invite code.',
          title: 'Code required');
      return;
    }
    final code = extractInviteCode(_codeCtrl.text);
    if (SupabaseService.currentUser == null) {
      const message =
          'Please sign in with the email your landlord invited, then '
          'enter the code again.';
      setState(() => _error = message);
      AppToast.warning(message, title: 'Sign in first');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await SupabaseService.client
          .rpc('accept_tenant_invite', params: {'p_token': code});
      if (!mounted) return;
      final resultError = _resultError(result);
      if (resultError != null) {
        setState(() {
          _submitting = false;
          _error = resultError;
        });
        await _showErrorPopup(resultError);
        return;
      }
      setState(() => _submitting = false);
      // The RPC may have changed the profile role to tenant; refetch it
      // so the shell/dashboard match the new role.
      ref.invalidate(authStateProvider);
      AppToast.success(
          'Invite accepted. Welcome! Your lease is now active on your '
          'dashboard.',
          title: 'Invite accepted');
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.check_circle_outline,
              color: AppColors.green, size: 40),
          title: const Text('Invite accepted'),
          content: const Text(
              'You are now a tenant for this property. Your lease, rent '
              'and payments are available on your dashboard.'),
          actions: [
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                context.go(RouteName.dashboard);
              },
              icon: const Icon(Icons.dashboard_outlined),
              label: const Text('Go to Dashboard'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final message = _friendlyRpcError(e);
      setState(() {
        _submitting = false;
        _error = message;
      });
      await _showErrorPopup(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = SupabaseService.currentUser != null;
    final email = SupabaseService.currentUser?.email;
    return Scaffold(
      appBar: AppBar(title: const Text('Accept Tenant Invite')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.mark_email_read_outlined,
                    size: 56, color: AppColors.navy),
                const SizedBox(height: 16),
                Text('Join your rented property',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Your landlord sent you an invite code or link. Sign in '
                  'with the invited email, enter the code below, and your '
                  'lease will be set up for you.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                if (!signedIn) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('You are not signed in. Sign in (or '
                            'create an account) with the email your '
                            'landlord invited, then come back and enter '
                            'the code.'),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () => context.go(RouteName.login),
                          icon: const Icon(Icons.login),
                          label: const Text('Sign In'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else if (email != null) ...[
                  Text('Signed in as $email',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                ],
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!),
                  ),
                  const SizedBox(height: 16),
                ],
                TextFormField(
                  controller: _codeCtrl,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) {
                    if (!_submitting) _submit();
                  },
                  style: const TextStyle(fontSize: 18, letterSpacing: 2),
                  decoration: InputDecoration(
                    labelText: 'Invite code *',
                    hintText: 'e.g. K7M2PX9Q4A',
                    helperText: 'You can also paste the full invite link.',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: 'Paste code',
                      icon: const Icon(Icons.content_paste_outlined),
                      onPressed: _submitting ? null : _paste,
                    ),
                  ),
                  validator: (v) => extractInviteCode(v ?? '').isEmpty
                      ? 'Please enter your invite code'
                      : null,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _submitting ? null : _submit,
                  icon: _submitting
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check_circle_outline),
                  label:
                      Text(_submitting ? 'Accepting invite…' : 'Accept Invite'),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _submitting
                      ? null
                      : () => context.go(RouteName.dashboard),
                  child: const Text('Go to Dashboard instead'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
