import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';

enum _BadgeDefaultLabel {
  normal,
  review,
  veryHigh,
  high,
  veryLow,
  low,
  outOfRange,
  recorded;

  String resolve(AppLocalizations l10n) => switch (this) {
    _BadgeDefaultLabel.normal => l10n.statusNormal,
    _BadgeDefaultLabel.review => l10n.statusReview,
    _BadgeDefaultLabel.veryHigh => l10n.statusVeryHigh,
    _BadgeDefaultLabel.high => l10n.statusHigh,
    _BadgeDefaultLabel.veryLow => l10n.statusVeryLow,
    _BadgeDefaultLabel.low => l10n.statusLow,
    _BadgeDefaultLabel.outOfRange => l10n.statusOutOfRange,
    _BadgeDefaultLabel.recorded => l10n.statusRecorded,
  };
}

class ClinicalStatusBadge extends StatelessWidget {
  const ClinicalStatusBadge({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
  }) : _defaultLabel = null;

  const ClinicalStatusBadge._withDefaultLabel(
    this._defaultLabel, {
    super.key,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
  }) : label = null;

  factory ClinicalStatusBadge.normal({
    Key? key,
    required AppClinicalColors colors,
    String? label,
  }) {
    if (label != null) {
      return ClinicalStatusBadge(
        key: key,
        label: label,
        backgroundColor: colors.normalBg,
        foregroundColor: colors.normalFg,
        icon: Icons.check_rounded,
      );
    }
    return ClinicalStatusBadge._withDefaultLabel(
      _BadgeDefaultLabel.normal,
      key: key,
      backgroundColor: colors.normalBg,
      foregroundColor: colors.normalFg,
      icon: Icons.check_rounded,
    );
  }

  factory ClinicalStatusBadge.review({
    Key? key,
    required AppClinicalColors colors,
    String? label,
  }) {
    if (label != null) {
      return ClinicalStatusBadge(
        key: key,
        label: label,
        backgroundColor: colors.reviewBg,
        foregroundColor: colors.reviewFg,
        icon: Icons.priority_high_rounded,
      );
    }
    return ClinicalStatusBadge._withDefaultLabel(
      _BadgeDefaultLabel.review,
      key: key,
      backgroundColor: colors.reviewBg,
      foregroundColor: colors.reviewFg,
      icon: Icons.priority_high_rounded,
    );
  }

  factory ClinicalStatusBadge.alert({
    Key? key,
    required AppClinicalColors colors,
    required String label,
    IconData icon = Icons.arrow_upward_rounded,
  }) {
    return ClinicalStatusBadge(
      key: key,
      label: label,
      backgroundColor: colors.alertBg,
      foregroundColor: colors.alertFg,
      icon: icon,
    );
  }

  factory ClinicalStatusBadge.fromInterpretation({
    Key? key,
    required AppClinicalColors colors,
    required ObservationInterpretation? interpretation,
  }) {
    switch (interpretation) {
      case ObservationInterpretation.normal:
        return ClinicalStatusBadge.normal(key: key, colors: colors);
      case ObservationInterpretation.high:
      case ObservationInterpretation.criticalHigh:
        return ClinicalStatusBadge._withDefaultLabel(
          interpretation == ObservationInterpretation.criticalHigh
              ? _BadgeDefaultLabel.veryHigh
              : _BadgeDefaultLabel.high,
          key: key,
          backgroundColor: colors.alertBg,
          foregroundColor: colors.alertFg,
          icon: Icons.arrow_upward_rounded,
        );
      case ObservationInterpretation.low:
      case ObservationInterpretation.criticalLow:
        return ClinicalStatusBadge._withDefaultLabel(
          interpretation == ObservationInterpretation.criticalLow
              ? _BadgeDefaultLabel.veryLow
              : _BadgeDefaultLabel.low,
          key: key,
          backgroundColor: colors.alertBg,
          foregroundColor: colors.alertFg,
          icon: Icons.arrow_downward_rounded,
        );
      case ObservationInterpretation.abnormal:
        return ClinicalStatusBadge._withDefaultLabel(
          _BadgeDefaultLabel.outOfRange,
          key: key,
          backgroundColor: colors.reviewBg,
          foregroundColor: colors.reviewFg,
          icon: Icons.priority_high_rounded,
        );
      case ObservationInterpretation.unknown:
      case null:
        return ClinicalStatusBadge._withDefaultLabel(
          _BadgeDefaultLabel.recorded,
          key: key,
          backgroundColor: colors.reviewBg,
          foregroundColor: colors.reviewFg,
          icon: Icons.priority_high_rounded,
        );
    }
  }

  final String? label;
  final _BadgeDefaultLabel? _defaultLabel;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final resolvedLabel = label ?? _defaultLabel!.resolve(context.l10n);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(context.layoutTokens.chipRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foregroundColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              resolvedLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
