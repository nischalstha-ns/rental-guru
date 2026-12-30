import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simple English / Nepali labels for the main screens. Full translation
/// of every string is future work; the words a first-time user taps most
/// (nav, dashboards, Add Tenant) switch instantly and the choice persists.
enum AppLanguage { en, ne }

class AppLanguageNotifier extends StateNotifier<AppLanguage> {
  AppLanguageNotifier() : super(AppLanguage.en) {
    _restore();
  }
  static const _key = 'rent_guru_language';
  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_key) == 'ne') state = AppLanguage.ne;
    } catch (_) {}
  }

  Future<void> set(AppLanguage lang) async {
    state = lang;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, lang.name);
    } catch (_) {}
  }

  Future<void> toggle() =>
      set(state == AppLanguage.en ? AppLanguage.ne : AppLanguage.en);
}

final appLanguageProvider =
    StateNotifierProvider<AppLanguageNotifier, AppLanguage>(
        (_) => AppLanguageNotifier());

const _ne = <String, String>{
  'Home': 'गृह',
  'Dashboard': 'गृह',
  'Homes': 'घरहरू',
  'Properties': 'घरहरू',
  'My Properties': 'मेरा घरहरू',
  'Requests': 'आवेदनहरू',
  'Applications': 'आवेदनहरू',
  'Rent': 'भाडा',
  'Payments': 'भाडा',
  'Repairs': 'मर्मत',
  'Maintenance': 'मर्मत',
  'Alerts': 'सूचनाहरू',
  'Notifications': 'सूचनाहरू',
  'Messages': 'सन्देशहरू',
  'Profile': 'प्रोफाइल',
  'Settings': 'सेटिङ',
  'Tenants': 'भाडावालहरू',
  'Leases': 'सम्झौताहरू',
  'Reports': 'रिपोर्ट',
  'Add Tenant': 'भाडावाल थप्नुहोस्',
  'Add Property': 'घर थप्नुहोस्',
  'More': 'थप',
  'Sign out': 'बाहिर निस्कनुहोस्',
};

extension SimpleLabel on AppLanguage {
  String t(String english) =>
      this == AppLanguage.ne ? (_ne[english] ?? english) : english;
  String get toggleLabel => this == AppLanguage.ne ? 'नेपाली' : 'English';
}

/// Labelled language pill for headers (same pattern as appearance pill).
class LanguageToggleButton extends ConsumerWidget {
  const LanguageToggleButton({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(appLanguageProvider);
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      key: const ValueKey('language-toggle'),
      borderRadius: BorderRadius.circular(999),
      onTap: () => ref.read(appLanguageProvider.notifier).toggle(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.language_outlined, size: 18, color: cs.onSurface),
          if (!compact) ...[
            const SizedBox(width: 6),
            Text(lang.toggleLabel,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface)),
          ],
        ]),
      ),
    );
  }
}
