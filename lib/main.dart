import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/config/environment_config.dart';
import 'core/services/supabase_service.dart';

bool _fatalErrorShown = false;

/// Show a plain, friendly error screen instead of a blank/crashed app.
/// Only the first fatal error replaces the UI, to avoid error loops.
void _showFatalError(Object error, StackTrace stackTrace) {
  debugPrint('Rental Guru fatal error: $error\n$stackTrace');
  if (_fatalErrorShown) return;
  _fatalErrorShown = true;
  runApp(const AppErrorApp());
}

void main() {
  // Catch uncaught async errors that would otherwise vanish silently.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Framework (build/layout) errors: report them, and let
    // ErrorWidget.builder below render a plain message in place of the
    // broken widget instead of the red/grey crash box.
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('Rental Guru framework error: ${details.exception}\n'
          '${details.stack}');
    };
    ErrorWidget.builder = (details) => const Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Something went wrong on this screen. '
                  'Please go back or restart the app.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        );
    // Errors from the platform/engine that reach neither of the above.
    ui.PlatformDispatcher.instance.onError = (error, stackTrace) {
      _showFatalError(error, stackTrace);
      return true;
    };

    // Lock orientation once at startup, not on every root rebuild.
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    if (!EnvironmentConfig.isConfigured) {
      runApp(ConfigMissingApp(missing: EnvironmentConfig.missing));
      return;
    }
    try {
      await SupabaseService.initialize();
    } catch (error, stackTrace) {
      _showFatalError(error, stackTrace);
      return;
    }
    runApp(const ProviderScope(child: RentalApp()));
  }, _showFatalError);
}

/// Plain full-screen error shown after an uncaught fatal error.
class AppErrorApp extends StatelessWidget {
  const AppErrorApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 64),
                  SizedBox(height: 16),
                  Text(
                    'Something went wrong.',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Please restart the app (or reload the page) and '
                    'try again. If it keeps happening, contact support.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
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
