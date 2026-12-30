import 'package:flutter/foundation.dart';

/// Runtime configuration supplied with `--dart-define`.
/// Only the publishable/anon key belongs in the app; never a service-role key.
class EnvironmentConfig {
  EnvironmentConfig._();
  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _publishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static String get supabaseUrl => _url.trim();
  static String get supabaseKey => _publishableKey.trim().isNotEmpty
      ? _publishableKey.trim()
      : _anonKey.trim();
  static bool get isConfigured =>
      supabaseUrl.startsWith('https://') &&
      !supabaseUrl.contains('YOUR_PROJECT_ID') &&
      supabaseKey.isNotEmpty &&
      !supabaseKey.contains('your_supabase');
  static List<String> get missing => [
        if (!supabaseUrl.startsWith('https://') ||
            supabaseUrl.contains('YOUR_PROJECT_ID'))
          'SUPABASE_URL',
        if (supabaseKey.isEmpty || supabaseKey.contains('your_supabase'))
          'SUPABASE_PUBLISHABLE_KEY',
      ];
  static bool validate() => isConfigured;

  /// Origin the web build is served from (e.g. the Vercel domain), or null
  /// on non-web platforms where no deep-link scheme is configured yet.
  static String? get webOrigin => kIsWeb ? Uri.base.origin : null;

  /// Where Supabase should send the user after clicking a password-reset
  /// link. Hash routing means the reset screen lives at `/#/reset-password`.
  /// This exact URL (or a wildcard covering it) must also be added to the
  /// Supabase Auth redirect allow-list by the project owner.
  static String? get passwordResetRedirectUrl {
    final origin = webOrigin;
    return origin == null ? null : '$origin/#/reset-password';
  }

  /// Where Supabase should send the user after confirming their email.
  /// Must likewise be on the Supabase Auth redirect allow-list.
  static String? get emailConfirmationRedirectUrl {
    final origin = webOrigin;
    return origin == null ? null : '$origin/#/login';
  }
}
