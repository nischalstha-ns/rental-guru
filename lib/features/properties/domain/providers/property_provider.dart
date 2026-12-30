import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/property_model.dart';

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
      final json = property.toJson()
        ..remove('id')
        ..remove('landlord_id')
        ..remove('created_at')
        ..remove('verification_status')
        ..remove('rejection_reason')
        ..removeWhere((_, v) => v == null);
      json['updated_at'] = DateTime.now().toUtc().toIso8601String();
      await SupabaseService.client.from('properties').update(json).eq('id', id);
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> delete(String id) async {
    try {
      await SupabaseService.client.from('properties').delete().eq('id', id);
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final propertyRepositoryProvider =
    Provider<PropertyRepositoryImpl>((ref) => PropertyRepositoryImpl());

final myPropertiesProvider = FutureProvider<List<PropertyModel>>((ref) async {
  final uid = SupabaseService.currentUser?.id;
  if (uid == null) return [];
  final data = await SupabaseService.client
      .from('properties')
      .select()
      .eq('landlord_id', uid)
      .order('created_at', ascending: false)
      .limit(200);
  return (data as List)
      .map((j) => PropertyModel.fromJson(Map<String, dynamic>.from(j as Map)))
      .toList();
});

final propertyListProvider = FutureProvider<List<PropertyModel>>((ref) async {
  final data = await SupabaseService.client
      .from('properties')
      .select()
      .eq('verification_status', 'approved')
      .eq('availability_status', 'available')
      .order('created_at', ascending: false)
      .limit(100);
  return (data as List)
      .map((j) => PropertyModel.fromJson(Map<String, dynamic>.from(j as Map)))
      .toList();
});

final propertyDetailProvider =
    FutureProvider.family<PropertyModel, String>((ref, id) async {
  final r = await ref.read(propertyRepositoryProvider).getById(id);
  return r.fold((f) => throw f, (v) => v);
});
