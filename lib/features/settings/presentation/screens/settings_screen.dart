import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/theme_mode_provider.dart';
import '../../../../core/i18n/app_language.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../core/widgets/text_scale.dart';
import '../../../auth/domain/providers/auth_provider.dart';
import '../../../better/better_widgets.dart';
import '../../export_data.dart';
import '../../export_download.dart';
import '../../notification_prefs.dart';

/// Keep in sync with `version:` in pubspec.yaml.
const appVersion = '1.0.0+1';

/// Complete settings: profile, security, appearance, text size, language,
/// notification preferences (this device), backup/export + restore,
/// help, about/version, licences and sign out. Every control here works:
/// choices persist on this device and apply immediately.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _infoDialog(
      BuildContext context, AppLanguage lang, String title, String body,
      {String? actionLabel, VoidCallback? onAction}) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(lang.t(title)),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(lang.t('Close'))),
          if (actionLabel != null && onAction != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                onAction();
              },
              child: Text(lang.t(actionLabel)),
            ),
        ],
      ),
    );
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final lang = ref.read(appLanguageProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(lang.t('Sign out')),
        content: Text(lang.t('Are you sure you want to sign out?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(lang.t('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(lang.t('Sign out'))),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(authRepositoryProvider).signOut();
      AppToast.success(lang.t('Signed out'), title: lang.t('Signed out'));
      if (context.mounted) context.go(RouteName.login);
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: lang.t('Sign out failed'));
    }
  }

  String _exportJson(WidgetRef ref) {
    final auth = ref.read(authStateProvider).valueOrNull;
    final user = auth?.user;
    final meta = user?.userMetadata ?? const <String, dynamic>{};
    final name = meta['full_name'] ?? meta['name'];
    final phone = meta['phone'];
    return buildExportJson(
      appVersion: appVersion,
      exportedAt: DateTime.now(),
      email: user?.email,
      fullName: name is String ? name : null,
      phone: phone is String ? phone : null,
      role: auth?.role,
      verificationStatus: auth?.verificationStatus,
      themeMode: ref.read(themeModeProvider).name,
      language: ref.read(appLanguageProvider).name,
      textScale: ref.read(textScaleProvider),
      notifications: ref.read(notificationPrefsProvider),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final lang = ref.read(appLanguageProvider);
    final json = _exportJson(ref);
    final downloaded = downloadTextFile('rent-guru-backup.json', json);
    if (!context.mounted) return;
    if (downloaded) {
      AppToast.success(
          lang.isNepali
              ? 'ब्याकअप फाइल डाउनलोड भयो।'
              : 'Backup file downloaded.',
          title: lang.t('Export ready'));
      return;
    }
    // Non-web (or download blocked): show the JSON to copy/save manually.
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(lang.t('Export my data (JSON)')),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(child: SelectableText(json)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(lang.t('Close'))),
          FilledButton.icon(
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: Text(lang.t('Copy')),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              AppToast.success(lang.isNepali ? 'प्रतिलिपि भयो।' : 'Copied.',
                  title: lang.t('Export ready'));
            },
          ),
        ],
      ),
    );
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final lang = ref.read(appLanguageProvider);
    final controller = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(lang.t('Restore settings')),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: controller,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: lang.isNepali
                  ? 'ब्याकअप JSON यहाँ टाँस्नुहोस्'
                  : 'Paste your backup JSON here',
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(lang.t('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: Text(lang.t('Restore settings'))),
        ],
      ),
    );
    controller.dispose();
    if (pasted == null || pasted.trim().isEmpty) return;
    final imported = parseSettingsImport(pasted);
    if (imported == null || imported.isEmpty) {
      AppToast.error(
          lang.isNepali
              ? 'यो Rent Guru ब्याकअप जस्तो देखिएन।'
              : 'That does not look like a Rent Guru backup.',
          title: lang.t('Restore settings'));
      return;
    }
    if (imported.themeMode != null) {
      await ref.read(themeModeProvider.notifier).set(
          ThemeMode.values.firstWhere((m) => m.name == imported.themeMode));
    }
    if (imported.language != null) {
      await ref
          .read(appLanguageProvider.notifier)
          .set(imported.language == 'ne' ? AppLanguage.ne : AppLanguage.en);
    }
    if (imported.textScale != null) {
      await ref.read(textScaleProvider.notifier).set(imported.textScale!);
    }
    if (imported.notifications != null) {
      await ref
          .read(notificationPrefsProvider.notifier)
          .set(imported.notifications!);
    }
    AppToast.success(
        lang.isNepali ? 'सेटिङ फिर्ता ल्याइयो।' : 'Settings restored.',
        title: lang.t('Restore settings'));
  }

  Widget _sectionHeader(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Semantics(
          header: true,
          child: Text(text,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700)),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(appLanguageProvider);
    final auth = ref.watch(authStateProvider).valueOrNull;
    final user = auth?.user;
    final meta = user?.userMetadata ?? const <String, dynamic>{};
    final rawName = meta['full_name'] ?? meta['name'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : (user?.email?.split('@').first ?? lang.t('Profile'));
    final roleLabel = switch (auth?.role) {
      'landlord' => lang.t('Landlord'),
      'property_manager' => lang.t('Property manager'),
      'admin' => lang.t('Admin'),
      _ => lang.t('Tenant'),
    };
    final notif = ref.watch(notificationPrefsProvider);
    final notifNotifier = ref.read(notificationPrefsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: Text(lang.t('Settings'))),
      body: ListView(children: [
        // ---- Profile -------------------------------------------------
        ListTile(
          leading: CircleAvatar(
            radius: 24,
            backgroundColor: Theme.of(context).colorScheme.primary,
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.w700),
            ),
          ),
          title: Text(name),
          subtitle: Text([
            if (user?.email != null) user!.email!,
            roleLabel,
          ].join(' · ')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.profile),
        ),
        ListTile(
          leading: const Icon(Icons.edit_outlined),
          title: Text(lang.t('Edit Profile')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.editProfile),
        ),
        ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: Text(lang.t('Verification Status')),
          subtitle: Text(auth?.verificationStatus ?? '—'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.verificationStatus),
        ),
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: Text(lang.t('Security')),
          subtitle: Text(lang.t('Change your password')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(
            context,
            lang,
            'Security',
            lang.isNepali
                ? 'पासवर्ड बदल्न, हामी तपाईंलाई सुरक्षित रिसेट लिङ्क इमेल गर्छौं।'
                : 'To change your password, we will email you a secure reset link.',
            actionLabel: 'Email reset link',
            onAction: () => context.push(RouteName.forgotPassword),
          ),
        ),

        // ---- Appearance ----------------------------------------------
        _sectionHeader(context, lang.t('Appearance')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<ThemeMode>(
            segments: [
              for (final m in ThemeMode.values)
                ButtonSegment(
                    value: m,
                    icon: Icon(m.icon, size: 18),
                    label: Text(lang.t(m.label))),
            ],
            selected: {ref.watch(themeModeProvider)},
            onSelectionChanged: (sel) {
              ref.read(themeModeProvider.notifier).set(sel.first);
              AppToast.success(
                  '${lang.t(sel.first.label)} ${lang.isNepali ? 'मोड चल्यो।' : 'mode is on.'}',
                  title: lang.t('Appearance'));
            },
          ),
        ),
        ListTile(
          leading: const Icon(Icons.format_size_outlined),
          title: Text(lang.t('Text size')),
          subtitle: Text(
            lang.isNepali
                ? 'यो फोनमा सुरक्षित हुन्छ; फोनको अक्षर आकार पनि मानिन्छ।'
                : 'Saved on this device; your system text size still applies.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SegmentedButton<double>(
            segments: [
              for (final step in TextScaleNotifier.steps.entries)
                ButtonSegment(value: step.value, label: Text(lang.t(step.key))),
            ],
            selected: {
              TextScaleNotifier.steps.values.reduce((a, b) =>
                  (a - ref.watch(textScaleProvider)).abs() <=
                          (b - ref.watch(textScaleProvider)).abs()
                      ? a
                      : b)
            },
            onSelectionChanged: (sel) =>
                ref.read(textScaleProvider.notifier).set(sel.first),
          ),
        ),

        // ---- Language --------------------------------------------------
        _sectionHeader(context, lang.t('Language')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<AppLanguage>(
            segments: const [
              ButtonSegment(value: AppLanguage.en, label: Text('English')),
              ButtonSegment(value: AppLanguage.ne, label: Text('नेपाली')),
            ],
            selected: {lang},
            onSelectionChanged: (sel) =>
                ref.read(appLanguageProvider.notifier).set(sel.first),
          ),
        ),

        // ---- Notifications ---------------------------------------------
        _sectionHeader(context, lang.t('Notification preferences')),
        ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: Text(lang.t('Notifications')),
          subtitle: Text(lang.isNepali
              ? 'सबै सूचना हेर्नुहोस्'
              : 'See all your notifications'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.notifications),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: Text(
              lang.isNepali ? 'एपभित्र सूचना पपअप' : 'In-app alert popups'),
          subtitle: Text(lang.isNepali
              ? 'यो उपकरणमा मात्र; सूचना सधैं Notifications मा रहन्छ।'
              : 'This device only; alerts always stay in Notifications.'),
          value: notif.master,
          onChanged: (v) => notifNotifier.set(notif.copyWith(master: v)),
        ),
        for (final (label, value, update)
            in <(String, bool, NotificationPrefs Function(bool))>[
          ('Rent due alerts', notif.rentDue, (v) => notif.copyWith(rentDue: v)),
          (
            'Payment alerts',
            notif.payments,
            (v) => notif.copyWith(payments: v)
          ),
          ('Repair alerts', notif.repairs, (v) => notif.copyWith(repairs: v)),
          (
            'Message alerts',
            notif.messages,
            (v) => notif.copyWith(messages: v)
          ),
          (
            'Announcements',
            notif.announcements,
            (v) => notif.copyWith(announcements: v)
          ),
        ])
          SwitchListTile(
            title: Text(lang.t(label)),
            value: value,
            onChanged:
                notif.master ? (v) => notifNotifier.set(update(v)) : null,
          ),

        // ---- Payment QR (landlord) + 2FA --------------------------------
        if (auth?.role == 'landlord' || auth?.role == 'admin')
          const PaymentQrSettingsSection(),
        const TwoFactorSection(),

        // ---- Backup ------------------------------------------------------
        _sectionHeader(context, lang.t('Backup & export')),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: Text(lang.t('Export my data (JSON)')),
          subtitle: Text(lang.isNepali
              ? 'खाता सारांश र यो उपकरणको सेटिङ; घर/भाडा डाटा होइन।'
              : 'Account summary + this device\'s settings; not property/payment records.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _export(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.upload_outlined),
          title: Text(lang.t('Restore settings')),
          subtitle: Text(lang.isNepali
              ? 'ब्याकअप JSON टाँसेर सेटिङ फिर्ता ल्याउनुहोस्'
              : 'Paste a backup JSON to restore settings'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _restore(context, ref),
        ),

        // ---- Help / About ------------------------------------------------
        _sectionHeader(context, lang.t('Help & Support')),
        ListTile(
          leading: const Icon(Icons.help_outline),
          title: Text(lang.t('Help & Support')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, lang, 'Help & Support',
              'For help with your account, property, payments or verification, contact the Rent Guru owner/admin. If a screen says the database setup is incomplete, the owner must run the SQL setup in Supabase.'),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: Text(lang.t('About')),
          subtitle: Text('Rent Guru ${lang.t('Version')} $appVersion'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, lang, 'About Rent Guru',
              'Rent Guru $appVersion — a rental management system for tenants, landlords and property managers in Nepal, powered by Flutter and Supabase.'),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(lang.t('Open-source licences')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'Rent Guru',
            applicationVersion: appVersion,
          ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout, color: AppColors.red),
          title: Text(lang.t('Sign Out'),
              style: const TextStyle(color: AppColors.red)),
          onTap: () => _signOut(context, ref),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}
