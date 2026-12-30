import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth_scope.dart';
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

  /// Open applications the caller may review (landlord owns the property,
  /// manager is assigned, or admin). RLS scopes the rows.
  Future<Result<List<RentalApplicationModel>, Failure>>
      reviewApplications() async {
    try {
      final data = await SupabaseService.client
          .from('rental_applications')
          .select()
          .inFilter('status', ['pending', 'under_review'])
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

  /// Approve = application approved + active lease created + property
  /// marked rented, atomically via RPC (migration 20261230040000).
  /// Audit §3.4: previously approval created no lease at all, so the
  /// tenant had no Pay Rent / maintenance. Fallback (RPC not applied
  /// yet) does the same steps client-side for landlord/admin; a manager
  /// cannot insert a lease under RLS, so that path fails honestly and
  /// reverts the application instead of half-approving.
  Future<Result<void, Failure>> approveApplication(String applicationId) async {
    try {
      await SupabaseService.client.rpc('approve_rental_application',
          params: {'p_application_id': applicationId});
      return const Result.success(null);
    } catch (e, st) {
      if (!isMissingFunction(e)) {
        return Result.failure(ErrorMapper.mapError(e, st));
      }
    }
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    String? previousStatus;
    try {
      final app = await SupabaseService.client
          .from('rental_applications')
          .select()
          .eq('id', applicationId)
          .single();
      previousStatus = app['status'] as String?;
      if (!['pending', 'under_review'].contains(previousStatus)) {
        return Result.failure(Failure.validation(
            {'status': 'This application is already $previousStatus.'}));
      }
      final property = await SupabaseService.client
          .from('properties')
          .select()
          .eq('id', app['property_id'])
          .single();
      if (property['verification_status'] != 'approved' ||
          property['availability_status'] != 'available') {
        return Result.failure(const Failure.validation({
          'property':
              'This property is not approved and available, so it cannot be rented yet.'
        }));
      }
      final activeLeases = await SupabaseService.client
          .from('leases')
          .select('id')
          .eq('property_id', app['property_id'])
          .eq('status', 'active')
          .limit(1);
      if ((activeLeases as List).isNotEmpty) {
        return Result.failure(const Failure.validation(
            {'property': 'This property already has an active lease.'}));
      }
      final updated = await SupabaseService.client
          .from('rental_applications')
          .update({
            'status': 'approved',
            'reviewed_by': uid,
            'reviewed_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', applicationId)
          .inFilter('status', ['pending', 'under_review'])
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Application was not updated. Only the property landlord, '
            'its manager, or an admin can approve it.'));
      }
      try {
        final start = app['preferred_move_in_date'] != null
            ? DateTime.parse(app['preferred_move_in_date'] as String)
            : DateTime.now();
        final end = DateTime(start.year + 1, start.month, start.day)
            .subtract(const Duration(days: 1));
        String date(DateTime d) => d.toIso8601String().split('T').first;
        await SupabaseService.client.from('leases').insert({
          'property_id': app['property_id'],
          'tenant_id': app['tenant_id'],
          'landlord_id': property['landlord_id'],
          'manager_id': property['assigned_manager_id'],
          'start_date': date(start),
          'end_date': date(end),
          'monthly_rent': property['monthly_rent'],
          'security_deposit': property['security_deposit'],
          'status': 'active',
        }).select('id');
        final rented = await SupabaseService.client
            .from('properties')
            .update({'availability_status': 'rented'})
            .eq('id', app['property_id'])
            .select('id');
        if (!affectedRows(rented)) {
          throw StateError('property not marked rented');
        }
      } catch (e) {
        // Best-effort revert so approval is never half-done.
        try {
          await SupabaseService.client
              .from('rental_applications')
              .update({'status': previousStatus}).eq('id', applicationId);
        } catch (_) {}
        return Result.failure(Failure.database(
            'Lease could not be created, so the application was not '
            'approved. Ask the app owner to apply migration '
            '20261230040000_advanced_fixes.sql, then try again.'));
      }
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
      final reason = rejectionReason?.trim();
      if (reason != null && reason.length > 2000) {
        return Result.failure(const Failure.validation(
            {'reason': 'Reason must be 2000 characters or fewer.'}));
      }
      if (status == 'approved') return await approveApplication(applicationId);
      final values = <String, dynamic>{
        'status': status,
        'reviewed_by': uid,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        if (status == 'rejected') 'rejection_reason': reason,
      };
      dynamic updated;
      try {
        updated = await SupabaseService.client
            .from('rental_applications')
            .update(values)
            .eq('id', applicationId)
            .select('id');
      } catch (e) {
        // rejection_reason column arrives with migration 20261230040000;
        // until then still record the decision itself.
        if (!isMissingColumn(e) || !values.containsKey('rejection_reason')) {
          rethrow;
        }
        updated = await SupabaseService.client
            .from('rental_applications')
            .update(values..remove('rejection_reason'))
            .eq('id', applicationId)
            .select('id');
      }
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Application was not updated. You may not have permission, '
            'or it no longer exists.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final applicationRepositoryProvider =
    Provider<ApplicationRepositoryImpl>((ref) => ApplicationRepositoryImpl());

// autoDispose + auth-keyed: no cross-user cache leak (audit §4.1).
final myApplicationsProvider =
    FutureProvider.autoDispose<List<RentalApplicationModel>>((ref) async {
  watchAuthUid(ref);
  final r = await ref.read(applicationRepositoryProvider).myApplications();
  return r.fold((f) => throw f, (v) => v);
});
final approvedApplicationsProvider =
    FutureProvider.autoDispose<List<RentalApplicationModel>>((ref) async {
  watchAuthUid(ref);
  final r =
      await ref.read(applicationRepositoryProvider).approvedApplications();
  return r.fold((f) => throw f, (v) => v);
});
final reviewApplicationsProvider =
    FutureProvider.autoDispose<List<RentalApplicationModel>>((ref) async {
  watchAuthUid(ref);
  final r = await ref.read(applicationRepositoryProvider).reviewApplications();
  return r.fold((f) => throw f, (v) => v);
});
final applicationDetailProvider = FutureProvider.autoDispose
    .family<RentalApplicationModel, String>((ref, id) async {
  watchAuthUid(ref);
  final r = await ref.read(applicationRepositoryProvider).getById(id);
  return r.fold((f) => throw f, (v) => v);
});
