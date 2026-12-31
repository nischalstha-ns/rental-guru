import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../maintenance/domain/providers/maintenance_provider.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';

class CreateMaintenanceScreen extends ConsumerStatefulWidget {
  const CreateMaintenanceScreen({super.key});
  @override
  ConsumerState<CreateMaintenanceScreen> createState() =>
      _CreateMaintenanceScreenState();
}

class _CreateMaintenanceScreenState
    extends ConsumerState<CreateMaintenanceScreen> {
  final _form = GlobalKey<FormState>();
  final _descCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  String _selectedPriority = 'medium';
  List<int>? _photoBytes;
  @override
  void dispose() {
    _descCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    String? photoPath;
    if (_photoBytes != null) {
      final uploaded = await ref
          .read(betterRepositoryProvider)
          .uploadEvidencePhoto('maintenance', _photoBytes!);
      photoPath = uploaded.fold((l) {
        context.toastWarning(
            'Photo could not upload; request will save without it.',
            title: 'Photo');
        return null;
      }, (path) => path);
    }
    final result = await ref.read(maintenanceRepositoryProvider).create(
        title: _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        priority: _selectedPriority,
        photoPath: photoPath);
    if (!mounted) return;
    result.fold((l) {
      setState(() {
        _error = ErrorMapper.friendly(l);
        _loading = false;
      });
      context.toastError(ErrorMapper.friendly(l),
          title: 'Could not create request');
    }, (_) {
      ref.invalidate(maintenanceRequestsProvider);
      context.toastSuccess('Maintenance request submitted successfully.',
          title: 'Request submitted');
      Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: const Text('New Request')),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Form(
                    key: _form,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null)
                            Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    color: theme.colorScheme.errorContainer,
                                    borderRadius: BorderRadius.circular(8)),
                                child: Text(_error!)),
                          TextFormField(
                              controller: _titleCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Title (e.g. Tap leaking)'),
                              validator: Validators.nonEmpty),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                              initialValue: _selectedPriority,
                              decoration:
                                  const InputDecoration(labelText: 'Priority'),
                              items: [
                                AppConstants.maintenancePriorityLow,
                                AppConstants.maintenancePriorityMedium,
                                AppConstants.maintenancePriorityHigh,
                                AppConstants.maintenancePriorityEmergency
                              ]
                                  .map((p) => DropdownMenuItem(
                                      value: p, child: Text(p.capitalize())))
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _selectedPriority = v!)),
                          const SizedBox(height: 16),
                          TextFormField(
                              controller: _descCtrl,
                              maxLines: 5,
                              decoration: const InputDecoration(
                                  labelText: 'Description',
                                  alignLabelWithHint: true),
                              validator: Validators.nonEmpty),
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: _loading
                                ? null
                                : () async {
                                    final bytes = await pickPhotoBytes(context,
                                        title: 'Problem photo');
                                    if (bytes != null && mounted) {
                                      setState(() => _photoBytes = bytes);
                                    }
                                  },
                            icon: Icon(_photoBytes == null
                                ? Icons.add_a_photo_outlined
                                : Icons.check_circle_outline),
                            label: Text(_photoBytes == null
                                ? 'Add photo of the problem (optional)'
                                : 'Photo selected'),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Text('Submit')),
                        ])))));
  }
}

extension on String {
  String capitalize() => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
