import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_semantic_colors.dart';

/// Shared design tokens and Material themes for Small Store Manager.
class AppTheme {
  const AppTheme._();

  static const double screenPadding = 16;
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double radiusSmall = 10;
  static const double radius = 14;
  static const double radiusLarge = 18;
  static const double buttonRadius = 12;
  static const double minimumTouchTarget = 48;

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final seeded = ColorScheme.fromSeed(
      seedColor: AppColors.navy,
      brightness: brightness,
      surface: isLight ? AppColors.backgroundLight : AppColors.backgroundDark,
    );
    final scheme = seeded.copyWith(
      primary: isLight ? AppColors.navy : const Color(0xFFA6C9DF),
      onPrimary: isLight ? Colors.white : AppColors.navyDark,
      primaryContainer: isLight
          ? const Color(0xFFE1EAF1)
          : const Color(0xFF29445A),
      onPrimaryContainer: isLight
          ? AppColors.navyDark
          : const Color(0xFFE5F1F8),
      secondary: isLight ? AppColors.teal : const Color(0xFF73D0C8),
      onSecondary: isLight ? Colors.white : const Color(0xFF073B3A),
      secondaryContainer: isLight
          ? const Color(0xFFDDF2F0)
          : const Color(0xFF214846),
      onSecondaryContainer: isLight
          ? const Color(0xFF124C4C)
          : const Color(0xFFD6F4F0),
      tertiary: isLight ? const Color(0xFF96600D) : const Color(0xFFFFC56D),
      onTertiary: isLight ? Colors.white : const Color(0xFF392400),
      tertiaryContainer: isLight
          ? const Color(0xFFFFEFCF)
          : const Color(0xFF4B381D),
      onTertiaryContainer: isLight
          ? const Color(0xFF503400)
          : const Color(0xFFFFE9C0),
      error: isLight ? AppColors.danger : const Color(0xFFFF958B),
      onError: isLight ? Colors.white : const Color(0xFF5F1411),
      errorContainer: isLight
          ? AppColors.dangerContainer
          : const Color(0xFF512B2C),
      onErrorContainer: isLight
          ? const Color(0xFF5C1610)
          : const Color(0xFFFFDAD6),
      surface: isLight ? AppColors.surfaceLight : AppColors.backgroundDark,
      onSurface: isLight ? AppColors.textLight : AppColors.textDark,
      surfaceContainerLowest: isLight ? Colors.white : const Color(0xFF151D25),
      surfaceContainerLow: isLight
          ? const Color(0xFFF9FAFC)
          : const Color(0xFF1B2530),
      surfaceContainer: isLight
          ? const Color(0xFFF2F5F8)
          : const Color(0xFF202B36),
      surfaceContainerHigh: isLight
          ? const Color(0xFFEBF0F4)
          : AppColors.elevatedDark,
      surfaceContainerHighest: isLight
          ? const Color(0xFFE5EBF0)
          : const Color(0xFF2C3945),
      onSurfaceVariant: isLight
          ? AppColors.secondaryTextLight
          : AppColors.secondaryTextDark,
      outline: isLight ? const Color(0xFF8492A3) : const Color(0xFF8997A5),
      outlineVariant: isLight ? AppColors.borderLight : AppColors.borderDark,
      shadow: Colors.black,
      scrim: Colors.black,
    );

    final textTheme =
        Typography.material2021(
              platform: TargetPlatform.android,
              colorScheme: scheme,
            ).black
            .copyWith(
              displayLarge: const TextStyle(
                fontSize: 32,
                height: 1.25,
                fontWeight: FontWeight.w700,
              ),
              headlineLarge: const TextStyle(
                fontSize: 28,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
              headlineMedium: const TextStyle(
                fontSize: 24,
                height: 1.35,
                fontWeight: FontWeight.w700,
              ),
              headlineSmall: const TextStyle(
                fontSize: 21,
                height: 1.35,
                fontWeight: FontWeight.w700,
              ),
              titleLarge: const TextStyle(
                fontSize: 20,
                height: 1.4,
                fontWeight: FontWeight.w700,
              ),
              titleMedium: const TextStyle(
                fontSize: 17,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
              titleSmall: const TextStyle(
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
              bodyLarge: const TextStyle(fontSize: 16, height: 1.55),
              bodyMedium: const TextStyle(fontSize: 14, height: 1.5),
              bodySmall: const TextStyle(fontSize: 12, height: 1.45),
              labelLarge: const TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
              labelMedium: const TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
              labelSmall: const TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            )
            .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        isLight ? AppSemanticColors.light : AppSemanticColors.dark,
      ],
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isLight ? AppColors.surfaceLight : AppColors.surfaceDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.secondary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(minimumTouchTarget, minimumTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(minimumTouchTarget, minimumTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          textStyle: textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(minimumTouchTarget, minimumTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.secondary,
        foregroundColor: scheme.onSecondary,
        elevation: 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: scheme.surface,
        indicatorColor: scheme.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
        ),
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: textTheme.labelMedium,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? AppColors.navyDark : AppColors.elevatedDark,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(radiusLarge),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.secondary,
        linearTrackColor: scheme.secondaryContainer,
      ),
    );
  }
}
