import 'package:flutter/material.dart';

class PacusTheme {
  static const _lightPrimary = Color(0xFF126C62);
  static const _darkPrimary = Color(0xFF8CE1CE);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: dark ? _darkPrimary : _lightPrimary,
      onPrimary: dark ? const Color(0xFF103C35) : Colors.white,
      primaryContainer: dark ? const Color(0xFF224F49) : const Color(0xFFDBF5E9),
      onPrimaryContainer: dark ? const Color(0xFFD5FAF0) : const Color(0xFF164A41),
      secondary: dark ? const Color(0xFFFFB9A4) : const Color(0xFF9B4F40),
      onSecondary: dark ? const Color(0xFF572A20) : Colors.white,
      secondaryContainer: dark ? const Color(0xFF54382E) : const Color(0xFFFFE4D9),
      onSecondaryContainer: dark ? const Color(0xFFFFE4D9) : const Color(0xFF682F24),
      tertiary: dark ? const Color(0xFFD4C2FF) : const Color(0xFF645099),
      onTertiary: dark ? const Color(0xFF332454) : Colors.white,
      tertiaryContainer: dark ? const Color(0xFF40365A) : const Color(0xFFF0E9FF),
      onTertiaryContainer: dark ? const Color(0xFFEEE6FF) : const Color(0xFF47336D),
      error: dark ? const Color(0xFFFFB4AB) : const Color(0xFFB3261E),
      onError: dark ? const Color(0xFF690005) : Colors.white,
      errorContainer: dark ? const Color(0xFF93000A) : const Color(0xFFF9DEDC),
      onErrorContainer: dark ? const Color(0xFFFFDAD6) : const Color(0xFF410E0B),
      surface: dark ? const Color(0xFF172C32) : const Color(0xFFF9FCFA),
      onSurface: dark ? const Color(0xFFE8F4F1) : const Color(0xFF203B3A),
      surfaceContainerLowest: dark ? const Color(0xFF172C32) : Colors.white,
      surfaceContainerLow: dark ? const Color(0xFF1B3338) : const Color(0xFFF9FCFA),
      surfaceContainer: dark ? const Color(0xFF244046) : const Color(0xFFE8F3EE),
      surfaceContainerHigh: dark ? const Color(0xFF2E4B50) : const Color(0xFFDEEBE5),
      surfaceContainerHighest: dark ? const Color(0xFF39575B) : const Color(0xFFD1E4DD),
      onSurfaceVariant: dark ? const Color(0xFFB1CCC7) : const Color(0xFF48645F),
      outline: dark ? const Color(0xFF94B3AD) : const Color(0xFF637D76),
      outlineVariant: dark ? const Color(0xFF466660) : const Color(0xFFBCD4CC),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: dark ? const Color(0xFFE4F1EC) : const Color(0xFF24413D),
      onInverseSurface: dark ? const Color(0xFF243F3B) : const Color(0xFFF0F8F4),
      inversePrimary: dark ? _lightPrimary : _darkPrimary,
    );

    final text = Typography.material2021()
        .black
        .copyWith(
          displayLarge: const TextStyle(fontSize: 54, height: 1.10, fontWeight: FontWeight.w700, letterSpacing: -1.2),
          displayMedium: const TextStyle(fontSize: 42, height: 1.13, fontWeight: FontWeight.w700, letterSpacing: -.8),
          headlineLarge: const TextStyle(fontSize: 32, height: 1.22, fontWeight: FontWeight.w700, letterSpacing: -.4),
          headlineMedium: const TextStyle(fontSize: 26, height: 1.26, fontWeight: FontWeight.w700, letterSpacing: -.2),
          headlineSmall: const TextStyle(fontSize: 24, height: 1.28, fontWeight: FontWeight.w800, letterSpacing: -.25),
          titleLarge: const TextStyle(fontSize: 21, height: 1.30, fontWeight: FontWeight.w800, letterSpacing: -.15),
          titleMedium: const TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w700),
          titleSmall: const TextStyle(fontSize: 15, height: 1.38, fontWeight: FontWeight.w600),
          bodyLarge: const TextStyle(fontSize: 16, height: 1.48, fontWeight: FontWeight.w400),
          bodyMedium: const TextStyle(fontSize: 15, height: 1.48, fontWeight: FontWeight.w400),
          bodySmall: const TextStyle(fontSize: 13, height: 1.45),
          labelLarge: const TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w700),
          labelMedium: const TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w600),
          labelSmall: const TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600),
        )
        .apply(
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
          fontFamily: 'Nunito',
          fontFamilyFallback: const ['Roboto', 'Segoe UI', 'Arial', 'sans-serif'],
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark ? const Color(0xFF101F25) : const Color(0xFFF1F7F3),
      fontFamily: 'Nunito',
      textTheme: text,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .55)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(22),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        indicatorShape: const StadiumBorder(),
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => text.labelLarge?.copyWith(
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
        )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorShape: const StadiumBorder(),
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: text.labelLarge?.copyWith(color: scheme.primary),
        unselectedLabelTextStyle: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        textStyle: text.bodyMedium,
        labelTextStyle: WidgetStatePropertyAll(text.bodyMedium),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: text.bodyMedium,
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: text.titleMedium,
        subtitleTextStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: text.labelLarge,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: .7)),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.all(12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        side: BorderSide(color: scheme.outline, width: 1.6),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        titleTextStyle: text.titleLarge,
      ),
    );
  }
}
