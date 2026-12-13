import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_text_styles.dart';
import 'app_dimensions.dart';

abstract final class AppTheme {
  static final ThemeData lightTheme = _build(
    const ColorScheme.light(
      primary: AppColors.primary,
      primaryContainer: AppColors.primaryLight,
      secondary: AppColors.secondary,
      secondaryContainer: AppColors.secondaryLight,
      tertiary: AppColors.accent,
      tertiaryContainer: AppColors.accentLight,
      error: AppColors.error,
      errorContainer: AppColors.errorLight,
      surface: AppColors.surfaceLight,
      onPrimary: Colors.white,
      onSecondary: AppColors.textPrimaryLight,
      onTertiary: AppColors.textPrimaryLight,
      onError: Colors.white,
      onSurface: AppColors.textPrimaryLight,
      onSurfaceVariant: AppColors.textSecondaryLight,
      outline: AppColors.controlOutlineLight,
      shadow: AppColors.shadowLight,
    ),
  );

  static final ThemeData darkTheme = _build(
    const ColorScheme.dark(
      primary: AppColors.primaryDark,
      primaryContainer: AppColors.primary,
      secondary: AppColors.secondaryDark,
      secondaryContainer: AppColors.secondary,
      tertiary: AppColors.accentDark,
      tertiaryContainer: AppColors.accent,
      error: AppColors.errorDark,
      errorContainer: AppColors.errorDark,
      surface: AppColors.surfaceDark,
      onPrimary: AppColors.backgroundDark,
      onSecondary: AppColors.textPrimaryDark,
      onTertiary: AppColors.textPrimaryDark,
      onError: Color(0xFF601410),
      onSurface: AppColors.textPrimaryDark,
      onSurfaceVariant: AppColors.textSecondaryDark,
      outline: AppColors.controlOutlineDark,
      shadow: AppColors.shadowDark,
    ),
  );

  static ThemeData _build(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final card = dark ? AppColors.cardDark : AppColors.cardLight;
    final sheet = AppColors.sheetSurface(dark);
    final muted = dark
        ? AppColors.textTertiaryDark
        : AppColors.textTertiaryLight;
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppDimensions.radius12)),
    );
    const buttonSize = Size(double.infinity, AppDimensions.buttonHeight);
    final buttonText = AppTextStyles.labelLarge();

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Poppins',
      brightness: scheme.brightness,
      colorScheme: scheme,
      textTheme: AppTextStyles.textTheme(
        scheme.onSurface,
        scheme.onSurfaceVariant,
      ),
      primaryColor: scheme.primary,
      scaffoldBackgroundColor: dark
          ? AppColors.backgroundDark
          : AppColors.backgroundLight,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: true,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleTextStyle: AppTextStyles.titleLarge(color: scheme.onSurface),
        iconTheme: IconThemeData(
          color: scheme.onSurface,
          size: AppDimensions.iconMd,
        ),
      ),

      cardTheme: CardThemeData(
        elevation: AppDimensions.elevationSm,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radius16),
        ),
        color: card,
        margin: const EdgeInsets.all(AppDimensions.spacing12),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: AppDimensions.elevationSm,
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: buttonSize,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          minimumSize: buttonSize,
          side: const BorderSide(
            color: AppColors.primary,
            width: AppDimensions.borderWidthMedium,
          ),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: buttonText,
        ),
      ),

      inputDecorationTheme: _inputs(scheme, muted),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: scheme.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: muted,
        type: BottomNavigationBarType.fixed,
        elevation: AppDimensions.elevationMd,
        selectedIconTheme: const IconThemeData(size: AppDimensions.iconMd),
        unselectedIconTheme: const IconThemeData(size: AppDimensions.iconMd),
      ),

      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: AppDimensions.elevationLg,
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheet,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(
          maxWidth: AppDimensions.maxContentWidth,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppDimensions.radius28),
          ),
        ),
        clipBehavior: Clip.antiAlias,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: sheet,
        elevation: AppDimensions.elevationXl,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radius20),
        ),
        titleTextStyle: AppTextStyles.titleLarge(color: scheme.onSurface),
        contentTextStyle: AppTextStyles.bodyMedium(
          color: scheme.onSurfaceVariant,
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? scheme.surface : scheme.onSurface,
        contentTextStyle: AppTextStyles.bodyMedium(
          color: dark ? scheme.onSurface : Colors.white,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radius8),
        ),
        behavior: SnackBarBehavior.floating,
      ),

      dividerTheme: DividerThemeData(
        color: dark ? AppColors.dividerDark : AppColors.dividerLight,
        thickness: AppDimensions.dividerThickness,
        space: AppDimensions.spacing16,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: card,
        deleteIconColor: scheme.onSurfaceVariant,
        labelStyle: AppTextStyles.labelMedium(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.spacing12,
          vertical: AppDimensions.spacing8,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
        ),
      ),

      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
      ),

      iconTheme: IconThemeData(
        color: scheme.onSurface,
        size: AppDimensions.iconMd,
      ),
    );
  }

  static InputDecorationTheme _inputs(ColorScheme scheme, Color muted) {
    OutlineInputBorder outline(Color color, {bool focused = false}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radius12),
          borderSide: BorderSide(
            color: color,
            width: focused
                ? AppDimensions.borderWidthMedium
                : AppDimensions.borderWidthThin,
          ),
        );

    final border = outline(
      scheme.brightness == Brightness.dark
          ? AppColors.borderDark
          : AppColors.borderLight,
    );
    return InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      contentPadding: const EdgeInsets.all(AppDimensions.spacing16),
      border: border,
      enabledBorder: border,
      focusedBorder: outline(AppColors.primary, focused: true),
      errorBorder: outline(AppColors.error),
      focusedErrorBorder: outline(AppColors.error, focused: true),
      hintStyle: AppTextStyles.bodyLarge(color: muted),
      labelStyle: AppTextStyles.bodyMedium(color: scheme.onSurfaceVariant),
      errorStyle: AppTextStyles.bodySmall(color: scheme.error),
    );
  }
}
