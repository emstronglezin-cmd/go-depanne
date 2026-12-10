import 'package:flutter/material.dart';

class AppColors {
  static const night = Color(0xFF07111F);
  static const nightSoft = Color(0xFF15263A);
  static const emerald = Color(0xFF14B8A6);
  static const emeraldDeep = Color(0xFF0F766E);
  static const ivory = Color(0xFFF6F3EC);
  static const paper = Color(0xFFFFFCF8);
  static const ink = Color(0xFF102033);
  static const muted = Color(0xFF5C6B7A);
  static const line = Color(0xFFE6E1D6);
  static const danger = Color(0xFFC44536);
  static const warning = Color(0xFFB7791F);
  static const success = Color(0xFF0F9F6E);

  static const forest = emeraldDeep;
  static const forestDark = night;
  static const forestDeep = night;
  static const leaf = emerald;
  static const gold = Color(0xFFD4A017);
  static const goldDeep = Color(0xFFB8890C);
  static const sand = ivory;
  static const sandDeep = Color(0xFFE7E1D4);
  static const white = paper;
}

class AppTheme {
  static ThemeData get light {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.emeraldDeep,
      onPrimary: Colors.white,
      secondary: AppColors.emerald,
      onSecondary: AppColors.night,
      error: AppColors.danger,
      onError: Colors.white,
      surface: AppColors.paper,
      onSurface: AppColors.ink,
      surfaceContainerHighest: AppColors.ivory,
      outline: AppColors.line,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.ivory,
      fontFamily: 'Outfit',
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.paper,
        indicatorColor: AppColors.emerald.withValues(alpha: 0.22),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppColors.emeraldDeep : AppColors.muted,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.paper,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: const TextStyle(
            color: AppColors.muted, fontWeight: FontWeight.w500),
        labelStyle: const TextStyle(
            color: AppColors.muted, fontWeight: FontWeight.w600),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
              const BorderSide(color: AppColors.emeraldDeep, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.danger),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.night,
        contentTextStyle: const TextStyle(
          fontFamily: 'Outfit',
          color: Colors.white,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerColor: AppColors.line,
    );
  }
}
