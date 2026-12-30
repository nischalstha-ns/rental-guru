import 'package:flutter/material.dart';

/// Stitch design system: navy primary, green accent, slate text,
/// #F9FAFB background, white rounded cards.
///
/// Typography uses only the bundled Inter font (declared in pubspec.yaml
/// under `flutter: fonts:`). No runtime font fetching: google_fonts caused
/// a flash of fallback text (FOUT) and failed offline.
abstract class AppColors {
  static const navy = Color(0xFF1F3A8A);
  static const navyDark = Color(0xFF172C6B);
  static const green = Color(0xFF22C55E);
  static const slate = Color(0xFF64748B);
  static const ink = Color(0xFF0F172A);
  static const bg = Color(0xFFF9FAFB);
  static const border = Color(0xFFE5E7EB);
  static const amber = Color(0xFFF59E0B);
  static const red = Color(0xFFEF4444);
}

abstract class AppTheme {
  AppTheme._();

  /// Bundled font family name, matching pubspec.yaml.
  static const fontFamily = 'Inter';

  static TextTheme _text(Color ink, Color slate) {
    const base = TextTheme();
    TextStyle h(double size, FontWeight w) => TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: w,
        color: ink,
        letterSpacing: -0.3);
    TextStyle body(double size, Color color,
            [FontWeight w = FontWeight.w400]) =>
        TextStyle(
            fontFamily: fontFamily,
            fontSize: size,
            fontWeight: w,
            color: color);
    return base.copyWith(
      displaySmall: h(32, FontWeight.w800),
      headlineMedium: h(26, FontWeight.w800),
      headlineSmall: h(22, FontWeight.w700),
      titleLarge: h(19, FontWeight.w700),
      titleMedium: h(16, FontWeight.w700),
      titleSmall: h(14, FontWeight.w600),
      bodyLarge: body(15, ink),
      bodyMedium: body(14, ink),
      bodySmall: body(12.5, slate),
      labelLarge: body(14, ink, FontWeight.w600),
    );
  }

  static ThemeData get lightTheme {
    const cs = ColorScheme.light(
      primary: AppColors.navy,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFDBEAFE),
      onPrimaryContainer: AppColors.navyDark,
      secondary: AppColors.green,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFDCFCE7),
      onSecondaryContainer: Color(0xFF166534),
      surface: Colors.white,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.slate,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
      error: AppColors.red,
      errorContainer: Color(0xFFFEE2E2),
    );
    final radius = BorderRadius.circular(14);
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: cs,
      scaffoldBackgroundColor: AppColors.bg,
      textTheme: _text(AppColors.ink, AppColors.slate),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: AppColors.border)),
        titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: const BorderSide(color: AppColors.border)),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        hintStyle:
            const TextStyle(fontFamily: fontFamily, color: AppColors.slate),
        labelStyle:
            const TextStyle(fontFamily: fontFamily, color: AppColors.slate),
        border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: const BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: const BorderSide(color: AppColors.navy, width: 1.6)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.navy,
              foregroundColor: Colors.white,
              elevation: 0,
              textStyle: const TextStyle(
                  fontFamily: fontFamily,
                  fontWeight: FontWeight.w600,
                  fontSize: 15),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius))),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              backgroundColor: AppColors.green,
              foregroundColor: Colors.white,
              textStyle: const TextStyle(
                  fontFamily: fontFamily, fontWeight: FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.navy,
              textStyle: const TextStyle(
                  fontFamily: fontFamily, fontWeight: FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius),
              side: const BorderSide(color: AppColors.border))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: AppColors.navy)),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: const Color(0xFFDBEAFE),
        side: const BorderSide(color: AppColors.border),
        labelStyle: const TextStyle(
            fontFamily: fontFamily, color: AppColors.ink, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: AppColors.slate,
        titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            color: AppColors.ink,
            fontSize: 15,
            fontWeight: FontWeight.w500),
        subtitleTextStyle: TextStyle(
            fontFamily: fontFamily, color: AppColors.slate, fontSize: 13),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
      dataTableTheme: const DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(Color(0xFFF1F5F9)),
        headingTextStyle: TextStyle(
            fontFamily: fontFamily,
            color: AppColors.slate,
            fontWeight: FontWeight.w600,
            fontSize: 12.5),
        dataTextStyle: TextStyle(
            fontFamily: fontFamily, color: AppColors.ink, fontSize: 13.5),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDBEAFE),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? AppColors.navy
                : AppColors.slate)),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.navy,
        unselectedItemColor: AppColors.slate,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: AppColors.green, foregroundColor: Colors.white),
      snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.ink,
          contentTextStyle:
              const TextStyle(fontFamily: fontFamily, color: Colors.white),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          behavior: SnackBarBehavior.floating),
      dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    );
  }

  static ThemeData get darkTheme {
    final base = lightTheme;
    const cs = ColorScheme.dark(
      primary: Color(0xFF93B4F5),
      onPrimary: AppColors.navyDark,
      secondary: AppColors.green,
      surface: Color(0xFF111827),
      onSurface: Color(0xFFF1F5F9),
      onSurfaceVariant: Color(0xFF94A3B8),
      outline: Color(0xFF1F2937),
      error: Color(0xFFF87171),
    );
    return base.copyWith(
      colorScheme: cs,
      scaffoldBackgroundColor: const Color(0xFF0B1120),
      textTheme: _text(const Color(0xFFF1F5F9), const Color(0xFF94A3B8)),
      appBarTheme: base.appBarTheme.copyWith(
          backgroundColor: const Color(0xFF111827),
          foregroundColor: const Color(0xFFF1F5F9)),
      cardTheme: base.cardTheme.copyWith(color: const Color(0xFF111827)),
    );
  }
}
