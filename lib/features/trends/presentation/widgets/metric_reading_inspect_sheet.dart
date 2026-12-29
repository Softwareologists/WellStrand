import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';

class MetricReadingInspectSheet extends StatelessWidget {
  const MetricReadingInspectSheet({
    super.key,
    required this.date,
    required this.valueDisplay,
    required this.unit,
    required this.interpretation,
    required this.asReportedDisplay,
    required this.wasConverted,
    required this.labRangeDisplay,
    required this.sourceName,
    required this.reportTitle,
    required this.sourceType,
    required this.reportId,
    required this.onOpenReport,
  });

  final DateTime date;
  final String valueDisplay;
  final String? unit;
  final ObservationInterpretation? interpretation;
  final String asReportedDisplay;
  final bool wasConverted;
  final String labRangeDisplay;
  final String sourceName;
  final String reportTitle;
  final RecordSourceType sourceType;
  final String? reportId;
  final VoidCallback? onOpenReport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatShortDate(
                          date,
                          locale: l10n.localeName,
                        ).toUpperCase(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          children: [
                            TextSpan(text: valueDisplay),
                            if (unit != null && unit!.isNotEmpty)
                              TextSpan(
                                text: ' $unit',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interpretation,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: clinical.tonalCard,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  _InspectDetailRow(
                    label: l10n.trendsInspectAsReported,
                    value: wasConverted
                        ? l10n.trendsInspectAsReportedConverted(
                            asReportedDisplay,
                          )
                        : asReportedDisplay,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: l10n.trendsInspectLabRange,
                    value: labRangeDisplay,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: l10n.trendsInspectSource,
                    value: sourceName,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: l10n.trendsInspectReport,
                    value: reportTitle,
                  ),
                  const SizedBox(height: 8),
                  _InspectDetailRow(
                    label: l10n.trendsInspectOrigin,
                    value: sourceType.displayLabel,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.commonClose),
                  ),
                ),
                if (onOpenReport != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('inspect_open_report_button'),
                      onPressed: onOpenReport,
                      child: Text(l10n.trendsInspectOpenReport),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InspectDetailRow extends StatelessWidget {
  const _InspectDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.labelMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
