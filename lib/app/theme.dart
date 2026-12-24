import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';

class AppTheme {
  static ThemeData light({
    AppPalette palette = AppPalettes.trustRoyalBlue,
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(tokens: palette.light, layout: layout);
  }

  static ThemeData dark({
    AppPalette palette = AppPalettes.trustRoyalBlue,
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(tokens: palette.dark, layout: layout);
  }

  static ThemeData highContrastLight({
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(
      tokens: AppPalettes.trustRoyalBlueHighContrast.light,
      layout: layout,
    );
  }

  static ThemeData highContrastDark({
    AppLayoutTokens layout = AppLayoutTokens.standard,
  }) {
    return _buildTheme(
      tokens: AppPalettes.trustRoyalBlueHighContrast.dark,
      layout: layout,
    );
  }

  static ThemeData _buildTheme({
    required AppColorTokens tokens,
    required AppLayoutTokens layout,
  }) {
    final colorScheme = ColorScheme(
      brightness: tokens.brightness,
      primary: tokens.primary,
      onPrimary: tokens.onPrimary,
      primaryContainer: tokens.primaryContainer,
      onPrimaryContainer: tokens.onPrimaryContainer,
      secondary: tokens.secondary,
      onSecondary: tokens.onSecondary,
      secondaryContainer: tokens.secondaryContainer,
      onSecondaryContainer: tokens.onSecondaryContainer,
      tertiary: tokens.tertiary,
      onTertiary: tokens.onTertiary,
      tertiaryContainer: tokens.tertiaryContainer,
      onTertiaryContainer: tokens.onTertiaryContainer,
      error: tokens.alertFg,
      onError: tokens.brightness == Brightness.light
          ? const Color(0xFFFFFFFF)
          : const Color(0xFF2B0A09),
      errorContainer: tokens.alertBg,
      onErrorContainer: tokens.alertFg,
      surface: tokens.canvas,
      onSurface: tokens.text,
      onSurfaceVariant: tokens.mutedText,
      outline: tokens.outline,
      outlineVariant: tokens.outlineVariant,
      shadow: tokens.shadow,
      scrim: tokens.scrim,
      inverseSurface: tokens.inverseSurface,
      onInverseSurface: tokens.onInverseSurface,
      inversePrimary: tokens.inversePrimary,
      surfaceDim: tokens.surfaceDim,
      surfaceBright: tokens.surfaceBright,
      surfaceContainerLowest: tokens.surfaceContainerLowest,
      surfaceContainerLow: tokens.card,
      surfaceContainer: tokens.surfaceContainer,
      surfaceContainerHigh: tokens.surfaceContainerHigh,
      surfaceContainerHighest: tokens.surfaceContainerHighest,
    );

    final typography = Typography.material2025(
      platform: defaultTargetPlatform,
      colorScheme: colorScheme,
    );

    final baseText =
        (tokens.brightness == Brightness.light
                ? typography.black
                : typography.white)
            .apply(
              fontFamily: 'Archivo',
              bodyColor: tokens.text,
              displayColor: tokens.text,
            );

    final headlineMedium = baseText.headlineMedium?.copyWith(
      fontSize: 26,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.4,
      height: 1.2,
    );
    final headlineSmall = baseText.headlineSmall?.copyWith(
      fontSize: 23,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.35,
      height: 1.2,
    );
    final titleLarge = baseText.titleLarge?.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
      height: 1.25,
    );
    final titleMedium = baseText.titleMedium?.copyWith(
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.1,
      height: 1.3,
    );
    final labelLarge = baseText.labelLarge?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      height: 1.25,
    );
    final labelMedium = baseText.labelMedium?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );

    final textTheme = baseText.copyWith(
      headlineMedium: headlineMedium,
      headlineMediumEmphasized: headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      headlineSmall: headlineSmall,
      headlineSmallEmphasized: headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      titleLarge: titleLarge,
      titleLargeEmphasized: titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: titleMedium,
      titleMediumEmphasized: titleMedium?.copyWith(fontWeight: FontWeight.w800),
      bodyLarge: baseText.bodyLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        color: tokens.mutedText,
        height: 1.35,
      ),
      labelLarge: labelLarge,
      labelLargeEmphasized: labelLarge?.copyWith(fontWeight: FontWeight.w700),
      labelMedium: labelMedium,
      labelMediumEmphasized: labelMedium?.copyWith(fontWeight: FontWeight.w700),
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Archivo',
      typography: typography,
      brightness: tokens.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        AppClinicalColors.fromTokens(tokens),
        layout,
      ],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
      loadingIndicatorTheme: LoadingIndicatorThemeData(
        containerColor: tokens.primaryContainer,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.canvas,
        foregroundColor: tokens.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
        systemOverlayStyle:
            (tokens.brightness == Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                ),
      ),
      cardTheme: CardThemeData(
        color: tokens.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(layout.cardRadius),
        ),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide.none,
        shape: WidgetStateOutlinedBorder.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const StadiumBorder();
          }
          return RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          );
        }),
        backgroundColor: tokens.surfaceContainerHigh,
        selectedColor: tokens.primaryContainer,
        checkmarkColor: tokens.onPrimaryContainer,
        disabledColor: tokens.surfaceContainer,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        labelStyle: textTheme.labelMedium?.copyWith(
          color: tokens.text,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: textTheme.labelMediumEmphasized?.copyWith(
          color: tokens.onPrimaryContainer,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        variant: StyleVariant.material3Expressive,
        style: FilledButton.styleFrom(
          backgroundColor: tokens.primaryActionBg,
          foregroundColor: tokens.primaryActionFg,
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        variant: StyleVariant.material3Expressive,
        style: OutlinedButton.styleFrom(
          backgroundColor: tokens.surfaceContainerHigh,
          foregroundColor: tokens.text,
          side: BorderSide.none,
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        variant: StyleVariant.material3Expressive,
        style: TextButton.styleFrom(
          foregroundColor: tokens.primary,
          minimumSize: Size(0, layout.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: textTheme.labelLarge,
        ),
      ),
      elevatedButtonTheme: const ElevatedButtonThemeData(
        variant: StyleVariant.material3Expressive,
      ),
      iconButtonTheme: const IconButtonThemeData(
        variant: StyleVariant.material3Expressive,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return tokens.primaryContainer;
            }
            return tokens.surfaceContainerHigh;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return tokens.onPrimaryContainer;
            }
            return tokens.mutedText;
          }),
          textStyle: WidgetStatePropertyAll(textTheme.labelMedium),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        variant: StyleVariant.material3Expressive,
        backgroundColor: tokens.primaryActionBg,
        foregroundColor: tokens.primaryActionFg,
        elevation: 3,
        extendedTextStyle: textTheme.labelLargeEmphasized,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: tokens.navBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: tokens.navIndicator,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected ? tokens.navIndicatorFg : tokens.mutedText,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return (isSelected
                  ? textTheme.labelMediumEmphasized
                  : textTheme.labelMedium)
              ?.copyWith(
                color: isSelected ? tokens.primary : tokens.mutedText,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        minWidth: 88,
        backgroundColor: tokens.navBg,
        indicatorColor: tokens.navIndicator,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(
          color: tokens.navIndicatorFg,
          size: 22,
        ),
        unselectedIconTheme: IconThemeData(color: tokens.mutedText, size: 22),
        selectedLabelTextStyle: textTheme.labelMediumEmphasized?.copyWith(
          color: tokens.primary,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: tokens.mutedText,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.alertFg, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.alertFg, width: 1.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: tokens.mutedText.withValues(alpha: 0.35),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.outlineVariant.withValues(alpha: 0.55),
        thickness: 1,
      ),
    );
  }
}
