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
      var query = SupabaseService.client.from('properties').select();
      if (search != null && search.isNotEmpty) {
        query = query.ilike('title', '%${search.replaceAll('%', '')}%');
      }
      final data = await query.range(
          (page - 1) * pageSize, (page - 1) * pageSize + pageSize - 1);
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
      // Let the DB generate id/timestamps; sending id:'' breaks the uuid PK.
      final json = property.toJson()
        ..remove('id')
        ..remove('created_at')
        ..remove('updated_at')
        ..removeWhere((_, v) => v == null);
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
      .order('created_at', ascending: false);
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
