import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../profile/domain/providers/profile_provider.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final uid = ref.read(authStateProvider).value?.user?.id;
    if (uid == null) {
      const message = 'Please sign in to edit your profile.';
      setState(() => _errorMsg = message);
      context.toastWarning(message, title: 'Not signed in');
      return;
    }
    final result = await ref.read(profileRepositoryProvider).getProfile(uid);
    if (!mounted) return;
    result.fold(
      (l) {
        final message = ErrorMapper.friendly(l);
        setState(() => _errorMsg = message);
        context.toastError(message, title: 'Profile load failed');
      },
      (profile) => setState(() {
        _nameCtrl.text = profile.fullName;
        _phoneCtrl.text = profile.phone ?? '';
      }),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      context.toastWarning('Please fix the highlighted fields and try again.',
          title: 'Check your details');
      return;
    }
    final uid = ref.read(authStateProvider).value?.user?.id;
    if (uid == null) {
      const message = 'Please sign in to edit your profile.';
      setState(() => _errorMsg = message);
      context.toastWarning(message, title: 'Not signed in');
      return;
    }
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    final result =
        await ref.read(profileRepositoryProvider).updateProfile(uid, {
      'full_name': _nameCtrl.text.trim(),
      'phone': _phoneCtrl.text.trim(),
    });
    if (!mounted) return;
    result.fold(
      (l) {
        final message = ErrorMapper.friendly(l);
        setState(() {
          _errorMsg = message;
          _loading = false;
        });
        context.toastError(message, title: 'Profile save failed');
      },
      (_) {
        ref.invalidate(authStateProvider);
        // Toast (not SnackBar) so the confirmation survives the pop.
        context.toastSuccess('Your profile has been saved.',
            title: 'Profile saved');
        Navigator.pop(context);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Profile'),
        actions: [
          TextButton(
            onPressed: _loading ? null : _save,
            child: _loading
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Save'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(children: [
              if (_errorMsg != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8)),
                  child: Text(_errorMsg!),
                ),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_outline)),
                validator: Validators.fullName,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Phone Number',
                    prefixIcon: Icon(Icons.phone_outlined)),
                validator: Validators.phone,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
