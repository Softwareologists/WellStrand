import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/byok_llm_extractor.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';

class ParsingPipeline {
  const ParsingPipeline({
    required this.extractors,
    this.minConfidenceThreshold = 0.65,
  });

  final List<ReportExtractor> extractors;
  final double minConfidenceThreshold;

  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot parse PDF document with zero pages.'),
      );
    }

    ParsedReportDraft? bestDraft;
    final warnings = <String>[];
    final diagnostics = <String>[];

    for (var i = 0; i < extractors.length; i++) {
      final extractor = extractors[i];
      if (extractor is LocalLlmExtractor) await extractor.ensureReady();
      final available = extractor is ByokLlmExtractor
          ? await extractor.ensureReady()
          : extractor.isAvailable;
      if (!available) {
        if (extractor is! LocalLlmExtractor) continue;
        logLocalLlm('extractor_skipped', {
          'id': extractor.extractorId,
          'reason': 'no_active_model',
        });
        continue;
      }

      if (extractor is PartialPageExtractor) {
        Result<PartialExtractionResult> partialResult;
        try {
          partialResult = await extractor.extractPartial(document);
        } catch (error) {
          warnings.add('${extractor.extractorId} threw an exception: $error');
          continue;
        }

        if (partialResult is Failure<PartialExtractionResult>) {
          if (partialResult.error is CancelledFailure) {
            return Failure(partialResult.error);
          }
          warnings.add(
            '${extractor.extractorId} failed: ${partialResult.error.message}',
          );
          continue;
        }

        final partial =
            (partialResult as Success<PartialExtractionResult>).value;
        final matchedDraft = partial.matchedDraft;
        if (matchedDraft == null || matchedDraft.observations.isEmpty) {
          diagnostics.add('${extractor.extractorId} did not match any page.');
          continue;
        }

        if (partial.remainingPageNumbers.isEmpty) {
          final mergedWarnings = _dedupeWarnings([
            ...matchedDraft.warnings,
            ...partial.warnings,
            ...warnings,
          ]);
          if (matchedDraft.overallConfidence >= minConfidenceThreshold) {
            return Success(
              mergedWarnings.isEmpty
                  ? matchedDraft
                  : matchedDraft.copyWith(warnings: mergedWarnings),
            );
          }

          warnings.add(
            '${extractor.extractorId} returned low confidence '
            '(${matchedDraft.overallConfidence.toStringAsFixed(2)}).',
          );
          if (bestDraft == null ||
              matchedDraft.overallConfidence > bestDraft.overallConfidence) {
            bestDraft = matchedDraft.copyWith(warnings: mergedWarnings);
          }
          continue;
        }

        final remainingSet = partial.remainingPageNumbers.toSet();
        final remainingDoc = IngestedPdfDocument(
          fileName: document.fileName,
          sha256: document.sha256,
          sizeBytes: document.sizeBytes,
          pages: document.pages
              .where((p) => remainingSet.contains(p.pageNumber))
              .toList(),
        );
        final subPipeline = ParsingPipeline(
          extractors: extractors.sublist(i + 1),
          minConfidenceThreshold: minConfidenceThreshold,
        );
        final fallbackResult = await subPipeline.extract(remainingDoc);
        if (fallbackResult is Failure<ParsedReportDraft> &&
            fallbackResult.error is CancelledFailure) {
          return fallbackResult;
        }

        if (fallbackResult is Success<ParsedReportDraft>) {
          final fallbackDraft = fallbackResult.value;
          final mergedObservations = _mergeObservations(
            matchedDraft.observations,
            fallbackDraft.observations,
          );
          final avgConfidence =
              mergedObservations.fold<double>(
                0,
                (sum, o) => sum + o.confidence,
              ) /
              mergedObservations.length;
          return Success(
            ParsedReportDraft(
              reportTitle: matchedDraft.reportTitle,
              vendorName: matchedDraft.vendorName,
              reportDate: matchedDraft.reportDate ?? fallbackDraft.reportDate,
              observations: mergedObservations,
              strategyUsed: fallbackDraft.strategyUsed,
              overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
              warnings: _dedupeWarnings([
                ...matchedDraft.warnings,
                ...partial.warnings,
                ...fallbackDraft.warnings,
                ...warnings,
              ]),
            ),
          );
        }

        return Success(
          matchedDraft.copyWith(
            warnings: _dedupeWarnings([
              ...matchedDraft.warnings,
              ...partial.warnings,
              ...warnings,
              'Unmatched page(s) ${partial.remainingPageNumbers.join(', ')} yielded no observations.',
            ]),
          ),
        );
      }

      Result<ParsedReportDraft> outcome;
      try {
        outcome = await extractor.extract(document);
      } catch (error) {
        warnings.add('${extractor.extractorId} threw an exception: $error');
        continue;
      }

      if (outcome is Failure<ParsedReportDraft>) {
        if (outcome.error is CancelledFailure) return Failure(outcome.error);
        warnings.add(
          '${extractor.extractorId} failed: ${outcome.error.message}',
        );
        continue;
      }

      final draft = (outcome as Success<ParsedReportDraft>).value;
      if (draft.observations.isEmpty) {
        warnings.add('${extractor.extractorId} extracted zero observations.');
        continue;
      }

      if (draft.overallConfidence >= minConfidenceThreshold) {
        final mergedWarnings = _dedupeWarnings([
          ...draft.warnings,
          ...warnings,
        ]);
        return Success(
          mergedWarnings.isEmpty
              ? draft
              : draft.copyWith(warnings: mergedWarnings),
        );
      }

      warnings.add(
        '${extractor.extractorId} returned low confidence '
        '(${draft.overallConfidence.toStringAsFixed(2)}).',
      );
      if (bestDraft == null ||
          draft.overallConfidence > bestDraft.overallConfidence) {
        bestDraft = draft;
      }
    }

    if (bestDraft != null) {
      return Success(
        bestDraft.copyWith(
          warnings: _dedupeWarnings([...bestDraft.warnings, ...warnings]),
        ),
      );
    }

    final combinedFailures = [...warnings, ...diagnostics];
    final detail = combinedFailures.isEmpty
        ? 'No available extractors could parse ${document.fileName}.'
        : combinedFailures.join(' | ');
    return Failure(ParsingFailure(detail));
  }

  static List<ExtractedObservationDraft> _mergeObservations(
    List<ExtractedObservationDraft> primary,
    List<ExtractedObservationDraft> secondary,
  ) {
    final combined = [...primary, ...secondary];
    final indexed = <({int order, ExtractedObservationDraft obs})>[
      for (var idx = 0; idx < combined.length; idx++)
        (order: idx, obs: combined[idx]),
    ];
    indexed.sort((a, b) {
      final pageCompare = a.obs.sourcePage.compareTo(b.obs.sourcePage);
      return pageCompare != 0 ? pageCompare : a.order.compareTo(b.order);
    });

    final seenIds = <String>{};
    final result = <ExtractedObservationDraft>[];
    for (var i = 0; i < indexed.length; i++) {
      final obs = indexed[i].obs;
      if (seenIds.add(obs.id)) {
        result.add(obs);
      } else {
        final uniqueId = 'merged-obs-${obs.sourcePage}-${i + 1}';
        seenIds.add(uniqueId);
        result.add(
          ExtractedObservationDraft(
            id: uniqueId,
            rawLabel: obs.rawLabel,
            canonicalCode: obs.canonicalCode,
            canonicalName: obs.canonicalName,
            numericValue: obs.numericValue,
            textValue: obs.textValue,
            unit: obs.unit,
            refLow: obs.refLow,
            refHigh: obs.refHigh,
            rawReferenceText: obs.rawReferenceText,
            confidence: obs.confidence,
            sourcePage: obs.sourcePage,
            sourceSnippet: obs.sourceSnippet,
            needsReview: obs.needsReview,
            reviewReasons: obs.reviewReasons,
            colAligned: obs.colAligned,
            refIsMultiline: obs.refIsMultiline,
            refAmbiguous: obs.refAmbiguous,
          ),
        );
      }
    }
    return result;
  }

  static List<String> _dedupeWarnings(List<String> input) {
    final seen = <String>{};
    final output = <String>[];
    for (final w in input) {
      if (seen.add(w)) {
        output.add(w);
      }
    }
    return output;
  }
}
