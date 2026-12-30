import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_management_system/app/theme/app_theme.dart';
import 'package:rental_management_system/app/theme/theme_mode_provider.dart';
import 'package:rental_management_system/core/widgets/stitch.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  double lum(Color c) {
    double f(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  final hi = math.max(lum(a), lum(b));
  final lo = math.min(lum(a), lum(b));
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default appearance is light, choice persists', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(themeModeProvider), ThemeMode.light);
    await container.read(themeModeProvider.notifier).set(ThemeMode.dark);
    expect(container.read(themeModeProvider), ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('rent_guru_theme_mode'), 'dark');

    // A fresh notifier restores the saved choice.
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    expect(restored.read(themeModeProvider), ThemeMode.light);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(restored.read(themeModeProvider), ThemeMode.dark);
  });

  test('both schemes pass text contrast on surface and scaffold', () {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      final cs = theme.colorScheme;
      expect(_contrast(cs.onSurface, cs.surface), greaterThan(4.5));
      expect(_contrast(cs.onSurface, theme.scaffoldBackgroundColor),
          greaterThan(4.5));
      expect(_contrast(cs.onSurfaceVariant, cs.surface), greaterThan(4.5));
      expect(_contrast(cs.onPrimary, cs.primary), greaterThan(4.5));
      expect(_contrast(cs.onPrimaryContainer, cs.primaryContainer),
          greaterThan(4.5));
      expect(theme.cardTheme.color, cs.surface);
      expect(theme.appBarTheme.backgroundColor, cs.surface);
      expect(theme.dialogTheme.backgroundColor, cs.surface);
      expect(theme.navigationBarTheme.backgroundColor, cs.surface);
    }
    expect(AppTheme.darkTheme.scaffoldBackgroundColor,
        isNot(AppTheme.lightTheme.scaffoldBackgroundColor));
  });

  testWidgets('header toggle switches light to dark', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(ProviderScope(
      child: Consumer(builder: (context, ref, _) {
        return MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ref.watch(themeModeProvider),
          home: const Scaffold(
            appBar: null,
            body: Center(child: ThemeModeMenuButton()),
          ),
        );
      }),
    ));
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    await tester.tap(find.byType(ThemeModeMenuButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
    final ctx = tester.element(find.byType(ThemeModeMenuButton));
    expect(Theme.of(ctx).brightness, Brightness.dark);
  });

  testWidgets('KPI card renders in dark without overflow', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: const Scaffold(
        body: SizedBox(
          width: 260,
          child: KpiCard(
            label: 'My properties — 2 of 3 occupied',
            value: '3',
            icon: Icons.home_work_outlined,
            trend: '67% occupied',
          ),
        ),
      ),
    ));
    expect(find.text('3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
