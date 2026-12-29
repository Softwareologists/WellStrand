import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';

final HealthDataTypeRegistry _registry = HealthDataTypeRegistry.standard();

/// Lists the home metrics with readings inside the chart's time range, except
/// the metric the chart already shows. Hidden when there are none.
class CompareWithChips extends ConsumerWidget {
  const CompareWithChips({
    super.key,
    required this.profileId,
    required this.startMs,
    required this.endMs,
    required this.openCanonicalCode,
    required this.selectedMetricId,
    required this.onSelected,
  });

  final String profileId;
  final int startMs;
  final int endMs;
  final String openCanonicalCode;
  final String? selectedMetricId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref
        .watch(
          overlayMetricIdsProvider((
            profileId: profileId,
            startMs: startMs,
            endMs: endMs,
          )),
        )
        .value
        ?.where((id) => _registry.byId(id)?.loincCode != openCanonicalCode)
        .toList();
    if (ids == null || ids.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.insightsCompareWithTitle,
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final id in ids)
                FilterChip(
                  key: ValueKey('compare_chip_$id'),
                  label: Text(
                    id == 'body_weight'
                        ? l10n.insightsWeightLabel
                        : (_registry.byId(id)?.label ?? id),
                  ),
                  selected: selectedMetricId == id,
                  onSelected: (on) => onSelected(on ? id : null),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
