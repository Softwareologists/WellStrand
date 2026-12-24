import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_types.dart';

class ClinicalStatusBadge extends StatelessWidget {
  const ClinicalStatusBadge({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
  });

  factory ClinicalStatusBadge.normal({
    Key? key,
    required AppClinicalColors colors,
    String label = 'Normal',
  }) {
    return ClinicalStatusBadge(
      key: key,
      label: label,
      backgroundColor: colors.normalBg,
      foregroundColor: colors.normalFg,
      icon: Icons.check_rounded,
    );
  }

  factory ClinicalStatusBadge.review({
    Key? key,
    required AppClinicalColors colors,
    String label = 'Review',
  }) {
    return ClinicalStatusBadge(
      key: key,
      label: label,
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
        return ClinicalStatusBadge.alert(
          key: key,
          colors: colors,
          label: interpretation == ObservationInterpretation.criticalHigh
              ? 'Very High'
              : 'High',
          icon: Icons.arrow_upward_rounded,
        );
      case ObservationInterpretation.low:
      case ObservationInterpretation.criticalLow:
        return ClinicalStatusBadge.alert(
          key: key,
          colors: colors,
          label: interpretation == ObservationInterpretation.criticalLow
              ? 'Very Low'
              : 'Low',
          icon: Icons.arrow_downward_rounded,
        );
      case ObservationInterpretation.abnormal:
        return ClinicalStatusBadge.review(
          key: key,
          colors: colors,
          label: 'Out of Range',
        );
      case ObservationInterpretation.unknown:
      case null:
        return ClinicalStatusBadge.review(
          key: key,
          colors: colors,
          label: 'Recorded',
        );
    }
  }

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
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
              label,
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
