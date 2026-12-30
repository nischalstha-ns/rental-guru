import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../data/models/application_model.dart';

class ApplicationRepositoryImpl {
  List<RentalApplicationModel> _map(dynamic data) => (data as List)
      .map((j) =>
          RentalApplicationModel.fromJson(Map<String, dynamic>.from(j as Map)))
      .toList();

  Future<Result<List<RentalApplicationModel>, Failure>> myApplications() async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      final data = await SupabaseService.client
          .from('rental_applications')
          .select()
          .eq('tenant_id', uid)
          .order('created_at', ascending: false)
          .limit(200);
      return Result.success(_map(data));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// RLS returns only applications for the caller's properties (or admin all).
  Future<Result<List<RentalApplicationModel>, Failure>>
      approvedApplications() async {
    try {
      final data = await SupabaseService.client
          .from('rental_applications')
          .select()
          .eq('status', 'approved')
          .order('created_at', ascending: false)
          .limit(200);
      return Result.success(_map(data));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<RentalApplicationModel, Failure>> getById(String id) async {
    try {
      final data = await SupabaseService.client
          .from('rental_applications')
          .select()
          .eq('id', id)
          .single();
      return Result.success(
          RentalApplicationModel.fromJson(Map<String, dynamic>.from(data)));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> createApplication({
    required String propertyId,
    required String message,
    DateTime? preferredMoveInDate,
  }) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in to apply.'));
      }
      if (message.trim().length > 2000) {
        return Result.failure(const Failure.validation(
            {'message': 'Message must be 2000 characters or fewer.'}));
      }
      await SupabaseService.client.from('rental_applications').insert({
        'property_id': propertyId,
        'tenant_id': uid,
        'message': message.trim(),
        if (preferredMoveInDate != null)
          'preferred_move_in_date':
              preferredMoveInDate.toIso8601String().split('T').first,
        'status': 'pending',
      });
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> updateStatus(
      {required String applicationId,
      required String status,
      String? rejectionReason}) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null) {
        return Result.failure(const Failure.auth('Please sign in.'));
      }
      if (!['under_review', 'approved', 'rejected', 'withdrawn']
          .contains(status)) {
        return Result.failure(const Failure.validation(
            {'status': 'Invalid application status.'}));
      }
      await SupabaseService.client.from('rental_applications').update({
        'status': status,
        'reviewed_by': uid,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', applicationId);
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final applicationRepositoryProvider =
    Provider<ApplicationRepositoryImpl>((ref) => ApplicationRepositoryImpl());
final myApplicationsProvider =
    FutureProvider<List<RentalApplicationModel>>((ref) async {
  final r = await ref.read(applicationRepositoryProvider).myApplications();
  return r.fold((f) => throw f, (v) => v);
});
final approvedApplicationsProvider =
    FutureProvider<List<RentalApplicationModel>>((ref) async {
  final r =
      await ref.read(applicationRepositoryProvider).approvedApplications();
  return r.fold((f) => throw f, (v) => v);
});
final applicationDetailProvider =
    FutureProvider.family<RentalApplicationModel, String>((ref, id) async {
  final r = await ref.read(applicationRepositoryProvider).getById(id);
  return r.fold((f) => throw f, (v) => v);
});
