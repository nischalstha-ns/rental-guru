import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthException;
import 'package:uuid/uuid.dart';

import '../../core/auth_scope.dart';
import '../../core/errors/failure.dart';
import '../../core/errors/result.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/error_mapper.dart';
import '../../core/utils/upload_validation.dart';

/// Data access for the better-features pass. Everything degrades
/// honestly until migration 20261231070000_better_features.sql is
/// applied: reads return empty/null with [BetterData.setupNeeded],
/// writes return a plain "database update needed" failure — never a
/// crash and never a fake success.
bool isBetterMissingTable(Object e) {
  final t = e.toString();
  return t.contains('PGRST205') ||
      t.contains('PGRST204') ||
      t.contains('42P01') ||
      t.contains('42703') ||
      t.contains('does not exist') ||
      t.contains('Could not find the table') ||
      t.contains('Could not find the');
}

const betterSetupMessage =
    'Database update needed: the owner must run migration '
    '20261231070000_better_features.sql in Supabase first.';

Failure _failure(Object e, StackTrace st) => isBetterMissingTable(e)
    ? const Failure.validation({'setup': betterSetupMessage})
    : ErrorMapper.mapError(e, st);

/// Landlord static-QR settings. The QR images are the landlord's own
/// eSewa/FonePay QR screenshots in the public property-images bucket
/// (they are meant to be shown to tenants); account labels are plain
/// text the landlord chooses to share. No merchant secret anywhere.
class PaymentQrSettings {
  const PaymentQrSettings({
    required this.landlordId,
    this.esewaQrPath,
    this.esewaLabel,
    this.fonepayQrPath,
    this.fonepayLabel,
    this.bankLabel,
    this.setupNeeded = false,
  });
  final String landlordId;
  final String? esewaQrPath;
  final String? esewaLabel;
  final String? fonepayQrPath;
  final String? fonepayLabel;
  final String? bankLabel;
  final bool setupNeeded;

  bool get hasAnyQr => esewaQrPath != null || fonepayQrPath != null;

  factory PaymentQrSettings.fromJson(Map<String, dynamic> j) =>
      PaymentQrSettings(
        landlordId: j['landlord_id'].toString(),
        esewaQrPath: j['esewa_qr_path'] as String?,
        esewaLabel: j['esewa_label'] as String?,
        fonepayQrPath: j['fonepay_qr_path'] as String?,
        fonepayLabel: j['fonepay_label'] as String?,
        bankLabel: j['bank_label'] as String?,
      );

  String? qrPathFor(String methodCode) => switch (methodCode) {
        'esewa' => esewaQrPath,
        'fonepay' => fonepayQrPath,
        _ => null,
      };
  String? labelFor(String methodCode) => switch (methodCode) {
        'esewa' => esewaLabel,
        'fonepay' => fonepayLabel,
        'bank' => bankLabel,
        _ => null,
      };
}

class PropertyPhoto {
  const PropertyPhoto(
      {required this.id,
      required this.propertyId,
      required this.filePath,
      this.isPrimary = false});
  final String id;
  final String propertyId;
  final String filePath;
  final bool isPrimary;
  factory PropertyPhoto.fromJson(Map<String, dynamic> j) => PropertyPhoto(
        id: j['id'].toString(),
        propertyId: j['property_id'].toString(),
        filePath: j['file_path'].toString(),
        isPrimary: j['is_primary'] == true,
      );
}

class BetterRepository {
  String publicImageUrl(String path) =>
      SupabaseService.storage.from('property-images').getPublicUrl(path);

  // ---- static QR settings -------------------------------------------
  Future<Result<PaymentQrSettings?, Failure>> loadQrSettings(
      String landlordId) async {
    try {
      final row = await SupabaseService.client
          .from('landlord_payment_settings')
          .select()
          .eq('landlord_id', landlordId)
          .maybeSingle();
      return Result.success(row == null
          ? null
          : PaymentQrSettings.fromJson(Map<String, dynamic>.from(row)));
    } catch (e, st) {
      if (isBetterMissingTable(e)) {
        return Result.success(
            PaymentQrSettings(landlordId: landlordId, setupNeeded: true));
      }
      return Result.failure(_failure(e, st));
    }
  }

  /// Upload a QR image (own folder in property-images) and return its
  /// storage path. Type is sniffed from bytes, never trusted.
  Future<Result<String, Failure>> uploadQrImage(
      String methodCode, List<int> bytes) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    if (!['esewa', 'fonepay'].contains(methodCode)) {
      return Result.failure(
          const Failure.validation({'method': 'Unknown QR method.'}));
    }
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      return Result.failure(const Failure.validation(
          {'qr': 'QR image must be 5 MB or smaller.'}));
    }
    final sniffed = sniffImage(bytes);
    if (sniffed == null) {
      return Result.failure(const Failure.validation(
          {'qr': 'Only JPEG, PNG or WebP QR images are accepted.'}));
    }
    try {
      final path = '$uid/payment-qr-$methodCode${sniffed.extension}';
      await SupabaseService.storage.from('property-images').uploadBinary(
          path, Uint8List.fromList(bytes),
          fileOptions:
              FileOptions(contentType: sniffed.mimeType, upsert: true));
      return Result.success(path);
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }

  Future<Result<void, Failure>> saveQrSettings({
    String? esewaQrPath,
    String? esewaLabel,
    String? fonepayQrPath,
    String? fonepayLabel,
    String? bankLabel,
  }) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    for (final (value, label) in [
      (esewaLabel, 'eSewa label'),
      (fonepayLabel, 'FonePay label'),
      (bankLabel, 'Bank label'),
    ]) {
      if (value != null && value.trim().length > 255) {
        return Result.failure(Failure.validation(
            {'label': '$label must be 255 characters or fewer.'}));
      }
    }
    String? clean(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
    try {
      await SupabaseService.client.from('landlord_payment_settings').upsert({
        'landlord_id': uid,
        'esewa_qr_path': clean(esewaQrPath),
        'esewa_label': clean(esewaLabel),
        'fonepay_qr_path': clean(fonepayQrPath),
        'fonepay_label': clean(fonepayLabel),
        'bank_label': clean(bankLabel),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'landlord_id');
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }

  // ---- property photos ------------------------------------------------
  Future<Result<List<PropertyPhoto>, Failure>> listPropertyPhotos(
      String propertyId) async {
    try {
      final data = await SupabaseService.client
          .from('properties_images')
          .select('id, property_id, file_path, is_primary, sort_order')
          .eq('property_id', propertyId)
          .order('sort_order', ascending: true)
          .limit(30);
      return Result.success((data as List)
          .map((j) =>
              PropertyPhoto.fromJson(Map<String, dynamic>.from(j as Map)))
          .toList());
    } catch (e, st) {
      if (isBetterMissingTable(e)) return const Result.success([]);
      return Result.failure(_failure(e, st));
    }
  }

  /// Upload one property photo + metadata row. If the row insert
  /// fails the uploaded object is removed (no orphans).
  Future<Result<PropertyPhoto, Failure>> uploadPropertyPhoto(
      String propertyId, List<int> bytes,
      {bool makePrimary = false}) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      return Result.failure(const Failure.validation(
          {'photo': 'Photo must be 5 MB or smaller.'}));
    }
    final sniffed = sniffImage(bytes);
    if (sniffed == null) {
      return Result.failure(const Failure.validation(
          {'photo': 'Only JPEG, PNG or WebP photos are accepted.'}));
    }
    final path = '$uid/$propertyId/${const Uuid().v4()}${sniffed.extension}';
    try {
      await SupabaseService.storage.from('property-images').uploadBinary(
          path, Uint8List.fromList(bytes),
          fileOptions: FileOptions(contentType: sniffed.mimeType));
      try {
        if (makePrimary) {
          await SupabaseService.client
              .from('properties_images')
              .update({'is_primary': false}).eq('property_id', propertyId);
        }
        final row = await SupabaseService.client
            .from('properties_images')
            .insert({
              'property_id': propertyId,
              'file_path': path,
              'mime_type': sniffed.mimeType,
              'is_primary': makePrimary,
            })
            .select('id, property_id, file_path, is_primary')
            .single();
        return Result.success(
            PropertyPhoto.fromJson(Map<String, dynamic>.from(row)));
      } catch (_) {
        try {
          await SupabaseService.storage.from('property-images').remove([path]);
        } catch (_) {}
        rethrow;
      }
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }

  Future<Result<void, Failure>> deletePropertyPhoto(PropertyPhoto photo) async {
    try {
      final deleted = await SupabaseService.client
          .from('properties_images')
          .delete()
          .eq('id', photo.id)
          .select('id');
      if (!affectedRows(deleted)) {
        return Result.failure(const Failure.auth(
            'Photo was not deleted. Only the property landlord, its '
            'manager, or an admin can delete it.'));
      }
      try {
        await SupabaseService.storage
            .from('property-images')
            .remove([photo.filePath]);
      } catch (_) {
        // Row is gone; a leftover public object is reported honestly
        // by the caller only if needed. Do not fail the delete.
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }

  /// First photo per property (primary first) for listing cards.
  Future<Map<String, String>> primaryPhotoPaths(
      List<String> propertyIds) async {
    if (propertyIds.isEmpty) return const {};
    try {
      final data = await SupabaseService.client
          .from('properties_images')
          .select('property_id, file_path, is_primary, sort_order')
          .inFilter('property_id', propertyIds)
          .order('is_primary', ascending: false)
          .order('sort_order', ascending: true)
          .limit(300);
      final out = <String, String>{};
      for (final row in data as List) {
        final map = Map<String, dynamic>.from(row as Map);
        out.putIfAbsent(
            map['property_id'].toString(), () => map['file_path'].toString());
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  // ---- maintenance / meter photos -------------------------------------
  /// Upload a photo for a maintenance request or meter reading into
  /// the caller's own folder; returns the storage path to store on
  /// the row (maintenance_requests.photo_path /
  /// utility_bills.meter_photo_path from the better-features SQL).
  /// Tenant uploads land in property-images too: the migration adds
  /// an own-folder insert policy for active tenants.
  Future<Result<String, Failure>> uploadEvidencePhoto(
      String kind, List<int> bytes) async {
    final uid = SupabaseService.currentUser?.id;
    if (uid == null) {
      return Result.failure(const Failure.auth('Please sign in.'));
    }
    if (!['maintenance', 'meter', 'payment'].contains(kind)) {
      return Result.failure(
          const Failure.validation({'kind': 'Unknown photo kind.'}));
    }
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      return Result.failure(const Failure.validation(
          {'photo': 'Photo must be 5 MB or smaller.'}));
    }
    final sniffed = sniffImage(bytes);
    if (sniffed == null) {
      return Result.failure(const Failure.validation(
          {'photo': 'Only JPEG, PNG or WebP photos are accepted.'}));
    }
    try {
      final path = '$uid/$kind/${const Uuid().v4()}${sniffed.extension}';
      await SupabaseService.storage.from('property-images').uploadBinary(
          path, Uint8List.fromList(bytes),
          fileOptions: FileOptions(contentType: sniffed.mimeType));
      return Result.success(path);
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }

  /// Attach an uploaded photo path to a maintenance request the
  /// caller is a party to (RLS + guard enforce).
  Future<Result<void, Failure>> attachMaintenancePhoto(
      String requestId, String photoPath) async {
    try {
      final updated = await SupabaseService.client
          .from('maintenance_requests')
          .update({'photo_path': photoPath})
          .eq('id', requestId)
          .select('id');
      if (!affectedRows(updated)) {
        return Result.failure(const Failure.auth(
            'Photo was not attached. You may not be a party to this '
            'request, or the database update is still pending.'));
      }
      return const Result.success(null);
    } catch (e, st) {
      return Result.failure(_failure(e, st));
    }
  }
}

final betterRepositoryProvider =
    Provider<BetterRepository>((ref) => BetterRepository());

/// QR settings for a landlord (tenant Pay Rent screen / landlord
/// Settings). Null = landlord has not set any QR up yet.
final paymentQrSettingsProvider = FutureProvider.autoDispose
    .family<PaymentQrSettings?, String>((ref, landlordId) async {
  watchAuthUid(ref);
  if (landlordId.isEmpty) return null;
  final result =
      await ref.read(betterRepositoryProvider).loadQrSettings(landlordId);
  return result.fold((f) => throw f, (v) => v);
});

final propertyPhotosProvider = FutureProvider.autoDispose
    .family<List<PropertyPhoto>, String>((ref, propertyId) async {
  watchAuthUid(ref);
  final result =
      await ref.read(betterRepositoryProvider).listPropertyPhotos(propertyId);
  return result.fold((f) => throw f, (v) => v);
});
