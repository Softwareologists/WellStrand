import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';

typedef LoincGateMeta = ({bool isAlias, double margin});

typedef AcceptGateResult = ({
  ParsedReportDraft draft,
  int autoAccepted,
  int needsReview,
});

/// Builds the 14-element feature vector matching `tool/ml/hybrid/pipeline.py`
/// (`GATE_FEATURE_NAMES`) and applies Platt-calibrated review gating.
class AcceptGateScorer {
  const AcceptGateScorer._();

  static List<double> buildFeatures(
    ExtractedObservationDraft obs, {
    required bool isDeterministic,
    required LoincGateMeta loincMeta,
    required bool pageMlFallback,
    required int pageRowCount,
  }) {
    final unit = obs.unit?.trim() ?? '';
    final hasUnit = unit.isNotEmpty;
    final hasText = obs.textValue != null && obs.textValue!.trim().isNotEmpty;
    final hasRef =
        (obs.rawReferenceText != null &&
            obs.rawReferenceText!.trim().isNotEmpty) ||
        obs.refLow != null ||
        obs.refHigh != null;

    return [
      isDeterministic ? 1.0 : 0.0,
      obs.colAligned ? 1.0 : 0.0,
      obs.numericValue != null ? 1.0 : 0.0,
      hasText ? 1.0 : 0.0,
      hasUnit ? 1.0 : 0.0,
      (hasUnit && ReportTextUtils.looksLikeUnit(unit)) ? 1.0 : 0.0,
      hasRef ? 1.0 : 0.0,
      obs.refIsMultiline ? 1.0 : 0.0,
      obs.refAmbiguous ? 1.0 : 0.0,
      loincMeta.isAlias ? 1.0 : 0.0,
      loincMeta.margin,
      pageMlFallback ? 1.0 : 0.0,
      pageRowCount.toDouble(),
      obs.confidence,
    ];
  }

  static AcceptGateResult apply({
    required ParsedReportDraft draft,
    required LgbmTreeEvaluator acceptGate,
    Map<String, LoincGateMeta> loincMetaById = const {},
    Set<int> mlFallbackPages = const {},
  }) {
    if (draft.observations.isEmpty) {
      return (draft: draft, autoAccepted: 0, needsReview: 0);
    }

    final byPageCount = <int, int>{};
    for (final obs in draft.observations) {
      byPageCount[obs.sourcePage] = (byPageCount[obs.sourcePage] ?? 0) + 1;
    }

    final isDeterministic =
        draft.strategyUsed == ExtractionStrategy.heuristic ||
        draft.strategyUsed == ExtractionStrategy.learnedTemplate;

    final updated = <ExtractedObservationDraft>[];
    var autoAccepted = 0;
    var needsReviewCount = 0;
    var probSum = 0.0;

    for (final obs in draft.observations) {
      final meta =
          loincMetaById[obs.id] ??
          (isAlias: obs.canonicalCode != null, margin: 0.0);
      final features = buildFeatures(
        obs,
        isDeterministic: isDeterministic,
        loincMeta: meta,
        pageMlFallback: mlFallbackPages.contains(obs.sourcePage),
        pageRowCount: byPageCount[obs.sourcePage] ?? 1,
      );
      final scored = acceptGate.score(features);
      final calibratedConfidence = double.parse(
        scored.probability.toStringAsFixed(4),
      );
      // Never clear an existing hard audit flag (unit/specimen/ambiguous range).
      final needsReview = obs.needsReview || scored.needsReview;
      if (needsReview) {
        needsReviewCount++;
      } else {
        autoAccepted++;
      }
      probSum += calibratedConfidence;
      updated.add(
        obs.copyWith(
          confidence: calibratedConfidence,
          needsReview: needsReview,
        ),
      );
    }

    final avgConfidence = double.parse(
      (probSum / updated.length).toStringAsFixed(3),
    );
    return (
      draft: draft.copyWith(
        observations: updated,
        overallConfidence: avgConfidence,
      ),
      autoAccepted: autoAccepted,
      needsReview: needsReviewCount,
    );
  }
}
