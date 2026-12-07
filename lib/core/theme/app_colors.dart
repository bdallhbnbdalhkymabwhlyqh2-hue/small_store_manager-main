import 'package:flutter/material.dart';

/// Brand and semantic colors for the Arabic-first retail experience.
///
/// Use [Theme.of] for component colors and [AppSemanticColors.of] for states
/// that do not have a Material color role.
class AppColors {
  const AppColors._();

  static const Color navy = Color(0xFF17324D);
  static const Color navyDark = Color(0xFF102437);
  static const Color teal = Color(0xFF0F8B8D);
  static const Color tealLight = Color(0xFFE3F3F1);
  static const Color warm = Color(0xFFE8A23A);

  static const Color backgroundLight = Color(0xFFF5F7FA);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color textLight = Color(0xFF182433);
  static const Color secondaryTextLight = Color(0xFF596779);
  static const Color borderLight = Color(0xFFD9E0E8);

  static const Color backgroundDark = Color(0xFF111820);
  static const Color surfaceDark = Color(0xFF1B2530);
  static const Color elevatedDark = Color(0xFF24313D);
  static const Color textDark = Color(0xFFF1F4F8);
  static const Color secondaryTextDark = Color(0xFFB3BFCC);
  static const Color borderDark = Color(0xFF3A4856);

  static const Color success = Color(0xFF1F7A52);
  static const Color successContainer = Color(0xFFE2F2E9);
  static const Color successDark = Color(0xFF78D4A5);
  static const Color successContainerDark = Color(0xFF1E4736);
  static const Color warning = Color(0xFF9A5B00);
  static const Color warningContainer = Color(0xFFFFF0D7);
  static const Color warningDark = Color(0xFFFFC56D);
  static const Color warningContainerDark = Color(0xFF4B381D);
  static const Color danger = Color(0xFFB42318);
  static const Color dangerContainer = Color(0xFFFCE9E7);
  static const Color dangerDark = Color(0xFFFF958B);
  static const Color dangerContainerDark = Color(0xFF512B2C);
  static const Color info = Color(0xFF245D91);
  static const Color infoContainer = Color(0xFFE4F0FA);
  static const Color infoDark = Color(0xFF94C8F2);
  static const Color infoContainerDark = Color(0xFF243D52);
}
