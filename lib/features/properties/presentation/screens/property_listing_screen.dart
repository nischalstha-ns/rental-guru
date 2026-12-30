import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/property_model.dart';
import '../../../properties/domain/providers/property_provider.dart';
import './property_detail_screen.dart';

class PropertyListingScreen extends ConsumerStatefulWidget {
  const PropertyListingScreen({super.key});
  @override
  ConsumerState<PropertyListingScreen> createState() =>
      _PropertyListingScreenState();
}

class _PropertyListingScreenState extends ConsumerState<PropertyListingScreen> {
  final _searchCtrl = TextEditingController();
  String? _query; // null = follow the ?q= route parameter (header search)
  String _filter = 'all'; // all | available | under15 | under25 | beds2
  bool _sortLow = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final routeQuery = GoRouterState.of(context).uri.queryParameters['q'] ?? '';
    final query = (_query ?? routeQuery).trim().toLowerCase();
    if (_query == null && _searchCtrl.text != routeQuery) {
      _searchCtrl.text = routeQuery;
    }
    final props = ref.watch(propertyListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Properties')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search by name, city or address…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _query = '';
                        _searchCtrl.clear();
                      }),
                    ),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            for (final (value, label) in const [
              ('all', 'All / सबै'),
              ('available', 'Available'),
              ('under15', 'Under Rs 15k'),
              ('under25', 'Under Rs 25k'),
              ('beds2', '2+ beds'),
            ]) ...[
              ChoiceChip(
                label: Text(label),
                selected: _filter == value,
                onSelected: (_) => setState(() => _filter = value),
              ),
              const SizedBox(width: 8),
            ],
            FilterChip(
              label: const Text('Rent: low first'),
              selected: _sortLow,
              onSelected: (v) => setState(() => _sortLow = v),
            ),
          ]),
        ),
        Expanded(
          child: props.when(
            data: (d) {
              var filtered = d.where((p) {
                final matchesQuery = query.isEmpty ||
                    [
                      p.title,
                      p.city ?? '',
                      p.addressLine ?? '',
                      p.district ?? '',
                      p.description ?? '',
                    ].join(' ').toLowerCase().contains(query);
                final matchesFilter = switch (_filter) {
                  'available' =>
                    p.availabilityStatus.toLowerCase().contains('avail'),
                  'under15' => p.monthlyRent <= 15000,
                  'under25' => p.monthlyRent <= 25000,
                  'beds2' => (p.bedrooms ?? 0) >= 2,
                  _ => true,
                };
                return matchesQuery && matchesFilter;
              }).toList();
              if (_sortLow) {
                filtered.sort((a, b) => a.monthlyRent.compareTo(b.monthlyRent));
              }
              if (filtered.isEmpty) {
                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.refresh(propertyListProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 100),
                      const Icon(Icons.home_outlined, size: 48),
                      const SizedBox(height: 16),
                      Text(
                        query.isEmpty
                            ? 'No properties yet'
                            : 'No properties match "$query"',
                        textAlign: TextAlign.center,
                      ),
                      if (query.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Center(
                          child: OutlinedButton(
                            onPressed: () => setState(() {
                              _query = '';
                              _searchCtrl.clear();
                            }),
                            child: const Text('Clear search'),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.refresh(propertyListProvider.future),
                child: ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) => PropertyCard(property: filtered[i]),
                ),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView.fromError(e,
                onRetry: () => ref.invalidate(propertyListProvider)),
          ),
        ),
      ]),
    );
  }
}

class PropertyCard extends StatelessWidget {
  final PropertyModel property;
  const PropertyCard({super.key, required this.property});
  @override
  Widget build(BuildContext context) {
    final description = property.description ?? '';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: InkWell(
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => PropertyDetailScreen(propertyId: property.id))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Image.asset(
            'assets/images/sample_house.jpg',
            height: 150,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              height: 150,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              child: const Icon(Icons.image_not_supported, size: 48),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(property.title,
                        style: Theme.of(context).textTheme.titleLarge)),
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12)),
                  child: Text(
                      'Rs. ${property.monthlyRent.toStringAsFixed(0)}/mo',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: [
                _infoChip(context, Icons.bedroom_parent,
                    '${property.bedrooms ?? 0} Beds'),
                _infoChip(
                    context, Icons.bathtub, '${property.bathrooms ?? 0} Baths'),
                _infoChip(context, Icons.square_foot,
                    '${property.areaSqFt ?? 0} sqft'),
              ]),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  description.length > 80
                      ? '${description.substring(0, 80)}...'
                      : description,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.location_on_outlined, size: 16),
                const SizedBox(width: 4),
                Expanded(
                    child: Text(
                        '${property.city ?? ''}, ${property.province ?? property.district ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _infoChip(BuildContext ctx, IconData icon, String label) {
    return Chip(
      avatar: Icon(icon, size: 16),
      label: Text(label, style: Theme.of(ctx).textTheme.labelSmall),
    );
  }
}
