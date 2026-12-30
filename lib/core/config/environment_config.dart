import 'dart:convert';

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
      isValidSupabaseUrl(supabaseUrl) && isPublishableKey(supabaseKey);
  static List<String> get missing => [
        if (!isValidSupabaseUrl(supabaseUrl)) 'SUPABASE_URL',
        if (!isPublishableKey(supabaseKey)) 'SUPABASE_PUBLISHABLE_KEY',
      ];

  /// HTTPS origin only: no credentials, path, query or fragment, so a
  /// misconfigured build cannot silently talk to an unexpected endpoint.
  static bool isValidSupabaseUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.contains('.') &&
        !uri.host.contains('YOUR_PROJECT_ID') &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        uri.query.isEmpty &&
        uri.fragment.isEmpty;
  }

  /// Only a publishable/anon key may ship in the client. A service-role
  /// JWT (role claim) or a secret key (sb_secret_...) bypasses RLS, so
  /// refuse to start with one instead of leaking it in the web bundle.
  static bool isPublishableKey(String value) {
    final key = value.trim();
    if (key.isEmpty || key.contains('your_supabase')) return false;
    if (key.startsWith('sb_secret_')) return false;
    final parts = key.split('.');
    if (parts.length == 3) {
      try {
        final payload =
            utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
        final claims = jsonDecode(payload);
        if (claims is Map && claims['role'] == 'service_role') return false;
      } catch (_) {
        return false; // JWT-shaped but undecodable: fail closed.
      }
    }
    return true;
  }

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
