import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/config/environment_config.dart';
import 'core/services/supabase_service.dart';
import 'app/app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!EnvironmentConfig.isConfigured) {
    runApp(ConfigMissingApp(missing: EnvironmentConfig.missing));
    return;
  }
  await SupabaseService.initialize();
  runApp(const ProviderScope(child: RentalApp()));
}

/// Shown on a fresh clone / misconfigured build instead of crashing.
class ConfigMissingApp extends StatelessWidget {
  final List<String> missing;
  const ConfigMissingApp({super.key, required this.missing});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          appBar: AppBar(title: const Text('Rental Guru setup')),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: SelectableText(
              'Supabase is not configured yet.\n\nMissing: ${missing.join(', ')}\n\n'
              'Run with:\nflutter run \\\n  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_ID.supabase.co \\\n'
              '  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY\n\n'
              'Use only the publishable/anon key in the app — never the service-role key. '
              'See README.md for the full Supabase setup.',
              style: const TextStyle(fontSize: 16, height: 1.5),
            ),
          ),
        ),
      );
}
