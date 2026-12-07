import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Theme-aware colors for business statuses and synchronization states.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.error,
    required this.errorContainer,
    required this.info,
    required this.infoContainer,
    required this.lowStock,
    required this.outOfStock,
    required this.debt,
    required this.paid,
    required this.syncPending,
    required this.syncFailed,
  });

  final Color success;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color error;
  final Color errorContainer;
  final Color info;
  final Color infoContainer;
  final Color lowStock;
  final Color outOfStock;
  final Color debt;
  final Color paid;
  final Color syncPending;
  final Color syncFailed;

  static AppSemanticColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  static const AppSemanticColors light = AppSemanticColors(
    success: AppColors.success,
    successContainer: AppColors.successContainer,
    warning: AppColors.warning,
    warningContainer: AppColors.warningContainer,
    error: AppColors.danger,
    errorContainer: AppColors.dangerContainer,
    info: AppColors.info,
    infoContainer: AppColors.infoContainer,
    lowStock: AppColors.warning,
    outOfStock: AppColors.danger,
    debt: AppColors.danger,
    paid: AppColors.success,
    syncPending: AppColors.info,
    syncFailed: AppColors.danger,
  );

  static const AppSemanticColors dark = AppSemanticColors(
    success: AppColors.successDark,
    successContainer: AppColors.successContainerDark,
    warning: AppColors.warningDark,
    warningContainer: AppColors.warningContainerDark,
    error: AppColors.dangerDark,
    errorContainer: AppColors.dangerContainerDark,
    info: AppColors.infoDark,
    infoContainer: AppColors.infoContainerDark,
    lowStock: AppColors.warningDark,
    outOfStock: AppColors.dangerDark,
    debt: AppColors.dangerDark,
    paid: AppColors.successDark,
    syncPending: AppColors.infoDark,
    syncFailed: AppColors.dangerDark,
  );

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? error,
    Color? errorContainer,
    Color? info,
    Color? infoContainer,
    Color? lowStock,
    Color? outOfStock,
    Color? debt,
    Color? paid,
    Color? syncPending,
    Color? syncFailed,
  }) {
    return AppSemanticColors(
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      error: error ?? this.error,
      errorContainer: errorContainer ?? this.errorContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      lowStock: lowStock ?? this.lowStock,
      outOfStock: outOfStock ?? this.outOfStock,
      debt: debt ?? this.debt,
      paid: paid ?? this.paid,
      syncPending: syncPending ?? this.syncPending,
      syncFailed: syncFailed ?? this.syncFailed,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      error: Color.lerp(error, other.error, t)!,
      errorContainer: Color.lerp(errorContainer, other.errorContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      lowStock: Color.lerp(lowStock, other.lowStock, t)!,
      outOfStock: Color.lerp(outOfStock, other.outOfStock, t)!,
      debt: Color.lerp(debt, other.debt, t)!,
      paid: Color.lerp(paid, other.paid, t)!,
      syncPending: Color.lerp(syncPending, other.syncPending, t)!,
      syncFailed: Color.lerp(syncFailed, other.syncFailed, t)!,
    );
  }
}
