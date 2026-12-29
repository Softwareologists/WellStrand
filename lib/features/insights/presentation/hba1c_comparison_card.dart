import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';

const String _glucoseCode = '2345-7';
const String _hba1cCode = '4548-4';

/// The HbA1c card of a report. Hidden when the report has no HbA1c result or
/// too few home glucose readings.
class ReportHba1cSection extends ConsumerWidget {
  const ReportHba1cSection({
    super.key,
    required this.profileId,
    required this.observations,
  });

  final String profileId;
  final List<IndexedObservation> observations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hba1c = observations
        .where((o) => hba1cCodes.contains(o.canonicalCode))
        .firstOrNull;
    if (hba1c == null) return const SizedBox.shrink();
    final comparison = ref
        .watch(
          reportHba1cComparisonProvider((profileId: profileId, hba1c: hba1c)),
        )
        .value;
    if (comparison == null) return const SizedBox.shrink();
    return Hba1cComparisonCard(comparison: comparison);
  }
}

/// The HbA1c card of the HbA1c trend, for the profile's latest HbA1c result.
class TrendHba1cSection extends ConsumerWidget {
  const TrendHba1cSection({
    super.key,
    required this.profileId,
    required this.canonicalCode,
  });

  final String profileId;
  final String canonicalCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!hba1cCodes.contains(canonicalCode)) return const SizedBox.shrink();
    final comparison = ref
        .watch(latestHba1cComparisonProvider(profileId))
        .value;
    if (comparison == null) return const SizedBox.shrink();
    return Hba1cComparisonCard(comparison: comparison);
  }
}

class Hba1cComparisonCard extends ConsumerWidget {
  const Hba1cComparisonCard({super.key, required this.comparison});

  final HbA1cComparison comparison;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final formatter = ref.watch(metricDisplayFormatterProvider);
    final preferences = ref.watch(effectiveUnitPreferencesProvider);
    final unit = formatter.resolveTargetUnit(
      canonicalCode: _glucoseCode,
      preferences: preferences,
      fallbackUnit: 'mg/dL',
    );

    String glucose(double mgDl) {
      final converted = formatter.convertFromCanonical(
        canonicalCode: _glucoseCode,
        canonicalValue: mgDl,
        targetUnit: unit,
      );
      final shownUnit = converted == null ? 'mg/dL' : unit;
      final text = formatter.formatNumber(
        converted ?? mgDl,
        canonicalCode: _glucoseCode,
        unit: shownUnit,
      );
      return '$text $shownUnit';
    }

    final percent = formatter.formatNumber(
      comparison.hba1cPercent,
      canonicalCode: _hba1cCode,
      unit: '%',
    );

    return Padding(
      padding: EdgeInsets.only(top: layout.sectionSpacing),
      child: Card(
        key: const ValueKey('hba1c_comparison_card'),
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.insightsHba1cTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.insightsHba1cEstimateBody(
                  percent,
                  glucose(comparison.eagMgDl),
                ),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.insightsHba1cHomeAvgBody(
                  glucose(comparison.homeAverageMgDl),
                  comparison.homeDays,
                ),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
