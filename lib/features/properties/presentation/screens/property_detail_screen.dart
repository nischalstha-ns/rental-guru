import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../properties/domain/providers/property_provider.dart';
import '../../../better/better_logic.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';

class PropertyDetailScreen extends ConsumerStatefulWidget {
  final String propertyId;
  const PropertyDetailScreen({super.key, required this.propertyId});
  @override
  ConsumerState<PropertyDetailScreen> createState() =>
      _PropertyDetailScreenState();
}

class _PropertyDetailScreenState extends ConsumerState<PropertyDetailScreen> {
  // Local favourite state (no favourites table yet).
  bool _isFavourite = false;

  @override
  Widget build(BuildContext context) {
    final prop = ref.watch(propertyDetailProvider(widget.propertyId));
    final state = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Property Details'),
        actions: [
          IconButton(
            tooltip: _isFavourite ? 'Remove favourite' : 'Save as favourite',
            icon: Icon(
              _isFavourite ? Icons.favorite : Icons.favorite_border,
              color: _isFavourite ? AppColors.red : null,
            ),
            onPressed: () {
              setState(() => _isFavourite = !_isFavourite);
              if (_isFavourite) {
                context.toastSuccess('Saved to favourites.',
                    title: 'Favourite saved');
              } else {
                context.toastInfo('Removed from favourites.',
                    title: 'Favourite removed');
              }
            },
          ),
        ],
      ),
      body: prop.when(
        data: (d) => state.when(
          data: (a) {
            if (a.accountStatus == 'suspended') {
              return const Center(child: Text('Account suspended'));
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Builder(builder: (context) {
                      final photos =
                          ref.watch(propertyPhotosProvider(d.id)).valueOrNull ??
                              const [];
                      if (photos.isEmpty) {
                        return Image.asset(
                          'assets/images/sample_house.jpg',
                          height: 200,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            height: 200,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            child:
                                const Icon(Icons.image_not_supported, size: 64),
                          ),
                        );
                      }
                      return SizedBox(
                        height: 220,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: photos.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 10),
                          itemBuilder: (_, i) => ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.network(
                              ref
                                  .read(betterRepositoryProvider)
                                  .publicImageUrl(photos[i].filePath),
                              width: 320,
                              height: 220,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                width: 320,
                                height: 220,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                child: const Icon(Icons.broken_image_outlined,
                                    size: 56),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    Text(d.title,
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    Text('Rs. ${d.monthlyRent.toStringAsFixed(0)}/month',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: Theme.of(context).colorScheme.primary)),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Icon(Icons.location_on_outlined, size: 16),
                      const SizedBox(width: 4),
                      Expanded(
                          child: Text(
                              '${d.city ?? ''}, ${d.province ?? d.district ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                    ]),
                    if (d.description != null && d.description!.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('Description',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Text(d.description!),
                    ],
                    const SizedBox(height: 16),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      _chip(context, Icons.bedroom_parent,
                          '${d.bedrooms ?? 0} Beds'),
                      _chip(
                          context, Icons.bathtub, '${d.bathrooms ?? 0} Baths'),
                      _chip(context, Icons.square_foot,
                          '${d.areaSqFt ?? 0} sqft'),
                    ]),
                    if (mapLink(d) != null) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () =>
                            openOrCopyLink(context, mapLink(d)!, label: 'Map'),
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('Open in Maps'),
                      ),
                    ],
                    const SizedBox(height: 32),
                    FilledButton(
                      // Route is /applications/new (no :id segment), so pass the
                      // property as a query parameter the form actually reads.
                      onPressed: () => context.push(
                          '${RouteName.applicationForm}?propertyId=${d.id}'),
                      child: const Text('Apply Now'),
                    ),
                  ]),
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorView.fromError(e,
              onRetry: () => ref.invalidate(authStateProvider)),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView.fromError(e,
            onRetry: () =>
                ref.invalidate(propertyDetailProvider(widget.propertyId))),
      ),
    );
  }

  Widget _chip(BuildContext ctx, IconData icon, String label) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label, style: Theme.of(ctx).textTheme.labelSmall),
    );
  }
}
