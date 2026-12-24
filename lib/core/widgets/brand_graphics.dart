import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/theme/design_tokens.dart';

enum PhrIllustrationKind {
  onboardingVault('assets/illustrations/onboarding_vault.svg'),
  vaultLock('assets/illustrations/vault_lock.svg'),
  emptyReports('assets/illustrations/empty_reports.svg'),
  emptyTrends('assets/illustrations/empty_trends.svg'),
  emptyTemplates('assets/illustrations/empty_templates.svg'),
  offlineQrBackup('assets/illustrations/offline_qr_backup.svg');

  const PhrIllustrationKind(this.assetPath);

  final String assetPath;
}

class PhrLogo extends StatelessWidget {
  const PhrLogo({
    super.key,
    this.size = 48,
    this.semanticsLabel = '${Brand.name} logo',
  });

  final double size;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final clinical = context.clinicalColors;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final beacon = colors.tertiary;
    final iceAccent = isDark
        ? colors.onPrimaryContainer
        : colors.primaryContainer;

    return SvgPicture.asset(
      'assets/branding/phr_logo.svg',
      width: size,
      height: size,
      semanticsLabel: semanticsLabel,
      colorMapper: _LogoSvgColorMapper(
        primaryActionBg: clinical.primaryActionBg,
        beacon: beacon,
        iceAccent: iceAccent,
      ),
    );
  }
}

class PhrMark extends StatelessWidget {
  const PhrMark({
    super.key,
    this.size = 32,
    this.semanticsLabel = '${Brand.name} mark',
  });

  final double size;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/branding/phr_mark.svg',
      width: size,
      height: size,
      semanticsLabel: semanticsLabel,
      excludeFromSemantics: semanticsLabel == null,
      colorMapper: _ThemeSvgColorMapper.fromContext(context),
    );
  }
}

class PhrWordmark extends StatelessWidget {
  const PhrWordmark({super.key, this.markSize = 28, this.fontSize = 18});

  final double markSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final baseStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      height: 1.1,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PhrMark(size: markSize, semanticsLabel: null),
        SizedBox(width: markSize * 0.28),
        Text.rich(
          TextSpan(
            style: baseStyle,
            children: [
              TextSpan(
                text: Brand.nameLead,
                style: TextStyle(color: colors.onSurface),
              ),
              TextSpan(
                text: Brand.nameTail,
                style: TextStyle(color: colors.primary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class PhrIllustration extends StatelessWidget {
  const PhrIllustration({
    super.key,
    required this.kind,
    this.height = 132,
    this.semanticsLabel,
  });

  final PhrIllustrationKind kind;
  final double height;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      kind.assetPath,
      height: height,
      fit: BoxFit.contain,
      semanticsLabel: semanticsLabel,
      excludeFromSemantics: semanticsLabel == null,
      colorMapper: _ThemeSvgColorMapper.fromContext(context),
    );
  }
}

@immutable
class _LogoSvgColorMapper extends ColorMapper {
  const _LogoSvgColorMapper({
    required this.primaryActionBg,
    required this.beacon,
    required this.iceAccent,
  });

  final Color primaryActionBg;
  final Color beacon;
  final Color iceAccent;

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    final mapped = switch (rgb) {
      0x17457C => primaryActionBg,
      0x5DD39E => beacon,
      0xD8E7FA => iceAccent,
      _ => null,
    };
    if (mapped == null) return color;
    return color.a < 1.0 ? mapped.withValues(alpha: color.a) : mapped;
  }

  @override
  bool operator ==(Object other) {
    return other is _LogoSvgColorMapper &&
        other.primaryActionBg == primaryActionBg &&
        other.beacon == beacon &&
        other.iceAccent == iceAccent;
  }

  @override
  int get hashCode => Object.hash(primaryActionBg, beacon, iceAccent);
}

@immutable
class _ThemeSvgColorMapper extends ColorMapper {
  const _ThemeSvgColorMapper({
    required this.primary,
    required this.secondary,
    required this.primaryActionBg,
    required this.primaryContainer,
    required this.secondaryContainer,
    required this.surface,
    required this.tonalCard,
    required this.outline,
    required this.onSurfaceVariant,
    required this.normalFg,
    required this.normalBg,
    required this.reviewFg,
    required this.beacon,
  });

  factory _ThemeSvgColorMapper.fromContext(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;

    return _ThemeSvgColorMapper(
      primary: colors.primary,
      secondary: colors.secondary,
      primaryActionBg: clinical.primaryActionBg,
      primaryContainer: colors.primaryContainer,
      secondaryContainer: colors.secondaryContainer,
      surface: colors.surfaceContainerLow,
      tonalCard: clinical.tonalCard,
      outline: colors.outline,
      onSurfaceVariant: colors.onSurfaceVariant,
      normalFg: clinical.normalFg,
      normalBg: clinical.normalBg,
      reviewFg: clinical.reviewFg,
      beacon: colors.tertiary,
    );
  }

  final Color primary;
  final Color secondary;
  final Color primaryActionBg;
  final Color primaryContainer;
  final Color secondaryContainer;
  final Color surface;
  final Color tonalCard;
  final Color outline;
  final Color onSurfaceVariant;
  final Color normalFg;
  final Color normalBg;
  final Color reviewFg;
  final Color beacon;

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    if (id != null && id.startsWith('keep_')) return color;

    final rgb = color.toARGB32() & 0x00FFFFFF;
    final mapped = switch (rgb) {
      0x1B4D89 => primary,
      0x2E629E => secondary,
      0x17457C => primaryActionBg,
      0xD8E7FA => primaryContainer,
      0xE7F0FA => secondaryContainer,
      0xFFFFFF => surface,
      0xE9EFF7 => tonalCard,
      0xD3DCE8 => outline,
      0x4A5568 => onSurfaceVariant,
      0x145A38 => normalFg,
      0xE3F4EC => normalBg,
      0x8A4F00 => reviewFg,
      0x5DD39E => beacon,
      _ => null,
    };
    if (mapped == null) return color;
    return color.a < 1.0 ? mapped.withValues(alpha: color.a) : mapped;
  }

  @override
  bool operator ==(Object other) {
    return other is _ThemeSvgColorMapper &&
        other.primary == primary &&
        other.secondary == secondary &&
        other.primaryActionBg == primaryActionBg &&
        other.primaryContainer == primaryContainer &&
        other.secondaryContainer == secondaryContainer &&
        other.surface == surface &&
        other.tonalCard == tonalCard &&
        other.outline == outline &&
        other.onSurfaceVariant == onSurfaceVariant &&
        other.normalFg == normalFg &&
        other.normalBg == normalBg &&
        other.reviewFg == reviewFg &&
        other.beacon == beacon;
  }

  @override
  int get hashCode => Object.hash(
    primary,
    secondary,
    primaryActionBg,
    primaryContainer,
    secondaryContainer,
    surface,
    tonalCard,
    outline,
    onSurfaceVariant,
    normalFg,
    normalBg,
    reviewFg,
    beacon,
  );
}
