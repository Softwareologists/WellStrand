import 'package:equatable/equatable.dart';
import 'package:phr/core/l10n/explanation_strings.dart';
import 'package:phr/core/normalization/unit_display.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/insights/domain/home_readings.dart';

enum QuestionKind { labChange, notRetested, homeMetricChange, hba1cDifference }

class VisitQuestion extends Equatable {
  const VisitQuestion({
    required this.id,
    required this.text,
    this.kind,
    this.selected = true,
  });

  final String id;

  /// Null for a question the user wrote.
  final QuestionKind? kind;
  final String text;
  final bool selected;

  @override
  List<Object?> get props => [id, kind, text, selected];
}

const int _retestAfterDays = 90;
final RegExp _plainCapitalised = RegExp(r'^[A-Z][a-z]+$');

/// Lower-cases ordinary capitalised words so "Total Cholesterol" reads
/// mid-sentence, and leaves acronyms such as "LDL" and "HbA1c" alone.
String _inSentence(String name) => name
    .split(' ')
    .map((w) => _plainCapitalised.hasMatch(w) ? w.toLowerCase() : w)
    .join(' ');

String _withUnit(String value, String unit) =>
    humanizeUnits(unit.isEmpty ? value : '$value $unit');

/// The only source of visit questions. Each question states what was
/// observed and asks whether it is a concern, and never names a diagnosis,
/// cause or treatment.
List<VisitQuestion> buildVisitQuestions(
  VisitFacts facts, {
  required DateTime today,
  ExplanationStrings strings = const EnglishExplanationStrings(),
}) {
  final questions = <VisitQuestion>[];

  for (final c in [...facts.changes, ...facts.qualitativeChanges]) {
    final changed = c.previous.status != c.latest.status;
    final unchanged = c.previous.valueText == c.latest.valueText && !changed;
    if (unchanged || (!c.latest.status.isOutOfRange && !changed)) continue;
    final word = strings.labChangeDirectionWord(c.change.direction.name);
    questions.add(
      VisitQuestion(
        id: 'labChange:${c.canonicalCode}:${formatFactDate(c.latest.date)}',
        kind: QuestionKind.labChange,
        text: strings.labChangeQuestion(
          test: _inSentence(c.test),
          previousValue: _withUnit(c.previous.valueText, c.previous.unit),
          previousDate: formatFactDate(c.previous.date, locale: strings.locale),
          latestValue: _withUnit(c.latest.valueText, c.latest.unit),
          latestDate: formatFactDate(c.latest.date, locale: strings.locale),
          directionWord: word,
        ),
      ),
    );
  }

  for (final u in facts.unretested) {
    final age = daysBetween(localDay(u.latest.date), localDay(today));
    if (age <= _retestAfterDays) continue;
    final flag = switch (u.latest.status) {
      ResultStatus.low => strings.flagLow,
      ResultStatus.high => strings.flagHigh,
      _ => null,
    };
    if (flag == null) continue;
    questions.add(
      VisitQuestion(
        id: 'notRetested:${u.canonicalCode}',
        kind: QuestionKind.notRetested,
        text: strings.notRetestedQuestion(
          test: _inSentence(u.test),
          flag: flag,
          date: formatFactDate(u.latest.date, locale: strings.locale),
        ),
      ),
    );
  }

  for (final h in facts.homeChanges) {
    questions.add(
      VisitQuestion(
        id: 'homeMetricChange:${h.metricId}',
        kind: QuestionKind.homeMetricChange,
        text: strings.homeMetricChangeQuestion(
          metric: _inSentence(h.metric),
          previousAverage: _withUnit(h.previousAverage, h.unit),
          previousStart: formatFactDate(
            h.previousStart,
            locale: strings.locale,
          ),
          previousEnd: formatFactDate(h.previousEnd, locale: strings.locale),
          currentAverage: _withUnit(h.currentAverage, h.unit),
          currentStart: formatFactDate(h.currentStart, locale: strings.locale),
          currentEnd: formatFactDate(h.currentEnd, locale: strings.locale),
        ),
      ),
    );
  }

  final a1c = facts.hba1c;
  if (a1c != null && a1c.exceedsMargin) {
    questions.add(
      VisitQuestion(
        id: 'hba1cDifference:${formatFactDate(a1c.date)}',
        kind: QuestionKind.hba1cDifference,
        text: strings.hba1cDifferenceQuestion(
          percent: a1c.percent,
          date: formatFactDate(a1c.date, locale: strings.locale),
          estimatedAverageGlucose: a1c.estimatedAverageGlucose,
          homeAverageGlucose: a1c.homeAverageGlucose,
          glucoseUnit: a1c.glucoseUnit,
        ),
      ),
    );
  }

  return questions;
}
