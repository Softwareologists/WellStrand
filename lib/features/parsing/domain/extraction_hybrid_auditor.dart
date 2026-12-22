import 'dart:math';

import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

class ExtractionPageAudit {
  const ExtractionPageAudit({
    required this.missedLabels,
    required this.valueMismatchLabels,
    required this.incompleteLabels,
    required this.isRepetitionLoop,
  });

  final List<String> missedLabels;
  final List<String> valueMismatchLabels;
  final List<String> incompleteLabels;
  final bool isRepetitionLoop;

  bool get hasIssues =>
      missedLabels.isNotEmpty ||
      valueMismatchLabels.isNotEmpty ||
      incompleteLabels.isNotEmpty ||
      isRepetitionLoop;
}

class HybridMergeResult {
  const HybridMergeResult({
    required this.observations,
    required this.warnings,
    required this.audit,
  });

  final List<ExtractedObservationDraft> observations;
  final List<String> warnings;
  final ExtractionPageAudit audit;
}

class ExtractionHybridAuditor {
  const ExtractionHybridAuditor({
    required this.normalizer,
    required this.heuristicExtractor,
  });

  final MetricNormalizer normalizer;
  final HeuristicReportExtractor heuristicExtractor;

  static bool isRepetitionLoop(IngestedPdfPage page, int observationCount) {
    final lines = SpatialPageTextFormatter.formatPageLines(page);
    return observationCount > max(30, lines.length);
  }

  List<ExtractedObservationDraft> deduplicateObservations(
    List<ExtractedObservationDraft> observations,
  ) => deduplicateList(observations, normalizer: normalizer);

  static List<ExtractedObservationDraft> deduplicateList(
    List<ExtractedObservationDraft> observations, {
    MetricNormalizer? normalizer,
  }) {
    final byKey = <String, ExtractedObservationDraft>{};
    final order = <String>[];

    for (final obs in observations) {
      final key = _dedupKey(obs, normalizer: normalizer);
      final existing = byKey[key];
      if (existing == null) {
        byKey[key] = obs;
        order.add(key);
      } else {
        byKey[key] = _backfillMetadata(existing, obs);
      }
    }
    return [for (final key in order) byKey[key]!];
  }

  HybridMergeResult mergeAndAuditPage({
    required IngestedPdfPage page,
    required List<ExtractedObservationDraft> llmObservations,
    required int idOffset,
  }) {
    final dedupedLlm = deduplicateObservations(llmObservations);
    final heuristicObs = heuristicExtractor.extractPageObservations(
      page,
      indexOffset: idOffset,
    );

    final heurByKey = <String, ExtractedObservationDraft>{};
    for (final h in heuristicObs) {
      heurByKey.putIfAbsent(_dedupKey(h, normalizer: normalizer), () => h);
    }

    final merged = <ExtractedObservationDraft>[];
    final seenKeys = <String>{};
    final mismatchLabels = <String>[];
    final incompleteLabels = <String>[];
    final missedLabels = <String>[];
    final warnings = <String>[];

    for (final obs in dedupedLlm) {
      final key = _dedupKey(obs, normalizer: normalizer);
      seenKeys.add(key);
      final heur = heurByKey[key];
      var updated = heur != null ? _backfillMetadata(obs, heur) : obs;
      final reasons = [...updated.reviewReasons];

      if (heur == null) {
        updated = updated.copyWith(
          aiRefinementStatus: AiRefinementStatus.foundByAi,
        );
      } else {
        final refined = _differsFromHeuristic(updated, heur);
        updated = updated.copyWith(
          aiRefinementStatus: refined
              ? AiRefinementStatus.aiRefined
              : AiRefinementStatus.aiVerified,
        );
      }

      if (heur != null &&
          updated.numericValue != null &&
          heur.numericValue != null &&
          (updated.numericValue! - heur.numericValue!).abs() > 1e-3) {
        mismatchLabels.add(updated.rawLabel);
        reasons.add('Value differs from table parser (${heur.numericValue})');
        updated = updated.copyWith(
          needsReview: true,
          reviewReasons: reasons,
          confidence: min(updated.confidence, 0.65),
        );
      }

      final missingUnit = updated.unit == null;
      final missingRange = updated.refLow == null && updated.refHigh == null;
      if (updated.numericValue != null && missingUnit && missingRange) {
        incompleteLabels.add(updated.rawLabel);
        reasons.add('Missing unit and reference range');
        updated = updated.copyWith(needsReview: true, reviewReasons: reasons);
      }

      merged.add(updated);
    }

    for (final h in heuristicObs) {
      if (h.canonicalCode == null) continue;
      final key = _dedupKey(h, normalizer: normalizer);
      if (seenKeys.contains(key)) continue;
      seenKeys.add(key);
      missedLabels.add(h.rawLabel);
      merged.add(
        h.copyWith(
          needsReview: true,
          reviewReasons: [
            ...h.reviewReasons,
            'Recovered by spatial table heuristic',
          ],
          aiRefinementStatus: AiRefinementStatus.fastPass,
        ),
      );
    }

    final repetition = isRepetitionLoop(page, dedupedLlm.length);
    if (mismatchLabels.isNotEmpty) {
      warnings.add(
        'Page ${page.pageNumber}: value disagreement between LLM and table parser for ${mismatchLabels.join(', ')}.',
      );
    }
    if (missedLabels.isNotEmpty) {
      warnings.add(
        'Page ${page.pageNumber}: recovered ${missedLabels.length} missed analyte(s) via spatial table heuristic (${missedLabels.join(', ')}).',
      );
    }
    if (incompleteLabels.isNotEmpty) {
      warnings.add(
        'Page ${page.pageNumber}: missing unit and reference range for ${incompleteLabels.join(', ')}.',
      );
    }

    return HybridMergeResult(
      observations: merged,
      warnings: warnings,
      audit: ExtractionPageAudit(
        missedLabels: missedLabels,
        valueMismatchLabels: mismatchLabels,
        incompleteLabels: incompleteLabels,
        isRepetitionLoop: repetition,
      ),
    );
  }

  static bool _differsFromHeuristic(
    ExtractedObservationDraft ai,
    ExtractedObservationDraft heuristic,
  ) {
    String norm(String? s) =>
        (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    if (norm(ai.rawLabel) != norm(heuristic.rawLabel)) return true;
    final numDiff =
        (ai.numericValue == null) != (heuristic.numericValue == null) ||
        (ai.numericValue != null &&
            heuristic.numericValue != null &&
            (ai.numericValue! - heuristic.numericValue!).abs() > 1e-3);
    if (numDiff) return true;
    if (norm(ai.textValue) != norm(heuristic.textValue)) return true;
    if (norm(ai.unit) != norm(heuristic.unit)) return true;
    if (ai.refLow != heuristic.refLow) return true;
    if (ai.refHigh != heuristic.refHigh) return true;
    return false;
  }

  static ExtractedObservationDraft _backfillMetadata(
    ExtractedObservationDraft primary,
    ExtractedObservationDraft secondary,
  ) {
    final unit = primary.unit ?? secondary.unit;
    final hasRange = primary.refLow != null || primary.refHigh != null;
    final refLow = hasRange ? primary.refLow : secondary.refLow;
    final refHigh = hasRange ? primary.refHigh : secondary.refHigh;
    final rawRefText = primary.rawReferenceText ?? secondary.rawReferenceText;

    return primary.copyWith(
      unit: unit,
      refLow: refLow,
      refHigh: refHigh,
      rawReferenceText: rawRefText,
    );
  }

  static String _dedupKey(
    ExtractedObservationDraft obs, {
    MetricNormalizer? normalizer,
  }) {
    if (obs.canonicalCode != null && obs.canonicalCode!.isNotEmpty) {
      return obs.canonicalCode!;
    }
    final resolved = normalizer?.resolveMetric(obs.rawLabel);
    if (resolved != null) return resolved.loincCode;
    return ReportTextUtils.normalizeLookupLabel(obs.rawLabel);
  }
}
