import 'package:flutter/material.dart';
import 'app_typography.dart';
import 'app_colors.dart';
import 'app_radius.dart';
import 'app_semantic_colors.dart';
import 'custom_colors.dart';

/// Shared geometry and paired colors keep both brightness modes consistent.
class AppTheme {
  static ThemeData get light => lightWith();
  static ThemeData get dark => darkWith();
  static ThemeData lightWith([ColorScheme? dynamicScheme]) =>
      _build(dynamicScheme ?? _scheme(Brightness.light));
  static ThemeData darkWith([ColorScheme? dynamicScheme]) =>
      _build(dynamicScheme ?? _scheme(Brightness.dark));

  // Opt-in for the independent UI review build. Dynamic system colors win.
  static ColorScheme _scheme(Brightness brightness) {
    if (const bool.fromEnvironment('LIFELOG_PROJECT_PREVIEW')) {
      final dark = brightness == Brightness.dark;
      return ColorScheme.fromSeed(
        seedColor: const Color(0xff287acc),
        brightness: brightness,
      ).copyWith(
        primary: Color(dark ? 0xff409cff : 0xff0062cc),
        onPrimary: Color(dark ? 0xff080a0e : 0xffffffff),
        surfaceContainerLowest: Color(dark ? 0xff080a0e : 0xfff5f7fa),
        surface: Color(dark ? 0xff12151b : 0xffffffff),
        surfaceContainerLow: Color(dark ? 0xff1a1e26 : 0xffeff2f7),
        surfaceContainer: Color(dark ? 0xff242933 : 0xffe6eaf1),
        onSurface: Color(dark ? 0xfff4f6fa : 0xff111318),
        onSurfaceVariant: Color(dark ? 0xffa6adbb : 0xff565e6d),
      );
    }
    return ColorScheme.fromSeed(
      seedColor: AppColors.primaryBlue,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
    ).copyWith(
      surface: brightness == Brightness.light
          ? AppColors.lightCard
          : AppColors.darkCard,
      surfaceContainerLowest: brightness == Brightness.light
          ? AppColors.lightBackground
          : AppColors.darkBackground,
      surfaceContainerLow: brightness == Brightness.light
          ? AppColors.lightMutedSurface
          : AppColors.darkMutedSurface,
    );
  }

  static ThemeData _build(ColorScheme colorScheme) {
    final isDark = colorScheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      extensions: [
        isDark ? LogColors.dark : LogColors.light,
        (isDark ? AppSemanticColors.dark : AppSemanticColors.light).copyWith(
          work: colorScheme.primary,
          mutedSurface: colorScheme.surfaceContainerLow,
          border: colorScheme.outlineVariant,
        ),
      ],
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surfaceContainerLowest,
      cardColor: colorScheme.surface,
      dividerColor: colorScheme.outlineVariant,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        titleSpacing: 20,
        backgroundColor: colorScheme.surfaceContainerLowest,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: TextStyle(
          fontFamily: 'Roboto',
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: colorScheme.primary),
        unselectedIconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
        selectedLabelTextStyle: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        selectedItemColor: colorScheme.primary,
        unselectedItemColor: colorScheme.onSurfaceVariant,
        elevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          shape: const CircleBorder(),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primaryContainer,
        foregroundColor: colorScheme.onPrimaryContainer,
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        extendedTextStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.all(16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
      textTheme: AppTypography.textTheme(colorScheme),
    );
  }
}
