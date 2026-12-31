import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

/// Builds a structured report explanation via the 4-stage Reiter & Dale NLG
/// pipeline.
ReportNarrative generateReportExplanation(
  ReportFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) => generateReportStructuredFromFacts(
  facts,
  mpIndex: mpIndex,
  strings: strings,
);

/// Plain-text report summary rendered from the 4-stage NLG pipeline.
String templateReportSummary(
  ReportFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  NarrativeStrings strings = const EnglishNarrativeStrings(),
}) {
  final narrative = generateReportExplanation(
    facts,
    mpIndex: mpIndex,
    strings: strings,
  );
  if (narrative.highlights.isEmpty) return narrative.summary;
  return '${narrative.summary} ${narrative.highlights.join(' ')}';
}

const String explanationDisclaimer =
    'WellStrand explains your results in plain words. It doesn\'t give '
    'medical advice. Talk to your doctor about what your results mean for you.';
