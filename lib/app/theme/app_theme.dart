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
  static const darkBg = Color(0xFF0B1220);
  static const darkSurface = Color(0xFF141E33);
  static const darkSurfaceVariant = Color(0xFF1C2947);
  static const darkBorder = Color(0xFF2A3A5F);
  static const darkInk = Color(0xFFF1F5F9);
  static const darkSlate = Color(0xFFA8B8D0);
  static const darkPrimary = Color(0xFF8FB0F7);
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

  static ThemeData get lightTheme => _build(_lightScheme, AppColors.bg);
  static ThemeData get darkTheme => _build(_darkScheme, AppColors.darkBg);

  static const _lightScheme = ColorScheme.light(
    primary: AppColors.navy,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFDBEAFE),
    onPrimaryContainer: AppColors.navyDark,
    secondary: Color(0xFF15803D),
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFDCFCE7),
    onSecondaryContainer: Color(0xFF166534),
    tertiary: Color(0xFFB45309),
    onTertiary: Colors.white,
    tertiaryContainer: Color(0xFFFEF3C7),
    onTertiaryContainer: Color(0xFF92400E),
    surface: Colors.white,
    onSurface: AppColors.ink,
    onSurfaceVariant: Color(0xFF52637A),
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Color(0xFFF8FAFC),
    surfaceContainer: Color(0xFFF1F5F9),
    surfaceContainerHigh: Color(0xFFE8EEF6),
    surfaceContainerHighest: Color(0xFFE2E8F0),
    outline: Color(0xFFC3CEDD),
    outlineVariant: AppColors.border,
    error: Color(0xFFDC2626),
    onError: Colors.white,
    errorContainer: Color(0xFFFEE2E2),
    onErrorContainer: Color(0xFF991B1B),
  );

  static const _darkScheme = ColorScheme.dark(
    primary: AppColors.darkPrimary,
    onPrimary: Color(0xFF0A1B4D),
    primaryContainer: Color(0xFF1E3A8A),
    onPrimaryContainer: Color(0xFFDBEAFE),
    secondary: Color(0xFF4ADE80),
    onSecondary: Color(0xFF052E16),
    secondaryContainer: Color(0xFF14532D),
    onSecondaryContainer: Color(0xFFBBF7D0),
    tertiary: Color(0xFFFBBF24),
    onTertiary: Color(0xFF451A03),
    tertiaryContainer: Color(0xFF713F12),
    onTertiaryContainer: Color(0xFFFDE68A),
    surface: AppColors.darkSurface,
    onSurface: AppColors.darkInk,
    onSurfaceVariant: AppColors.darkSlate,
    surfaceContainerLowest: Color(0xFF0E1729),
    surfaceContainerLow: Color(0xFF111B30),
    surfaceContainer: AppColors.darkSurface,
    surfaceContainerHigh: AppColors.darkSurfaceVariant,
    surfaceContainerHighest: Color(0xFF24345A),
    outline: Color(0xFF3D5484),
    outlineVariant: AppColors.darkBorder,
    error: Color(0xFFFCA5A5),
    onError: Color(0xFF450A0A),
    errorContainer: Color(0xFF7F1D1D),
    onErrorContainer: Color(0xFFFECACA),
  );

  /// One builder for both modes: every component derives from [cs], so
  /// nothing can leak the other mode's colours (the old half-dark bug).
  static ThemeData _build(ColorScheme cs, Color scaffold) {
    final dark = cs.brightness == Brightness.dark;
    final radius = BorderRadius.circular(14);
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: cs,
      scaffoldBackgroundColor: scaffold,
      brightness: cs.brightness,
      canvasColor: cs.surface,
      cardColor: cs.surface,
      dividerColor: cs.outlineVariant,
      iconTheme: IconThemeData(color: cs.onSurfaceVariant),
      textTheme: _text(cs.onSurface, cs.onSurfaceVariant),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: cs.outlineVariant)),
        titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: cs.onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cs.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: radius, side: BorderSide(color: cs.outlineVariant)),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? cs.surfaceContainerLow : Colors.white,
        hintStyle:
            TextStyle(fontFamily: fontFamily, color: cs.onSurfaceVariant),
        labelStyle:
            TextStyle(fontFamily: fontFamily, color: cs.onSurfaceVariant),
        border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: cs.outlineVariant)),
        enabledBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: cs.outlineVariant)),
        focusedBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: cs.primary, width: 1.6)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
              backgroundColor: dark ? cs.primary : AppColors.navy,
              foregroundColor: dark ? cs.onPrimary : Colors.white,
              elevation: 0,
              textStyle: const TextStyle(
                  fontFamily: fontFamily,
                  fontWeight: FontWeight.w600,
                  fontSize: 15),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius))),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              backgroundColor: dark ? cs.primary : AppColors.navy,
              foregroundColor: dark ? cs.onPrimary : Colors.white,
              textStyle: const TextStyle(
                  fontFamily: fontFamily, fontWeight: FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              foregroundColor: cs.primary,
              textStyle: const TextStyle(
                  fontFamily: fontFamily, fontWeight: FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: radius),
              side: BorderSide(color: cs.outlineVariant))),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: cs.primary)),
      chipTheme: ChipThemeData(
        backgroundColor: cs.surface,
        selectedColor: cs.primaryContainer,
        side: BorderSide(color: cs.outlineVariant),
        labelStyle: TextStyle(
            fontFamily: fontFamily, color: cs.onSurface, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            color: cs.onSurface,
            fontSize: 15,
            fontWeight: FontWeight.w500),
        subtitleTextStyle: TextStyle(
            fontFamily: fontFamily, color: cs.onSurfaceVariant, fontSize: 13),
      ),
      dividerTheme: DividerThemeData(color: cs.outlineVariant, space: 1),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(cs.surfaceContainer),
        headingTextStyle: TextStyle(
            fontFamily: fontFamily,
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            fontSize: 12.5),
        dataTextStyle: TextStyle(
            fontFamily: fontFamily, color: cs.onSurface, fontSize: 13.5),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        height: 68,
        indicatorColor: cs.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected)
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant)),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? cs.primary
                : cs.onSurfaceVariant)),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: cs.surface,
        selectedItemColor: cs.primary,
        unselectedItemColor: cs.onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: cs.secondary, foregroundColor: cs.onSecondary),
      snackBarTheme: SnackBarThemeData(
          backgroundColor: dark ? cs.surfaceContainerHighest : AppColors.ink,
          contentTextStyle: TextStyle(
              fontFamily: fontFamily,
              color: dark ? cs.onSurface : Colors.white),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          behavior: SnackBarBehavior.floating),
      bottomSheetTheme: BottomSheetThemeData(
          backgroundColor: cs.surface,
          surfaceTintColor: Colors.transparent,
          modalBackgroundColor: cs.surface,
          shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)))),
      popupMenuTheme: PopupMenuThemeData(
          color: cs.surface,
          surfaceTintColor: Colors.transparent,
          textStyle: TextStyle(fontFamily: fontFamily, color: cs.onSurface),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      dropdownMenuTheme: DropdownMenuThemeData(
          textStyle: TextStyle(fontFamily: fontFamily, color: cs.onSurface),
          menuStyle: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(cs.surface),
              surfaceTintColor:
                  const WidgetStatePropertyAll(Colors.transparent))),
      menuTheme: MenuThemeData(
          style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(cs.surface),
              surfaceTintColor:
                  const WidgetStatePropertyAll(Colors.transparent))),
      segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((st) =>
                  st.contains(WidgetState.selected)
                      ? cs.primaryContainer
                      : cs.surface),
              foregroundColor: WidgetStateProperty.resolveWith((st) =>
                  st.contains(WidgetState.selected)
                      ? cs.onPrimaryContainer
                      : cs.onSurfaceVariant),
              side: WidgetStatePropertyAll(
                  BorderSide(color: cs.outlineVariant)))),
      switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected) ? cs.onSecondary : cs.outline),
          trackColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected)
                  ? cs.secondary
                  : cs.surfaceContainerHighest),
          trackOutlineColor: WidgetStatePropertyAll(cs.outlineVariant)),
      checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected)
                  ? cs.primary
                  : Colors.transparent),
          checkColor: WidgetStatePropertyAll(cs.onPrimary),
          side: BorderSide(color: cs.outline)),
      radioTheme: RadioThemeData(
          fillColor: WidgetStateProperty.resolveWith((st) =>
              st.contains(WidgetState.selected) ? cs.primary : cs.outline)),
      progressIndicatorTheme: ProgressIndicatorThemeData(
          color: cs.primary,
          linearTrackColor: cs.surfaceContainerHighest,
          circularTrackColor: cs.surfaceContainerHighest),
      tabBarTheme: TabBarThemeData(
          labelColor: cs.primary,
          unselectedLabelColor: cs.onSurfaceVariant,
          indicatorColor: cs.primary,
          dividerColor: cs.outlineVariant),
      bannerTheme: MaterialBannerThemeData(
          backgroundColor: cs.tertiaryContainer,
          contentTextStyle:
              TextStyle(fontFamily: fontFamily, color: cs.onTertiaryContainer)),
      tooltipTheme: TooltipThemeData(
          decoration: BoxDecoration(
              color: dark ? cs.surfaceContainerHighest : AppColors.ink,
              borderRadius: BorderRadius.circular(8)),
          textStyle: TextStyle(
              fontFamily: fontFamily,
              color: dark ? cs.onSurface : Colors.white,
              fontSize: 12)),
      scrollbarTheme: ScrollbarThemeData(
          thumbColor: WidgetStatePropertyAll(cs.outline),
          trackColor: WidgetStatePropertyAll(cs.surfaceContainer)),
      expansionTileTheme: ExpansionTileThemeData(
          iconColor: cs.onSurfaceVariant,
          collapsedIconColor: cs.onSurfaceVariant,
          textColor: cs.onSurface,
          collapsedTextColor: cs.onSurface,
          backgroundColor: cs.surface,
          collapsedBackgroundColor: cs.surface),
      navigationRailTheme: NavigationRailThemeData(
          backgroundColor: cs.surface,
          indicatorColor: cs.primaryContainer,
          selectedIconTheme: IconThemeData(color: cs.onPrimaryContainer),
          unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
          selectedLabelTextStyle: TextStyle(
              fontFamily: fontFamily,
              color: cs.primary,
              fontWeight: FontWeight.w700),
          unselectedLabelTextStyle:
              TextStyle(fontFamily: fontFamily, color: cs.onSurfaceVariant)),
      dialogTheme: DialogThemeData(
          backgroundColor: cs.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    );
  }
}
