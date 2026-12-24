import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';

class MetricsToWatchCard extends ConsumerWidget {
  const MetricsToWatchCard({
    super.key,
    required this.metrics,
    required this.onSeeTrends,
    this.onOpenMetric,
  });

  final List<ProfileMetricOverview> metrics;
  final VoidCallback onSeeTrends;
  final ValueChanged<String>? onOpenMetric;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final watchItems = metrics.where(_isFlagged).take(3).toList();
    if (watchItems.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;
    final unitPreferences = ref.watch(effectiveUnitPreferencesProvider);
    final formatter = ref.watch(metricDisplayFormatterProvider);

    return Card(
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Metrics to Watch',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                  ),
                  onPressed: onSeeTrends,
                  child: const Text('Trends ›'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedListGroup(
              itemColor: colors.surfaceContainer,
              outerRadius: 16,
              innerRadius: 6,
              gap: 4,
              children: [
                for (final item in watchItems)
                  _WatchMetricRow(
                    item: item,
                    clinical: clinical,
                    unitPreferences: unitPreferences,
                    formatter: formatter,
                    onTap: onOpenMetric != null
                        ? () => onOpenMetric!(item.canonicalCode)
                        : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static bool _isFlagged(ProfileMetricOverview item) {
    final interp = item.interpretation;
    return interp != null &&
        interp != ObservationInterpretation.normal &&
        interp != ObservationInterpretation.unknown;
  }
}

class _WatchMetricRow extends StatelessWidget {
  const _WatchMetricRow({
    required this.item,
    required this.clinical,
    required this.unitPreferences,
    required this.formatter,
    this.onTap,
  });

  final ProfileMetricOverview item;
  final AppClinicalColors clinical;
  final UnitPreferences unitPreferences;
  final MetricDisplayFormatter formatter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final formatted = formatter.formatMetricOverview(
      item,
      preferences: unitPreferences,
    );
    final valueDisplay = formatted.formattedValue;
    final unitDisplay = formatted.displayUnit;

    final isLow =
        item.interpretation == ObservationInterpretation.low ||
        item.interpretation == ObservationInterpretation.criticalLow;
    final statusLabel =
        item.interpretation == ObservationInterpretation.abnormal
        ? 'Abnormal'
        : (isLow ? 'Below range' : 'Above range');

    return InkWell(
      key: ValueKey('watch_metric_row_${item.canonicalCode}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.observationCount == 1
                        ? '1 reading'
                        : '${item.observationCount} readings',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                RichText(
                  text: TextSpan(
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    children: [
                      TextSpan(text: valueDisplay),
                      if (unitDisplay != null && unitDisplay.isNotEmpty)
                        TextSpan(
                          text: ' $unitDisplay',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  statusLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: clinical.alertFg,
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
