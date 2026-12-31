import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth_scope.dart';
import '../../../core/errors/failure.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/utils/error_mapper.dart';
import '../../profile/data/models/profile_model.dart';
import '../../properties/data/models/property_model.dart';
import '../../verification/data/models/user_document_model.dart';

/// Real admin actions (audit §3.1: the four admin screens were stubs, so
/// property/identity approval could never happen in-app).
///
/// Approval goes through the atomic RPCs in migration
/// 20261230040000_advanced_fixes.sql (`admin_review_property`,
/// `admin_review_identity`). If that migration has not been applied yet,
/// the fallback performs the same writes directly — RLS + guard triggers
/// already restrict them to admins — and checks affected rows so a
/// 0-row (RLS-filtered) write is never reported as success.
class AdminRepositoryImpl {
  Future<Result<List<PropertyModel>, Failure>> listProperties(
      {String? verificationStatus}) async {
    try {
      var query = SupabaseService.client.from('properties').select();
      if (verificationStatus != null) {
        query = query.eq('verification_status', verificationStatus);
      }
      final data = await query.order('created_at', ascending: false).limit(200);
      return Result.success((data as List)
          .map((j) =>
              PropertyModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<PropertyModel?, Failure>> getProperty(String id) async {
    try {
      final data = await SupabaseService.client
          .from('properties')
          .select()
          .eq('id', id)
          .maybeSingle();
      return Result.success(data == null
          ? null
          : PropertyModel.fromJson(Map<String, dynamic>.from(data)));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<ProfileModel?, Failure>> getProfile(String id) async {
    try {
      final data = await SupabaseService.client
          .from('profiles')
          .select()
          .eq('id', id)
          .maybeSingle();
      return Result.success(data == null
          ? null
          : ProfileModel.fromJson(Map<String, dynamic>.from(data)));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> reviewProperty({
    required String propertyId,
    required bool approve,
    String? rejectionReason,
  }) async {
    final reason = rejectionReason?.trim();
    if (!approve && (reason == null || reason.isEmpty)) {
      return Result.failure(const Failure.validation(
          {'reason': 'Please give a reason for rejecting.'}));
    }
    if (reason != null && reason.length > 2000) {
      return Result.failure(const Failure.validation(
          {'reason': 'Reason must be 2000 characters or fewer.'}));
    }
    try {
      await SupabaseService.client.rpc('admin_review_property', params: {
        'p_property_id': propertyId,
        'p_approve': approve,
        'p_rejection_reason': approve ? null : reason,
      });
      return const Result.success(null);
    } catch (e, st) {
      if (!isMissingFunction(e)) {
        return Result.failure(ErrorMapper.mapError(e, st));
      }
    }
    // Fallback: direct admin update (pre-migration databases).
    try {
      final updated = await SupabaseService.client
          .from('properties')
          .update({
            'verification_status': approve ? 'approved' : 'rejected',
            'rejection_reason': approve ? null : reason,
          })
          .eq('id', propertyId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Property was not updated. You may not have admin access, '
            'or it no longer exists.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Profiles awaiting identity review, plus their pending documents.
  Future<Result<List<ProfileModel>, Failure>> listProfiles(
      {String? verificationStatus, String? accountStatus}) async {
    try {
      var query = SupabaseService.client.from('profiles').select();
      if (verificationStatus != null) {
        query = query.eq('verification_status', verificationStatus);
      }
      if (accountStatus != null) {
        query = query.eq('account_status', accountStatus);
      }
      final data = await query.order('created_at', ascending: false).limit(200);
      return Result.success((data as List)
          .map(
              (j) => ProfileModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<List<UserDocumentModel>, Failure>> listDocuments(
      {String? userId, String? verificationStatus}) async {
    try {
      var query = SupabaseService.client.from('user_documents').select();
      if (userId != null) query = query.eq('user_id', userId);
      if (verificationStatus != null) {
        query = query.eq('verification_status', verificationStatus);
      }
      final data = await query.order('created_at', ascending: false).limit(200);
      return Result.success((data as List)
          .map((j) =>
              UserDocumentModel.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  /// Approve/reject a user's identity: pending documents and the profile
  /// verification_status move together (RPC), so the status screen and
  /// dashboards agree with the queue.
  Future<Result<void, Failure>> reviewIdentity({
    required String userId,
    required bool approve,
    String? rejectionReason,
  }) async {
    final reason = rejectionReason?.trim();
    if (!approve && (reason == null || reason.isEmpty)) {
      return Result.failure(const Failure.validation(
          {'reason': 'Please give a reason for rejecting.'}));
    }
    if (reason != null && reason.length > 2000) {
      return Result.failure(const Failure.validation(
          {'reason': 'Reason must be 2000 characters or fewer.'}));
    }
    try {
      await SupabaseService.client.rpc('admin_review_identity', params: {
        'p_user_id': userId,
        'p_approve': approve,
        'p_rejection_reason': approve ? null : reason,
      });
      return const Result.success(null);
    } catch (e, st) {
      if (!isMissingFunction(e)) {
        return Result.failure(ErrorMapper.mapError(e, st));
      }
    }
    try {
      final uid = SupabaseService.currentUser?.id;
      final now = DateTime.now().toUtc().toIso8601String();
      await SupabaseService.client
          .from('user_documents')
          .update({
            'verification_status': approve ? 'approved' : 'rejected',
            'rejection_reason': approve ? null : reason,
            'reviewed_by': uid,
            'reviewed_at': now,
          })
          .eq('user_id', userId)
          .eq('verification_status', 'pending')
          .select('id');
      final updated = await SupabaseService.client
          .from('profiles')
          .update({'verification_status': approve ? 'approved' : 'rejected'})
          .eq('id', userId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Identity was not updated. You may not have admin access, '
            'or the user no longer exists.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> setAccountStatus(
      String userId, String status) async {
    if (!['active', 'suspended', 'pending_review'].contains(status)) {
      return Result.failure(
          const Failure.validation({'status': 'Invalid account status.'}));
    }
    if (userId == SupabaseService.currentUser?.id && status != 'active') {
      return Result.failure(const Failure.validation(
          {'status': 'You cannot suspend your own account.'}));
    }
    try {
      final updated = await SupabaseService.client
          .from('profiles')
          .update({'account_status': status})
          .eq('id', userId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Account was not updated. You may not have admin access.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> setRole(String userId, String role) async {
    if (!['tenant', 'landlord', 'property_manager', 'admin'].contains(role)) {
      return Result.failure(
          const Failure.validation({'role': 'Invalid role.'}));
    }
    if (userId == SupabaseService.currentUser?.id && role != 'admin') {
      return Result.failure(const Failure.validation(
          {'role': 'You cannot remove your own admin role.'}));
    }
    try {
      final updated = await SupabaseService.client
          .from('profiles')
          .update({'role': role})
          .eq('id', userId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Role was not updated. You may not have admin access.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<List<Map<String, dynamic>>, Failure>> listAuditLogs() async {
    try {
      final data = await SupabaseService.client
          .from('audit_logs')
          .select('id, performed_by, action, entity, entity_id, created_at')
          .order('created_at', ascending: false)
          .limit(100);
      return Result.success((data as List)
          .map((j) => Map<String, dynamic>.from(j as Map))
          .toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final adminRepositoryProvider =
    Provider<AdminRepositoryImpl>((ref) => AdminRepositoryImpl());

List<T> _unwrap<T>(Result<List<T>, Failure> r) =>
    r.fold((f) => throw f, (v) => v);

final pendingPropertiesProvider =
    FutureProvider.autoDispose<List<PropertyModel>>((ref) async {
  watchAuthUid(ref);
  return _unwrap(await ref
      .read(adminRepositoryProvider)
      .listProperties(verificationStatus: 'pending'));
});

final propertyReviewProvider =
    FutureProvider.autoDispose.family<PropertyModel?, String>((ref, id) async {
  watchAuthUid(ref);
  final r = await ref.read(adminRepositoryProvider).getProperty(id);
  return r.fold((f) => throw f, (v) => v);
});

final identityProfileProvider =
    FutureProvider.autoDispose.family<ProfileModel?, String>((ref, id) async {
  watchAuthUid(ref);
  final r = await ref.read(adminRepositoryProvider).getProfile(id);
  return r.fold((f) => throw f, (v) => v);
});

final pendingIdentitiesProvider =
    FutureProvider.autoDispose<List<ProfileModel>>((ref) async {
  watchAuthUid(ref);
  return _unwrap(await ref
      .read(adminRepositoryProvider)
      .listProfiles(verificationStatus: 'pending'));
});

final identityDocumentsProvider = FutureProvider.autoDispose
    .family<List<UserDocumentModel>, String>((ref, userId) async {
  watchAuthUid(ref);
  return _unwrap(
      await ref.read(adminRepositoryProvider).listDocuments(userId: userId));
});

final adminUsersProvider =
    FutureProvider.autoDispose<List<ProfileModel>>((ref) async {
  watchAuthUid(ref);
  return _unwrap(await ref.read(adminRepositoryProvider).listProfiles());
});

final suspendedUsersProvider =
    FutureProvider.autoDispose<List<ProfileModel>>((ref) async {
  watchAuthUid(ref);
  return _unwrap(await ref
      .read(adminRepositoryProvider)
      .listProfiles(accountStatus: 'suspended'));
});

final auditLogsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  watchAuthUid(ref);
  return _unwrap(await ref.read(adminRepositoryProvider).listAuditLogs());
});
