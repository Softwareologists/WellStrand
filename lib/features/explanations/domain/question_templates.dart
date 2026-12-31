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

/// Generates prioritized visit-prep questions via the 4-stage Reiter & Dale
/// NLG pipeline.
List<VisitQuestion> buildVisitQuestions(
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
  return [
    for (final q in narrative.questions)
      VisitQuestion(id: q.id, kind: _mapQuestionKind(q.kind), text: q.text),
  ];
}
