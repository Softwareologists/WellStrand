import 'package:material_ui/material_ui.dart';

class AppColorTokens {
  const AppColorTokens({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primaryActionBg,
    required this.primaryActionFg,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.canvas,
    required this.surfaceDim,
    required this.surfaceBright,
    required this.surfaceContainerLowest,
    required this.card,
    required this.tonalCard,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.text,
    required this.mutedText,
    required this.outline,
    required this.outlineVariant,
    required this.inverseSurface,
    required this.onInverseSurface,
    required this.inversePrimary,
    required this.scrim,
    required this.shadow,
    required this.navBg,
    required this.navIndicator,
    required this.navIndicatorFg,
    required this.normalFg,
    required this.normalBg,
    required this.reviewFg,
    required this.reviewBg,
    required this.alertFg,
    required this.alertBg,
  });

  final Brightness brightness;
  final Color primary;
  final Color onPrimary;
  final Color primaryActionBg;
  final Color primaryActionFg;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color onSecondary;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color tertiary;
  final Color onTertiary;
  final Color tertiaryContainer;
  final Color onTertiaryContainer;
  final Color canvas;
  final Color surfaceDim;
  final Color surfaceBright;
  final Color surfaceContainerLowest;
  final Color card;
  final Color tonalCard;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;
  final Color text;
  final Color mutedText;
  final Color outline;
  final Color outlineVariant;
  final Color inverseSurface;
  final Color onInverseSurface;
  final Color inversePrimary;
  final Color scrim;
  final Color shadow;
  final Color navBg;
  final Color navIndicator;
  final Color navIndicatorFg;
  final Color normalFg;
  final Color normalBg;
  final Color reviewFg;
  final Color reviewBg;
  final Color alertFg;
  final Color alertBg;
}

class AppPalette {
  const AppPalette({required this.id, required this.light, required this.dark});

  final String id;
  final AppColorTokens light;
  final AppColorTokens dark;
}

class AppPalettes {
  const AppPalettes._();

  static const AppPalette trustRoyalBlue = AppPalette(
    id: 'trust_royal_blue',
    light: AppColorTokens(
      brightness: Brightness.light,
      primary: Color(0xFF1B4D89),
      onPrimary: Color(0xFFFFFFFF),
      primaryActionBg: Color(0xFF1B4D89),
      primaryActionFg: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFD6E6FF),
      onPrimaryContainer: Color(0xFF0B284D),
      secondary: Color(0xFF2E5C94),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFD6F3E7),
      onSecondaryContainer: Color(0xFF0D4731),
      tertiary: Color(0xFF0E6647),
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: Color(0xFFD6F3E7),
      onTertiaryContainer: Color(0xFF0B4631),
      canvas: Color(0xFFF2F6FC),
      surfaceDim: Color(0xFFD5E0F0),
      surfaceBright: Color(0xFFFAFCFF),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      card: Color(0xFFFAFCFF),
      tonalCard: Color(0xFFE8EFFA),
      surfaceContainer: Color(0xFFE8EFFA),
      surfaceContainerHigh: Color(0xFFDDE7F6),
      surfaceContainerHighest: Color(0xFFCFDCEF),
      text: Color(0xFF0E1726),
      mutedText: Color(0xFF4A5B75),
      outline: Color(0xFF647692),
      outlineVariant: Color(0xFFD8E3F2),
      inverseSurface: Color(0xFF1D2736),
      onInverseSurface: Color(0xFFECF2FA),
      inversePrimary: Color(0xFF9AC2FF),
      scrim: Color(0xFF000000),
      shadow: Color(0xFF000000),
      navBg: Color(0xFFEDF3FB),
      navIndicator: Color(0xFFCFE2FF),
      navIndicatorFg: Color(0xFF0B284D),
      normalFg: Color(0xFF0E6647),
      normalBg: Color(0xFFD6F3E7),
      reviewFg: Color(0xFF8A5300),
      reviewBg: Color(0xFFFFF0CE),
      alertFg: Color(0xFFB3261E),
      alertBg: Color(0xFFFDE8E6),
    ),
    dark: AppColorTokens(
      brightness: Brightness.dark,
      primary: Color(0xFF8AB8FF),
      onPrimary: Color(0xFF0A1D3B),
      primaryActionBg: Color(0xFF3369D6),
      primaryActionFg: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFF1C2E4A),
      onPrimaryContainer: Color(0xFFD8E7FF),
      secondary: Color(0xFF7CB2F5),
      onSecondary: Color(0xFF0B213E),
      secondaryContainer: Color(0xFF143329),
      onSecondaryContainer: Color(0xFF9CE9C6),
      tertiary: Color(0xFF5DD39E),
      onTertiary: Color(0xFF06291B),
      tertiaryContainer: Color(0xFF143329),
      onTertiaryContainer: Color(0xFFA8F0CE),
      canvas: Color(0xFF0E1218),
      surfaceDim: Color(0xFF0A0D12),
      surfaceBright: Color(0xFF283244),
      surfaceContainerLowest: Color(0xFF0A0D12),
      card: Color(0xFF151A23),
      tonalCard: Color(0xFF1C2330),
      surfaceContainer: Color(0xFF1C2330),
      surfaceContainerHigh: Color(0xFF252E3E),
      surfaceContainerHighest: Color(0xFF2F3A4E),
      text: Color(0xFFEEF3FA),
      mutedText: Color(0xFF99A6BA),
      outline: Color(0xFF6E7E97),
      outlineVariant: Color(0xFF263142),
      inverseSurface: Color(0xFFE7EEF8),
      onInverseSurface: Color(0xFF1A2331),
      inversePrimary: Color(0xFF1B4D89),
      scrim: Color(0xFF000000),
      shadow: Color(0xFF000000),
      navBg: Color(0xFF131822),
      navIndicator: Color(0xFF20385E),
      navIndicatorFg: Color(0xFFD8E7FF),
      normalFg: Color(0xFF5DD39E),
      normalBg: Color(0xFF143329),
      reviewFg: Color(0xFFF0C36D),
      reviewBg: Color(0xFF322614),
      alertFg: Color(0xFFF28B82),
      alertBg: Color(0xFF3B1D1E),
    ),
  );

  static const AppPalette trustRoyalBlueHighContrast = AppPalette(
    id: 'trust_royal_blue_high_contrast',
    light: AppColorTokens(
      brightness: Brightness.light,
      primary: Color(0xFF0B2D5C),
      onPrimary: Color(0xFFFFFFFF),
      primaryActionBg: Color(0xFF0B2D5C),
      primaryActionFg: Color(0xFFFFFFFF),
      primaryContainer: Color(0xFFC2DAFF),
      onPrimaryContainer: Color(0xFF051833),
      secondary: Color(0xFF163B66),
      onSecondary: Color(0xFFFFFFFF),
      secondaryContainer: Color(0xFFBEEAD6),
      onSecondaryContainer: Color(0xFF04291A),
      tertiary: Color(0xFF06442E),
      onTertiary: Color(0xFFFFFFFF),
      tertiaryContainer: Color(0xFFBEEAD6),
      onTertiaryContainer: Color(0xFF04291A),
      canvas: Color(0xFFFFFFFF),
      surfaceDim: Color(0xFFC8D5E8),
      surfaceBright: Color(0xFFFFFFFF),
      surfaceContainerLowest: Color(0xFFFFFFFF),
      card: Color(0xFFF7FAFF),
      tonalCard: Color(0xFFE3ECFA),
      surfaceContainer: Color(0xFFE3ECFA),
      surfaceContainerHigh: Color(0xFFD5E2F5),
      surfaceContainerHighest: Color(0xFFC3D5EE),
      text: Color(0xFF000000),
      mutedText: Color(0xFF1E293B),
      outline: Color(0xFF33435C),
      outlineVariant: Color(0xFF70829C),
      inverseSurface: Color(0xFF111827),
      onInverseSurface: Color(0xFFFFFFFF),
      inversePrimary: Color(0xFFB3D2FF),
      scrim: Color(0xFF000000),
      shadow: Color(0xFF000000),
      navBg: Color(0xFFEBF2FC),
      navIndicator: Color(0xFFB7D3FF),
      navIndicatorFg: Color(0xFF051833),
      normalFg: Color(0xFF06442E),
      normalBg: Color(0xFFD2F5E5),
      reviewFg: Color(0xFF5C3500),
      reviewBg: Color(0xFFFFF0C2),
      alertFg: Color(0xFF7F0000),
      alertBg: Color(0xFFFFDAD6),
    ),
    dark: AppColorTokens(
      brightness: Brightness.dark,
      primary: Color(0xFFBFD8FF),
      onPrimary: Color(0xFF001B3E),
      primaryActionBg: Color(0xFFBFD8FF),
      primaryActionFg: Color(0xFF001B3E),
      primaryContainer: Color(0xFF1B3B6B),
      onPrimaryContainer: Color(0xFFF0F6FF),
      secondary: Color(0xFFB4D4FF),
      onSecondary: Color(0xFF001D3D),
      secondaryContainer: Color(0xFF0F4733),
      onSecondaryContainer: Color(0xFFD4FCE9),
      tertiary: Color(0xFF8FF0BE),
      onTertiary: Color(0xFF002114),
      tertiaryContainer: Color(0xFF0F4733),
      onTertiaryContainer: Color(0xFFD4FCE9),
      canvas: Color(0xFF000000),
      surfaceDim: Color(0xFF000000),
      surfaceBright: Color(0xFF2B3648),
      surfaceContainerLowest: Color(0xFF000000),
      card: Color(0xFF0D1117),
      tonalCard: Color(0xFF161E2B),
      surfaceContainer: Color(0xFF161E2B),
      surfaceContainerHigh: Color(0xFF202A3C),
      surfaceContainerHighest: Color(0xFF2C3950),
      text: Color(0xFFFFFFFF),
      mutedText: Color(0xFFDCE5F2),
      outline: Color(0xFF9FB1CA),
      outlineVariant: Color(0xFF5D6E87),
      inverseSurface: Color(0xFFFFFFFF),
      onInverseSurface: Color(0xFF000000),
      inversePrimary: Color(0xFF0B2D5C),
      scrim: Color(0xFF000000),
      shadow: Color(0xFF000000),
      navBg: Color(0xFF0A0E14),
      navIndicator: Color(0xFF23457A),
      navIndicatorFg: Color(0xFFFFFFFF),
      normalFg: Color(0xFF8FF0BE),
      normalBg: Color(0xFF0A2E20),
      reviewFg: Color(0xFFFFE08A),
      reviewBg: Color(0xFF382700),
      alertFg: Color(0xFFFFB4AB),
      alertBg: Color(0xFF4A0D0B),
    ),
  );
}

class AppClinicalColors extends ThemeExtension<AppClinicalColors> {
  const AppClinicalColors({
    required this.normalFg,
    required this.normalBg,
    required this.reviewFg,
    required this.reviewBg,
    required this.alertFg,
    required this.alertBg,
    required this.tonalCard,
    required this.primaryActionBg,
    required this.primaryActionFg,
  });

  factory AppClinicalColors.fromTokens(AppColorTokens tokens) {
    return AppClinicalColors(
      normalFg: tokens.normalFg,
      normalBg: tokens.normalBg,
      reviewFg: tokens.reviewFg,
      reviewBg: tokens.reviewBg,
      alertFg: tokens.alertFg,
      alertBg: tokens.alertBg,
      tonalCard: tokens.tonalCard,
      primaryActionBg: tokens.primaryActionBg,
      primaryActionFg: tokens.primaryActionFg,
    );
  }

  final Color normalFg;
  final Color normalBg;
  final Color reviewFg;
  final Color reviewBg;
  final Color alertFg;
  final Color alertBg;
  final Color tonalCard;
  final Color primaryActionBg;
  final Color primaryActionFg;

  @override
  AppClinicalColors copyWith({
    Color? normalFg,
    Color? normalBg,
    Color? reviewFg,
    Color? reviewBg,
    Color? alertFg,
    Color? alertBg,
    Color? tonalCard,
    Color? primaryActionBg,
    Color? primaryActionFg,
  }) {
    return AppClinicalColors(
      normalFg: normalFg ?? this.normalFg,
      normalBg: normalBg ?? this.normalBg,
      reviewFg: reviewFg ?? this.reviewFg,
      reviewBg: reviewBg ?? this.reviewBg,
      alertFg: alertFg ?? this.alertFg,
      alertBg: alertBg ?? this.alertBg,
      tonalCard: tonalCard ?? this.tonalCard,
      primaryActionBg: primaryActionBg ?? this.primaryActionBg,
      primaryActionFg: primaryActionFg ?? this.primaryActionFg,
    );
  }

  @override
  AppClinicalColors lerp(ThemeExtension<AppClinicalColors>? other, double t) {
    if (other is! AppClinicalColors) return this;
    return AppClinicalColors(
      normalFg: Color.lerp(normalFg, other.normalFg, t) ?? normalFg,
      normalBg: Color.lerp(normalBg, other.normalBg, t) ?? normalBg,
      reviewFg: Color.lerp(reviewFg, other.reviewFg, t) ?? reviewFg,
      reviewBg: Color.lerp(reviewBg, other.reviewBg, t) ?? reviewBg,
      alertFg: Color.lerp(alertFg, other.alertFg, t) ?? alertFg,
      alertBg: Color.lerp(alertBg, other.alertBg, t) ?? alertBg,
      tonalCard: Color.lerp(tonalCard, other.tonalCard, t) ?? tonalCard,
      primaryActionBg:
          Color.lerp(primaryActionBg, other.primaryActionBg, t) ??
          primaryActionBg,
      primaryActionFg:
          Color.lerp(primaryActionFg, other.primaryActionFg, t) ??
          primaryActionFg,
    );
  }
}

class AppLayoutTokens extends ThemeExtension<AppLayoutTokens> {
  const AppLayoutTokens({
    required this.pageHorizontalPadding,
    required this.sectionSpacing,
    required this.cardPadding,
    required this.cardRadius,
    required this.chipRadius,
    required this.minTouchTarget,
    required this.railBreakpoint,
    required this.extendedRailBreakpoint,
    this.segmentedOuterRadius = 20,
    this.segmentedInnerRadius = 6,
    this.segmentedGap = 3,
  });

  static const AppLayoutTokens standard = AppLayoutTokens(
    pageHorizontalPadding: 16,
    sectionSpacing: 14,
    cardPadding: 16,
    cardRadius: 24,
    chipRadius: 999,
    minTouchTarget: 48,
    railBreakpoint: 600,
    extendedRailBreakpoint: 840,
    segmentedOuterRadius: 20,
    segmentedInnerRadius: 6,
    segmentedGap: 3,
  );

  final double pageHorizontalPadding;
  final double sectionSpacing;
  final double cardPadding;
  final double cardRadius;
  final double chipRadius;
  final double minTouchTarget;
  final double railBreakpoint;
  final double extendedRailBreakpoint;
  final double segmentedOuterRadius;
  final double segmentedInnerRadius;
  final double segmentedGap;

  @override
  AppLayoutTokens copyWith({
    double? pageHorizontalPadding,
    double? sectionSpacing,
    double? cardPadding,
    double? cardRadius,
    double? chipRadius,
    double? minTouchTarget,
    double? railBreakpoint,
    double? extendedRailBreakpoint,
    double? segmentedOuterRadius,
    double? segmentedInnerRadius,
    double? segmentedGap,
  }) {
    return AppLayoutTokens(
      pageHorizontalPadding:
          pageHorizontalPadding ?? this.pageHorizontalPadding,
      sectionSpacing: sectionSpacing ?? this.sectionSpacing,
      cardPadding: cardPadding ?? this.cardPadding,
      cardRadius: cardRadius ?? this.cardRadius,
      chipRadius: chipRadius ?? this.chipRadius,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
      railBreakpoint: railBreakpoint ?? this.railBreakpoint,
      extendedRailBreakpoint:
          extendedRailBreakpoint ?? this.extendedRailBreakpoint,
      segmentedOuterRadius: segmentedOuterRadius ?? this.segmentedOuterRadius,
      segmentedInnerRadius: segmentedInnerRadius ?? this.segmentedInnerRadius,
      segmentedGap: segmentedGap ?? this.segmentedGap,
    );
  }

  @override
  AppLayoutTokens lerp(ThemeExtension<AppLayoutTokens>? other, double t) {
    if (other is! AppLayoutTokens) return this;
    return AppLayoutTokens(
      pageHorizontalPadding: _lerpDouble(
        pageHorizontalPadding,
        other.pageHorizontalPadding,
        t,
      ),
      sectionSpacing: _lerpDouble(sectionSpacing, other.sectionSpacing, t),
      cardPadding: _lerpDouble(cardPadding, other.cardPadding, t),
      cardRadius: _lerpDouble(cardRadius, other.cardRadius, t),
      chipRadius: _lerpDouble(chipRadius, other.chipRadius, t),
      minTouchTarget: _lerpDouble(minTouchTarget, other.minTouchTarget, t),
      railBreakpoint: _lerpDouble(railBreakpoint, other.railBreakpoint, t),
      extendedRailBreakpoint: _lerpDouble(
        extendedRailBreakpoint,
        other.extendedRailBreakpoint,
        t,
      ),
      segmentedOuterRadius: _lerpDouble(
        segmentedOuterRadius,
        other.segmentedOuterRadius,
        t,
      ),
      segmentedInnerRadius: _lerpDouble(
        segmentedInnerRadius,
        other.segmentedInnerRadius,
        t,
      ),
      segmentedGap: _lerpDouble(segmentedGap, other.segmentedGap, t),
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

extension AppThemeContextX on BuildContext {
  AppClinicalColors get clinicalColors {
    return Theme.of(this).extension<AppClinicalColors>() ??
        AppClinicalColors.fromTokens(AppPalettes.trustRoyalBlue.light);
  }

  AppLayoutTokens get layoutTokens {
    return Theme.of(this).extension<AppLayoutTokens>() ??
        AppLayoutTokens.standard;
  }
}
