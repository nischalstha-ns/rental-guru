import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/validators.dart';
import '../../../properties/domain/providers/property_provider.dart';
import '../../data/models/property_model.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/widgets/app_toast.dart';

class AddPropertyScreen extends ConsumerStatefulWidget {
  const AddPropertyScreen({super.key});
  @override
  ConsumerState<AddPropertyScreen> createState() => _AddPropertyScreenState();
}

class _AddPropertyScreenState extends ConsumerState<AddPropertyScreen> {
  final _form = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _rentCtrl = TextEditingController();
  final _depositCtrl = TextEditingController();
  bool _loading = false;
  String? _errorMsg;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _rentCtrl.dispose();
    _depositCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final landlordId = SupabaseService.currentUser?.id;
    if (landlordId == null) {
      setState(() => _errorMsg = 'Please sign in to add a property.');
      context.toastWarning('Please sign in to add a property.',
          title: 'Sign in required');
      return;
    }
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    final result = await ref.read(propertyRepositoryProvider).create(
          PropertyModel(
            id: '',
            landlordId: landlordId,
            title: _nameCtrl.text.trim(),
            addressLine: _addressCtrl.text.trim(),
            monthlyRent: num.parse(_rentCtrl.text.trim()),
            securityDeposit: num.tryParse(_depositCtrl.text.trim()) ?? 0,
            availabilityStatus: 'available',
            verificationStatus: 'pending',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
    if (!mounted) return;
    result.fold(
      (l) {
        setState(() {
          _errorMsg = ErrorMapper.friendly(l);
          _loading = false;
        });
        context.toastError(ErrorMapper.friendly(l),
            title: 'Could not add property');
      },
      (_) {
        ref.invalidate(myPropertiesProvider);
        ref.invalidate(propertyListProvider);
        context.toastSuccess('Property added successfully.',
            title: 'Property added');
        context.pop();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add Property')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                        labelText: 'Property Name',
                        prefixIcon: Icon(Icons.home_outlined)),
                    validator: Validators.nonEmpty,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _addressCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Address',
                        prefixIcon: Icon(Icons.location_on_outlined)),
                    validator: Validators.nonEmpty,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _rentCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Monthly Rent (Rs.)',
                        prefixIcon: Icon(Icons.payments_outlined)),
                    validator: (v) {
                      final rent = num.tryParse((v ?? '').trim());
                      return (rent == null || rent <= 0)
                          ? 'Enter a rent greater than zero'
                          : null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _depositCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Security Deposit (Rs., optional)',
                        prefixIcon: Icon(Icons.savings_outlined)),
                    validator: (v) => (v == null ||
                            v.trim().isEmpty ||
                            num.tryParse(v.trim()) != null)
                        ? null
                        : 'Enter a valid amount',
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Add Property'),
                  ),
                ]),
          ),
        ),
      ),
    );
  }
}
