import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../app/theme/theme_mode_provider.dart';
import '../../../../core/utils/error_mapper.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../auth/domain/providers/auth_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  void _infoDialog(BuildContext context, String title, String body,
      {String? actionLabel, VoidCallback? onAction}) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
          if (actionLabel != null && onAction != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                onAction();
              },
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }

  // Language/Appearance/Help/About/Security already open an info dialog
  // (the popup for those actions), so they get no second toast on top.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).signOut();
      AppToast.success('You have been signed out.', title: 'Signed out');
      if (context.mounted) context.go(RouteName.login);
    } catch (e) {
      AppToast.error(ErrorMapper.friendly(e), title: 'Sign out failed');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(children: [
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('Profile'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.profile),
        ),
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: const Text('Security'),
          subtitle: const Text('Change your password'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(
            context,
            'Security',
            'To change your password, we will email you a secure reset link.',
            actionLabel: 'Email reset link',
            onAction: () => context.push(RouteName.forgotPassword),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: const Text('Notifications'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(RouteName.notifications),
        ),
        ListTile(
          leading: const Icon(Icons.language),
          title: const Text('Language'),
          subtitle: const Text('English'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, 'Language',
              'English is the only language available right now.'),
        ),
        ListTile(
          leading: const Icon(Icons.brightness_6_outlined),
          title: const Text('Appearance'),
          subtitle: Text(
              '${ref.watch(themeModeProvider).label} mode — saved on this device'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SegmentedButton<ThemeMode>(
            segments: [
              for (final m in ThemeMode.values)
                ButtonSegment(
                    value: m,
                    icon: Icon(m.icon, size: 18),
                    label: Text(m.label)),
            ],
            selected: {ref.watch(themeModeProvider)},
            onSelectionChanged: (sel) {
              ref.read(themeModeProvider.notifier).set(sel.first);
              AppToast.success('${sel.first.label} mode is on.',
                  title: 'Appearance updated');
            },
          ),
        ),
        ListTile(
          leading: const Icon(Icons.help_outline),
          title: const Text('Help & Support'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, 'Help & Support',
              'For help with your account, property, payments or verification, contact the Rent Guru owner/admin. If a screen says the database setup is incomplete, the owner must run the SQL setup in Supabase.'),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About'),
          subtitle: const Text('Rent Guru v1.0.0'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, 'About Rent Guru',
              'A rental management system for tenants, landlords and property managers, powered by Flutter and Supabase.'),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout, color: AppColors.red),
          title: const Text('Sign Out', style: TextStyle(color: AppColors.red)),
          onTap: () => _signOut(context, ref),
        ),
      ]),
    );
  }
}
