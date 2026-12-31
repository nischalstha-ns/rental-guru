import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../domain/providers/property_provider.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';

/// Landlord assigns a property manager (`/landlord/properties/:id/
/// assign-manager`, audit §3.4 — route and writer were both missing, so
/// no property could ever have a manager). Manager profiles the caller
/// may see are listed; an ID can also be pasted (RLS may hide managers
/// with no existing relation). The DB guard verifies the role.
class AssignManagerScreen extends ConsumerStatefulWidget {
  const AssignManagerScreen({super.key, required this.propertyId});
  final String propertyId;

  @override
  ConsumerState<AssignManagerScreen> createState() =>
      _AssignManagerScreenState();
}

class _AssignManagerScreenState extends ConsumerState<AssignManagerScreen> {
  final _idCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _idCtrl.dispose();
    super.dispose();
  }

  Future<void> _assign(String? managerId) async {
    setState(() => _saving = true);
    final result = await ref
        .read(propertyRepositoryProvider)
        .assignManager(widget.propertyId, managerId);
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (l) => context.toastError(ErrorMapper.friendly(l),
          title: 'Manager not assigned'),
      (_) {
        ref.invalidate(myPropertiesProvider);
        ref.invalidate(propertyDetailProvider(widget.propertyId));
        context.toastSuccess(
            managerId == null
                ? 'Manager removed from this property.'
                : 'Manager assigned. They can now review applications, '
                    'maintenance and payments for this property.',
            title: 'Manager updated');
        Navigator.pop(context);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Assign Manager')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Paste the property manager\'s user ID. They must have a '
            'property_manager account.'),
        const SizedBox(height: 12),
        TextField(
          controller: _idCtrl,
          decoration: const InputDecoration(
              labelText: 'Manager user ID', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving
              ? null
              : () {
                  final id = _idCtrl.text.trim();
                  if (id.isEmpty) {
                    context.toastWarning('Paste the manager user ID first.');
                    return;
                  }
                  _assign(id);
                },
          child: const Text('Assign manager'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _saving ? null : () => _assign(null),
          child: const Text('Remove manager'),
        ),
        const SizedBox(height: 24),
        const Text('Managers you can see:',
            style: TextStyle(fontWeight: FontWeight.w700)),
        FutureBuilder<dynamic>(
          future: SupabaseService.client
              .from('profiles')
              .select('id, full_name')
              .eq('role', 'property_manager')
              .limit(50),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Text(ErrorMapper.friendly(snapshot.error));
            }
            final rows = (snapshot.data as List?) ?? const [];
            if (rows.isEmpty) {
              return const Text(
                  'None visible yet — paste their user ID above.');
            }
            return Column(children: [
              for (final row in rows)
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text((row as Map)['full_name']?.toString() ?? ''),
                  subtitle: Text(row['id'].toString()),
                  trailing: FilledButton(
                      onPressed:
                          _saving ? null : () => _assign(row['id'].toString()),
                      child: const Text('Assign')),
                ),
            ]);
          },
        ),
      ]),
    );
  }
}

/// Manager inspections (`/manager/inspections`): assigned properties to
/// inspect. There is no inspections table yet, so this lists the real
/// assigned properties and says so — no fake inspection records.
class ManagerInspectionsScreen extends ConsumerWidget {
  const ManagerInspectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final props = ref.watch(myPropertiesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Inspections')),
      body: props.when(
        data: (items) => ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'Properties assigned to you. Inspection checklists are not '
              'recorded in the app yet — use this list for site visits.'),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Text('No properties assigned to you yet.')
          else
            for (final p in items)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: Text(p.title),
                  subtitle: Text(
                      '${p.addressLine ?? 'No address'} · ${p.availabilityStatus}'),
                ),
              ),
        ]),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(myPropertiesProvider)),
      ),
    );
  }
}

/// Property photos (`/landlord/properties/:id/images`): real upload
/// to the property-images bucket + properties_images rows, primary
/// photo selection and delete. Documents kind stays honest: lease
/// documents live in Manage > Agreements.
class PropertyExtrasScreen extends ConsumerStatefulWidget {
  const PropertyExtrasScreen(
      {super.key, required this.propertyId, required this.kind});
  final String propertyId;
  final String kind;

  @override
  ConsumerState<PropertyExtrasScreen> createState() =>
      _PropertyExtrasScreenState();
}

class _PropertyExtrasScreenState extends ConsumerState<PropertyExtrasScreen> {
  bool _busy = false;

  Future<void> _upload() async {
    final bytes = await pickPhotoBytes(context, title: 'Property photo');
    if (bytes == null || !mounted) return;
    setState(() => _busy = true);
    final existing =
        ref.read(propertyPhotosProvider(widget.propertyId)).valueOrNull ??
            const [];
    final result = await ref.read(betterRepositoryProvider).uploadPropertyPhoto(
        widget.propertyId, bytes,
        makePrimary: existing.isEmpty);
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold(
      (l) =>
          AppToast.error(ErrorMapper.friendly(l), title: 'Photo upload failed'),
      (_) {
        ref.invalidate(propertyPhotosProvider(widget.propertyId));
        AppToast.success('Property photo uploaded.', title: 'Photo added');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind != 'images') {
      return Scaffold(
        appBar: AppBar(title: Text('Property ${widget.kind}')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Lease/agreement documents live in Manage > Agreements. '
              'No separate property documents are stored here.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final photos = ref.watch(propertyPhotosProvider(widget.propertyId));
    return Scaffold(
      appBar: AppBar(title: const Text('Property Photos')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _upload,
        icon: _busy
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add_a_photo_outlined),
        label: const Text('Add photo'),
      ),
      body: photos.when(
        data: (items) => items.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'No photos yet. Add the first photo — it becomes '
                      'the cover photo tenants see.',
                      textAlign: TextAlign.center),
                ),
              )
            : GridView.builder(
                padding: const EdgeInsets.all(14),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 260,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 4 / 3),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final photo = items[i];
                  return Stack(fit: StackFit.expand, children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        ref
                            .read(betterRepositoryProvider)
                            .publicImageUrl(photo.filePath),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                    if (photo.isPrimary)
                      const Positioned(
                        left: 8,
                        top: 8,
                        child: Chip(
                            label: Text('Cover'),
                            visualDensity: VisualDensity.compact),
                      ),
                    Positioned(
                      right: 4,
                      top: 4,
                      child: IconButton.filledTonal(
                        tooltip: 'Delete photo',
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                final result = await ref
                                    .read(betterRepositoryProvider)
                                    .deletePropertyPhoto(photo);
                                if (!mounted) return;
                                setState(() => _busy = false);
                                result.fold(
                                  (l) => AppToast.error(ErrorMapper.friendly(l),
                                      title: 'Photo not deleted'),
                                  (_) {
                                    ref.invalidate(propertyPhotosProvider(
                                        widget.propertyId));
                                    AppToast.success('Photo deleted.',
                                        title: 'Deleted');
                                  },
                                );
                              },
                      ),
                    ),
                  ]);
                },
              ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () =>
                ref.invalidate(propertyPhotosProvider(widget.propertyId))),
      ),
    );
  }
}
