import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/offline/offline_cache.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/property_model.dart';

/// Dart bounds mirroring DB checks/guards (audit §2.6): without these a
/// valid-in-app value was rejected by Postgres with a generic toast.
Failure? validatePropertyBounds(PropertyModel p) {
  final checks = <String, String?>{
    'title': (p.title.trim().isEmpty || p.title.trim().length > 255)
        ? 'Property name must be 1-255 characters.'
        : null,
    'address': (p.addressLine != null && p.addressLine!.length > 1000)
        ? 'Address must be 1000 characters or fewer.'
        : null,
    'description': (p.description != null && p.description!.length > 10000)
        ? 'Description must be 10000 characters or fewer.'
        : null,
    'city': (p.city != null && p.city!.length > 100)
        ? 'City must be 100 characters or fewer.'
        : null,
    'district': (p.district != null && p.district!.length > 100)
        ? 'District must be 100 characters or fewer.'
        : null,
    'province': (p.province != null && p.province!.length > 100)
        ? 'Province must be 100 characters or fewer.'
        : null,
    'rent': (!p.monthlyRent.isFinite ||
            p.monthlyRent <= 0 ||
            p.monthlyRent > 100000000)
        ? 'Rent must be above 0 and Rs 10,00,00,000 or less.'
        : null,
    'deposit': (!p.securityDeposit.isFinite ||
            p.securityDeposit < 0 ||
            p.securityDeposit > 100000000)
        ? 'Deposit must be 0 to Rs 10,00,00,000.'
        : null,
    'latitude': (p.latitude != null &&
            (!p.latitude!.isFinite || p.latitude! < -90 || p.latitude! > 90))
        ? 'Latitude must be between -90 and 90.'
        : null,
    'longitude': (p.longitude != null &&
            (!p.longitude!.isFinite ||
                p.longitude! < -180 ||
                p.longitude! > 180))
        ? 'Longitude must be between -180 and 180.'
        : null,
    'bedrooms': (p.bedrooms != null && (p.bedrooms! < 0 || p.bedrooms! > 100))
        ? 'Bedrooms must be 0-100.'
        : null,
    'bathrooms':
        (p.bathrooms != null && (p.bathrooms! < 0 || p.bathrooms! > 100))
            ? 'Bathrooms must be 0-100.'
            : null,
    'area': (p.areaSqFt != null &&
            (!p.areaSqFt!.isFinite ||
                p.areaSqFt! < 0 ||
                p.areaSqFt! > 10000000))
        ? 'Area must be 0-10000000 sq ft.'
        : null,
    'furnishing':
        (p.furnishingStatus != null && p.furnishingStatus!.length > 50)
            ? 'Furnishing must be 50 characters or fewer.'
            : null,
  };
  for (final entry in checks.entries) {
    if (entry.value != null) {
      return Failure.validation({entry.key: entry.value!});
    }
  }
  return null;
}

class PropertyRepositoryImpl {
  Future<Result<List<PropertyModel>, Failure>> getAll(
      {int page = 1, int pageSize = 20, String? search}) async {
    try {
      // Clamp paging so a crafted call cannot request unbounded rows.
      final safePage = page.clamp(1, 1000);
      final safeSize = pageSize.clamp(1, 100);
      var query = SupabaseService.client.from('properties').select();
      if (search != null && search.trim().isNotEmpty) {
        // Escape LIKE wildcards so %/_ in user input match literally.
        final escaped = search
            .trim()
            .substring(0, search.trim().length.clamp(0, 100))
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        query = query.ilike('title', '%$escaped%');
      }
      final data = await query.order('created_at', ascending: false).range(
          (safePage - 1) * safeSize, (safePage - 1) * safeSize + safeSize - 1);
      return Result.success(
          (data as List).map((j) => PropertyModel.fromJson(j)).toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<PropertyModel, Failure>> getById(String id) async {
    try {
      final data = await SupabaseService.client
          .from('properties')
          .select()
          .eq('id', id)
          .single();
      return Result.success(PropertyModel.fromJson(data));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<PropertyModel, Failure>> create(PropertyModel property) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      final invalid = validatePropertyBounds(property);
      if (invalid != null) return Result.failure(invalid);
      // Let the DB generate id/timestamps; sending id:'' breaks the uuid PK.
      // Owner/verification are never caller-chosen (DB guard enforces too).
      final json = property.toJson()
        ..remove('id')
        ..remove('created_at')
        ..remove('updated_at')
        ..remove('rejection_reason')
        ..removeWhere((_, v) => v == null);
      json['landlord_id'] = uid;
      json['verification_status'] = 'pending';
      final data = await SupabaseService.client
          .from('properties')
          .insert(json)
          .select()
          .single();
      return Result.success(PropertyModel.fromJson(data));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> update(
      String id, PropertyModel property) async {
    try {
      final invalid = validatePropertyBounds(property);
      if (invalid != null) return Result.failure(invalid);
      // Explicit nulls are sent for nullable fields so they can be
      // cleared (audit §3.6); only protected columns are removed.
      final json = property.toJson()
        ..remove('id')
        ..remove('landlord_id')
        ..remove('created_at')
        ..remove('verification_status')
        ..remove('rejection_reason');
      json['updated_at'] = DateTime.now().toUtc().toIso8601String();
      final updated = await SupabaseService.client
          .from('properties')
          .update(json)
          .eq('id', id)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Property was not updated. You may not have permission, '
            'or it no longer exists.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> delete(String id) async {
    try {
      final deleted = await SupabaseService.client
          .from('properties')
          .delete()
          .eq('id', id)
          .select('id');
      if (!affectedRows(deleted)) {
        return Result.failure(const Failure.auth(
            'Property was not deleted. Only its landlord or an admin '
            'can delete it.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Landlord assigns a property_manager to their property (audit
  /// §3.4: assigned_manager_id was never written, so the manager role
  /// was unreachable). DB guard checks the manager's role.
  Future<Result<void, Failure>> assignManager(
      String propertyId, String? managerId) async {
    try {
      final updated = await SupabaseService.client
          .from('properties')
          .update({'assigned_manager_id': managerId})
          .eq('id', propertyId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Manager was not assigned. Only the property landlord or '
            'an admin can assign a manager.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final propertyRepositoryProvider =
    Provider<PropertyRepositoryImpl>((ref) => PropertyRepositoryImpl());

/// Properties the caller owns (landlord) or is assigned to manage
/// (property_manager) — manager screens reuse this (audit §3.5).
final myPropertiesProvider =
    FutureProvider.autoDispose<List<PropertyModel>>((ref) {
  final uid = watchAuthUid(ref);
  if (uid == null) return Future.value([]);
  return cachedList<PropertyModel>(
    ref: ref,
    name: 'my_properties',
    label: 'your homes',
    fetch: () async {
      final data = await SupabaseService.client
          .from('properties')
          .select()
          .or('landlord_id.eq.$uid,assigned_manager_id.eq.$uid')
          .order('created_at', ascending: false)
          .limit(200);
      return (data as List)
          .map((j) =>
              PropertyModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();
    },
    toJson: (p) => p.toJson(),
    fromJson: PropertyModel.fromJson,
  );
});

final propertyListProvider =
    FutureProvider.autoDispose<List<PropertyModel>>((ref) {
  watchAuthUid(ref);
  return cachedList<PropertyModel>(
    ref: ref,
    name: 'property_listing',
    label: 'homes',
    fetch: () async {
      final data = await SupabaseService.client
          .from('properties')
          .select()
          .eq('verification_status', 'approved')
          .eq('availability_status', 'available')
          .order('created_at', ascending: false)
          .limit(100);
      return (data as List)
          .map((j) =>
              PropertyModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList();
    },
    toJson: (p) => p.toJson(),
    fromJson: PropertyModel.fromJson,
  );
});

final propertyDetailProvider =
    FutureProvider.autoDispose.family<PropertyModel, String>((ref, id) async {
  watchAuthUid(ref);
  final r = await ref.read(propertyRepositoryProvider).getById(id);
  return r.fold((f) => throw f, (v) => v);
});
