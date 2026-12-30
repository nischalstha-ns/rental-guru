import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/error_mapper.dart';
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

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (context.mounted) context.go(RouteName.login);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(ErrorMapper.friendly(e))));
      }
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
          subtitle: Text(Theme.of(context).brightness == Brightness.dark
              ? 'Dark (follows your device)'
              : 'Light (follows your device)'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _infoDialog(context, 'Appearance',
              'Rent Guru follows your device light/dark setting. Change it in your device or browser settings.'),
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
