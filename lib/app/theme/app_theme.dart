import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_radius.dart';

abstract final class AppTheme {
  static final light = _build(ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    primary: AppColors.primary,
    secondary: AppColors.secondary,
    surface: AppColors.surface,
  ));

  static final dark = _build(ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.dark,
    secondary: const Color(0xFF65D8CA),
  ));

  static ThemeData _build(ColorScheme colors) {
    return ThemeData(
      useMaterial3: true,

      scaffoldBackgroundColor: colors.brightness == Brightness.dark
          ? colors.surface
          : AppColors.background,
      colorScheme: colors,

      inputDecorationTheme: InputDecorationTheme(
        filled: true,

        fillColor: colors.surfaceContainerLow,

        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),

        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.medium),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),

        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.medium),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),

        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.medium),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,

          foregroundColor: colors.onPrimary,

          minimumSize: const Size(double.infinity, 58),

          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
          ),

          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
