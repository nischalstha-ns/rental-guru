import 'data/models/property_model.dart';

/// Pure search / filter / sort / area-grouping for the property list.
/// Kept widget-free so the rules are unit testable.

enum PropertySort { newest, rentLow, rentHigh, beds, area }

extension PropertySortLabel on PropertySort {
  String get label => switch (this) {
        PropertySort.newest => 'Newest first',
        PropertySort.rentLow => 'Rent: low first',
        PropertySort.rentHigh => 'Rent: high first',
        PropertySort.beds => 'Most bedrooms',
        PropertySort.area => 'Largest area',
      };
}

class PropertyFilter {
  final String query;
  final String quick; // all | available | under15 | under25 | beds2
  final String? area; // city/district/province label from groupByArea
  final String? type; // property_type value
  final int minBeds;
  final bool furnishedOnly;
  final PropertySort sort;
  const PropertyFilter({
    this.query = '',
    this.quick = 'all',
    this.area,
    this.type,
    this.minBeds = 0,
    this.furnishedOnly = false,
    this.sort = PropertySort.newest,
  });

  bool get isActive =>
      query.trim().isNotEmpty ||
      quick != 'all' ||
      area != null ||
      type != null ||
      minBeds > 0 ||
      furnishedOnly;
}

/// The area a home is grouped under: city first, then district, then
/// province. Homes with none of those land in "Area not set" instead
/// of being hidden or given a made-up location.
String propertyArea(PropertyModel p) {
  for (final v in [p.city, p.district, p.province]) {
    if (v != null && v.trim().isNotEmpty) return v.trim();
  }
  return 'Area not set';
}

List<PropertyModel> filterAndSortProperties(
    List<PropertyModel> all, PropertyFilter f) {
  final query = f.query.trim().toLowerCase();
  final out = all.where((p) {
    final matchesQuery = query.isEmpty ||
        [
          p.title,
          p.city ?? '',
          p.addressLine ?? '',
          p.district ?? '',
          p.province ?? '',
          p.propertyType ?? '',
          p.description ?? '',
        ].join(' ').toLowerCase().contains(query);
    final matchesQuick = switch (f.quick) {
      'available' => p.availabilityStatus.toLowerCase().contains('avail'),
      'under15' => p.monthlyRent <= 15000,
      'under25' => p.monthlyRent <= 25000,
      'beds2' => (p.bedrooms ?? 0) >= 2,
      _ => true,
    };
    final matchesArea = f.area == null || propertyArea(p) == f.area;
    final matchesType = f.type == null ||
        (p.propertyType ?? '').toLowerCase() == f.type!.toLowerCase();
    final matchesBeds = (p.bedrooms ?? 0) >= f.minBeds;
    final matchesFurnished = !f.furnishedOnly ||
        (p.furnishingStatus ?? '').toLowerCase().contains('furnished') &&
            !(p.furnishingStatus ?? '').toLowerCase().contains('unfurnished');
    return matchesQuery &&
        matchesQuick &&
        matchesArea &&
        matchesType &&
        matchesBeds &&
        matchesFurnished;
  }).toList();

  switch (f.sort) {
    case PropertySort.newest:
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case PropertySort.rentLow:
      out.sort((a, b) => a.monthlyRent.compareTo(b.monthlyRent));
    case PropertySort.rentHigh:
      out.sort((a, b) => b.monthlyRent.compareTo(a.monthlyRent));
    case PropertySort.beds:
      out.sort((a, b) => (b.bedrooms ?? 0).compareTo(a.bedrooms ?? 0));
    case PropertySort.area:
      out.sort((a, b) => (b.areaSqFt ?? 0).compareTo(a.areaSqFt ?? 0));
  }
  return out;
}

class AreaGroup {
  final String area;
  final List<PropertyModel> homes;
  const AreaGroup(this.area, this.homes);

  num get minRent =>
      homes.map((p) => p.monthlyRent).reduce((a, b) => a < b ? a : b);
  num get maxRent =>
      homes.map((p) => p.monthlyRent).reduce((a, b) => a > b ? a : b);
  int get withCoordinates =>
      homes.where((p) => p.latitude != null && p.longitude != null).length;
}

/// Homes grouped by area, biggest group first (name breaks ties).
/// This is the honest stand-in for a map: real area names and counts
/// from the data, no invented pins.
List<AreaGroup> groupByArea(List<PropertyModel> all) {
  final byArea = <String, List<PropertyModel>>{};
  for (final p in all) {
    byArea.putIfAbsent(propertyArea(p), () => []).add(p);
  }
  final groups = [
    for (final e in byArea.entries) AreaGroup(e.key, e.value),
  ];
  groups.sort((a, b) {
    final byCount = b.homes.length.compareTo(a.homes.length);
    return byCount != 0 ? byCount : a.area.compareTo(b.area);
  });
  return groups;
}

/// Distinct property types present in the data (for filter chips).
List<String> propertyTypesOf(List<PropertyModel> all) {
  final types = <String>{};
  for (final p in all) {
    final t = p.propertyType?.trim() ?? '';
    if (t.isNotEmpty) types.add(t);
  }
  return types.toList()..sort();
}
