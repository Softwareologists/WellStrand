import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';
import 'package:phr/features/trends/presentation/trends_controller.dart';
import 'package:phr/features/trends/presentation/widgets/metric_reading_inspect_sheet.dart';
import 'package:phr/features/trends/presentation/widgets/metric_trend_cards.dart';

typedef TrendOverlayBuild = Widget Function(
  ChartOverlay? overlay,
  Widget? compareChips,
);

/// What the app layer needs to offer a comparison overlay for the open
/// metric: the chart's time range, the current selection and a callback to
/// change it. It calls [build] with the overlay and the chips to show.
class TrendOverlaySlotArgs {
  const TrendOverlaySlotArgs({
    required this.profileId,
    required this.canonicalCode,
    required this.startMs,
    required this.endMs,
    required this.selectedMetricId,
    required this.onSelected,
    required this.build,
  });

  final String profileId;
  final String canonicalCode;
  final int startMs;
  final int endMs;
  final String? selectedMetricId;
  final ValueChanged<String?> onSelected;
  final TrendOverlayBuild build;
}

typedef TrendOverlaySlotBuilder = Widget Function(
  BuildContext context,
  TrendOverlaySlotArgs args,
);

class MetricTrendDetailScreen extends ConsumerStatefulWidget {
  const MetricTrendDetailScreen({
    super.key,
    required this.profileId,
    required this.canonicalCode,
    required this.onOpenReport,
    this.profileDisplayName,
    this.overlayBuilder,
    this.labChangeSection,
    this.hba1cSection,
    this.onClose,
  });

  final String profileId;
  final String canonicalCode;
  final ValueChanged<String> onOpenReport;
  final String? profileDisplayName;
  final TrendOverlaySlotBuilder? overlayBuilder;
  final Widget? labChangeSection;
  final Widget? hba1cSection;
  final VoidCallback? onClose;

  @override
  ConsumerState<MetricTrendDetailScreen> createState() =>
      _MetricTrendDetailScreenState();
}

class _MetricTrendDetailScreenState
    extends ConsumerState<MetricTrendDetailScreen> {
  TrendTimeRange _range = TrendTimeRange.all;
  int? _selectedPointIndex;
  String? _overlayMetricId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final args = (
      profileId: widget.profileId,
      canonicalCode: widget.canonicalCode,
      range: _range,
    );
    final detailAsync = ref.watch(metricTrendDetailProvider(args));
    final title = detailAsync.value?.displayName ?? l10n.routeMetricTrendTitle;

    return PopScope(
      canPop: widget.onClose == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose?.call();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.onClose == null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (widget.profileDisplayName != null)
                Text(
                  widget.profileDisplayName!,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        body: detailAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) {
            final message = error is AppFailure
                ? error.localizedMessage(l10n)
                : l10n.trendsDetailLoadError('$error');
            return SafeArea(
              top: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () =>
                            ref.invalidate(metricTrendDetailProvider(args)),
                        child: Text(l10n.commonRetry),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          data: (detail) {
            if (detail == null) {
              return SafeArea(
                top: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.show_chart_rounded,
                          size: 44,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.trendsNoReadingsForMetric,
                          style: theme.textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: widget.onClose != null
                              ? widget.onClose!
                              : () => Navigator.of(context).maybePop(),
                          child: Text(l10n.recordsBack),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final startMs = detail.minX.round();
            final endMs = detail.maxX.round();
            final canCompare =
                detail.kind == TrendMetricKind.numeric &&
                detail.visiblePoints.isNotEmpty;

            Widget buildChart(ChartOverlay? overlay, Widget? compareChips) {
              return MetricChartSectionCard(
                overlay: overlay,
                compareChips: compareChips,
                detail: detail,
                range: _range,
                selectedIndex: _selectedPointIndex,
                clinical: clinical,
                onRangeChanged: (nextRange) {
                  setState(() {
                    _range = nextRange;
                    _selectedPointIndex = null;
                  });
                },
                onUnitChanged: (unit) {
                  setState(() {
                    _selectedPointIndex = null;
                  });
                  ref
                      .read(unitPreferencesControllerProvider.notifier)
                      .setMetricUnit(detail.canonicalCode, unit);
                },
                onSelectPoint: (index) {
                  setState(() {
                    _selectedPointIndex = index;
                  });
                  final point = detail.visiblePoints[index];
                  _showNumericInspectSheet(context, point);
                },
                onTapQualitative: (reading) =>
                    _showQualitativeInspectSheet(context, detail, reading),
              );
            }

            final overlaySlot = widget.overlayBuilder;

            final trailingSlivers = <Widget>[
              MetricLatestSummaryCard(detail: detail, clinical: clinical),
              SizedBox(height: layout.sectionSpacing),
              if (overlaySlot == null || !canCompare)
                buildChart(null, null)
              else
                overlaySlot(
                  context,
                  TrendOverlaySlotArgs(
                    profileId: widget.profileId,
                    canonicalCode: widget.canonicalCode,
                    startMs: startMs,
                    endMs: endMs,
                    selectedMetricId: _overlayMetricId,
                    onSelected: (id) => setState(() => _overlayMetricId = id),
                    build: buildChart,
                  ),
                ),
              ?widget.labChangeSection,
              ?widget.hba1cSection,
              if (detail.allPoints.isNotEmpty) ...[
                SizedBox(height: layout.sectionSpacing),
                MetricReadingsListCard(
                  detail: detail,
                  clinical: clinical,
                  onTapReading: (point) {
                    final visibleIdx = detail.visiblePoints.indexOf(point);
                    if (visibleIdx >= 0) {
                      setState(() {
                        _selectedPointIndex = visibleIdx;
                      });
                    }
                    _showNumericInspectSheet(context, point);
                  },
                ),
              ],
              if (detail.unplottedReadings.isNotEmpty) ...[
                SizedBox(height: layout.sectionSpacing),
                MetricUnplottedReadingsCard(
                  readings: detail.unplottedReadings,
                  onOpenReport: widget.onOpenReport,
                ),
              ],
              if (detail.hasMixedUnitSources) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    l10n.trendsMixedUnitsFootnote(detail.activeUnit),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ];

            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: safeScrollPadding(
                    context,
                    EdgeInsets.fromLTRB(
                      layout.pageHorizontalPadding,
                      8,
                      layout.pageHorizontalPadding,
                      32,
                    ),
                  ),
                  sliver: SliverList.builder(
                    itemCount: trailingSlivers.length,
                    itemBuilder: (_, index) => trailingSlivers[index],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showNumericInspectSheet(BuildContext context, TrendDataPoint point) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => MetricReadingInspectSheet(
        date: point.date,
        valueDisplay: point.formattedValue,
        unit: point.unit,
        interpretation: point.interpretation,
        asReportedDisplay: point.reportedDisplay,
        wasConverted: point.wasConverted,
        labRangeDisplay:
            point.labRangeDisplay ?? sheetContext.l10n.trendsRangeNotProvided,
        sourceName: point.sourceName,
        reportTitle:
            point.reportTitle ?? sheetContext.l10n.trendsStandaloneReading,
        sourceType: point.sourceType,
        reportId: point.reportId,
        onOpenReport: point.reportId != null
            ? () {
                Navigator.of(sheetContext).pop();
                widget.onOpenReport(point.reportId!);
              }
            : null,
      ),
    );
  }

  void _showQualitativeInspectSheet(
    BuildContext context,
    MetricTrendDetail detail,
    QualitativeTrendReading reading,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => MetricReadingInspectSheet(
        date: reading.date,
        valueDisplay: reading.valueText,
        unit: null,
        interpretation: reading.interpretation,
        asReportedDisplay: reading.valueText,
        wasConverted: false,
        labRangeDisplay:
            reading.expectedText ?? sheetContext.l10n.trendsRangeNotProvided,
        sourceName: reading.sourceName,
        reportTitle:
            reading.reportTitle ?? sheetContext.l10n.trendsStandaloneReading,
        sourceType: reading.sourceType,
        reportId: reading.reportId,
        onOpenReport: reading.reportId != null
            ? () {
                Navigator.of(sheetContext).pop();
                widget.onOpenReport(reading.reportId!);
              }
            : null,
      ),
    );
  }
}
