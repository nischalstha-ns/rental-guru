import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'dart:typed_data';
import '../../../../core/auth_scope.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/utils/upload_validation.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/profile_model.dart';

class ProfileRepositoryImpl {
  Future<Result<ProfileModel, Failure>> getProfile(String userId) async {
    try {
      final data = await SupabaseService.client
          .from('profiles')
          .select()
          .eq('id', userId)
          .single();
      return Result.success(ProfileModel.fromJson(data));
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> updateProfile(
      String userId, Map<String, dynamic> updates) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null || uid != userId) {
        return Result.failure(
            const Failure.auth('You can only update your own profile.'));
      }
      // Allowlist only; role/verification/account status are admin-managed
      // (also enforced by the DB guard trigger).
      final safe = <String, dynamic>{};
      final name = updates['full_name'];
      if (name is String) {
        final trimmed = name.trim();
        if (trimmed.isEmpty || trimmed.length > 255) {
          return Result.failure(const Failure.validation(
              {'full_name': 'Please enter a valid name.'}));
        }
        safe['full_name'] = trimmed;
      }
      final phone = updates['phone'];
      if (phone is String) {
        final trimmed = phone.trim();
        if (trimmed.length > 20 ||
            (trimmed.isNotEmpty &&
                !RegExp(r'^[\d\s+()-]{7,20}$').hasMatch(trimmed))) {
          return Result.failure(const Failure.validation(
              {'phone': 'Please enter a valid phone number.'}));
        }
        safe['phone'] = trimmed.isEmpty ? null : trimmed;
      }
      final avatar = updates['avatar_path'];
      if (avatar is String) {
        // Only an object inside the caller's own avatar folder.
        if (!avatar.startsWith('$uid/') || avatar.contains('..')) {
          return Result.failure(
              const Failure.validation({'avatar_path': 'Invalid avatar.'}));
        }
        safe['avatar_path'] = avatar;
      }
      if (safe.isEmpty) return const Result.success(null);
      final updated = await SupabaseService.client
          .from('profiles')
          .update(safe)
          .eq('id', uid)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Profile was not updated. Please sign in again.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<void, Failure>> uploadAvatar(
      String userId, List<int> imageData) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null || uid != userId) {
        return Result.failure(
            const Failure.auth('You can only update your own profile.'));
      }
      if (imageData.isEmpty || imageData.length > 2 * 1024 * 1024) {
        return Result.failure(const Failure.validation(
            {'avatar': 'Avatar must be 2 MB or smaller.'}));
      }
      final sniffed = sniffImage(imageData);
      if (sniffed == null) {
        return Result.failure(const Failure.validation(
            {'avatar': 'Only JPEG, PNG or WebP images are accepted.'}));
      }
      final path = '$uid/avatar${sniffed.extension}';
      await SupabaseService.storage
          .from(AppConstants.bucketUserAvatars)
          .uploadBinary(path, Uint8List.fromList(imageData),
              fileOptions:
                  FileOptions(contentType: sniffed.mimeType, upsert: true));
      final updated = await SupabaseService.client
          .from('profiles')
          .update({'avatar_path': path})
          .eq('id', uid)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Avatar was uploaded but your profile was not updated.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final profileRepositoryProvider =
    Provider<ProfileRepositoryImpl>((ref) => ProfileRepositoryImpl());
