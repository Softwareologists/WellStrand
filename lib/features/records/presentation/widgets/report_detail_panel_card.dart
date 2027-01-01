import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/features/records/domain/records_models.dart';

class ReportDetailPanelCard extends StatelessWidget {
  const ReportDetailPanelCard({
    super.key,
    required this.panel,
    required this.detail,
    required this.collapsed,
    required this.expandedObservationIds,
    required this.clinical,
    required this.unitPreferences,
    required this.formatter,
    required this.onTogglePanel,
    required this.onToggleObservation,
    required this.onOpenResult,
  });

  final ReportObservationPanel panel;
  final ReportDetailData detail;
  final bool collapsed;
  final Set<String> expandedObservationIds;
  final AppClinicalColors clinical;
  final UnitPreferences unitPreferences;
  final MetricDisplayFormatter formatter;
  final VoidCallback onTogglePanel;
  final ValueChanged<String> onToggleObservation;
  final ValueChanged<IndexedObservation> onOpenResult;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTogglePanel,
            child: Padding(
              padding: EdgeInsets.all(layout.cardPadding),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            panel.panelName,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '(${panel.observations.length})',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (panel.abnormalCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: clinical.alertBg,
                        borderRadius: BorderRadius.circular(layout.chipRadius),
                      ),
                      child: Text(
                        context.l10n.recordsPanelFlaggedCount(
                          panel.abnormalCount,
                        ),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: clinical.alertFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    collapsed
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (!collapsed)
            for (var i = 0; i < panel.observations.length; i++) ...[
              Container(height: 2, color: colors.surface),
              _ObservationRow(
                item: panel.observations[i],
                detail: detail,
                expanded: expandedObservationIds.contains(
                  panel.observations[i].observation.id,
                ),
                clinical: clinical,
                unitPreferences: unitPreferences,
                formatter: formatter,
                onTap: () => onOpenResult(panel.observations[i]),
                onToggleDetails: () =>
                    onToggleObservation(panel.observations[i].observation.id),
              ),
            ],
        ],
      ),
    );
  }
}

class _ObservationRow extends StatelessWidget {
  const _ObservationRow({
    required this.item,
    required this.detail,
    required this.expanded,
    required this.clinical,
    required this.unitPreferences,
    required this.formatter,
    required this.onTap,
    required this.onToggleDetails,
  });

  final VoidCallback onToggleDetails;
  final IndexedObservation item;
  final ReportDetailData detail;
  final bool expanded;
  final AppClinicalColors clinical;
  final UnitPreferences unitPreferences;
  final MetricDisplayFormatter formatter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final obs = item.observation;
    final rawLabel = obs.code.text?.trim();
    final showLabLabel =
        rawLabel != null &&
        rawLabel.isNotEmpty &&
        rawLabel.toLowerCase() != item.canonicalDisplayName.toLowerCase();

    final abnormal = isAbnormalInterpretation(item.interpretation);
    final formatted = formatter.formatIndexedObservation(
      item,
      preferences: unitPreferences,
    );
    final valueDisplay = formatted.formattedValueWithUnit;

    final hasRangeBar =
        formatted.displayValue != null &&
        (formatted.displayRefLow != null || formatted.displayRefHigh != null);
    final qualitativeRefText = obs.referenceRange.isNotEmpty
        ? obs.referenceRange.first.text?.trim()
        : null;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.canonicalDisplayName,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (showLabLabel) ...[
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.recordsLabLabel(rawLabel),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (item.interpretation != null)
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: item.interpretation,
                  ),
                IconButton(
                  key: ValueKey('observation_details_${obs.id}'),
                  tooltip: expanded
                      ? context.l10n.recordsHideDetailsTooltip
                      : context.l10n.recordsShowDetailsTooltip,
                  onPressed: onToggleDetails,
                  icon: Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    valueDisplay,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: abnormal ? clinical.alertFg : colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (!hasRangeBar &&
                    qualitativeRefText != null &&
                    qualitativeRefText.isNotEmpty)
                  Flexible(
                    child: Text(
                      context.l10n.recordsExpectedValue(qualitativeRefText),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
            if (formatted.wasConverted &&
                formatted.reportedDisplay != null) ...[
              const SizedBox(height: 2),
              Text(
                context.l10n.recordsReportedValue(formatted.reportedDisplay!),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            if (hasRangeBar) ...[
              const SizedBox(height: 10),
              _ObservationRangeBar(
                key: ValueKey('range_bar_${obs.id}'),
                value: formatted.displayValue!,
                low: formatted.displayRefLow,
                high: formatted.displayRefHigh,
                unit: formatted.displayUnit ?? '',
                abnormal: abnormal,
                rawRefText: formatted.wasConverted ? null : qualitativeRefText,
                clinical: clinical,
              ),
            ],
            if (expanded) ...[
              const SizedBox(height: 10),
              _ExpandedObservationMetadata(
                item: item,
                detail: detail,
                clinical: clinical,
                refText: (hasRangeBar && formatted.wasConverted)
                    ? qualitativeRefText
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ObservationRangeBar extends StatelessWidget {
  const _ObservationRangeBar({
    super.key,
    required this.value,
    required this.low,
    required this.high,
    required this.unit,
    required this.abnormal,
    required this.rawRefText,
    required this.clinical,
  });

  final double value;
  final double? low;
  final double? high;
  final String unit;
  final bool abnormal;
  final String? rawRefText;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final geometry = _computeGeometry(value: value, low: low, high: high);
    final rangeLabel = _formatRangeText(
      low: low,
      high: high,
      unit: unit,
      rawRefText: rawRefText,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 14,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final zoneLeftPx = geometry.zoneLeft * width;
              final zoneWidthPx = math.max(
                4.0,
                (geometry.zoneRight - geometry.zoneLeft) * width,
              );
              const markerDiameter = 12.0;
              final markerLeftPx =
                  (geometry.markerPos * width) - (markerDiameter / 2);

              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(
                        context.layoutTokens.chipRadius,
                      ),
                    ),
                  ),
                  Positioned(
                    left: zoneLeftPx,
                    width: zoneWidthPx,
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: clinical.normalFg.withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.34
                              : 0.24,
                        ),
                        borderRadius: BorderRadius.circular(
                          context.layoutTokens.chipRadius,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: markerLeftPx.clamp(
                      0.0,
                      math.max(0.0, width - markerDiameter),
                    ),
                    child: Container(
                      width: markerDiameter,
                      height: markerDiameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: abnormal ? clinical.alertFg : clinical.normalFg,
                        border: Border.all(
                          color: theme.colorScheme.surfaceContainerLow,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Text(
          context.l10n.recordsRefValue(rangeLabel),
          style: theme.textTheme.bodySmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  static ({double zoneLeft, double zoneRight, double markerPos})
  _computeGeometry({required double value, double? low, double? high}) {
    if (low != null && high != null && high > low) {
      final span = high - low;
      final pad = span * 0.45;
      final minScale = low - pad;
      final maxScale = high + pad;
      final total = math.max(maxScale - minScale, 0.001);
      return (
        zoneLeft: ((low - minScale) / total).clamp(0.0, 1.0),
        zoneRight: ((high - minScale) / total).clamp(0.0, 1.0),
        markerPos: ((value - minScale) / total).clamp(0.03, 0.97),
      );
    }

    if (high != null) {
      final baseMin = high > 0 && value >= 0
          ? 0.0
          : math.min(value, high) - math.max(high.abs() * 0.45, 1.0);
      final maxScale = high > 0
          ? math.max(high * 1.45, value * 1.1)
          : high + math.max(high.abs() * 0.45, 1.0);
      final total = math.max(maxScale - baseMin, 0.001);
      return (
        zoneLeft: 0.0,
        zoneRight: ((high - baseMin) / total).clamp(0.15, 0.85),
        markerPos: ((value - baseMin) / total).clamp(0.03, 0.97),
      );
    }

    final effectiveLow = low!;
    final minScale = effectiveLow > 0
        ? math.max(0.0, effectiveLow - math.max(effectiveLow * 0.45, 1.0))
        : effectiveLow - math.max(effectiveLow.abs() * 0.45, 1.0);
    final maxScale = math.max(
      effectiveLow + math.max(effectiveLow.abs() * 0.6, 1.0),
      value + math.max(value.abs() * 0.1, 1.0),
    );
    final total = math.max(maxScale - minScale, 0.001);
    return (
      zoneLeft: ((effectiveLow - minScale) / total).clamp(0.15, 0.85),
      zoneRight: 1.0,
      markerPos: ((value - minScale) / total).clamp(0.03, 0.97),
    );
  }

  static String _formatRangeText({
    double? low,
    double? high,
    required String unit,
    String? rawRefText,
  }) {
    if (rawRefText != null && rawRefText.isNotEmpty) {
      return rawRefText;
    }
    final suffix = unit.isEmpty ? '' : ' $unit';
    if (low != null && high != null) {
      return '${formatClinicalNumber(low)} - ${formatClinicalNumber(high)}$suffix';
    }
    if (high != null) {
      return '≤ ${formatClinicalNumber(high)}$suffix';
    }
    if (low != null) {
      return '≥ ${formatClinicalNumber(low)}$suffix';
    }
    return '';
  }
}

class _ExpandedObservationMetadata extends StatelessWidget {
  const _ExpandedObservationMetadata({
    required this.item,
    required this.detail,
    required this.clinical,
    this.refText,
  });

  final IndexedObservation item;
  final ReportDetailData detail;
  final AppClinicalColors clinical;
  final String? refText;

  @override
  Widget build(BuildContext context) {
    final hasLoinc = !item.canonicalCode.startsWith('custom:');
    final origQty = item.observation.valueQuantity;
    final showNormalized =
        origQty != null &&
        item.normalizedValue != null &&
        item.normalizedUnit != null &&
        origQty.unit.trim() != item.normalizedUnit!.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasLoinc)
            _MetaRow(
              label: context.l10n.recordsMetaLoincCode,
              value: item.canonicalCode,
            ),
          if (showNormalized) ...[
            if (hasLoinc) const SizedBox(height: 6),
            _MetaRow(
              label: context.l10n.recordsMetaNormalized,
              value:
                  '${formatClinicalNumber(item.normalizedValue!)} ${item.normalizedUnit}',
            ),
          ],
          if (refText != null && refText!.isNotEmpty) ...[
            if (hasLoinc || showNormalized) const SizedBox(height: 6),
            _MetaRow(
              label: context.l10n.recordsMetaReferenceText,
              value: refText!,
            ),
          ],
          if (hasLoinc || showNormalized || (refText?.isNotEmpty ?? false))
            const SizedBox(height: 6),
          _MetaRow(
            label: context.l10n.recordsMetaSource,
            value: {
              recordSourceTypeLabel(detail.report.provenance.sourceType),
              detail.report.provenance.sourceName,
            }.join(' · '),
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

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
