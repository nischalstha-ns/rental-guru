import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/widgets/error_view.dart';
import '../../data/models/property_model.dart';
import '../../property_search.dart';
import '../../../better/better_logic.dart';
import '../../../better/better_repository.dart';
import '../../../better/better_widgets.dart';
import '../../../properties/domain/providers/property_provider.dart';
import './property_detail_screen.dart';

/// Property search with filters, sorting, and an honest area view.
/// There is no map: home coordinates are mostly unset/unverified, so
/// instead of fake pins the "Areas" view groups real homes by their
/// city/district and says plainly that a map is not available yet.
class PropertyListingScreen extends ConsumerStatefulWidget {
  const PropertyListingScreen({super.key});
  @override
  ConsumerState<PropertyListingScreen> createState() =>
      _PropertyListingScreenState();
}

class _PropertyListingScreenState extends ConsumerState<PropertyListingScreen> {
  final _searchCtrl = TextEditingController();
  String? _query; // null = follow the ?q= route parameter (header search)
  String _quick = 'all'; // all | available | under15 | under25 | beds2
  String? _area;
  String? _type;
  int _minBeds = 0;
  bool _furnishedOnly = false;
  PropertySort _sort = PropertySort.newest;
  bool _areasView = false;
  num? _maxRent;
  AreaCentre? _nearCentre;
  double? _radiusKm;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearAll() => setState(() {
        _query = '';
        _searchCtrl.clear();
        _quick = 'all';
        _area = null;
        _type = null;
        _minBeds = 0;
        _furnishedOnly = false;
        _sort = PropertySort.newest;
        _maxRent = null;
        _nearCentre = null;
        _radiusKm = null;
      });

  @override
  Widget build(BuildContext context) {
    final routeQuery = GoRouterState.of(context).uri.queryParameters['q'] ?? '';
    final query = (_query ?? routeQuery).trim();
    if (_query == null && _searchCtrl.text != routeQuery) {
      _searchCtrl.text = routeQuery;
    }
    final props = ref.watch(propertyListProvider);
    final all = props.valueOrNull ?? const <PropertyModel>[];
    final types = propertyTypesOf(all);
    final areas = groupByArea(all);
    final filter = PropertyFilter(
      query: query,
      quick: _quick,
      area: _area,
      type: _type,
      minBeds: _minBeds,
      furnishedOnly: _furnishedOnly,
      sort: _sort,
      maxRent: _maxRent,
      nearLat: _nearCentre?.lat,
      nearLng: _nearCentre?.lng,
      radiusKm: _radiusKm,
    );
    final filtered = filterAndSortProperties(all, filter);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Properties'),
        actions: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.view_list_outlined, size: 18),
                  label: MediaQuery.sizeOf(context).width < 480
                      ? null
                      : const Text('List')),
              ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: MediaQuery.sizeOf(context).width < 480
                      ? null
                      : const Text('Areas')),
            ],
            selected: {_areasView},
            onSelectionChanged: (s) => setState(() => _areasView = s.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search by name, city, area or address…',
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
                selected: _quick == value,
                onSelected: (_) => setState(() => _quick = value),
              ),
              const SizedBox(width: 8),
            ],
            for (final t in types) ...[
              ChoiceChip(
                label: Text(t),
                selected: _type == t,
                onSelected: (v) => setState(() => _type = v ? t : null),
              ),
              const SizedBox(width: 8),
            ],
            for (final beds in const [1, 2, 3]) ...[
              ChoiceChip(
                label: Text('$beds+ bed${beds == 1 ? '' : 's'}'),
                selected: _minBeds == beds,
                onSelected: (v) => setState(() => _minBeds = v ? beds : 0),
              ),
              const SizedBox(width: 8),
            ],
            FilterChip(
              label: const Text('Furnished'),
              selected: _furnishedOnly,
              onSelected: (v) => setState(() => _furnishedOnly = v),
            ),
            const SizedBox(width: 8),
            for (final cap in const [10000, 20000, 30000, 50000]) ...[
              ChoiceChip(
                label: Text('≤ Rs ${cap ~/ 1000}k'),
                selected: _maxRent == cap,
                onSelected: (v) => setState(() => _maxRent = v ? cap : null),
              ),
              const SizedBox(width: 8),
            ],
            DropdownButton<AreaCentre?>(
              value: _nearCentre,
              hint: const Text('Nearby…'),
              underline: const SizedBox.shrink(),
              items: [
                const DropdownMenuItem(value: null, child: Text('Anywhere')),
                for (final centre in areaCentres)
                  DropdownMenuItem(
                      value: centre, child: Text('Near ${centre.name}')),
              ],
              onChanged: (v) => setState(() {
                _nearCentre = v;
                if (v != null && _radiusKm == null) _radiusKm = 5;
                if (v != null) _sort = PropertySort.nearest;
              }),
            ),
            const SizedBox(width: 8),
            if (_nearCentre != null)
              for (final km in const [2.0, 5.0, 10.0, 25.0]) ...[
                ChoiceChip(
                  label: Text('${km.toStringAsFixed(0)} km'),
                  selected: _radiusKm == km,
                  onSelected: (v) => setState(() => _radiusKm = v ? km : null),
                ),
                const SizedBox(width: 8),
              ],
            DropdownButton<PropertySort>(
              value: _sort,
              underline: const SizedBox.shrink(),
              items: [
                for (final s in PropertySort.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (v) =>
                  setState(() => _sort = v ?? PropertySort.newest),
            ),
            if (filter.isActive) ...[
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.clear_all, size: 16),
                label: const Text('Clear filters'),
                onPressed: _clearAll,
              ),
            ],
          ]),
        ),
        if (_area != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(children: [
              Chip(
                avatar: const Icon(Icons.place_outlined, size: 16),
                label: Text('Area: $_area'),
                onDeleted: () => setState(() => _area = null),
              ),
            ]),
          ),
        Expanded(
          child: props.when(
            data: (_) {
              if (_areasView) return _areasList(areas, all.length);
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
                        filter.isActive
                            ? 'No properties match these filters'
                            : 'No properties yet',
                        textAlign: TextAlign.center,
                      ),
                      if (filter.isActive) ...[
                        const SizedBox(height: 12),
                        Center(
                          child: OutlinedButton(
                            onPressed: _clearAll,
                            child: const Text('Clear search & filters'),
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
                  itemCount: filtered.length + 1,
                  itemBuilder: (_, i) => i == 0
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                          child: Text(
                              '${filtered.length} home${filtered.length == 1 ? '' : 's'}'
                              ' · ${_sort.label}'),
                        )
                      : PropertyCard(
                          property: filtered[i - 1], nearCentre: _nearCentre),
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

  /// Honest map placeholder: real areas with real counts and rent
  /// ranges. Tapping an area filters the list to it.
  Widget _areasList(List<AreaGroup> areas, int total) {
    final withCoords = areas.fold<int>(0, (s, a) => s + a.withCoordinates);
    return RefreshIndicator(
      onRefresh: () async => ref.refresh(propertyListProvider.future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.map_outlined, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Map is not available yet. Home locations are '
                      'not verified ($withCoords of $total homes have '
                      'coordinates saved), so we show real areas '
                      'instead of made-up map pins. Tap an area to '
                      'see its homes.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (areas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text('No properties yet.', textAlign: TextAlign.center),
            )
          else
            for (final group in areas)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(group.area),
                  subtitle: Text(
                      '${group.homes.length} home${group.homes.length == 1 ? '' : 's'}'
                      ' · Rs ${group.minRent.toStringAsFixed(0)}'
                      '${group.maxRent != group.minRent ? '–${group.maxRent.toStringAsFixed(0)}' : ''}/month'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() {
                    _area = group.area;
                    _areasView = false;
                  }),
                ),
              ),
        ],
      ),
    );
  }
}

class PropertyCard extends ConsumerWidget {
  final PropertyModel property;
  final AreaCentre? nearCentre;
  const PropertyCard({super.key, required this.property, this.nearCentre});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final description = property.description ?? '';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: InkWell(
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => PropertyDetailScreen(propertyId: property.id))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Builder(builder: (context) {
            final photos =
                ref.watch(propertyPhotosProvider(property.id)).valueOrNull ??
                    const [];
            final primary = photos.isEmpty
                ? null
                : (photos.where((p) => p.isPrimary).firstOrNull ??
                    photos.first);
            if (primary == null) {
              return Image.asset(
                'assets/images/sample_house.jpg',
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  height: 150,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  child: const Icon(Icons.image_not_supported, size: 48),
                ),
              );
            }
            return Image.network(
              ref
                  .read(betterRepositoryProvider)
                  .publicImageUrl(primary.filePath),
              height: 150,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                height: 150,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                child: const Icon(Icons.broken_image_outlined, size: 48),
              ),
            );
          }),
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
                        '${property.city ?? ''}, ${property.province ?? property.district ?? ''}'
                        '${distanceLabel(property, nearCentre) == null ? '' : ' · ${distanceLabel(property, nearCentre)}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall)),
                if (mapLink(property) != null)
                  TextButton.icon(
                    onPressed: () => openOrCopyLink(context, mapLink(property)!,
                        label: 'Map'),
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: const Text('Map'),
                  ),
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

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
