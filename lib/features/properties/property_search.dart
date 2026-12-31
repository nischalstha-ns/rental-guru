import 'data/models/property_model.dart';
import '../better/better_logic.dart' show haversineKm;

/// Pure search / filter / sort / area-grouping for the property list.
/// Kept widget-free so the rules are unit testable.

enum PropertySort { newest, rentLow, rentHigh, beds, area, nearest }

extension PropertySortLabel on PropertySort {
  String get label => switch (this) {
        PropertySort.newest => 'Newest first',
        PropertySort.rentLow => 'Rent: low first',
        PropertySort.rentHigh => 'Rent: high first',
        PropertySort.beds => 'Most bedrooms',
        PropertySort.area => 'Largest area',
        PropertySort.nearest => 'Nearest first',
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
  final num? maxRent;
  final double? nearLat;
  final double? nearLng;
  final double? radiusKm;
  const PropertyFilter({
    this.query = '',
    this.quick = 'all',
    this.area,
    this.type,
    this.minBeds = 0,
    this.furnishedOnly = false,
    this.sort = PropertySort.newest,
    this.maxRent,
    this.nearLat,
    this.nearLng,
    this.radiusKm,
  });

  bool get isActive =>
      query.trim().isNotEmpty ||
      quick != 'all' ||
      area != null ||
      type != null ||
      minBeds > 0 ||
      furnishedOnly ||
      maxRent != null ||
      (nearLat != null && radiusKm != null);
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
    final matchesPrice = f.maxRent == null || p.monthlyRent <= f.maxRent!;
    var matchesNear = true;
    if (f.nearLat != null && f.nearLng != null && f.radiusKm != null) {
      // Homes without saved coordinates cannot be placed nearby;
      // they are excluded only while a radius filter is on.
      matchesNear = p.latitude != null &&
          p.longitude != null &&
          haversineKm(f.nearLat!, f.nearLng!, p.latitude!, p.longitude!) <=
              f.radiusKm!;
    }
    return matchesQuery &&
        matchesQuick &&
        matchesArea &&
        matchesType &&
        matchesBeds &&
        matchesFurnished &&
        matchesPrice &&
        matchesNear;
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
    case PropertySort.nearest:
      double distance(PropertyModel p) => (f.nearLat == null ||
              f.nearLng == null ||
              p.latitude == null ||
              p.longitude == null)
          ? double.infinity
          : haversineKm(f.nearLat!, f.nearLng!, p.latitude!, p.longitude!);
      out.sort((a, b) => distance(a).compareTo(distance(b)));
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

/// Well-known area centres for "nearby" search. Distances are from
/// these centres to each home's saved coordinates — homes without
/// coordinates are never given a made-up distance.
class AreaCentre {
  const AreaCentre(this.name, this.lat, this.lng);
  final String name;
  final double lat;
  final double lng;
}

const areaCentres = <AreaCentre>[
  AreaCentre('Kathmandu centre', 27.7172, 85.3240),
  AreaCentre('Baneshwor', 27.6915, 85.3370),
  AreaCentre('Thamel', 27.7150, 85.3123),
  AreaCentre('Patan / Lalitpur', 27.6644, 85.3188),
  AreaCentre('Bhaktapur', 27.6710, 85.4298),
  AreaCentre('Pokhara Lakeside', 28.2096, 83.9856),
  AreaCentre('Chitwan / Bharatpur', 27.6833, 84.4333),
  AreaCentre('Butwal', 27.7006, 83.4484),
  AreaCentre('Dharan', 26.8124, 87.2836),
  AreaCentre('Biratnagar', 26.4525, 87.2718),
];

/// Distance label for a home from [centre], or null without coords.
String? distanceLabel(PropertyModel p, AreaCentre? centre) {
  if (centre == null || p.latitude == null || p.longitude == null) {
    return null;
  }
  final km = haversineKm(centre.lat, centre.lng, p.latitude!, p.longitude!);
  return '${km.toStringAsFixed(1)} km from ${centre.name}';
}
