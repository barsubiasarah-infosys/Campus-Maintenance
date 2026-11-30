import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';

abstract final class AppTheme {
  static ThemeData get light {
    final colorScheme = ColorScheme.light(
      primary: AppColors.accent,
      onPrimary: AppColors.surface,
      primaryContainer: AppColors.accentSoft,
      onPrimaryContainer: AppColors.accent,
      secondary: AppColors.accent,
      onSecondary: AppColors.surface,
      secondaryContainer: AppColors.accentSoft,
      onSecondaryContainer: AppColors.text,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.muted,
      error: AppColors.danger,
      onError: AppColors.surface,
      errorContainer: AppColors.alertDanger.background,
      onErrorContainer: AppColors.alertDanger.foreground,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
    );

    const baseTextTheme = TextTheme(
      displaySmall: TextStyle(
        fontSize: AppTypography.size28,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
        height: 1.25,
      ),
      headlineMedium: TextStyle(
        fontSize: AppTypography.size28,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
        height: 1.25,
      ),
      headlineSmall: TextStyle(
        fontSize: AppTypography.size20,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        height: 1.3,
      ),
      titleLarge: TextStyle(
        fontSize: AppTypography.size20,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        height: 1.3,
      ),
      titleMedium: TextStyle(
        fontSize: AppTypography.size16,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        height: 1.4,
      ),
      titleSmall: TextStyle(
        fontSize: AppTypography.size14,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        height: 1.4,
      ),
      bodyLarge: TextStyle(
        fontSize: AppTypography.size16,
        fontWeight: FontWeight.w400,
        color: AppColors.text,
        height: 1.5,
      ),
      bodyMedium: TextStyle(
        fontSize: AppTypography.size14,
        fontWeight: FontWeight.w400,
        color: AppColors.text,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        fontSize: AppTypography.size12,
        fontWeight: FontWeight.w400,
        color: AppColors.muted,
        height: 1.4,
      ),
      labelLarge: TextStyle(
        fontSize: AppTypography.size14,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        height: 1.3,
      ),
      labelMedium: TextStyle(
        fontSize: AppTypography.size12,
        fontWeight: FontWeight.w500,
        color: AppColors.text,
        height: 1.3,
      ),
      labelSmall: TextStyle(
        fontSize: AppTypography.size12,
        fontWeight: FontWeight.w500,
        color: AppColors.muted,
        height: 1.3,
      ),
    );

    final interTextTheme = GoogleFonts.interTextTheme(baseTextTheme);

    final controlBorderRadius = BorderRadius.circular(AppRadii.control);
    const defaultBorderSide = BorderSide(
      color: AppColors.border,
      width: AppSpacing.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      textTheme: interTextTheme,
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: interTextTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: defaultBorderSide,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: AppSpacing.hairline,
        space: AppSpacing.hairline,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s12,
        ),
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        border: OutlineInputBorder(
          borderRadius: controlBorderRadius,
          borderSide: defaultBorderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: controlBorderRadius,
          borderSide: defaultBorderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: controlBorderRadius,
          borderSide: const BorderSide(
            color: AppColors.accent,
            width: AppSpacing.hairline,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: controlBorderRadius,
          borderSide: const BorderSide(
            color: AppColors.danger,
            width: AppSpacing.hairline,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: controlBorderRadius,
          borderSide: const BorderSide(
            color: AppColors.danger,
            width: AppSpacing.hairline,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.surface,
          elevation: 0,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s12,
          ),
          textStyle: interTextTheme.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: controlBorderRadius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.text,
          backgroundColor: AppColors.surface,
          elevation: 0,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s12,
          ),
          side: defaultBorderSide,
          textStyle: interTextTheme.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: controlBorderRadius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.accent,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: AppSpacing.s8,
          ),
          textStyle: interTextTheme.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: controlBorderRadius),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.statusSubmitted.background,
        selectedColor: AppColors.accentSoft,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: interTextTheme.labelMedium,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s4,
        ),
      ),
      extensions: const <ThemeExtension<dynamic>>[CampusFixTokens.light],
    );
  }
}
