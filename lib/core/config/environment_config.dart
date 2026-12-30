/// Runtime configuration supplied with `--dart-define`.
/// Only the publishable/anon key belongs in the app; never a service-role key.
class EnvironmentConfig {
  EnvironmentConfig._();
  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static String get supabaseUrl => _url.trim();
  static String get supabaseKey => _publishableKey.trim().isNotEmpty ? _publishableKey.trim() : _anonKey.trim();
  static bool get isConfigured => supabaseUrl.startsWith('https://') && !supabaseUrl.contains('YOUR_PROJECT_ID') && supabaseKey.isNotEmpty && !supabaseKey.contains('your_supabase');
  static List<String> get missing => [
        if (!supabaseUrl.startsWith('https://') || supabaseUrl.contains('YOUR_PROJECT_ID')) 'SUPABASE_URL',
        if (supabaseKey.isEmpty || supabaseKey.contains('your_supabase')) 'SUPABASE_PUBLISHABLE_KEY',
      ];
  static bool validate() => isConfigured;
}
