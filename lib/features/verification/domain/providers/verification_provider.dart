import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'dart:typed_data';
import 'package:uuid/uuid.dart';
import '../../../../core/auth_scope.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/utils/upload_validation.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/supabase_service.dart';
import '../../data/models/user_document_model.dart';

/// Document types the DB enum accepts (incl. citizenship_back and
/// live_face_photo, added by the 20261230020000 migration).
const allowedDocumentTypes = {
  'national_id',
  'citizenship_front',
  'citizenship_back',
  'passport',
  'landlord_identity',
  'property_manager_identity',
  'live_face_photo',
};

class VerificationRepositoryImpl {
  /// Uploads the actual [bytes] (web-safe: callers read XFile.readAsBytes(),
  /// never dart:io File). [filePath]/[mimeType]/[fileSize] from the caller
  /// are ignored for storage decisions: type is sniffed from magic bytes,
  /// size is bytes.length, and the object path is server-shaped
  /// (own-uid/uuid.sniffed-ext) so no caller input reaches the path.
  Future<Result<void, Failure>> uploadDocument({
    required String userId,
    required String documentType,
    required String filePath,
    required String mimeType,
    required int fileSize,
    List<int>? bytes,
  }) async {
    String? objectPath;
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null || uid != userId) {
        return Result.failure(
            const Failure.auth('Please sign in to upload documents.'));
      }
      if (!allowedDocumentTypes.contains(documentType)) {
        return Result.failure(const Failure.validation(
            {'document': 'Please choose a valid document type.'}));
      }
      if (bytes == null || bytes.isEmpty) {
        return Result.failure(const Failure.validation(
            {'document': 'Please choose a document photo first.'}));
      }
      if (bytes.length > AppConstants.maxUploadSizeBytes) {
        return Result.failure(const Failure.validation(
            {'document': 'Document must be 10 MB or smaller.'}));
      }
      final sniffed = sniffDocument(bytes);
      if (sniffed == null) {
        return Result.failure(const Failure.validation(
            {'document': 'Only JPEG, PNG or PDF documents are accepted.'}));
      }
      final docId = const Uuid().v4();
      final bucket = AppConstants.bucketUserDocuments;
      objectPath = '$uid/$docId${sniffed.extension}';
      await SupabaseService.storage.from(bucket).uploadBinary(
          objectPath, Uint8List.fromList(bytes),
          fileOptions: FileOptions(contentType: sniffed.mimeType));
      try {
        await SupabaseService.client.from('user_documents').insert({
          'id': docId,
          'user_id': uid,
          'document_type': documentType,
          'file_path': objectPath,
          'mime_type': sniffed.mimeType,
          'file_size': bytes.length,
          'verification_status': AppConstants.verificationStatusPending,
        });
      } catch (_) {
        // Do not leave an orphaned identity document in storage when the
        // metadata row could not be created.
        try {
          await SupabaseService.storage.from(bucket).remove([objectPath]);
        } catch (_) {}
        rethrow;
      }
      // Audit §3.2: move the profile to `pending` so the status screen
      // and dashboards stop saying "not submitted" and inviting
      // duplicate uploads. Migration 20261230040000 also does this in a
      // trigger and relaxes guard_profiles for exactly this own-user
      // transition (not_submitted/rejected/pending -> pending); an
      // already-approved profile is left approved. 0 rows + not
      // approved = the status did not move: say so honestly instead of
      // a false success.
      final updated = await SupabaseService.client
          .from('profiles')
          .update(
              {'verification_status': AppConstants.verificationStatusPending})
          .eq('id', uid)
          .inFilter(
              'verification_status', ['not_submitted', 'rejected', 'pending'])
          .select('id');
      if (!affectedRows(updated)) {
        final profile = await SupabaseService.client
            .from('profiles')
            .select('verification_status')
            .eq('id', uid)
            .maybeSingle();
        if (profile?['verification_status'] !=
            AppConstants.verificationStatusApproved) {
          return Result.failure(const Failure.database(
              'Document saved, but your verification status could not '
              'be set to pending. Ask the app owner to apply migration '
              '20261230040000_advanced_fixes.sql.'));
        }
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }

  Future<Result<List<UserDocumentModel>, Failure>> getUserDocuments(
      String userId) async {
    try {
      final uid = SupabaseService.currentUser?.id;
      if (uid == null || uid != userId) {
        return Result.failure(
            const Failure.auth('Please sign in to view documents.'));
      }
      final data = await SupabaseService.client
          .from('user_documents')
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(50);
      return Result.success(
          (data as List).map((j) => UserDocumentModel.fromJson(j)).toList());
    } catch (e, st) {
      return Result.failure(ErrorMapper.mapError(e, st));
    }
  }
}

final verificationRepositoryProvider =
    Provider<VerificationRepositoryImpl>((ref) => VerificationRepositoryImpl());
