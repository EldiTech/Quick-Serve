import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'transitions.dart';

/// The app-wide Material theme, built on the [Brand] palette so every
/// stock widget (buttons, fields, cards, bars) comes out on-brand.
ThemeData buildQuickServeTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Brand.navy,
        brightness: Brightness.light,
      ).copyWith(
        primary: Brand.navy,
        onPrimary: Brand.paperLight,
        primaryContainer: Brand.paperDeep,
        onPrimaryContainer: Brand.navyDark,
        secondary: Brand.royal,
        onSecondary: Colors.white,
        secondaryContainer: Brand.skyLight,
        onSecondaryContainer: Brand.navyDark,
        tertiary: Brand.bun,
        onTertiary: Brand.ink,
        surface: Brand.paper,
        onSurface: Brand.ink,
        onSurfaceVariant: Brand.slate,
        surfaceContainerLowest: Brand.paperLight,
        surfaceContainerLow: Brand.paperLight,
        surfaceContainer: const Color(0xFFEBF2FD),
        surfaceContainerHigh: Brand.paperDeep,
        surfaceContainerHighest: const Color(0xFFD8E4F8),
        outline: Brand.mist,
        outlineVariant: Brand.paperDeep,
        shadow: Brand.navyDark,
        inverseSurface: Brand.ink,
        onInverseSurface: Brand.paperLight,
      );

  final text = _nunito(Typography.material2021().black)
      .apply(bodyColor: Brand.ink, displayColor: Brand.navy);

  const pill = StadiumBorder();
  const buttonPadding = EdgeInsets.symmetric(horizontal: 28, vertical: 16);
  final buttonText = Brand.text(16, weight: 800, letterSpacing: 0.2);
  final rounded16 = BorderRadius.circular(16);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.paper,
    canvasColor: Brand.paper,
    fontFamily: Brand.fontFamily,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    // One page transition everywhere, instead of each platform's own.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final p in TargetPlatform.values)
          p: const BrandPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Brand.paper,
      foregroundColor: Brand.navy,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: Brand.text(22, weight: 900, color: Brand.navy),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.navy,
        foregroundColor: Brand.paperLight,
        disabledBackgroundColor: Brand.paperDeep,
        shape: pill,
        padding: buttonPadding,
        textStyle: buttonText,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: Brand.royal,
        foregroundColor: Colors.white,
        elevation: 2,
        shadowColor: Brand.navyDark.withValues(alpha: 0.35),
        shape: pill,
        padding: buttonPadding,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.navy,
        side: const BorderSide(color: Brand.navy, width: 2),
        shape: pill,
        padding: buttonPadding,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Brand.navy,
        textStyle: buttonText,
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: Brand.royal,
      foregroundColor: Colors.white,
      shape: StadiumBorder(),
    ),
    cardTheme: CardThemeData(
      color: Brand.paperLight,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Brand.mist, width: 1.5),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.paperLight,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      hintStyle: Brand.text(
        16,
        weight: 600,
        color: Brand.slate.withValues(alpha: 0.7),
      ),
      labelStyle: Brand.text(16, weight: 700, color: Brand.slate),
      floatingLabelStyle: Brand.text(16, weight: 800, color: Brand.navy),
      border: OutlineInputBorder(
        borderRadius: rounded16,
        borderSide: const BorderSide(color: Brand.mist, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: rounded16,
        borderSide: const BorderSide(color: Brand.mist, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: rounded16,
        borderSide: const BorderSide(color: Brand.navy, width: 2),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Brand.paperLight,
      selectedColor: Brand.skyLight,
      side: const BorderSide(color: Brand.mist),
      shape: const StadiumBorder(),
      labelStyle: Brand.text(14, weight: 700, color: Brand.navyDark),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Brand.paperLight,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Brand.skyLight,
      height: 72,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Brand.text(12.5, weight: 900, color: Brand.navy)
            : Brand.text(12.5, weight: 700, color: Brand.slate),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 26,
          color: states.contains(WidgetState.selected)
              ? Brand.navy
              : Brand.slate,
        ),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Brand.royal,
      linearTrackColor: Brand.paperDeep,
      circularTrackColor: Brand.paperDeep,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Brand.ink,
      contentTextStyle: Brand.text(15, weight: 700, color: Brand.paperLight),
      actionTextColor: Brand.sky,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: rounded16),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Brand.paperLight,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: Brand.text(22, weight: 900, color: Brand.navy),
      contentTextStyle: Brand.text(16, weight: 600),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Brand.paperLight,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Brand.mist,
    ),
    dividerTheme: const DividerThemeData(color: Brand.mist, thickness: 1),
    iconTheme: const IconThemeData(color: Brand.navy),
  );
}

/// Applies Nunito to every style, and drives the variable font's `wght`
/// axis from each style's weight. Headings get heavier, rounder weights.
TextTheme _nunito(TextTheme base) {
  TextStyle? w(TextStyle? s, int weight) => s?.copyWith(
    fontFamily: Brand.fontFamily,
    fontWeight: FontWeight.values[((weight ~/ 100) - 1).clamp(0, 8)],
    fontVariations: [FontVariation('wght', weight.toDouble())],
  );

  return base.copyWith(
    displayLarge: w(base.displayLarge, 900),
    displayMedium: w(base.displayMedium, 900),
    displaySmall: w(base.displaySmall, 900),
    headlineLarge: w(base.headlineLarge, 900),
    headlineMedium: w(base.headlineMedium, 800),
    headlineSmall: w(base.headlineSmall, 800),
    titleLarge: w(base.titleLarge, 800),
    titleMedium: w(base.titleMedium, 700),
    titleSmall: w(base.titleSmall, 700),
    bodyLarge: w(base.bodyLarge, 500),
    bodyMedium: w(base.bodyMedium, 500),
    bodySmall: w(base.bodySmall, 500),
    labelLarge: w(base.labelLarge, 800),
    labelMedium: w(base.labelMedium, 700),
    labelSmall: w(base.labelSmall, 700),
  );
}
