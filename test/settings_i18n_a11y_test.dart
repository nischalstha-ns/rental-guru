import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/core/i18n/app_language.dart';
import 'package:rental_management_system/core/widgets/empty_state.dart';
import 'package:rental_management_system/core/widgets/loading_shimmer.dart';
import 'package:rental_management_system/core/widgets/stitch.dart';
import 'package:rental_management_system/core/widgets/text_scale.dart';
import 'package:rental_management_system/features/settings/export_data.dart';
import 'package:rental_management_system/features/settings/notification_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('i18n', () {
    test('Nepali translates main-screen strings, falls back to English', () {
      expect(AppLanguage.ne.t('Settings'), 'सेटिङ');
      expect(AppLanguage.ne.t('Sign out'), 'बाहिर निस्कनुहोस्');
      expect(AppLanguage.ne.t('Text size'), 'अक्षरको आकार');
      expect(AppLanguage.ne.t('Some untranslated string'),
          'Some untranslated string');
      expect(AppLanguage.en.t('Settings'), 'Settings');
    });

    test('language choice persists', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(appLanguageProvider.notifier).set(AppLanguage.ne);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('rent_guru_language'), 'ne');
    });
  });

  group('text scale', () {
    test('choice persists and clamps', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(textScaleProvider.notifier).set(1.3);
      expect(container.read(textScaleProvider), 1.3);
      await container.read(textScaleProvider.notifier).set(9);
      expect(container.read(textScaleProvider), 1.5);
    });

    testWidgets('scope multiplies system scale, clamped', (tester) async {
      SharedPreferences.setMockInitialValues({});
      double? seen;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          textScaleProvider.overrideWith((_) => TextScaleNotifier()..set(1.3)),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: AppTextScaleScope(child: child!),
          ),
          home: Builder(builder: (context) {
            seen = MediaQuery.textScalerOf(context).scale(1.0);
            return const SizedBox.shrink();
          }),
        ),
      ));
      // 1.4 * 1.3 = 1.82 -> clamped to 1.6.
      expect(seen, closeTo(1.6, 0.001));
    });
  });

  group('notification prefs', () {
    test('persist and round-trip JSON', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container
          .read(notificationPrefsProvider.notifier)
          .set(const NotificationPrefs(master: false, repairs: false));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('rent_guru_notif_master'), isFalse);
      expect(prefs.getBool('rent_guru_notif_repairs'), isFalse);
      expect(prefs.getBool('rent_guru_notif_rentDue'), isTrue);

      const original = NotificationPrefs(messages: false);
      expect(NotificationPrefs.fromJson(original.toJson()).messages, isFalse);
    });
  });

  group('export / restore', () {
    test('export JSON contains account + settings, restore parses it', () {
      final json = buildExportJson(
        appVersion: '1.0.0+1',
        exportedAt: DateTime.utc(2026, 12, 30),
        email: 'a@example.com',
        role: 'landlord',
        themeMode: 'dark',
        language: 'ne',
        textScale: 1.15,
        notifications: const NotificationPrefs(master: false),
      );
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['app'], 'Rent Guru');
      expect((decoded['account'] as Map)['email'], 'a@example.com');

      final imported = parseSettingsImport(json);
      expect(imported, isNotNull);
      expect(imported!.themeMode, 'dark');
      expect(imported.language, 'ne');
      expect(imported.textScale, 1.15);
      expect(imported.notifications!.master, isFalse);
    });

    test('garbage and invalid values are rejected field by field', () {
      expect(parseSettingsImport('not json'), isNull);
      expect(parseSettingsImport('{"x":1}'), isNull);
      final imported = parseSettingsImport(
          '{"settings":{"themeMode":"purple","language":"fr","textScale":99}}');
      expect(imported, isNotNull);
      expect(imported!.isEmpty, isTrue);
    });
  });

  group('accessibility semantics', () {
    testWidgets('KPI card is one labelled node; status pill announces status',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Column(children: [
            KpiCard(
                label: 'Collected rent',
                value: 'Rs 10,000',
                icon: Icons.payments),
            StatusPill('Paid'),
          ]),
        ),
      ));
      expect(
          find.bySemanticsLabel('Collected rent: Rs 10,000'), findsOneWidget);
      expect(find.bySemanticsLabel('Status: Paid'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('empty state title is a header; loading announces itself',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: EmptyState(
              icon: Icons.home_outlined,
              title: 'No listings yet',
              subtitle: 'Check back soon'),
        ),
      ));
      final node = tester.getSemantics(find.text('No listings yet'));
      expect(node.flagsCollection.isHeader, isTrue);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: LoadingShimmer(itemCount: 2)),
      ));
      expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('language toggle has button semantics and 48dp target',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Center(child: LanguageToggleButton())),
        ),
      ));
      expect(
          find.bySemanticsLabel('Language: English. Tap to switch to Nepali'),
          findsOneWidget);
      final size =
          tester.getSize(find.byKey(const ValueKey('language-toggle')));
      expect(size.height, greaterThanOrEqualTo(48));
      handle.dispose();
    });
  });
}
