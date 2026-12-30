import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../applications/domain/providers/application_provider.dart';

class ApplicationFormScreen extends ConsumerStatefulWidget {
  const ApplicationFormScreen({super.key});
  @override
  ConsumerState<ApplicationFormScreen> createState() =>
      _ApplicationFormScreenState();
}

class _ApplicationFormScreenState extends ConsumerState<ApplicationFormScreen> {
  final _form = GlobalKey<FormState>();
  final _msgCtrl = TextEditingController();
  DateTime? _moveInDate;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  String? get _propertyId {
    final state = GoRouterState.of(context);
    return state.uri.queryParameters['propertyId'] ??
        (state.extra is String ? state.extra as String : null);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final propertyId = _propertyId;
    if (propertyId == null || propertyId.isEmpty) {
      setState(() =>
          _error = 'No property selected. Open a property and tap Apply Now.');
      context.toastWarning(
          'No property selected. Open a property and tap Apply Now.',
          title: 'No property selected');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final result =
        await ref.read(applicationRepositoryProvider).createApplication(
              propertyId: propertyId,
              message: _msgCtrl.text.trim(),
              preferredMoveInDate: _moveInDate,
            );
    if (!mounted) return;
    result.fold(
      (l) {
        setState(() {
          _error = ErrorMapper.friendly(l);
          _loading = false;
        });
        context.toastError(ErrorMapper.friendly(l),
            title: 'Could not submit application');
      },
      (_) {
        ref.invalidate(myApplicationsProvider);
        ref.invalidate(approvedApplicationsProvider);
        context.toastSuccess('Application submitted successfully.',
            title: 'Application submitted');
        context.go(RouteName.myApplications);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasProperty = (_propertyId ?? '').isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Rental Application')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _form,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!hasProperty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8)),
                      child: const Text(
                          'No property selected. Open a property and tap Apply Now.'),
                    ),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8)),
                      child: Text(_error!),
                    ),
                  TextFormField(
                    decoration:
                        const InputDecoration(labelText: 'Message to Landlord'),
                    maxLines: 3,
                    controller: _msgCtrl,
                    validator: (v) => (v == null || v.trim().length < 10)
                        ? 'Please add a message (min 10 chars)'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  InputDecorator(
                    decoration: const InputDecoration(
                        labelText: 'Preferred Move-in Date'),
                    child: InkWell(
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: DateTime.now(),
                          firstDate: DateTime.now(),
                          lastDate:
                              DateTime.now().add(const Duration(days: 365)),
                        );
                        if (d != null) setState(() => _moveInDate = d);
                      },
                      child: Text(_moveInDate == null
                          ? 'Select date'
                          : _moveInDate!.toLocal().toString().split(' ')[0]),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _loading || !hasProperty ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Submit Application'),
                  ),
                ]),
          ),
        ),
      ),
    );
  }
}
