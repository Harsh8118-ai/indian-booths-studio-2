import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_typography.dart';

/// Material Design 3 theme customized for Indian Booths Studio.
abstract final class AppTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.mutedOlive,
      onPrimary: AppColors.onOlive,
      primaryContainer: AppColors.mutedOliveSoft,
      onPrimaryContainer: AppColors.mutedOliveDark,
      secondary: AppColors.charcoalInk,
      onSecondary: AppColors.ivoryBackground,
      secondaryContainer: AppColors.warmGreyContainer,
      onSecondaryContainer: AppColors.charcoalInk,
      tertiary: AppColors.charcoalSecondary,
      onTertiary: AppColors.ivoryBackground,
      error: AppColors.statusError,
      onError: Colors.white,
      errorContainer: AppColors.statusErrorSoft,
      onErrorContainer: AppColors.statusError,
      surface: AppColors.ivoryBackground,
      onSurface: AppColors.charcoalInk,
      surfaceContainerLowest: AppColors.ivoryElevated,
      surfaceContainerLow: AppColors.ivoryBackground,
      surfaceContainer: AppColors.warmGreySurface,
      surfaceContainerHigh: AppColors.warmGreyContainer,
      onSurfaceVariant: AppColors.charcoalSecondary,
      outline: AppColors.hairlineBorder,
      outlineVariant: AppColors.warmGreyContainer,
    );

    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      borderSide: const BorderSide(color: AppColors.hairlineBorder),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.ivoryBackground,
      textTheme: AppTypography.textTheme,
      dividerTheme: const DividerThemeData(
        color: AppColors.hairlineBorder,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.ivoryBackground,
        foregroundColor: AppColors.charcoalInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: AppColors.ivoryElevated,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
          side: const BorderSide(
            color: AppColors.hairlineBorder,
            width: AppSpacing.cardBorderWidth,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.mutedOlive,
          foregroundColor: AppColors.onOlive,
          minimumSize: const Size(88, AppSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          textStyle: AppTypography.textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.charcoalInk,
          side: const BorderSide(color: AppColors.hairlineBorder),
          minimumSize: const Size(88, AppSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
          textStyle: AppTypography.textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.mutedOliveDark,
          minimumSize: const Size(64, AppSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          ),
          textStyle: AppTypography.textTheme.labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.ivoryElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        border: baseBorder,
        enabledBorder: baseBorder,
        focusedBorder: baseBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.mutedOlive, width: 1.6),
        ),
        errorBorder: baseBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.statusError, width: 1.4),
        ),
        focusedErrorBorder: baseBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.statusError, width: 1.6),
        ),
        labelStyle: AppTypography.textTheme.bodyMedium,
        hintStyle: AppTypography.textTheme.bodyMedium?.copyWith(
          color: AppColors.mutedInk,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.warmGreySurface,
        selectedIconTheme: const IconThemeData(color: AppColors.mutedOliveDark),
        unselectedIconTheme:
            const IconThemeData(color: AppColors.charcoalSecondary),
        selectedLabelTextStyle: AppTypography.textTheme.labelMedium?.copyWith(
          color: AppColors.charcoalInk,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: AppTypography.textTheme.labelMedium,
        indicatorColor: AppColors.mutedOliveSoft,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.warmGreySurface,
        indicatorColor: AppColors.mutedOliveSoft,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AppTypography.textTheme.labelSmall?.copyWith(
            color: selected
                ? AppColors.charcoalInk
                : AppColors.charcoalSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
    );
  }
}
