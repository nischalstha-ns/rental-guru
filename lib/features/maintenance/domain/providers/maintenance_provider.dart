import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/offline/offline_cache.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../data/models/maintenance_request_model.dart';

class MaintenanceRepositoryImpl {
  Future<Result<List<MaintenanceRequestModel>, Failure>> list() async {
    try {
      final data = await SupabaseService.client
          .from('maintenance_requests')
          .select()
          .order('created_at', ascending: false)
          .limit(200);
      return Result.success((data as List)
          .map((j) => MaintenanceRequestModel.fromJson(
              Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> create(
      {required String description,
      required String priority,
      String? title,
      String? propertyId,
      String? photoPath}) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      if (description.trim().isEmpty || description.trim().length > 5000) {
        return Result.failure(const Failure.validation({
          'description': 'Please describe the problem (max 5000 characters).'
        }));
      }
      if (!['low', 'medium', 'high', 'urgent', 'emergency']
          .contains(priority)) {
        return Result.failure(
            const Failure.validation({'priority': 'Invalid priority.'}));
      }
      var propId = propertyId;
      if (propId == null) {
        final leases = await SupabaseService.client
            .from('leases')
            .select('property_id')
            .eq('tenant_id', uid)
            .eq('status', 'active')
            .limit(1);
        if ((leases as List).isEmpty) {
          return Result.failure(const Failure.validation({
            'property':
                'No active lease found. Maintenance requests need an active lease.'
          }));
        }
        propId = leases.first['property_id'] as String;
      }
      final cleanTitle = (title == null || title.trim().isEmpty)
          ? description.trim().split('\n').first
          : title.trim();
      final payload = <String, dynamic>{
        'property_id': propId,
        'tenant_id': uid,
        'title':
            cleanTitle.length > 255 ? cleanTitle.substring(0, 255) : cleanTitle,
        'description': description.trim(),
        'priority': priority == 'emergency' ? 'urgent' : priority,
        'status': 'open',
        if (photoPath != null) 'photo_path': photoPath,
      };
      try {
        await SupabaseService.client
            .from('maintenance_requests')
            .insert(payload);
      } catch (e) {
        // Pre-migration database without photo_path: keep the request.
        if (photoPath == null) rethrow;
        payload.remove('photo_path');
        await SupabaseService.client
            .from('maintenance_requests')
            .insert(payload);
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Landlord/manager status update; DB trigger notifies the tenant.
  Future<Result<void, Failure>> updateStatus(String id, String status) async {
    if (!['open', 'in_progress', 'completed', 'cancelled'].contains(status)) {
      return Result.failure(
          const Failure.validation({'status': 'Invalid status.'}));
    }
    try {
      final updated = await SupabaseService.client
          .from('maintenance_requests')
          .update({'status': status})
          .eq('id', id)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Request was not updated. Only the property landlord, its '
            'manager, or an admin can change its status.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final maintenanceRepositoryProvider =
    Provider<MaintenanceRepositoryImpl>((ref) => MaintenanceRepositoryImpl());
final maintenanceRequestsProvider =
    FutureProvider.autoDispose<List<MaintenanceRequestModel>>((ref) {
  watchAuthUid(ref);
  return cachedList<MaintenanceRequestModel>(
    ref: ref,
    name: 'maintenance',
    label: 'repairs',
    fetch: () async {
      final result = await ref.read(maintenanceRepositoryProvider).list();
      return result.fold((f) => throw f, (v) => v);
    },
    toJson: (m) => m.toJson(),
    fromJson: MaintenanceRequestModel.fromJson,
  );
});
