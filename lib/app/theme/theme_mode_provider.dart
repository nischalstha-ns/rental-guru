import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted appearance choice. Default is LIGHT (Stitch look) — the app
/// no longer silently follows a dark OS into a half-dark UI. The user can
/// pick Dark or System in the header toggle / Settings > Appearance, and
/// the choice survives reloads (shared_preferences / localStorage on web).
class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.light) {
    _restore();
  }

  static const _key = 'rent_guru_theme_mode';

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      state = switch (saved) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
    } catch (_) {
      state = ThemeMode.light;
    }
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.name);
    } catch (_) {
      // Persistence is best-effort; the in-session choice still applies.
    }
  }

  /// Header quick toggle: light <-> dark (system resolves to its opposite).
  Future<void> toggle(Brightness current) =>
      set(current == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>(
    (_) => ThemeModeNotifier());

extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
        ThemeMode.light => 'Light',
        ThemeMode.dark => 'Dark',
        ThemeMode.system => 'System',
      };
  IconData get icon => switch (this) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };
}

/// Header appearance menu: Light / Dark / System with a check on current.
class ThemeModeMenuButton extends ConsumerWidget {
  const ThemeModeMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Appearance: ${mode.label}',
      icon: Icon(mode.icon, color: cs.onSurfaceVariant),
      onSelected: (m) => ref.read(themeModeProvider.notifier).set(m),
      itemBuilder: (_) => [
        for (final m in ThemeMode.values)
          PopupMenuItem(
            value: m,
            child: Row(children: [
              Icon(m.icon, size: 19, color: cs.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(child: Text(m.label)),
              if (m == mode) Icon(Icons.check, size: 18, color: cs.primary),
            ]),
          ),
      ],
    );
  }
}
