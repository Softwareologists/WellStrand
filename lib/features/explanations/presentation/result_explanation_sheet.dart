import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/l10n/l10n.dart';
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
    final l10n = context.l10n;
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
              _SectionTitle(l10n.explanationsWhatMeasuresTitle),
              for (final text in measures) _Paragraph(text),
            ],
            const SizedBox(height: 16),
            _SectionTitle(l10n.explanationsYourResultTitle),
            _Paragraph(_resultSentence(l10n, item, formatter, preferences)),
            if (resultsMean != null) ...[
              const SizedBox(height: 16),
              _SectionTitle(l10n.explanationsWhatResultsMeanTitle),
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
  AppLocalizations l10n,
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
  return switch (resultStatus(item)) {
    ResultStatus.criticalLow || ResultStatus.low when range.isNotEmpty =>
      l10n.explanationsResultLowRange(value, range),
    ResultStatus.criticalHigh || ResultStatus.high when range.isNotEmpty =>
      l10n.explanationsResultHighRange(value, range),
    ResultStatus.normal when range.isNotEmpty =>
      l10n.explanationsResultNormalRange(value, range),
    ResultStatus.criticalLow ||
    ResultStatus.low => l10n.explanationsResultLow(value),
    ResultStatus.criticalHigh ||
    ResultStatus.high => l10n.explanationsResultHigh(value),
    ResultStatus.abnormal => l10n.explanationsResultAbnormal(value),
    ResultStatus.normal => l10n.explanationsResultNormal(value),
    ResultStatus.unknown => l10n.explanationsResultUnknown(value),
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
        Text(context.l10n.explanationsMedlinePlusAttribution, style: style),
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
