import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/stitch.dart';
import '../../data/models/property_model.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../properties/domain/providers/property_provider.dart';
import 'edit_property_screen.dart';

class MyPropertiesScreen extends ConsumerWidget {
  const MyPropertiesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final props = ref.watch(myPropertiesProvider);
    final isManager =
        ref.watch(authStateProvider).valueOrNull?.role == 'property_manager';
    return Scaffold(
      appBar: AppBar(
          title: Text(isManager ? 'Assigned Properties' : 'My Properties')),
      floatingActionButton: isManager
          ? null
          : FloatingActionButton(
              onPressed: () => context.push(RouteName.addProperty),
              child: const Icon(Icons.add),
            ),
      body: props.when(
        data: (d) {
          if (d.isEmpty) {
            return RefreshIndicator(
              onRefresh: () async => ref.refresh(myPropertiesProvider.future),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 100),
                  const Icon(Icons.home_outlined, size: 48),
                  const SizedBox(height: 16),
                  const Text('No properties yet. Add your first property.',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  Center(
                    child: isManager
                        ? const Text(
                            'No properties assigned to you yet. Ask the landlord to assign you.')
                        : FilledButton.icon(
                            onPressed: () =>
                                context.push(RouteName.addProperty),
                            icon: const Icon(Icons.add),
                            label: const Text('Add Property'),
                          ),
                  ),
                ],
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.refresh(myPropertiesProvider.future),
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: d.length,
              itemBuilder: (_, i) => _MyPropertyCard(property: d[i]),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () => ref.invalidate(myPropertiesProvider)),
      ),
    );
  }
}

class _MyPropertyCard extends ConsumerWidget {
  final PropertyModel property;
  const _MyPropertyCard({required this.property});

  Future<void> _manage(BuildContext context, WidgetRef ref) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('View listing'),
            onTap: () => Navigator.pop(sheetContext, 'view'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit property'),
            onTap: () => Navigator.pop(sheetContext, 'edit'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photos'),
            subtitle: const Text('Upload photos tenants will see'),
            onTap: () => Navigator.pop(sheetContext, 'photos'),
          ),
          if (property.landlordId == SupabaseService.currentUser?.id)
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Assign manager'),
              onTap: () => Navigator.pop(sheetContext, 'assign-manager'),
            ),
          if (property.landlordId == SupabaseService.currentUser?.id)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppColors.red),
              title: const Text('Delete property',
                  style: TextStyle(color: AppColors.red)),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
        ]),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'view':
        context.push('/properties/${property.id}');
      case 'edit':
        await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => EditPropertyScreen(property: property)));
        ref.invalidate(myPropertiesProvider);
      case 'photos':
        context.push('/landlord/properties/${property.id}/images');
      case 'assign-manager':
        context.push(RouteName.assignManager.replaceFirst(':id', property.id));
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Delete property?'),
            content: Text('Delete "${property.title}"? This cannot be undone.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Delete')),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
        final result =
            await ref.read(propertyRepositoryProvider).delete(property.id);
        if (!context.mounted) return;
        result.fold(
          (l) => context.toastError(ErrorMapper.friendly(l),
              title: 'Could not delete property'),
          (_) {
            ref.invalidate(myPropertiesProvider);
            ref.invalidate(propertyListProvider);
            ref.invalidate(propertyDetailProvider(property.id));
            context.toastSuccess('Property deleted successfully.',
                title: 'Property deleted');
          },
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Image.asset(
          'assets/images/sample_house.jpg',
          height: 120,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            height: 120,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            child: const Icon(Icons.image_not_supported, size: 36),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(property.title,
                      style: Theme.of(context).textTheme.titleMedium)),
              const SizedBox(width: 8),
              StatusPill(property.verificationStatus),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => _manage(context, ref),
                child: const Text('Manage'),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              'Rs. ${property.monthlyRent.toStringAsFixed(0)}/mo',
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          ]),
        ),
      ]),
    );
  }
}
