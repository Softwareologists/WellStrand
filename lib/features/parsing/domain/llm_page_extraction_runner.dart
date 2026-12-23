import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

typedef LlmStructuredJsonGenerator = Future<Result<String>> Function({
  required String systemPrompt,
  required String userPrompt,
  required String jsonSchema,
});

typedef LlmPageExtractionOutput = ({
  List<ExtractedObservationDraft> observations,
  List<String> warnings,
  String? reportTitle,
  String? vendorName,
  DateTime? reportDate,
  AppFailure? lastFailure,
  bool llmSucceeded,
});

class LlmPageExtractionRunner {
  const LlmPageExtractionRunner._();

  static Future<Result<LlmPageExtractionOutput>> runPage({
    required IngestedPdfDocument document,
    required IngestedPdfPage page,
    required ExtractionStrategy strategy,
    required LlmExtractionJsonParser jsonParser,
    required ExtractionHybridAuditor? hybridAuditor,
    required LlmStructuredJsonGenerator generate,
    int observationIdOffset = 0,
    bool Function(AppFailure failure)? isFatalFailure,
    bool allowHeuristicRecoveryOnFailure = true,
    int? preChunkHeuristicRowThreshold,
  }) async {
    final fallbackTitle = LlmExtractionJsonParser.defaultTitleFromFileName(
      document.fileName,
    );
    final warnings = <String>[];
    String? vendorName;
    String? reportTitle;
    DateTime? reportDate;
    AppFailure? lastFailure;

    void captureDraftMetadata(ParsedReportDraft draft) {
      warnings.addAll(draft.warnings);
      if (vendorName == null && draft.vendorName != 'Unknown Lab') {
        vendorName = draft.vendorName;
      }
      if (reportTitle == null && draft.reportTitle != fallbackTitle) {
        reportTitle = draft.reportTitle;
      }
      reportDate ??= draft.reportDate;
    }

    final pageText = LlmExtractionJsonParser.extractPageText(page);
    if (pageText.isEmpty) {
      warnings.add('Skipped page ${page.pageNumber} with no readable text.');
      return Success((
        observations: const <ExtractedObservationDraft>[],
        warnings: warnings,
        reportTitle: null,
        vendorName: null,
        reportDate: null,
        lastFailure: null,
        llmSucceeded: true,
      ));
    }

    final heuristicPageObs = hybridAuditor == null
        ? const <ExtractedObservationDraft>[]
        : hybridAuditor.heuristicExtractor.extractPageObservations(
            page,
            indexOffset: observationIdOffset,
          );
    final hasHeuristicRows = heuristicPageObs.isNotEmpty;
    final stickyChunks = SpatialPageTextFormatter.splitPageIntoStickyChunks(
      pageText,
    );
    final shouldPreChunk =
        preChunkHeuristicRowThreshold != null &&
        hybridAuditor != null &&
        heuristicPageObs.length >= preChunkHeuristicRowThreshold &&
        stickyChunks.length > 1;

    var pageObservations = <ExtractedObservationDraft>[];
    var singlePassUsable = false;
    var llmSucceeded = false;

    if (!shouldPreChunk) {
      final generated = await generate(
        systemPrompt: LlmExtractionJsonParser.systemPrompt,
        userPrompt: LlmExtractionJsonParser.buildPagePrompt(document, page),
        jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
      );

      if (generated is Failure<String>) {
        if (isFatalFailure?.call(generated.error) ?? false) {
          return Failure(generated.error);
        }
        lastFailure = generated.error;
        warnings.add(
          'Page ${page.pageNumber} inference failed: ${generated.error.message}',
        );
      } else {
        final rawOutput = (generated as Success<String>).value;
        final parsed = jsonParser.parseResponse(
          rawOutput: rawOutput,
          strategy: strategy,
          fallbackFileName: document.fileName,
          defaultPage: page.pageNumber,
          forceDefaultPage: true,
          observationIdOffset: observationIdOffset,
          allowEmptyObservations: true,
        );

        parsed.when(
          success: (pageDraft) {
            captureDraftMetadata(pageDraft);
            if (pageDraft.observations.isNotEmpty) {
              singlePassUsable = true;
              llmSucceeded = true;
              pageObservations = pageDraft.observations;
              lastFailure = null;
            } else if (!hasHeuristicRows) {
              singlePassUsable = true;
              llmSucceeded = true;
              pageObservations = const [];
              lastFailure = null;
              warnings.add(
                'Page ${page.pageNumber} contained no lab observations.',
              );
            } else {
              lastFailure = const ParsingFailure(
                'Model output contained zero valid observations.',
              );
              warnings.add(
                'Page ${page.pageNumber} produced no usable observations: ${lastFailure!.message}',
              );
            }
          },
          failure: (error) {
            lastFailure = error;
            warnings.add(
              'Page ${page.pageNumber} produced no usable observations: ${error.message}',
            );
          },
        );
      }
    }

    final repetitionDetected =
        singlePassUsable &&
        ExtractionHybridAuditor.isRepetitionLoop(page, pageObservations.length);
    if (!singlePassUsable || repetitionDetected) {
      if (stickyChunks.length > 1) {
        final chunkObservations = <ExtractedObservationDraft>[];
        for (var i = 0; i < stickyChunks.length; i++) {
          final chunkGenerated = await generate(
            systemPrompt: LlmExtractionJsonParser.systemPrompt,
            userPrompt: LlmExtractionJsonParser.buildChunkPrompt(
              document,
              page,
              chunkText: stickyChunks[i],
              chunkIndex: i + 1,
              totalChunks: stickyChunks.length,
            ),
            jsonSchema: LlmExtractionJsonParser.extractionJsonSchema,
          );
          if (chunkGenerated is Failure<String>) {
            if (isFatalFailure?.call(chunkGenerated.error) ?? false) {
              return Failure(chunkGenerated.error);
            }
            warnings.add(
              'Page ${page.pageNumber} chunk ${i + 1} failed: ${chunkGenerated.error.message}',
            );
            continue;
          }
          final chunkParsed = jsonParser.parseResponse(
            rawOutput: (chunkGenerated as Success<String>).value,
            strategy: strategy,
            fallbackFileName: document.fileName,
            defaultPage: page.pageNumber,
            forceDefaultPage: true,
            observationIdOffset: observationIdOffset + chunkObservations.length,
          );
          chunkParsed.when(
            success: (chunkDraft) {
              chunkObservations.addAll(chunkDraft.observations);
              captureDraftMetadata(chunkDraft);
            },
            failure: (error) {
              warnings.add(
                'Page ${page.pageNumber} chunk ${i + 1} produced no usable observations: ${error.message}',
              );
            },
          );
        }

        if (chunkObservations.isNotEmpty) {
          pageObservations = hybridAuditor != null
              ? hybridAuditor.deduplicateObservations(chunkObservations)
              : ExtractionHybridAuditor.deduplicateList(chunkObservations);
          llmSucceeded = true;
          lastFailure = null;
        }
      }
    }

    if (!llmSucceeded && !allowHeuristicRecoveryOnFailure) {
      return Success((
        observations: const <ExtractedObservationDraft>[],
        warnings: warnings,
        reportTitle: reportTitle,
        vendorName: vendorName,
        reportDate: reportDate,
        lastFailure:
            lastFailure ??
            const ParsingFailure(
              'Model output contained zero valid observations.',
            ),
        llmSucceeded: false,
      ));
    }

    final List<ExtractedObservationDraft> finalObservations;
    if (hybridAuditor != null) {
      if (llmSucceeded && pageObservations.isEmpty && !hasHeuristicRows) {
        finalObservations = const <ExtractedObservationDraft>[];
      } else {
        final mergeResult = hybridAuditor.mergeAndAuditPage(
          page: page,
          llmObservations: pageObservations,
          idOffset: observationIdOffset,
        );
        finalObservations = mergeResult.observations;
        warnings.addAll(mergeResult.warnings);
      }
    } else {
      finalObservations = [
        for (final obs in pageObservations)
          obs.copyWith(aiRefinementStatus: AiRefinementStatus.aiVerified),
      ];
    }

    return Success((
      observations: finalObservations,
      warnings: warnings,
      reportTitle: reportTitle,
      vendorName: vendorName,
      reportDate: reportDate,
      lastFailure: lastFailure,
      llmSucceeded: llmSucceeded,
    ));
  }

  static Future<Result<ParsedReportDraft>> run({
    required IngestedPdfDocument document,
    required ExtractionStrategy strategy,
    required LlmExtractionJsonParser jsonParser,
    required ExtractionHybridAuditor? hybridAuditor,
    required LlmStructuredJsonGenerator generate,
    required String zeroObservationsMessage,
    bool Function(AppFailure failure)? isFatalFailure,
  }) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final fallbackTitle = LlmExtractionJsonParser.defaultTitleFromFileName(
      document.fileName,
    );
    final mergedObservations = <ExtractedObservationDraft>[];
    final warnings = <String>[];
    String? vendorName;
    String? reportTitle;
    DateTime? reportDate;
    AppFailure? lastFailure;

    for (final page in document.pages) {
      final pageResult = await runPage(
        document: document,
        page: page,
        strategy: strategy,
        jsonParser: jsonParser,
        hybridAuditor: hybridAuditor,
        generate: generate,
        observationIdOffset: mergedObservations.length,
        isFatalFailure: isFatalFailure,
      );
      if (pageResult is Failure<LlmPageExtractionOutput>) {
        return Failure(pageResult.error);
      }
      final output = (pageResult as Success<LlmPageExtractionOutput>).value;
      mergedObservations.addAll(output.observations);
      warnings.addAll(output.warnings);
      vendorName ??= output.vendorName;
      reportTitle ??= output.reportTitle;
      reportDate ??= output.reportDate;
      lastFailure = output.lastFailure ?? lastFailure;
    }

    if (mergedObservations.isEmpty) {
      return Failure(lastFailure ?? ParsingFailure(zeroObservationsMessage));
    }

    final avgConfidence =
        mergedObservations.fold<double>(0, (sum, o) => sum + o.confidence) /
        mergedObservations.length;

    return Success(
      ParsedReportDraft(
        reportTitle: reportTitle ?? fallbackTitle,
        vendorName: vendorName ?? 'Unknown Lab',
        reportDate: reportDate ?? _printedReportDate(document),
        observations: mergedObservations,
        strategyUsed: strategy,
        overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
        warnings: warnings,
      ),
    );
  }

  /// Finds the printed report date in the document text with the same finder
  /// the heuristic extractor uses, for when the model returns no date.
  static DateTime? _printedReportDate(IngestedPdfDocument document) {
    final lines = [
      for (final page in document.pages)
        ...SpatialPageTextFormatter.formatPageLines(page),
    ];
    return ReportTextUtils.extractReportDate(lines);
  }
}
