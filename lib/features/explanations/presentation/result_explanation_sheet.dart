import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';

Future<void> showResultExplanationSheet(
  BuildContext context,
  IndexedObservation item,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ResultExplanationSheet(item: item),
  );
}

/// Explains one result: what the test measures and what the result means
/// come from MedlinePlus, and the sentence about the result is computed. A
/// code without a MedlinePlus entry shows only the computed sentence.
class ResultExplanationSheet extends ConsumerWidget {
  const ResultExplanationSheet({super.key, required this.item});

  final IndexedObservation item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final entry = ref.watch(labTestEntryProvider(item.canonicalCode)).value;
    final formatter = ref.watch(metricDisplayFormatterProvider);
    final preferences = ref.watch(effectiveUnitPreferencesProvider);
    final measures = [
      if (entry?.whatIsIt != null) entry!.whatIsIt!,
      if (entry?.usedFor != null) entry!.usedFor!,
    ];
    final resultsMean = entry?.resultsMean;
    final hasMedlinePlus = measures.isNotEmpty || resultsMean != null;

    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('result_explanation_sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.canonicalDisplayName, style: theme.textTheme.titleLarge),
            if (measures.isNotEmpty) ...[
              const SizedBox(height: 16),
              const _SectionTitle('What this test measures'),
              for (final text in measures) _Paragraph(text),
            ],
            const SizedBox(height: 16),
            const _SectionTitle('Your result'),
            _Paragraph(_resultSentence(item, formatter, preferences)),
            if (resultsMean != null) ...[
              const SizedBox(height: 16),
              const _SectionTitle('What results can mean'),
              _Paragraph(resultsMean),
            ],
            if (hasMedlinePlus) ...[
              const SizedBox(height: 16),
              _Attribution(entry: entry!),
            ],
          ],
        ),
      ),
    );
  }
}

String _resultSentence(
  IndexedObservation item,
  MetricDisplayFormatter formatter,
  UnitPreferences preferences,
) {
  final formatted = formatter.formatIndexedObservation(
    item,
    preferences: preferences,
  );
  final value = formatted.formattedValueWithUnit;
  final range = formatter.formatRange(
    low: formatted.displayRefLow,
    high: formatted.displayRefHigh,
    unit: formatted.displayUnit ?? '',
    canonicalCode: item.canonicalCode,
  );
  final base = 'Your result is $value';
  return switch (resultStatus(item)) {
    ResultStatus.low when range.isNotEmpty =>
      '$base, below the reference range of $range.',
    ResultStatus.high when range.isNotEmpty =>
      '$base, above the reference range of $range.',
    ResultStatus.normal when range.isNotEmpty =>
      '$base, within the reference range of $range.',
    ResultStatus.low => '$base, which is below the lab\'s reference range.',
    ResultStatus.high => '$base, which is above the lab\'s reference range.',
    ResultStatus.abnormal =>
      '$base, which the lab flagged as outside the reference range.',
    ResultStatus.normal => '$base, which the lab marked as normal.',
    ResultStatus.unknown => '$base.',
  };
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );
}

class _Attribution extends StatelessWidget {
  const _Attribution({required this.entry});

  final LabTestEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(medlinePlusAttribution, style: style),
        SelectableText(
          key: const ValueKey('medlineplus_link'),
          entry.url.toString(),
          style: style?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
        ),
      ],
    );
  }
}
