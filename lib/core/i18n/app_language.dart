import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// English / Nepali labels for the main screens.
///
/// Strings are keyed by their English text: call `lang.t('Settings')` and
/// Nepali users see the translation, everyone else the key itself. A key
/// with no Nepali entry falls back to English rather than showing a blank
/// or a raw key, so partially translated screens degrade gracefully.
/// The choice persists on this device (shared_preferences / localStorage).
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

/// Nepali translations, keyed by the exact English string used in the UI.
/// Keep words simple and spoken-style: many users read Nepali more easily
/// than formal/technical Nepali.
const _ne = <String, String>{
  // Navigation / shell
  'Home': 'गृह',
  'Dashboard': 'गृह',
  'Overview': 'सारांश',
  'Homes': 'घरहरू',
  'Properties': 'घरहरू',
  'My Properties': 'मेरा घरहरू',
  'All Properties': 'सबै घरहरू',
  'Find a home': 'घर खोज्नुहोस्',
  'Browse': 'हेर्नुहोस्',
  'Requests': 'आवेदनहरू',
  'Applications': 'आवेदनहरू',
  'My requests': 'मेरा आवेदनहरू',
  'Rent': 'भाडा',
  'Payments': 'भाडा',
  'Pay / see rent': 'भाडा तिर्नुहोस् / हेर्नुहोस्',
  'Repairs': 'मर्मत',
  'Maintenance': 'मर्मत',
  'Alerts': 'सूचनाहरू',
  'Notifications': 'सूचनाहरू',
  'Notification': 'सूचना',
  'Messages': 'सन्देशहरू',
  'Message': 'सन्देश',
  'Profile': 'प्रोफाइल',
  'Edit Profile': 'प्रोफाइल बदल्नुहोस्',
  'Settings': 'सेटिङ',
  'Tenants': 'भाडावालहरू',
  'Leases': 'सम्झौताहरू',
  'Active leases': 'चालु सम्झौताहरू',
  'Reports': 'रिपोर्ट',
  'Manage': 'व्यवस्थापन',
  'Reminders': 'सम्झना',
  'Users': 'प्रयोगकर्ताहरू',
  'Verifications': 'प्रमाणीकरणहरू',
  'Verification': 'प्रमाणीकरण',
  'Verification Status': 'प्रमाणीकरण स्थिति',
  'Property Approvals': 'घर स्वीकृतिहरू',
  'Audit Logs': 'जाँच अभिलेख',
  'Suspended': 'रोकिएको',
  'More': 'थप',
  'Search': 'खोज्नुहोस्',
  'Search homes': 'घर खोज्नुहोस्',
  'Search properties…': 'घर खोज्नुहोस्…',
  'Clear search': 'खोज मेटाउनुहोस्',

  // Common actions
  'Add Tenant': 'भाडावाल थप्नुहोस्',
  'Add / Invite Tenant': 'भाडावाल थप्नुहोस् / बोलाउनुहोस्',
  'Accept Invite': 'बोलावट स्वीकार गर्नुहोस्',
  'Add Property': 'घर थप्नुहोस्',
  'List your first property': 'आफ्नो पहिलो घर राख्नुहोस्',
  'Save': 'सुरक्षित गर्नुहोस्',
  'Cancel': 'रद्द गर्नुहोस्',
  'Delete': 'मेटाउनुहोस्',
  'Edit': 'बदल्नुहोस्',
  'Close': 'बन्द गर्नुहोस्',
  'Back': 'पछाडि',
  'Next': 'अर्को',
  'Continue': 'अगाडि बढ्नुहोस्',
  'Retry': 'फेरि प्रयास गर्नुहोस्',
  'Try again': 'फेरि प्रयास गर्नुहोस्',
  'Send': 'पठाउनुहोस्',
  'Reply': 'जवाफ दिनुहोस्',
  'Submit': 'पेश गर्नुहोस्',
  'Confirm': 'पक्का गर्नुहोस्',
  'Yes': 'हो',
  'No': 'होइन',
  'OK': 'ठीक छ',
  'View': 'हेर्नुहोस्',
  'View all': 'सबै हेर्नुहोस्',
  'Details': 'विवरण',
  'Copy': 'प्रतिलिपि गर्नुहोस्',
  'Download': 'डाउनलोड गर्नुहोस्',
  'Share': 'बाँड्नुहोस्',
  'Refresh': 'ताजा गर्नुहोस्',
  'Dismiss': 'हटाउनुहोस्',
  'Mark read': 'पढेको भनेर चिन्ह लगाउनुहोस्',
  'Mark all read': 'सबै पढेको भनेर चिन्ह लगाउनुहोस्',
  'Follow up': 'पछि सोध्नुहोस्',
  'Review tenants': 'भाडावालहरू हेर्नुहोस्',

  // Auth / account
  'Sign in': 'साइन इन गर्नुहोस्',
  'Sign In': 'साइन इन गर्नुहोस्',
  'Sign out': 'बाहिर निस्कनुहोस्',
  'Sign Out': 'बाहिर निस्कनुहोस्',
  'Signed out': 'बाहिर निस्कियो',
  'Sign out failed': 'बाहिर निस्कन सकिएन',
  'Create account': 'खाता बनाउनुहोस्',
  'Register': 'दर्ता गर्नुहोस्',
  'Email': 'इमेल',
  'Password': 'पासवर्ड',
  'Forgot password?': 'पासवर्ड बिर्सनुभयो?',
  'Show password': 'पासवर्ड देखाउनुहोस्',
  'Hide password': 'पासवर्ड लुकाउनुहोस्',
  'Full name': 'पूरा नाम',
  'Phone': 'फोन',
  'Phone number': 'फोन नम्बर',
  'Role': 'भूमिका',
  'Tenant': 'भाडावाल',
  'Landlord': 'घरधनी',
  'Property manager': 'घर व्यवस्थापक',
  'Admin': 'प्रशासक',
  'Not signed in': 'साइन इन गरिएको छैन',
  'Security': 'सुरक्षा',
  'Change your password': 'आफ्नो पासवर्ड बदल्नुहोस्',
  'Email reset link': 'रिसेट लिङ्क इमेल गर्नुहोस्',
  'Complete identity verification': 'पहिचान प्रमाणीकरण पूरा गर्नुहोस्',
  'Access all features after approval': 'स्वीकृतिपछि सबै सुविधा पाउनुहोस्',
  'Identity': 'पहिचान',

  // Dashboards / money
  'Landlord Dashboard': 'घरधनी गृह',
  'Manager Dashboard': 'व्यवस्थापक गृह',
  'Money at a glance': 'पैसाको सारांश',
  'Collected rent': 'उठेको भाडा',
  'Collected (paid rent)': 'उठेको भाडा',
  'Pending rent': 'बाँकी भाडा',
  'Pending amount': 'बाँकी रकम',
  'Overdue rent': 'म्याद नाघेको भाडा',
  'Collections': 'उठेको रकम',
  'All clear': 'सबै ठीक छ',
  'Assigned properties and operations at a glance.':
      'तपाईंलाई दिइएका घर र कामको सारांश।',

  // Statuses
  'Paid': 'तिरेको',
  'Pending': 'बाँकी',
  'Overdue': 'म्याद नाघेको',
  'Approved': 'स्वीकृत',
  'Rejected': 'अस्वीकृत',
  'Active': 'चालु',
  'Completed': 'पूरा भयो',
  'Cancelled': 'रद्द भयो',
  'Available': 'खाली छ',
  'Occupied': 'भाडामा छ',
  'Verified': 'प्रमाणित',
  'Due': 'तिर्नुपर्ने',
  'Received': 'पाइयो',
  'Sent': 'पठाइयो',
  'Apps': 'आवेदनहरू',

  // Empty / info states
  'No listings yet': 'अहिलेसम्म कुनै घर छैन',
  'No messages yet': 'अहिलेसम्म कुनै सन्देश छैन',
  'No new notifications': 'नयाँ सूचना छैन',
  'No payments to export yet': 'निर्यात गर्न भाडा छैन',
  'Sign in to view notifications': 'सूचना हेर्न साइन इन गर्नुहोस्',
  'Sign in to view your messages': 'सन्देश हेर्न साइन इन गर्नुहोस्',
  'Sign in to view your profile': 'प्रोफाइल हेर्न साइन इन गर्नुहोस्',
  'Loading…': 'लोड हुँदैछ…',
  'Message sent': 'सन्देश पठाइयो',
  'Marked as read': 'पढेको भनेर चिन्ह लगाइयो',
  'Export ready': 'निर्यात तयार छ',
  'Landlord invite code': 'घरधनीको बोलावट कोड',
  'Landlord messages': 'घरधनीका सन्देशहरू',

  // Settings
  'Account': 'खाता',
  'Appearance': 'देखावट',
  'Language': 'भाषा',
  'English': 'English',
  'Nepali': 'नेपाली',
  'Light': 'उज्यालो',
  'Dark': 'अँध्यारो',
  'System': 'फोनको जस्तै',
  'Text size': 'अक्षरको आकार',
  'Small': 'सानो',
  'Normal': 'सामान्य',
  'Large': 'ठूलो',
  'Extra large': 'धेरै ठूलो',
  'Notification preferences': 'सूचनाको छनोट',
  'Rent due alerts': 'भाडा तिर्ने सूचना',
  'Payment alerts': 'भाडा तिरेको सूचना',
  'Repair alerts': 'मर्मतको सूचना',
  'Message alerts': 'सन्देशको सूचना',
  'Announcements': 'घोषणाहरू',
  'Backup & export': 'ब्याकअप र निर्यात',
  'Export my data (JSON)': 'मेरो डाटा निर्यात गर्नुहोस् (JSON)',
  'Restore settings': 'सेटिङ फिर्ता ल्याउनुहोस्',
  'Help & Support': 'सहायता',
  'About': 'बारेमा',
  'About Rent Guru': 'Rent Guru बारेमा',
  'Version': 'संस्करण',
  'Open-source licences': 'खुला स्रोत इजाजतपत्रहरू',
  'Are you sure you want to sign out?':
      'के तपाईं साँच्चै बाहिर निस्कन चाहनुहुन्छ?',
};

extension SimpleLabel on AppLanguage {
  /// Translate [english] into the selected language (English fallback).
  String t(String english) =>
      this == AppLanguage.ne ? (_ne[english] ?? english) : english;

  bool get isNepali => this == AppLanguage.ne;

  /// Name shown on the toggle pill (the current language, in itself).
  String get toggleLabel => this == AppLanguage.ne ? 'नेपाली' : 'English';

  /// Screen-reader label for the toggle, in the current language.
  String get toggleSemanticsLabel => this == AppLanguage.ne
      ? 'भाषा: नेपाली। English मा बदल्न थिच्नुहोस्'
      : 'Language: English. Tap to switch to Nepali';
}

/// Labelled language pill for headers (same pattern as appearance pill).
class LanguageToggleButton extends ConsumerWidget {
  const LanguageToggleButton({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(appLanguageProvider);
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: lang.toggleSemanticsLabel,
      child: ExcludeSemantics(
        child: InkWell(
          key: const ValueKey('language-toggle'),
          borderRadius: BorderRadius.circular(999),
          // Visible keyboard focus ring on web/desktop.
          focusColor: cs.primary.withValues(alpha: 0.18),
          hoverColor: cs.primary.withValues(alpha: 0.08),
          onTap: () => ref.read(appLanguageProvider.notifier).toggle(),
          child: Container(
            // 48dp minimum touch target (accessibility guideline).
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            alignment: Alignment.center,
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
        ),
      ),
    );
  }
}
