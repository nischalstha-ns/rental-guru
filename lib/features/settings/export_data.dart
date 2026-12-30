import 'dart:convert';

import 'notification_prefs.dart';

/// Backup/export payload: the signed-in account summary plus every
/// on-device app setting. Deliberately NOT a database dump — properties,
/// leases and payments live in Supabase and are not copied into a file
/// the user might share by accident. Settings can be restored from this
/// JSON (see [parseSettingsImport]); account fields are informational.
const exportFormatVersion = 1;

String buildExportJson({
  required String appVersion,
  required DateTime exportedAt,
  String? email,
  String? fullName,
  String? phone,
  String? role,
  String? verificationStatus,
  required String themeMode,
  required String language,
  required double textScale,
  required NotificationPrefs notifications,
}) {
  final payload = <String, dynamic>{
    'app': 'Rent Guru',
    'exportFormatVersion': exportFormatVersion,
    'appVersion': appVersion,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'account': {
      'email': email,
      'fullName': fullName,
      'phone': phone,
      'role': role,
      'verificationStatus': verificationStatus,
    },
    'settings': {
      'themeMode': themeMode,
      'language': language,
      'textScale': textScale,
      'notifications': notifications.toJson(),
    },
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// Settings recovered from an export file. Null fields = not present /
/// not valid in the file, so restore only applies what it understands.
class ImportedSettings {
  const ImportedSettings({
    this.themeMode,
    this.language,
    this.textScale,
    this.notifications,
  });
  final String? themeMode; // light | dark | system
  final String? language; // en | ne
  final double? textScale;
  final NotificationPrefs? notifications;

  bool get isEmpty =>
      themeMode == null &&
      language == null &&
      textScale == null &&
      notifications == null;
}

/// Parse pasted export JSON. Returns null when the text is not a Rent
/// Guru export at all; unknown/invalid values are ignored field by field.
ImportedSettings? parseSettingsImport(String text) {
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final settings = decoded['settings'];
  if (settings is! Map<String, dynamic>) return null;

  final theme = settings['themeMode'];
  final language = settings['language'];
  final scale = settings['textScale'];
  final notif = settings['notifications'];
  return ImportedSettings(
    themeMode:
        theme is String && const {'light', 'dark', 'system'}.contains(theme)
            ? theme
            : null,
    language: language is String && const {'en', 'ne'}.contains(language)
        ? language
        : null,
    textScale:
        scale is num && scale >= 0.8 && scale <= 1.5 ? scale.toDouble() : null,
    notifications: notif is Map<String, dynamic>
        ? NotificationPrefs.fromJson(notif)
        : null,
  );
}
