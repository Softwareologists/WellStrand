import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_content_planner.dart';
import 'package:phr/features/explanations/domain/nlg_microplanner.dart';
import 'package:phr/features/explanations/domain/nlg_realizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

ReportNarrative generateReportStructured(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  final contentPlan = determineReportContent(facts, mpIndex: mpIndex);
  final microPlan = planReportClusters(contentPlan, mpIndex: mpIndex);
  return realizeReportStructured(microPlan, strings: strings);
}

VisitNarrative generateVisitStructured(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
  DateTime? today,
}) {
  final contentPlan = determineVisitContent(
    facts,
    mpIndex: mpIndex,
    today: today,
  );
  final microPlan = planVisitClusters(contentPlan, mpIndex: mpIndex);
  return realizeVisitStructured(microPlan, strings: strings);
}

ReportNarrative generateReportStructuredFromFacts(
  ReportFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  final contentPlan = determineReportContentFromFacts(facts, mpIndex: mpIndex);
  final microPlan = planReportClusters(contentPlan, mpIndex: mpIndex);
  return realizeReportStructured(microPlan, strings: strings);
}

VisitNarrative generateVisitStructuredFromFacts(
  VisitFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
  DateTime? today,
}) {
  final contentPlan = determineVisitContentFromFacts(
    facts,
    mpIndex: mpIndex,
    today: today,
  );
  final microPlan = planVisitClusters(contentPlan, mpIndex: mpIndex);
  return realizeVisitStructured(microPlan, strings: strings);
}

String generateReportNarrative(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) => generateReportStructured(
  facts,
  mpIndex: mpIndex,
  strings: strings,
).toWireText();

String generateVisitNarrative(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
  DateTime? today,
}) => generateVisitStructured(
  facts,
  mpIndex: mpIndex,
  strings: strings,
  today: today,
).toWireText();
