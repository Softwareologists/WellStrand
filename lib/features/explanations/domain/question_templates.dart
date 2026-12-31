import 'package:equatable/equatable.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

enum QuestionKind {
  labChange,
  notRetested,
  homeMetricChange,
  hba1cDifference,
  inRangeTrend,
  betweenVisits,
  gap,
  routine,
  mixedOverflow,
}

QuestionKind _mapQuestionKind(VisitQuestionKind kind) => switch (kind) {
  VisitQuestionKind.labChange => QuestionKind.labChange,
  VisitQuestionKind.notRetested => QuestionKind.notRetested,
  VisitQuestionKind.homeMetricChange => QuestionKind.homeMetricChange,
  VisitQuestionKind.hba1cDifference => QuestionKind.hba1cDifference,
  VisitQuestionKind.inRangeTrend => QuestionKind.inRangeTrend,
  VisitQuestionKind.betweenVisits => QuestionKind.betweenVisits,
  VisitQuestionKind.gap => QuestionKind.gap,
  VisitQuestionKind.routine => QuestionKind.routine,
  VisitQuestionKind.mixedOverflow => QuestionKind.mixedOverflow,
};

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

class VisitPrepNarrative {
  const VisitPrepNarrative({
    required this.summary,
    required this.summaryKind,
    required this.questions,
    this.hasHba1cDiscordance = false,
    this.inRangeTrendCount = 0,
  });

  final String summary;
  final VisitSummaryKind summaryKind;
  final List<VisitQuestion> questions;
  final bool hasHba1cDiscordance;
  final int inRangeTrendCount;
}

/// Generates a structured visit-prep summary and prioritized questions via the
/// 4-stage Reiter & Dale NLG pipeline.
VisitPrepNarrative buildVisitNarrative(
  VisitFacts facts, {
  required DateTime today,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  final narrative = generateVisitStructuredFromFacts(
    facts,
    mpIndex: mpIndex,
    strings: strings,
    today: today,
  );
  return VisitPrepNarrative(
    summary: narrative.summary,
    summaryKind: narrative.summaryKind,
    hasHba1cDiscordance: narrative.hasHba1cDiscordance,
    inRangeTrendCount: narrative.inRangeTrendCount,
    questions: [
      for (final q in narrative.questions)
        VisitQuestion(id: q.id, kind: _mapQuestionKind(q.kind), text: q.text),
    ],
  );
}

/// Generates prioritized visit-prep questions via the 4-stage Reiter & Dale
/// NLG pipeline.
List<VisitQuestion> buildVisitQuestions(
  VisitFacts facts, {
  required DateTime today,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) => buildVisitNarrative(
  facts,
  today: today,
  mpIndex: mpIndex,
  strings: strings,
).questions;
