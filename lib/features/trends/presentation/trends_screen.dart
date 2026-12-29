import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/clinical_status_badge.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';

class TrendsScreen extends StatelessWidget {
  const TrendsScreen({
    super.key,
    required this.activeProfile,
    required this.overviewAsync,
    required this.filter,
    required this.onFilterChanged,
    required this.onOpenMetric,
    required this.onRefresh,
  });

  final ProfileSummary? activeProfile;
  final AsyncValue<TrendsOverviewData> overviewAsync;
  final TrendFilterMode filter;
  final ValueChanged<TrendFilterMode> onFilterChanged;
  final ValueChanged<String> onOpenMetric;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final overviewData = overviewAsync.value;
    final subtitleText = activeProfile == null
        ? null
        : (overviewData != null && overviewData.totalMetricCount > 0
              ? '${activeProfile!.displayName} · '
                    '${l10n.profilesMetricCount(overviewData.totalMetricCount)}'
              : activeProfile!.displayName);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.shellNavTrends,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (subtitleText != null)
              Text(
                subtitleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
      body: overviewAsync.when(
        loading: () => const Center(child: LoadingIndicator()),
        error: (error, _) {
          final message = error is AppFailure
              ? error.localizedMessage(l10n)
              : l10n.trendsLoadError('$error');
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
                      onPressed: onRefresh,
                      child: Text(l10n.commonRetry),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
        data: (overview) {
          if (overview.isEmpty) {
            return SafeArea(
              top: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PhrIllustration(
                        kind: PhrIllustrationKind.emptyTrends,
                        height: 132,
                        semanticsLabel: l10n.trendsEmptySemantics,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        activeProfile == null
                            ? l10n.trendsEmptyTitle
                            : l10n.trendsEmptyTitleForProfile(
                                activeProfile!.displayName,
                              ),
                        style: theme.textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.trendsEmptyBody,
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final twoColumn =
                  constraints.maxWidth >= 600 && constraints.maxWidth < 840;
              final rows = <Widget>[];
              for (var p = 0; p < overview.panels.length; p++) {
                if (p > 0) {
                  rows.add(const SizedBox(height: 14));
                }
                final panel = overview.panels[p];
                rows.add(
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text(
                      panel.panelName.toUpperCase(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        letterSpacing: 0.7,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
                if (twoColumn) {
                  for (var m = 0; m < panel.metrics.length; m += 2) {
                    if (m > 0) rows.add(const SizedBox(height: 10));
                    final first = panel.metrics[m];
                    final second = m + 1 < panel.metrics.length
                        ? panel.metrics[m + 1]
                        : null;
                    rows.add(
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _TrendMetricCard(
                              metric: first,
                              clinical: clinical,
                              onTap: () => onOpenMetric(first.canonicalCode),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: second == null
                                ? const SizedBox.shrink()
                                : _TrendMetricCard(
                                    metric: second,
                                    clinical: clinical,
                                    onTap: () =>
                                        onOpenMetric(second.canonicalCode),
                                  ),
                          ),
                        ],
                      ),
                    );
                  }
                } else {
                  for (var m = 0; m < panel.metrics.length; m++) {
                    if (m > 0) rows.add(const SizedBox(height: 10));
                    final metric = panel.metrics[m];
                    rows.add(
                      _TrendMetricCard(
                        metric: metric,
                        clinical: clinical,
                        onTap: () => onOpenMetric(metric.canonicalCode),
                      ),
                    );
                  }
                }
              }

              final safeInsets = MediaQuery.paddingOf(context);
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      layout.pageHorizontalPadding + safeInsets.left,
                      4,
                      layout.pageHorizontalPadding + safeInsets.right,
                      12,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            key: const ValueKey('trends_filter_all'),
                            label: Text(l10n.trendsFilterAll),
                            selected: filter == TrendFilterMode.all,
                            onSelected: (_) =>
                                onFilterChanged(TrendFilterMode.all),
                          ),
                          ChoiceChip(
                            key: const ValueKey('trends_filter_out_of_range'),
                            label: Text(
                              overview.flaggedMetricCount > 0
                                  ? l10n.trendsFilterOutOfRangeCount(
                                      overview.flaggedMetricCount,
                                    )
                                  : l10n.trendsFilterOutOfRange,
                            ),
                            selected: filter == TrendFilterMode.outOfRange,
                            onSelected: (_) =>
                                onFilterChanged(TrendFilterMode.outOfRange),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (overview.panels.isEmpty)
                    SliverPadding(
                      padding: safeScrollPadding(
                        context,
                        EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding,
                          0,
                          layout.pageHorizontalPadding,
                          24,
                        ),
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                Text(
                                  l10n.trendsNoOutOfRangeTitle,
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  l10n.trendsNoOutOfRangeBody,
                                  style: theme.textTheme.bodySmall,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () =>
                                      onFilterChanged(TrendFilterMode.all),
                                  child: Text(l10n.trendsShowAllMetrics),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: safeScrollPadding(
                        context,
                        EdgeInsets.fromLTRB(
                          layout.pageHorizontalPadding,
                          0,
                          layout.pageHorizontalPadding,
                          24,
                        ),
                      ),
                      sliver: SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, index) => rows[index],
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _TrendMetricCard extends StatelessWidget {
  const _TrendMetricCard({
    required this.metric,
    required this.clinical,
    required this.onTap,
  });

  final TrendMetricCardData metric;
  final AppClinicalColors clinical;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final readingsLabel = l10n.recordsReadingCount(metric.readingCount);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('trend_metric_card_${metric.canonicalCode}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metric.displayName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        children: [
                          TextSpan(text: metric.formattedLatestValue),
                          if (metric.latestUnit != null &&
                              metric.latestUnit!.isNotEmpty)
                            TextSpan(
                              text: ' ${metric.latestUnit}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (metric.latestInterpretation != null)
                          ClinicalStatusBadge.fromInterpretation(
                            colors: clinical,
                            interpretation: metric.latestInterpretation,
                          ),
                        Text(
                          '$readingsLabel · ${formatMonthYear(metric.latestDate, locale: l10n.localeName)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _buildTrailingVisual(context, layout),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrailingVisual(BuildContext context, AppLayoutTokens layout) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    if (metric.kind == TrendMetricKind.qualitative) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < metric.qualitativeChips.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Semantics(
              label: metric.qualitativeChips[i].isFlagged
                  ? l10n.trendsQualitativeFlaggedSemantics(
                      metric.qualitativeChips[i].label,
                    )
                  : metric.qualitativeChips[i].label,
              child: Tooltip(
                message: metric.qualitativeChips[i].label,
                child: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: metric.qualitativeChips[i].isFlagged
                        ? clinical.reviewFg.withValues(alpha: 0.24)
                        : clinical.normalFg.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    metric.qualitativeChips[i].isFlagged
                        ? Icons.priority_high_rounded
                        : Icons.check_rounded,
                    size: 12,
                    color: metric.qualitativeChips[i].isFlagged
                        ? clinical.reviewFg
                        : clinical.normalFg,
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    }

    if (metric.isSingleReading || metric.sparkPoints.length < 2) {
      return SizedBox(
        width: 96,
        child: Text(
          metric.kind == TrendMetricKind.unconvertibleOnly
              ? l10n.trendsUnitCannotBePlotted
              : l10n.trendsImportMoreToSeeTrend,
          textAlign: TextAlign.right,
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
        ),
      );
    }

    return TrendSparkline(
      points: metric.sparkPoints,
      stepped: metric.gradeLabels != null,
    );
  }
}
