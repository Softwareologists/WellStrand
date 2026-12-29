import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';

class MetricLatestSummaryCard extends StatelessWidget {
  const MetricLatestSummaryCard({
    super.key,
    required this.detail,
    required this.clinical,
  });

  final MetricTrendDetail detail;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    final latestNumeric = detail.latestPoint;
    final latestQual = detail.qualitativeReadings.isNotEmpty
        ? detail.qualitativeReadings.last
        : null;
    final latestUnplotted = detail.unplottedReadings.isNotEmpty
        ? detail.unplottedReadings.last
        : null;

    final DateTime? latestDate =
        latestNumeric?.date ?? latestQual?.date ?? latestUnplotted?.date;
    final String valueText =
        latestNumeric?.formattedValue ??
        latestQual?.valueText ??
        latestUnplotted?.rawValueDisplay ??
        '—';
    final String? unitText = latestNumeric?.unit;
    final ObservationInterpretation? interp =
        latestNumeric?.interpretation ?? latestQual?.interpretation;

    final readingsLabel = l10n.recordsReadingCount(detail.totalReadingCount);
    final sourcesLabel = l10n.recordsSourceCount(detail.distinctSourceCount);

    return Card(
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
                      if (latestDate != null)
                        Text(
                          l10n.trendsLatestHeader(
                            formatShortDate(
                              latestDate,
                              locale: l10n.localeName,
                            ).toUpperCase(),
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          children: [
                            TextSpan(text: valueText),
                            if (unitText != null && unitText.isNotEmpty)
                              TextSpan(
                                text: ' $unitText',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (interp != null) ...[
                  const SizedBox(width: 8),
                  ClinicalStatusBadge.fromInterpretation(
                    colors: clinical,
                    interpretation: interp,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                if (detail.formattedDelta != null &&
                    detail.previousDate != null)
                  Text(
                    detail.formattedDelta == '0'
                        ? l10n.trendsNoChangeSince(
                            formatMonthYear(
                              detail.previousDate!,
                              locale: l10n.localeName,
                            ),
                          )
                        : l10n.trendsDeltaSince(
                            detail.deltaPositive == true ? '▲' : '▼',
                            detail.formattedDelta!,
                            formatMonthYear(
                              detail.previousDate!,
                              locale: l10n.localeName,
                            ),
                          ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (detail.latestRangeLabel != null)
                  Text(
                    l10n.trendsRangeLabel(detail.latestRangeLabel!),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                Text(
                  '$readingsLabel · $sourcesLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MetricChartSectionCard extends StatelessWidget {
  const MetricChartSectionCard({
    super.key,
    required this.detail,
    required this.range,
    required this.selectedIndex,
    required this.clinical,
    required this.onRangeChanged,
    required this.onUnitChanged,
    required this.onSelectPoint,
    required this.onTapQualitative,
    this.overlay,
    this.compareChips,
  });

  final ChartOverlay? overlay;
  final Widget? compareChips;
  final MetricTrendDetail detail;
  final TrendTimeRange range;
  final int? selectedIndex;
  final AppClinicalColors clinical;
  final ValueChanged<TrendTimeRange> onRangeChanged;
  final ValueChanged<String> onUnitChanged;
  final ValueChanged<int> onSelectPoint;
  final ValueChanged<QualitativeTrendReading> onTapQualitative;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (detail.kind == TrendMetricKind.numeric ||
                detail.kind == TrendMetricKind.graded) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final r in TrendTimeRange.values)
                        ChoiceChip(
                          key: ValueKey('trend_range_${r.label}'),
                          label: Text(r.label),
                          selected: range == r,
                          onSelected: (_) => onRangeChanged(r),
                        ),
                    ],
                  ),
                  if (detail.availableUnits.length > 1)
                    ConnectedButtonGroup<String>(
                      key: const ValueKey('trend_unit_segmented'),
                      options: [
                        for (final u in detail.availableUnits)
                          ConnectedButtonOption<String>(
                            key: ValueKey('trend_unit_$u'),
                            value: u,
                            label: u,
                          ),
                      ],
                      selected: detail.activeUnit,
                      onSelected: onUnitChanged,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ?compareChips,
            ],
            if (detail.kind == TrendMetricKind.qualitative)
              MetricQualitativeTimelineView(
                readings: detail.qualitativeReadings,
                clinical: clinical,
                onTapReading: onTapQualitative,
              )
            else if (detail.kind == TrendMetricKind.unconvertibleOnly)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: clinical.tonalCard,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.l10n.trendsUnconvertibleBanner,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              )
            else if (detail.visiblePoints.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  children: [
                    Text(
                      context.l10n.trendsNoReadingsInPeriod,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      key: const ValueKey('trend_show_all_button'),
                      onPressed: () => onRangeChanged(TrendTimeRange.all),
                      child: Text(context.l10n.trendsShowAll),
                    ),
                  ],
                ),
              )
            else ...[
              MetricTrendChart(
                detail: detail,
                selectedIndex: selectedIndex,
                onSelectPoint: onSelectPoint,
                overlay: overlay,
              ),
              if (detail.isSingleReading) ...[
                const SizedBox(height: 10),
                _ChartHintBanner(
                  message: context.l10n.trendsSingleReadingHint(
                    detail.displayName,
                  ),
                  clinical: clinical,
                ),
              ] else if (detail.gradeLabels == null &&
                  !detail.hasAnyReferenceRange) ...[
                const SizedBox(height: 10),
                _ChartHintBanner(
                  message: context.l10n.trendsNoRefRangeHint,
                  clinical: clinical,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChartHintBanner extends StatelessWidget {
  const _ChartHintBanner({required this.message, required this.clinical});

  final String message;
  final AppClinicalColors clinical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: clinical.tonalCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 17,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class MetricQualitativeTimelineView extends StatelessWidget {
  const MetricQualitativeTimelineView({
    super.key,
    required this.readings,
    required this.clinical,
    required this.onTapReading,
  });

  final List<QualitativeTrendReading> readings;
  final AppClinicalColors clinical;
  final ValueChanged<QualitativeTrendReading> onTapReading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < readings.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 18,
                    height: 2,
                    color: theme.colorScheme.outlineVariant,
                    margin: const EdgeInsets.only(bottom: 18),
                  ),
                InkWell(
                  key: ValueKey(
                    'trend_qualitative_chip_${readings[i].observationId}',
                  ),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onTapReading(readings[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: readings[i].isFlagged
                                ? clinical.reviewBg
                                : clinical.normalBg,
                            borderRadius: BorderRadius.circular(
                              context.layoutTokens.chipRadius,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                readings[i].isFlagged
                                    ? Icons.priority_high_rounded
                                    : Icons.check_rounded,
                                size: 12,
                                color: readings[i].isFlagged
                                    ? clinical.reviewFg
                                    : clinical.normalFg,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                readings[i].valueText,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: readings[i].isFlagged
                                      ? clinical.reviewFg
                                      : clinical.normalFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatMonthYear(
                            readings[i].date,
                            locale: context.l10n.localeName,
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          context.l10n.trendsTextResultsNote,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class MetricReadingsListCard extends StatelessWidget {
  const MetricReadingsListCard({
    super.key,
    required this.detail,
    required this.clinical,
    required this.onTapReading,
  });

  final MetricTrendDetail detail;
  final AppClinicalColors clinical;
  final ValueChanged<TrendDataPoint> onTapReading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final newestFirst = detail.allPoints.reversed.toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.l10n.trendsReadingsHeader,
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  context.l10n.trendsNewestFirst,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          for (final point in newestFirst) ...[
            Divider(height: 1, color: colors.outlineVariant),
            InkWell(
              key: ValueKey('trend_reading_row_${point.observationId}'),
              onTap: () => onTapReading(point),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatShortDate(point.date),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            point.sourceName,
                            style: theme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text.rich(
                          TextSpan(
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            children: [
                              TextSpan(text: point.formattedValue),
                              if (point.unit.isNotEmpty)
                                TextSpan(
                                  text: ' ${point.unit}',
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (point.wasConverted)
                          Text(
                            context.l10n.trendsReportedLower(
                              point.reportedDisplay,
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),
                    if (point.status != TrendPointStatus.noRange)
                      ClinicalStatusBadge.fromInterpretation(
                        colors: clinical,
                        interpretation:
                            point.interpretation ??
                            _statusToFallbackInterpretation(point.status),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static ObservationInterpretation _statusToFallbackInterpretation(
    TrendPointStatus status,
  ) {
    return switch (status) {
      TrendPointStatus.high => ObservationInterpretation.high,
      TrendPointStatus.low => ObservationInterpretation.low,
      TrendPointStatus.criticalHigh => ObservationInterpretation.criticalHigh,
      TrendPointStatus.criticalLow => ObservationInterpretation.criticalLow,
      TrendPointStatus.normal => ObservationInterpretation.normal,
      TrendPointStatus.noRange => ObservationInterpretation.unknown,
    };
  }
}

class MetricUnplottedReadingsCard extends StatelessWidget {
  const MetricUnplottedReadingsCard({
    super.key,
    required this.readings,
    required this.onOpenReport,
  });

  final List<UnplottedTrendReading> readings;
  final ValueChanged<String> onOpenReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      key: const ValueKey('trend_unplotted_card'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              context.l10n.trendsNotPlottedHeader,
              style: theme.textTheme.titleMedium,
            ),
          ),
          for (final item in readings.reversed) ...[
            Divider(height: 1, color: colors.outlineVariant),
            InkWell(
              key: ValueKey('trend_unplotted_row_${item.observationId}'),
              onTap: item.reportId != null
                  ? () => onOpenReport(item.reportId!)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${formatShortDate(item.date, locale: context.l10n.localeName)} · ${item.sourceName}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(item.reason, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      item.rawValueDisplay,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
