import 'package:phr/core/l10n/explanation_strings.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';

/// The summary written without a model, from the same facts.
String templateReportSummary(
  ReportFacts facts, {
  ExplanationStrings strings = const EnglishExplanationStrings(),
}) {
  final count = facts.results.length;
  final out = [
    for (final r in facts.results)
      if (r.current.status.isOutOfRange) r,
  ];
  final sentences = <String>[
    strings.resultCountSentence(count),
    if (out.isEmpty)
      strings.noneOutsideRange
    else
      strings.outsideRangeSentence(
        out.length,
        strings.listItems([
          for (final r in out) '${r.test} (${r.current.status.name})',
        ]),
      ),
  ];
  for (final r in facts.results) {
    final previous = r.previous;
    if (previous == null || previous.valueText == r.current.valueText) {
      continue;
    }
    sentences.add(
      strings.comparedWithSentence(
        previousDate: formatFactDate(previous.date, locale: strings.locale),
        test: r.test,
        previousValue: previous.valueText,
        currentValueWithUnit: r.current.valueWithUnit,
      ),
    );
  }
  return sentences.join(' ');
}

const String explanationDisclaimer =
    'WellStrand explains your results in plain words. It doesn\'t give medical '
    'advice. Talk to your doctor about what your results mean for you.';
