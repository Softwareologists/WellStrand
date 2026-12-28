import 'dart:math';
import 'dart:typed_data';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/section_classifier.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/metric_match_ai.dart';
import 'package:phr/features/import/domain/section_annotator.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:phr/features/parsing/domain/accept_gate_scorer.dart';
import 'package:phr/features/parsing/domain/byok_llm_extractor.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

class ReportImportWorkflowService {
  const ReportImportWorkflowService({
    required this.pdfIngestionService,
    required this.parsingPipeline,
    required this.draftToFhirMapper,
    required this.layoutTemplateLearner,
    required this.retentionSettingsRepository,
    required this.metricNormalizer,
    this.ocrDocumentEnricher,
    this.knowledgeBase,
    this.matchAdvisor,
    this.mlBundle,
    this.hybridLoincService,
  });

  final PdfIngestionService pdfIngestionService;
  final ParsingPipeline parsingPipeline;
  final DraftToFhirMapper draftToFhirMapper;
  final LayoutTemplateLearner layoutTemplateLearner;
  final PdfRetentionSettingsRepository retentionSettingsRepository;
  final MetricNormalizer metricNormalizer;
  final OcrDocumentEnricher? ocrDocumentEnricher;
  final Future<LoincKnowledgeBase> Function()? knowledgeBase;
  final MetricMatchAiAdvisor? matchAdvisor;
  final Future<LoadedMlBundle?> Function()? mlBundle;
  final Future<HybridLoincService?> Function()? hybridLoincService;

  static const double _hybridAutoMatchMargin = 1.5;

  static const specimenUnclearReason = 'Specimen unclear';

  static const rememberedRangeReason = 'Range from your earlier entry';

  static const scannedPagesUnreadableWarning =
      "This version can't read scanned pages. Enter those results by hand.";

  bool get canReadScannedPages =>
      ocrDocumentEnricher?.ocrEngine.isAvailable ?? false;

  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async {
    final inspected = await pdfIngestionService.inspectPdf(
      pdfBytes: file.bytes,
      fileName: file.fileName,
    );
    if (inspected is Failure<IngestedPdfDocument>) {
      return Failure(inspected.error);
    }
    final document = (inspected as Success<IngestedPdfDocument>).value;

    final modeResult = await retentionSettingsRepository.getGlobalMode();
    if (modeResult is Failure<PdfRetentionMode>) {
      return Failure(modeResult.error);
    }
    final globalMode = (modeResult as Success<PdfRetentionMode>).value;
    final defaultRetain = PdfRetentionResolver.shouldRetain(
      globalMode: globalMode,
    );

    return Success((document: document, defaultRetainPdf: defaultRetain));
  }

  Future<Result<({IngestedPdfDocument document, ParsedReportDraft draft})>>
  runExtraction({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async {
    var effectiveDocument = document;
    final ocrWarnings = <String>[];

    final enricher = ocrDocumentEnricher;
    if (effectiveDocument.hasScannedPages && enricher != null) {
      final enriched = await enricher.enrichScannedPages(
        document: effectiveDocument,
        pdfBytes: pdfBytes,
      );
      if (enriched is Success<IngestedPdfDocument>) {
        effectiveDocument = enriched.value;
      } else if (enriched is Failure<IngestedPdfDocument>) {
        ocrWarnings.add(
          'Scanned page text recognition failed: ${enriched.error.message}',
        );
      }
    }

    final skipsScannedPages =
        effectiveDocument.hasScannedPages && !canReadScannedPages;

    final extracted = await parsingPipeline.extract(effectiveDocument);
    if (extracted is Failure<ParsedReportDraft>) {
      return Failure(
        skipsScannedPages
            ? const ParsingFailure(scannedPagesUnreadableWarning)
            : extracted.error,
      );
    }
    final kb = await _loadKnowledgeBase();
    final bundle = await _loadMlBundle();
    final draft = await _finalizeDraft(
      document: effectiveDocument,
      rawDraft: (extracted as Success<ParsedReportDraft>).value,
      kb: kb,
      skipsScannedPages: skipsScannedPages,
      ocrWarnings: ocrWarnings,
      mlBundle: bundle,
    );

    return Success((document: effectiveDocument, draft: draft));
  }

  /// Runs OCR (when available) plus deterministic extractors (learned
  /// templates and heuristics), remembered ranges, sectioning, deterministic
  /// matching, and unit auditing. Returns the pages that still qualify for AI
  /// refinement when an AI extractor is ready.
  Future<Result<FastPassResult>> runFastPass({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async {
    final sw = Stopwatch()..start();
    var effectiveDocument = document;
    final ocrWarnings = <String>[];

    final enricher = ocrDocumentEnricher;
    if (effectiveDocument.hasScannedPages && enricher != null) {
      final enriched = await enricher.enrichScannedPages(
        document: effectiveDocument,
        pdfBytes: pdfBytes,
      );
      if (enriched is Success<IngestedPdfDocument>) {
        effectiveDocument = enriched.value;
      } else if (enriched is Failure<IngestedPdfDocument>) {
        ocrWarnings.add(
          'Scanned page text recognition failed: ${enriched.error.message}',
        );
      }
    }

    final skipsScannedPages =
        effectiveDocument.hasScannedPages && !canReadScannedPages;

    final nonAiExtractors = <ReportExtractor>[
      for (final e in parsingPipeline.extractors)
        if (!_isAiExtractor(e)) e,
    ];
    final bundle = await _loadMlBundle();
    final aiExtractor = await _firstReadyAiExtractor(
      allowLocalLlm: bundle == null,
    );

    final coveredPages = <int>{};
    final partialMatchedDrafts = <ParsedReportDraft>[];
    final partialWarnings = <String>[];
    final remainingExtractors = <ReportExtractor>[];

    for (final extractor in nonAiExtractors) {
      if (extractor is PartialPageExtractor && extractor.isAvailable) {
        try {
          final partialResult = await extractor.extractPartial(
            effectiveDocument,
          );
          if (partialResult is Success<PartialExtractionResult>) {
            final partial = partialResult.value;
            partialWarnings.addAll(partial.warnings);
            final matched = partial.matchedDraft;
            if (matched != null &&
                matched.observations.isNotEmpty &&
                matched.overallConfidence >=
                    parsingPipeline.minConfidenceThreshold) {
              partialMatchedDrafts.add(matched);
              final remainingSet = partial.remainingPageNumbers.toSet();
              for (final page in effectiveDocument.pages) {
                if (!remainingSet.contains(page.pageNumber)) {
                  coveredPages.add(page.pageNumber);
                }
              }
            }
          }
        } on Object catch (error) {
          partialWarnings.add('${extractor.extractorId} threw: $error');
        }
      } else {
        remainingExtractors.add(extractor);
      }
    }

    final uncoveredPages = [
      for (final page in effectiveDocument.pages)
        if (!coveredPages.contains(page.pageNumber)) page,
    ];

    ParsedReportDraft? baseDraft;
    if (uncoveredPages.isNotEmpty && remainingExtractors.isNotEmpty) {
      final uncoveredDoc = IngestedPdfDocument(
        fileName: effectiveDocument.fileName,
        sha256: effectiveDocument.sha256,
        sizeBytes: effectiveDocument.sizeBytes,
        pages: uncoveredPages,
      );
      final fastPipeline = ParsingPipeline(
        extractors: remainingExtractors,
        minConfidenceThreshold: parsingPipeline.minConfidenceThreshold,
      );
      final extracted = await fastPipeline.extract(uncoveredDoc);
      if (extracted is Success<ParsedReportDraft>) {
        baseDraft = extracted.value;
      } else if (extracted is Failure<ParsedReportDraft> &&
          partialMatchedDrafts.isEmpty &&
          aiExtractor == null) {
        return Failure(
          skipsScannedPages
              ? const ParsingFailure(scannedPagesUnreadableWarning)
              : extracted.error,
        );
      }
    }

    if (baseDraft == null &&
        partialMatchedDrafts.isEmpty &&
        aiExtractor == null) {
      return Failure(
        skipsScannedPages
            ? const ParsingFailure(scannedPagesUnreadableWarning)
            : const ParsingFailure('No readable lab results found in PDF.'),
      );
    }

    final fallbackTitle = LlmExtractionJsonParser.defaultTitleFromFileName(
      effectiveDocument.fileName,
    );
    final combinedObservations = <ExtractedObservationDraft>[
      for (final d in partialMatchedDrafts) ...d.observations,
      if (baseDraft != null) ...baseDraft.observations,
    ];
    final uniqueObservations = _dedupeIdsByPage(combinedObservations);
    final templateDraft = partialMatchedDrafts.isNotEmpty
        ? partialMatchedDrafts.first
        : null;
    final avgConfidence = uniqueObservations.isEmpty
        ? 0.0
        : uniqueObservations.fold<double>(0, (s, o) => s + o.confidence) /
              uniqueObservations.length;

    final mergedRaw = ParsedReportDraft(
      reportTitle:
          templateDraft?.reportTitle ?? baseDraft?.reportTitle ?? fallbackTitle,
      vendorName:
          templateDraft?.vendorName ?? baseDraft?.vendorName ?? 'Unknown Lab',
      reportDate: templateDraft?.reportDate ?? baseDraft?.reportDate,
      observations: uniqueObservations,
      strategyUsed:
          baseDraft?.strategyUsed ??
          templateDraft?.strategyUsed ??
          ExtractionStrategy.heuristic,
      overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
      warnings: [
        ...partialWarnings,
        for (final d in partialMatchedDrafts) ...d.warnings,
        if (baseDraft != null) ...baseDraft.warnings,
      ],
    );

    final kb = await _loadKnowledgeBase();
    var draft = await _finalizeDraft(
      document: effectiveDocument,
      rawDraft: mergedRaw,
      kb: kb,
      skipsScannedPages: skipsScannedPages,
      ocrWarnings: ocrWarnings,
      mlBundle: bundle,
    );

    final initialObsByPage = <int, List<ExtractedObservationDraft>>{};
    for (final obs in draft.observations) {
      initialObsByPage.putIfAbsent(obs.sourcePage, () => []).add(obs);
    }
    final duplicateSummaryPages = <int>{};
    if (effectiveDocument.pages.length > 1) {
      final summaryHeadingPages = {
        for (final page in effectiveDocument.pages)
          if (_hasAbnormalSummaryHeading(
            LlmExtractionJsonParser.extractPageText(page),
          ))
            page.pageNumber,
      };
      if (summaryHeadingPages.isNotEmpty) {
        final detailKeys = <String>{};
        for (final obs in draft.observations) {
          if (!summaryHeadingPages.contains(obs.sourcePage)) {
            detailKeys.add(_observationDedupKey(obs));
          }
        }
        if (detailKeys.isNotEmpty) {
          for (final pageNumber in summaryHeadingPages) {
            final pageObs = initialObsByPage[pageNumber] ?? const [];
            if (pageObs.isEmpty) {
              duplicateSummaryPages.add(pageNumber);
              continue;
            }
            final overlap = pageObs
                .where((o) => detailKeys.contains(_observationDedupKey(o)))
                .length;
            if (overlap * 2 >= pageObs.length) {
              duplicateSummaryPages.add(pageNumber);
            }
          }
          if (duplicateSummaryPages.isNotEmpty) {
            final keptObservations = [
              for (final obs in draft.observations)
                if (!(duplicateSummaryPages.contains(obs.sourcePage) &&
                    detailKeys.contains(_observationDedupKey(obs))))
                  obs,
            ];
            if (keptObservations.length != draft.observations.length) {
              final nextConfidence = keptObservations.isEmpty
                  ? 0.0
                  : keptObservations.fold<double>(
                          0,
                          (s, o) => s + o.confidence,
                        ) /
                        keptObservations.length;
              draft = draft.copyWith(
                observations: keptObservations,
                overallConfidence: double.parse(
                  nextConfidence.toStringAsFixed(3),
                ),
              );
            }
          }
        }
      }
    }

    final obsByPage = <int, List<ExtractedObservationDraft>>{};
    for (final obs in draft.observations) {
      obsByPage.putIfAbsent(obs.sourcePage, () => []).add(obs);
    }
    final fastPassPages = obsByPage.keys.toSet();
    final resultCandidatePages = <int>[];
    final otherCandidatePages = <int>[];
    if (aiExtractor != null) {
      for (final page in effectiveDocument.pages) {
        if (coveredPages.contains(page.pageNumber) ||
            duplicateSummaryPages.contains(page.pageNumber)) {
          continue;
        }
        final text = LlmExtractionJsonParser.extractPageText(page);
        if (text.isEmpty) continue;
        if (fastPassPages.contains(page.pageNumber)) {
          if (!_isPageCleanFromFastPass(
            page,
            obsByPage[page.pageNumber] ?? const [],
          )) {
            resultCandidatePages.add(page.pageNumber);
          }
        } else if (_pageMayContainObservations(text)) {
          otherCandidatePages.add(page.pageNumber);
        }
      }
    }
    final aiCandidatePages = [...resultCandidatePages, ...otherCandidatePages];
    sw.stop();
    logMl('fast_pass', {
      'pages': effectiveDocument.pages.length,
      'rows': draft.observations.length,
      'ai_candidate_pages': aiCandidatePages.length,
      'bundle_active': bundle != null,
      'ms': sw.elapsedMilliseconds,
    });

    return Success(
      FastPassResult(
        document: effectiveDocument,
        draft: draft,
        aiCandidatePageNumbers: aiCandidatePages,
      ),
    );
  }

  /// Refines [aiCandidatePageNumbers] one page at a time using the first ready
  /// AI extractor, keeping fast-pass results on any page that fails or is
  /// skipped, then ranks pending match suggestions.
  Future<ParsedReportDraft> refineDraftWithAi({
    required IngestedPdfDocument document,
    required ParsedReportDraft initialDraft,
    required List<int> aiCandidatePageNumbers,
    required LlmCancelToken cancelToken,
    required void Function(
      ParsedReportDraft draft,
      ImportProcessingProgress progress,
    )
    onProgress,
  }) async {
    var currentDraft = initialDraft;
    final kb = await _loadKnowledgeBase();
    final bundle = await _loadMlBundle();
    final completedPages = <int>{};
    final failedPages = <int>{};
    final aiExtractor = await _firstReadyAiExtractor(
      allowLocalLlm: bundle == null,
    );

    ImportProcessingProgress buildProgress({
      required ImportProcessingPhase phase,
      int? currentAiPage,
    }) {
      var verified = 0;
      var refined = 0;
      var added = 0;
      for (final obs in currentDraft.observations) {
        switch (obs.aiRefinementStatus) {
          case AiRefinementStatus.aiVerified:
            verified++;
          case AiRefinementStatus.aiRefined:
            refined++;
          case AiRefinementStatus.foundByAi:
            added++;
          case AiRefinementStatus.fastPass:
            break;
        }
      }
      return ImportProcessingProgress(
        phase: phase,
        totalPages: document.pages.length,
        aiTargetPages: aiCandidatePageNumbers,
        aiCompletedPages: Set.unmodifiable(completedPages),
        currentAiPage: currentAiPage,
        verifiedCount: verified,
        refinedCount: refined,
        addedCount: added,
        failedPages: Set.unmodifiable(failedPages),
      );
    }

    if (aiExtractor != null && aiCandidatePageNumbers.isNotEmpty) {
      final pageByNumber = {for (final p in document.pages) p.pageNumber: p};
      final fallbackTitle = LlmExtractionJsonParser.defaultTitleFromFileName(
        document.fileName,
      );

      for (final pageNumber in aiCandidatePageNumbers) {
        if (cancelToken.isCancelled) return currentDraft;
        final page = pageByNumber[pageNumber];
        if (page == null) {
          completedPages.add(pageNumber);
          continue;
        }

        onProgress(
          currentDraft,
          buildProgress(
            phase: ImportProcessingPhase.refiningWithAi,
            currentAiPage: pageNumber,
          ),
        );

        final pageResult = await _extractSinglePageWithAi(
          extractor: aiExtractor,
          document: document,
          page: page,
          idOffset: currentDraft.observations.length,
        );

        if (cancelToken.isCancelled) return currentDraft;

        if (pageResult is Failure<LlmPageExtractionOutput>) {
          final error = pageResult.error;
          if (error is CancelledFailure) return currentDraft;
          if (error is PlatformFailure ||
              error is AuthFailure ||
              error is NetworkFailure ||
              error is ValidationFailure) {
            for (final remainingPage in aiCandidatePageNumbers) {
              if (!completedPages.contains(remainingPage)) {
                failedPages.add(remainingPage);
                completedPages.add(remainingPage);
              }
            }
            currentDraft = currentDraft.copyWith(
              warnings: _dedupeWarnings([
                ...currentDraft.warnings,
                'AI refinement stopped (${error.message}) — showing fast-pass results.',
              ]),
            );
            onProgress(
              currentDraft,
              buildProgress(phase: ImportProcessingPhase.refiningWithAi),
            );
            break;
          }
          failedPages.add(pageNumber);
          completedPages.add(pageNumber);
          currentDraft = currentDraft.copyWith(
            warnings: _dedupeWarnings([
              ...currentDraft.warnings,
              'AI couldn\'t finish page $pageNumber — showing fast-pass results for that page.',
            ]),
          );
          onProgress(
            currentDraft,
            buildProgress(phase: ImportProcessingPhase.refiningWithAi),
          );
          continue;
        }

        final output = (pageResult as Success<LlmPageExtractionOutput>).value;
        if (!output.llmSucceeded) {
          failedPages.add(pageNumber);
          completedPages.add(pageNumber);
          currentDraft = currentDraft.copyWith(
            warnings: _dedupeWarnings([
              ...currentDraft.warnings,
              'AI couldn\'t finish page $pageNumber — showing fast-pass results for that page.',
            ]),
          );
          onProgress(
            currentDraft,
            buildProgress(phase: ImportProcessingPhase.refiningWithAi),
          );
          continue;
        }

        final updatedTitle =
            (currentDraft.reportTitle == fallbackTitle &&
                output.reportTitle != null)
            ? output.reportTitle!
            : currentDraft.reportTitle;
        final updatedVendor =
            (currentDraft.vendorName == 'Unknown Lab' &&
                output.vendorName != null)
            ? output.vendorName!
            : currentDraft.vendorName;
        final updatedDate = currentDraft.reportDate ?? output.reportDate;

        if (output.observations.isEmpty) {
          currentDraft = currentDraft.copyWith(
            reportTitle: updatedTitle,
            vendorName: updatedVendor,
            reportDate: updatedDate,
          );
          completedPages.add(pageNumber);
          onProgress(
            currentDraft,
            buildProgress(phase: ImportProcessingPhase.refiningWithAi),
          );
          continue;
        }

        final otherObservations = [
          for (final obs in currentDraft.observations)
            if (obs.sourcePage != pageNumber) obs,
        ];
        final mergedObservations = _dedupeIdsByPage([
          ...otherObservations,
          ...output.observations,
        ]);
        final avgConfidence = mergedObservations.isEmpty
            ? 0.0
            : mergedObservations.fold<double>(0, (s, o) => s + o.confidence) /
                  mergedObservations.length;
        final hasAiStatus = output.observations.any(
          (o) => o.aiRefinementStatus != AiRefinementStatus.fastPass,
        );

        final rawUpdated = currentDraft.copyWith(
          reportTitle: updatedTitle,
          vendorName: updatedVendor,
          reportDate: updatedDate,
          observations: mergedObservations,
          strategyUsed: hasAiStatus
              ? aiExtractor.strategy
              : currentDraft.strategyUsed,
          overallConfidence: double.parse(avgConfidence.toStringAsFixed(3)),
          warnings: _dedupeWarnings([
            ...currentDraft.warnings,
            ...output.warnings,
          ]),
        );

        currentDraft = await _finalizeDraft(
          document: document,
          rawDraft: rawUpdated,
          kb: kb,
          skipsScannedPages: false,
          ocrWarnings: const [],
          mlBundle: bundle,
        );
        completedPages.add(pageNumber);
        onProgress(
          currentDraft,
          buildProgress(phase: ImportProcessingPhase.refiningWithAi),
        );
      }
    }

    if (cancelToken.isCancelled) return currentDraft;

    if (currentDraft.observations.any((o) => o.matchPending)) {
      onProgress(
        currentDraft,
        buildProgress(phase: ImportProcessingPhase.rankingMatches),
      );
      var answers = const <String, List<MatchCandidate>>{};
      try {
        answers = await suggestMatchesWithAi(currentDraft);
      } on Object {
        answers = const {};
      }
      if (cancelToken.isCancelled) return currentDraft;
      currentDraft = currentDraft.copyWith(
        observations: [
          for (final obs in currentDraft.observations)
            if (obs.matchPending)
              obs.copyWith(
                matchPending: false,
                matchSuggestions: answers[obs.id]?.isNotEmpty ?? false
                    ? answers[obs.id]
                    : obs.matchSuggestions,
                aiRanked: answers[obs.id]?.isNotEmpty ?? false,
              )
            else
              obs,
        ],
      );
    }

    return currentDraft;
  }

  static final RegExp _digitRegex = RegExp(r'\d');
  static final RegExp _wordSplitRegex = RegExp(r'[^A-Za-z0-9+]+');
  static final RegExp _columnSplitRegex = RegExp(r'\s{2,}|\t|\|');
  static final RegExp _pureNumberRegex = RegExp(r'^[+-]?\d+(?:\.\d+)?$');
  static final RegExp _abnormalSummaryHeadingRegex = RegExp(
    r'\b(tests?\s+outside\s+reference\s+range|out[\s\-]+of[\s\-]+range\s+summary|'
    r'abnormal\s+results?\s+summary|summary\s+of\s+abnormal)\b',
    caseSensitive: false,
  );
  static final RegExp _availabilitySummaryRegex = RegExp(
    r'\b((report|test)\s+(availability|status)\s+summary|table\s+of\s+contents)\b',
    caseSensitive: false,
  );
  static final RegExp _conditionsHeadingRegex = RegExp(
    r'\b((conditions|terms)\s+(of\s+reporting|and\s+conditions))\b',
    caseSensitive: false,
  );
  static final RegExp _labValueHeaderWordRegex = RegExp(
    r'\b(value|result|results|observed)\b',
    caseSensitive: false,
  );
  static final RegExp _referenceContinuationRegex = RegExp(
    r'^(?:(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*$|'
    r'(?:male|female|adults?|children|infants?|pregnancy|newborn)\s*[:\-]|'
    r'(?:<=|<|>=|>|≤|≥)\s*-?\d|'
    r'-?\d+(?:\.\d+)?\s*(?:-|–|—|\bto\b)\s*-?\d+(?:\.\d+)?\s*(?:\S.*)?$)',
    caseSensitive: false,
  );
  static final RegExp _tableStopRegex = RegExp(
    r'^(?:disclaimer|please\s+correlate|clinically\s+tested|~+)',
    caseSensitive: false,
  );
  static final RegExp _coverMetadataKeyRegex = RegExp(
    r'^(?:test\s+asked|report\s+status|barcode|home\s+collection|'
    r'processed\s+at|sample\s+type|sample\s+collected|sample\s+received|'
    r'report\s+released|referred\s+by|patient\s+name|name|date|age|sex|'
    r'gender|status|phone|tel|fax|email|address|labcode|sct|srt|rrt)\b',
    caseSensitive: false,
  );
  static final RegExp _coverNoiseLineRegex = RegExp(
    r'(?:test\s+asked|report\s+status|barcode|home\s+collection|'
    r'processed\s+at|sample\s+type|referred\s+by|patient\s+name|'
    r'years?\s+of|crore|\bstep\b|scan\s+qr|valid\s+for|\bnabl\b|'
    r'\b(?:office|flat|plot|door)\s+no\b|\b(?:first|second|third|ground)\s+floor\b|'
    r'\b(?:road|rd\.?,|street|avenue|lane|sector)\b|\bpo\s+|'
    r'\(\s*\d+\s*y\s*/\s*[mf]\s*\)|\b\d{6}\b|\b\d{7,}\b)',
    caseSensitive: false,
  );
  static final RegExp _inlineNumberUnitRegex = RegExp(
    r'(?:^|\s)[+-]?\d+(?:\.\d+)?\s*([A-Za-zµ%][A-Za-z0-9µ/\^.\[\]%]{0,16})(?=\s|$)',
  );

  static String _observationDedupKey(ExtractedObservationDraft obs) {
    final code = obs.canonicalCode;
    if (code != null && code.isNotEmpty) return code;
    return ReportTextUtils.normalizeLookupLabel(obs.rawLabel);
  }

  static bool _hasAbnormalSummaryHeading(String pageText) {
    final lower = pageText.toLowerCase();
    return _abnormalSummaryHeadingRegex.hasMatch(lower) ||
        (lower.contains('summary of the parameters') &&
            lower.contains('subsequent pages'));
  }

  static bool _hasMeasurementLine(List<String> lines) {
    for (final line in lines) {
      if (ReportTextUtils.isIgnoredNonDataLine(line) ||
          ReportTextUtils.isTableHeaderLine(line)) {
        continue;
      }
      for (final match in _inlineNumberUnitRegex.allMatches(line)) {
        final unit = match.group(1)!.trim();
        if (unit == '%') {
          if (line.split(_columnSplitRegex).length >= 2) return true;
          continue;
        }
        if (ReportTextUtils.looksLikeUnit(unit)) return true;
      }
      final colonIdx = line.indexOf(':');
      if (colonIdx > 0) {
        final label = line.substring(0, colonIdx).trim();
        final value = line.substring(colonIdx + 1).trim();
        if (ReportTextUtils.isValidLabel(label) &&
            !_coverMetadataKeyRegex.hasMatch(label) &&
            value.isNotEmpty) {
          final stripped = ReportTextUtils.stripAbnormalFlag(value);
          if (ReportTextUtils.isStatusText(stripped) ||
              _pureNumberRegex.hasMatch(stripped)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  static bool _isPageCleanFromFastPass(
    IngestedPdfPage page,
    List<ExtractedObservationDraft> pageObs,
  ) {
    if (page.isLikelyScanned || pageObs.isEmpty) return false;
    final lines = SpatialPageTextFormatter.formatPageLines(page);
    final headerIdx = lines.indexWhere(ReportTextUtils.isTableHeaderLine);
    if (headerIdx < 0) return false;

    for (final obs in pageObs) {
      if (obs.confidence < 0.85 || obs.needsReview || obs.matchPending) {
        return false;
      }
      if (obs.canonicalCode == null || obs.canonicalCode!.isEmpty) return false;
      final hasUnit = obs.unit != null && obs.unit!.trim().isNotEmpty;
      final hasText = obs.textValue != null && obs.textValue!.trim().isNotEmpty;
      if (!hasUnit && !hasText) return false;
      final hasRange =
          obs.refLow != null ||
          obs.refHigh != null ||
          (obs.rawReferenceText != null &&
              obs.rawReferenceText!.trim().isNotEmpty);
      if (!hasRange) return false;
    }

    final parsedSnippets = {
      for (final obs in pageObs)
        if (obs.sourceSnippet != null) obs.sourceSnippet!.trim(),
    };
    var skippingProse = false;
    for (var i = headerIdx + 1; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) continue;
      if (_tableStopRegex.hasMatch(trimmed)) break;
      if (ReportTextUtils.isIgnoredNonDataLine(trimmed)) continue;
      if (parsedSnippets.contains(trimmed) ||
          ReportTextUtils.isTableHeaderLine(trimmed)) {
        skippingProse = false;
        continue;
      }
      if (LlmExtractionJsonParser.isNarrativeBoundaryLine(trimmed)) {
        skippingProse = true;
        continue;
      }
      if (skippingProse) {
        if (LlmExtractionJsonParser.looksLikeMeasurementRow(trimmed)) {
          return false;
        }
        continue;
      }
      if (_referenceContinuationRegex.hasMatch(trimmed)) continue;
      final cells = trimmed
          .split(_columnSplitRegex)
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .toList();
      if (cells.length < 2 || !ReportTextUtils.isValidLabel(cells.first)) {
        continue;
      }
      for (var c = 1; c < cells.length; c++) {
        final token = ReportTextUtils.stripAbnormalFlag(cells[c]);
        if (token.isEmpty) continue;
        if (ReportTextUtils.isStatusText(token) ||
            _pureNumberRegex.hasMatch(token)) {
          return false;
        }
        final numMatch = ReportTextUtils.numberPrefixRegex.firstMatch(token);
        if (numMatch != null) {
          final trailing = ReportTextUtils.stripAbnormalFlag(
            (numMatch.group(2) ?? '').trim(),
          );
          if (trailing.isNotEmpty && ReportTextUtils.looksLikeUnit(trailing)) {
            return false;
          }
        }
      }
    }
    return true;
  }

  static bool _pageMayContainObservations(String pageText) {
    final hasDigits = _digitRegex.hasMatch(pageText);
    var hasStatusToken = false;
    if (!hasDigits) {
      for (final token in pageText.split(_wordSplitRegex)) {
        if (token.isNotEmpty && ReportTextUtils.isStatusText(token)) {
          hasStatusToken = true;
          break;
        }
      }
      if (!hasStatusToken) return false;
    }

    final lines = pageText
        .split(RegExp(r'\r?\n'))
        .map((ln) => ln.trim())
        .where((ln) => ln.isNotEmpty)
        .toList();
    final hasLabValueHeader = lines.any(
      (ln) =>
          ReportTextUtils.isTableHeaderLine(ln) &&
          _labValueHeaderWordRegex.hasMatch(ln),
    );
    final hasMeasurement = _hasMeasurementLine(lines);
    if (hasLabValueHeader || hasMeasurement) return true;

    final lower = pageText.toLowerCase();
    if (_availabilitySummaryRegex.hasMatch(lower) ||
        (lower.contains('test details') && lower.contains('report status'))) {
      return false;
    }
    if (_conditionsHeadingRegex.hasMatch(lower) ||
        (lower.contains('explanations') && lower.contains('suggestions'))) {
      return false;
    }

    if (hasDigits) {
      final allDigitLinesAreCoverOrMeta = lines
          .where(_digitRegex.hasMatch)
          .every(
            (ln) =>
                ReportTextUtils.isIgnoredNonDataLine(ln) ||
                ReportTextUtils.pageFooterRegex.hasMatch(ln) ||
                _coverMetadataKeyRegex.hasMatch(ln) ||
                _coverNoiseLineRegex.hasMatch(ln) ||
                ReportTextUtils.parseDateFromText(ln) != null,
          );
      if (allDigitLinesAreCoverOrMeta && !hasStatusToken) return false;
    }

    return true;
  }

  Future<ParsedReportDraft> _finalizeDraft({
    required IngestedPdfDocument document,
    required ParsedReportDraft rawDraft,
    required LoincKnowledgeBase? kb,
    required bool skipsScannedPages,
    required List<String> ocrWarnings,
    LoadedMlBundle? mlBundle,
  }) async {
    final withRanges = await layoutTemplateLearner.applyRememberedRanges(
      document: document,
      draft: rawDraft,
      reason: rememberedRangeReason,
    );
    final sectioned = _applySections(withRanges, document, kb);
    final matched = await _applyMatching(sectioned, kb, mlBundle: mlBundle);
    var audited = _auditDraftUnits(matched.draft);
    if (mlBundle != null) {
      final gateSw = Stopwatch()..start();
      final gated = AcceptGateScorer.apply(
        draft: audited,
        acceptGate: mlBundle.acceptGate,
        loincMetaById: matched.loincMetaById,
      );
      gateSw.stop();
      logMl('accept_gate', {
        'rows': gated.draft.observations.length,
        'auto_accepted': gated.autoAccepted,
        'needs_review': gated.needsReview,
        'threshold': mlBundle.acceptGate.acceptThreshold,
        'ms': gateSw.elapsedMilliseconds,
      });
      audited = gated.draft;
    }
    final extractorWarnings = skipsScannedPages
        ? audited.warnings
              .where((w) => w != scannedPagesIncompleteTextWarning)
              .toList()
        : audited.warnings;
    final leadingWarnings = [
      if (skipsScannedPages) scannedPagesUnreadableWarning,
      ...ocrWarnings,
    ];
    return leadingWarnings.isEmpty
        ? audited
        : audited.copyWith(
            warnings: [...leadingWarnings, ...extractorWarnings],
          );
  }

  static bool _isAiExtractor(ReportExtractor extractor) =>
      extractor.strategy == ExtractionStrategy.localLlm ||
      extractor.strategy == ExtractionStrategy.byokLlm;

  Future<ReportExtractor?> _firstReadyAiExtractor({
    bool allowLocalLlm = true,
  }) async {
    for (final extractor in parsingPipeline.extractors) {
      if (!_isAiExtractor(extractor)) continue;
      if (!allowLocalLlm && extractor.strategy == ExtractionStrategy.localLlm) {
        continue;
      }
      if (extractor is LocalLlmExtractor) await extractor.ensureReady();
      final available = extractor is ByokLlmExtractor
          ? await extractor.ensureReady()
          : extractor.isAvailable;
      if (available) return extractor;
    }
    return null;
  }

  Future<Result<LlmPageExtractionOutput>> _extractSinglePageWithAi({
    required ReportExtractor extractor,
    required IngestedPdfDocument document,
    required IngestedPdfPage page,
    required int idOffset,
  }) async {
    try {
      if (extractor is LocalLlmExtractor) {
        return await extractor.extractPage(
          document,
          page,
          observationIdOffset: idOffset,
        );
      }
      if (extractor is ByokLlmExtractor) {
        return await extractor.extractPage(
          document,
          page,
          observationIdOffset: idOffset,
        );
      }
      final singlePageDoc = IngestedPdfDocument(
        fileName: document.fileName,
        sha256: document.sha256,
        sizeBytes: document.sizeBytes,
        pages: [page],
      );
      final extracted = await extractor.extract(singlePageDoc);
      if (extracted is Failure<ParsedReportDraft>) {
        return Failure(extracted.error);
      }
      final draft = (extracted as Success<ParsedReportDraft>).value;
      return Success((
        observations: [
          for (final obs in draft.observations)
            if (obs.sourcePage == page.pageNumber)
              obs.copyWith(
                aiRefinementStatus:
                    obs.aiRefinementStatus == AiRefinementStatus.fastPass
                    ? AiRefinementStatus.aiVerified
                    : obs.aiRefinementStatus,
              ),
        ],
        warnings: draft.warnings,
        reportTitle: draft.reportTitle,
        vendorName: draft.vendorName,
        reportDate: draft.reportDate,
        lastFailure: null,
        llmSucceeded: true,
      ));
    } on Object catch (error) {
      return Failure(
        ParsingFailure('Page ${page.pageNumber} AI extraction failed: $error'),
      );
    }
  }

  static List<ExtractedObservationDraft> _dedupeIdsByPage(
    List<ExtractedObservationDraft> observations,
  ) {
    final indexed = [
      for (var i = 0; i < observations.length; i++)
        (order: i, obs: observations[i]),
    ];
    indexed.sort((a, b) {
      final pageCmp = a.obs.sourcePage.compareTo(b.obs.sourcePage);
      return pageCmp != 0 ? pageCmp : a.order.compareTo(b.order);
    });
    final seenIds = <String>{};
    final result = <ExtractedObservationDraft>[];
    for (var i = 0; i < indexed.length; i++) {
      final obs = indexed[i].obs;
      if (seenIds.add(obs.id)) {
        result.add(obs);
      } else {
        final uniqueId = 'obs-p${obs.sourcePage}-${i + 1}';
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
            userConfirmed: obs.userConfirmed,
            sectionHeading: obs.sectionHeading,
            specimen: obs.specimen,
            printedFlag: obs.printedFlag,
            matchSuggestions: obs.matchSuggestions,
            automaticMatch: obs.automaticMatch,
            matchPending: obs.matchPending,
            aiRanked: obs.aiRanked,
            aiRefinementStatus: obs.aiRefinementStatus,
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
    return [
      for (final w in input)
        if (seen.add(w)) w,
    ];
  }

  /// Gives every row the specimen of its printed section and re-resolves rows
  /// whose catalog metric belongs to another specimen. In a report that mixes
  /// specimens, a row outside any section whose name LOINC knows for several
  /// specimens is flagged for review.
  ParsedReportDraft _applySections(
    ParsedReportDraft draft,
    IngestedPdfDocument document,
    LoincKnowledgeBase? knowledgeBase,
  ) {
    const classifier = SectionClassifier();
    final annotated = annotateSections(draft, document, classifier: classifier);
    final rows = [
      for (final obs in annotated.observations)
        obs.copyWith(
          specimen:
              classifier.classify(obs.sectionHeading)?.specimen ?? obs.specimen,
        ),
    ];
    final mixesSpecimens = rows.any(
      (obs) =>
          obs.specimen != Specimen.blood && obs.specimen != Specimen.unknown,
    );
    final kb = mixesSpecimens ? knowledgeBase : null;

    final updated = <ExtractedObservationDraft>[];
    for (final obs in rows) {
      var row = obs;
      final code = obs.canonicalCode;
      final current = code == null
          ? null
          : metricNormalizer.definitionForCode(code);
      final needsResolve =
          code == null ||
          (current != null &&
              !MetricNormalizer.matchesSpecimen(current, obs.specimen));
      if (needsResolve) {
        final resolved = metricNormalizer.resolveMetric(
          obs.rawLabel,
          specimen: obs.specimen,
        );
        row = resolved == null
            ? row.copyWith(clearCanonicalCode: true, clearCanonicalName: true)
            : row.copyWith(
                canonicalCode: resolved.loincCode,
                canonicalName: resolved.canonicalName,
              );
      }
      if (kb != null &&
          row.specimen == Specimen.unknown &&
          !row.reviewReasons.contains(specimenUnclearReason)) {
        final specimens = {
          for (final term in kb.exactMatches(row.rawLabel)) term.specimen,
        }.where((s) => s != Specimen.other && s != Specimen.unknown);
        if (specimens.length >= 2) {
          row = row.copyWith(
            needsReview: true,
            reviewReasons: [...row.reviewReasons, specimenUnclearReason],
          );
        }
      }
      updated.add(row);
    }
    return annotated.copyWith(observations: updated);
  }

  /// Runs the matching tiers on every row: matches set the row's code,
  /// suggestions wait for the user, and rows with several suggestions or
  /// nothing matched are marked for the AI tier when a model is ready and the
  /// hybrid ML bundle is not active.
  Future<({ParsedReportDraft draft, Map<String, LoincGateMeta> loincMetaById})>
  _applyMatching(
    ParsedReportDraft draft,
    LoincKnowledgeBase? kb, {
    LoadedMlBundle? mlBundle,
  }) async {
    final resolver = await _resolver(kb);
    final mlService = mlBundle?.loincService ?? await _loadHybridLoincService();
    final advisor = matchAdvisor;
    final aiReady =
        mlService == null && advisor != null && await advisor.isAvailable();
    final updated = <ExtractedObservationDraft>[];
    final keptSeparateIndices = <int>{};
    final loincMetaById = <String, LoincGateMeta>{};
    var aliasHits = 0;
    for (var i = 0; i < draft.observations.length; i++) {
      final obs = draft.observations[i];
      final isStatus = obs.numericValue == null;
      final outcome = resolver.resolve(
        label: obs.rawLabel,
        specimen: obs.specimen,
        unit: obs.unit,
        isStatus: isStatus,
      );
      final unclearSpecimen = obs.reviewReasons.contains(specimenUnclearReason);
      if (outcome is NoMatchOutcome && outcome.keptSeparate) {
        keptSeparateIndices.add(i);
      }
      if (outcome is MatchedOutcome ||
          (outcome is AutoMatchedOutcome && !unclearSpecimen)) {
        aliasHits++;
        loincMetaById[obs.id] = (isAlias: true, margin: 1.0);
      }
      updated.add(switch (outcome) {
        AutoMatchedOutcome(:final candidates) when unclearSpecimen =>
          obs.copyWith(
            matchSuggestions: candidates,
            matchPending: aiReady && candidates.length > 1,
          ),
        MatchedOutcome(:final candidate) => obs.copyWith(
          canonicalCode: candidate.code,
          canonicalName: candidate.name,
        ),
        AutoMatchedOutcome(:final candidates) => obs.copyWith(
          canonicalCode: candidates.first.code,
          canonicalName: candidates.first.name,
          automaticMatch: candidates,
        ),
        SuggestedOutcome(:final candidates) => obs.copyWith(
          matchSuggestions: candidates,
          matchPending: aiReady && candidates.length > 1,
        ),
        NoMatchOutcome(keptSeparate: true) => obs.copyWith(
          clearCanonicalCode: true,
          clearCanonicalName: true,
        ),
        NoMatchOutcome() =>
          aiReady &&
                  obs.canonicalCode == null &&
                  resolver
                      .aiCandidates(
                        label: obs.rawLabel,
                        specimen: obs.specimen,
                        unit: obs.unit,
                        isStatus: isStatus,
                      )
                      .isNotEmpty
              ? obs.copyWith(matchPending: true)
              : obs,
      });
    }

    final mlCandidateIndices = [
      for (var i = 0; i < updated.length; i++)
        if (updated[i].canonicalCode == null &&
            !keptSeparateIndices.contains(i))
          i,
    ];
    if (mlService != null) {
      final sw = Stopwatch()..start();
      var autoMatched = 0;
      var suggested = 0;
      if (mlCandidateIndices.isNotEmpty) {
        List<HybridLoincMatchResult>? mlResults;
        try {
          mlResults = await mlService.matchBatch([
            for (final idx in mlCandidateIndices) updated[idx],
          ]);
        } on Object {
          mlResults = null;
        }
        if (mlResults != null) {
          for (var k = 0; k < mlCandidateIndices.length; k++) {
            final idx = mlCandidateIndices[k];
            final obs = updated[idx];
            final ml = mlResults[k];
            final isAlias = ml.tier == 'alias';
            if (isAlias) aliasHits++;
            loincMetaById[obs.id] = (isAlias: isAlias, margin: ml.margin);
            if (ml.top3Codes.isEmpty) continue;
            final candidates = <MatchCandidate>[
              for (final code in ml.top3Codes)
                _matchCandidateForLoinc(code, kb: kb, index: mlService.index),
            ];
            final unclearSpecimen = obs.reviewReasons.contains(
              specimenUnclearReason,
            );
            if (!unclearSpecimen && ml.margin >= _hybridAutoMatchMargin) {
              autoMatched++;
              updated[idx] = obs.copyWith(
                canonicalCode: candidates.first.code,
                canonicalName: candidates.first.name,
                automaticMatch: candidates,
                matchSuggestions: const [],
                matchPending: false,
              );
            } else {
              suggested++;
              final seen = <String>{};
              final merged = <MatchCandidate>[
                for (final c in [...candidates, ...obs.matchSuggestions])
                  if (seen.add(c.code)) c,
              ].take(MetricResolver.maxSuggestions).toList();
              updated[idx] = obs.copyWith(
                matchSuggestions: merged,
                matchPending: false,
                aiRanked: true,
              );
            }
          }
        }
      }
      sw.stop();
      logMl('loinc_match', {
        'rows': updated.length,
        'ml_candidates': mlCandidateIndices.length,
        'alias_hits': aliasHits,
        'auto_matched': autoMatched,
        'suggested': suggested,
        'ms': sw.elapsedMilliseconds,
      });
    }
    return (
      draft: draft.copyWith(observations: updated),
      loincMetaById: loincMetaById,
    );
  }

  Future<LoadedMlBundle?> _loadMlBundle() async {
    final load = mlBundle;
    if (load == null) return null;
    try {
      return await load();
    } on Object {
      return null;
    }
  }

  Future<HybridLoincService?> _loadHybridLoincService() async {
    final load = hybridLoincService;
    if (load == null) return null;
    try {
      return await load();
    } on Object {
      return null;
    }
  }

  MatchCandidate _matchCandidateForLoinc(
    String code, {
    required LoincKnowledgeBase? kb,
    required LoincInt8Index index,
  }) {
    final def = metricNormalizer.definitionForCode(code);
    final kbTerm = kb?.byCode(code);
    final idxRec = index.recordForCode(code);
    final name =
        def?.canonicalName ??
        (kbTerm != null && kbTerm.component.isNotEmpty
            ? kbTerm.component
            : null) ??
        (idxRec != null && idxRec.component.isNotEmpty
            ? idxRec.component
            : code);
    return MatchCandidate(
      code: code,
      name: name,
      tier: MatchTier.loinc,
      panelName: def?.panelName,
    );
  }

  /// Asks the AI tier to rank the candidates of the rows marked pending in
  /// [draft]. Every pending row id is in the result, mapped to its chips in
  /// the AI's order, or to an empty list when the AI gave no answer.
  ///
  /// A row with suggestions gets the AI's picks followed by the rest of its
  /// tier's candidates in resolver order. A row nothing matched gets only the
  /// AI's picks. Both are capped at [MetricResolver.maxSuggestions].
  Future<Map<String, List<MatchCandidate>>> suggestMatchesWithAi(
    ParsedReportDraft draft,
  ) async {
    final pending = [
      for (final obs in draft.observations)
        if (obs.matchPending) obs,
    ];
    if (pending.isEmpty) return const {};
    final advisor = matchAdvisor;
    final pools = <String, List<MatchCandidate>>{};
    var answers = const <String, List<MatchCandidate>>{};
    if (advisor != null) {
      final resolver = await _resolver(await _loadKnowledgeBase());
      final queries = <AiMatchQuery>[];
      for (final obs in pending) {
        final isStatus = obs.numericValue == null;
        final outcome = resolver.resolve(
          label: obs.rawLabel,
          specimen: obs.specimen,
          unit: obs.unit,
          isStatus: isStatus,
        );
        final candidates = switch (outcome) {
          SuggestedOutcome(:final pool) ||
          AutoMatchedOutcome(:final pool) => pools[obs.id] = pool,
          NoMatchOutcome(keptSeparate: false) => resolver.aiCandidates(
            label: obs.rawLabel,
            specimen: obs.specimen,
            unit: obs.unit,
            isStatus: isStatus,
          ),
          _ => const <MatchCandidate>[],
        };
        queries.add(
          AiMatchQuery(
            rowId: obs.id,
            label: obs.rawLabel,
            specimen: obs.specimen,
            unit: obs.unit,
            candidates: candidates,
          ),
        );
      }
      answers = await advisor.rank(queries);
    }
    return {
      for (final obs in pending)
        obs.id: _chips(answers[obs.id] ?? const [], pools[obs.id]),
    };
  }

  static List<MatchCandidate> _chips(
    List<MatchCandidate> ranked,
    List<MatchCandidate>? pool,
  ) {
    if (ranked.isEmpty) return const [];
    final picked = {for (final c in ranked) c.code};
    return [
      ...ranked,
      for (final c in pool ?? const <MatchCandidate>[])
        if (!picked.contains(c.code)) c,
    ].take(MetricResolver.maxSuggestions).toList();
  }

  Future<MetricResolver> _resolver(LoincKnowledgeBase? kb) async {
    return MetricResolver(normalizer: metricNormalizer, knowledgeBase: kb);
  }

  Future<LoincKnowledgeBase?> _loadKnowledgeBase() async {
    final load = knowledgeBase;
    if (load == null) return null;
    try {
      return await load();
    } on Object {
      return null;
    }
  }

  ParsedReportDraft _auditDraftUnits(ParsedReportDraft draft) {
    var changed = false;
    final updatedObservations = <ExtractedObservationDraft>[];

    for (final obs in draft.observations) {
      if (obs.numericValue == null) {
        updatedObservations.add(obs);
        continue;
      }

      final def =
          (obs.canonicalCode != null
              ? metricNormalizer.definitionForCode(obs.canonicalCode!)
              : null) ??
          metricNormalizer.resolveMetric(obs.rawLabel, specimen: obs.specimen);
      if (def == null) {
        updatedObservations.add(obs);
        continue;
      }

      final rawUnit = obs.unit?.trim() ?? '';
      if (rawUnit.isEmpty) {
        final inferred = metricNormalizer.inferMissingUnit(
          definition: def,
          value: obs.numericValue!,
          refLow: obs.refLow,
          refHigh: obs.refHigh,
        );
        final reasons = List<String>.from(obs.reviewReasons);
        if (!inferred.ambiguous && inferred.inferredUnit != null) {
          final reason =
              'Unit inferred as ${inferred.inferredUnit} — please verify';
          if (!reasons.contains(reason)) {
            reasons.add(reason);
          }
          updatedObservations.add(
            obs.copyWith(
              unit: inferred.inferredUnit,
              needsReview: true,
              reviewReasons: reasons,
            ),
          );
          changed = true;
        } else {
          final hasMissingUnitReason = reasons.any(
            (r) => r.toLowerCase().contains('missing unit'),
          );
          if (!hasMissingUnitReason) {
            reasons.add(
              'Missing unit — choose ${inferred.candidateUnits.join(' or ')}',
            );
          }
          updatedObservations.add(
            obs.copyWith(
              clearUnit: true,
              needsReview: true,
              reviewReasons: reasons,
            ),
          );
          changed = true;
        }
        continue;
      }

      final conversion = metricNormalizer.convertValue(
        loincCode: def.loincCode,
        value: obs.numericValue!,
        fromUnit: rawUnit,
        toUnit: def.canonicalUnit,
      );
      if (conversion is Failure<double>) {
        final reasons = List<String>.from(obs.reviewReasons);
        final reason =
            'Unrecognized unit "$rawUnit" — won\'t plot on trend charts';
        if (!reasons.contains(reason)) {
          reasons.add(reason);
        }
        updatedObservations.add(
          obs.copyWith(needsReview: true, reviewReasons: reasons),
        );
        changed = true;
        continue;
      }

      if (!def.supportedUnits.contains(UnitNormalizer.canonicalize(rawUnit))) {
        final reasons = List<String>.from(obs.reviewReasons);
        final reason = def.isPossible((conversion as Success<double>).value)
            ? 'Unusual unit "$rawUnit" for ${def.canonicalName} — check the value'
            : 'Unusual unit "$rawUnit" for ${def.canonicalName} gives an '
                  'impossible value — won\'t plot until the unit is fixed';
        if (!reasons.contains(reason)) reasons.add(reason);
        updatedObservations.add(
          obs.copyWith(needsReview: true, reviewReasons: reasons),
        );
        changed = true;
        continue;
      }

      updatedObservations.add(obs);
    }

    if (!changed) return draft;
    return draft.copyWith(observations: updatedObservations);
  }

  Future<Result<PreparedPdfImport>> extractFromPdf({
    required PickedPdfFile file,
  }) async {
    final inspectedResult = await inspectDocument(file);
    if (inspectedResult
        is Failure<({IngestedPdfDocument document, bool defaultRetainPdf})>) {
      return Failure(inspectedResult.error);
    }
    final inspected =
        (inspectedResult
                as Success<
                  ({IngestedPdfDocument document, bool defaultRetainPdf})
                >)
            .value;

    final extractedResult = await runExtraction(
      document: inspected.document,
      pdfBytes: file.bytes,
    );
    if (extractedResult
        is Failure<({IngestedPdfDocument document, ParsedReportDraft draft})>) {
      return Failure(extractedResult.error);
    }
    final extracted =
        (extractedResult
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;

    return Success(
      PreparedPdfImport(
        fileName: file.fileName,
        pdfBytes: file.bytes,
        document: extracted.document,
        initialDraft: extracted.draft,
        defaultRetainPdf: inspected.defaultRetainPdf,
      ),
    );
  }

  ParsedReportDraft createManualDraft(
    IngestedPdfDocument document, {
    List<String> warnings = const [],
  }) {
    return ParsedReportDraft(
      reportTitle: LlmExtractionJsonParser.defaultTitleFromFileName(
        document.fileName,
      ),
      vendorName: '',
      observations: const [],
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 1.0,
      warnings: warnings,
    );
  }

  ExtractedObservationDraft applyUserEdit({
    required ObservationEditInput input,
    ExtractedObservationDraft? existing,
    required String id,
  }) {
    final sameLabel =
        existing != null && existing.rawLabel.trim() == input.rawLabel.trim();
    final edited = _normalizeObservationFields(
      id: id,
      rawLabel: input.rawLabel,
      numericValue: input.numericValue,
      textValue: input.textValue,
      unit: input.unit,
      refLow: input.refLow,
      refHigh: input.refHigh,
      rawReferenceText: input.rawReferenceText,
      confidence: 1.0,
      sourcePage: input.sourcePage < 1 ? 1 : input.sourcePage,
      sourceSnippet: existing?.sourceSnippet,
      sectionHeading: existing?.sectionHeading,
      specimen: existing?.specimen ?? Specimen.unknown,
      printedFlag:
          existing != null &&
              existing.numericValue == input.numericValue &&
              existing.textValue?.trim() == input.textValue?.trim()
          ? existing.printedFlag
          : null,
      matchedCode: sameLabel ? existing.canonicalCode : null,
      matchedName: sameLabel ? existing.canonicalName : null,
    );
    return sameLabel
        ? edited.copyWith(
            matchSuggestions: existing.matchSuggestions,
            automaticMatch: existing.automaticMatch,
            aiRanked: existing.aiRanked,
          )
        : edited;
  }

  /// The draft a layout template learns from: codes that a saved test name
  /// match or an automatic match supplies are left out, so removing the match also stops future
  /// reports from that lab joining it.
  ParsedReportDraft _withoutRuleCodes(ParsedReportDraft draft) {
    return draft.copyWith(
      observations: [
        for (final obs in draft.observations)
          _ruleSuppliesCode(obs) || _isAutomatic(obs)
              ? obs.copyWith(clearCanonicalCode: true, clearCanonicalName: true)
              : obs,
      ],
    );
  }

  bool _isAutomatic(ExtractedObservationDraft obs) =>
      obs.automaticMatch.isNotEmpty &&
      obs.automaticMatch.first.code == obs.canonicalCode;

  bool _ruleSuppliesCode(ExtractedObservationDraft obs) {
    final rule = metricNormalizer.matchRules.lookup(obs.rawLabel, obs.specimen);
    return rule?.decision == MatchDecision.accept &&
        rule?.targetCode == obs.canonicalCode;
  }

  ExtractedObservationDraft _normalizeObservationFields({
    required String id,
    required String rawLabel,
    required double? numericValue,
    required String? textValue,
    required String? unit,
    required double? refLow,
    required double? refHigh,
    required String? rawReferenceText,
    required double confidence,
    required int sourcePage,
    required String? sourceSnippet,
    String? sectionHeading,
    Specimen specimen = Specimen.unknown,
    String? printedFlag,
    String? matchedCode,
    String? matchedName,
  }) {
    final trimmedLabel = rawLabel.trim();
    final resolved = metricNormalizer.resolveMetric(
      trimmedLabel,
      specimen: specimen,
    );

    final trimmedUnit = unit?.trim();
    final canonicalUnit = trimmedUnit != null && trimmedUnit.isNotEmpty
        ? UnitNormalizer.canonicalize(trimmedUnit)
        : null;

    final trimmedRefText = rawReferenceText?.trim();
    final normalizedRefText =
        trimmedRefText != null && trimmedRefText.isNotEmpty
        ? trimmedRefText
        : null;

    var resolvedLow = refLow;
    var resolvedHigh = refHigh;
    if (resolvedLow == null &&
        resolvedHigh == null &&
        normalizedRefText != null) {
      final parsedRange = LlmExtractionJsonParser.parseReferenceRange(
        normalizedRefText,
      );
      if (parsedRange != null) {
        resolvedLow = parsedRange.low;
        resolvedHigh = parsedRange.high;
      }
    }

    final trimmedText = textValue?.trim();
    final normalizedText =
        numericValue == null && trimmedText != null && trimmedText.isNotEmpty
        ? trimmedText
        : null;

    return ExtractedObservationDraft(
      id: id,
      rawLabel: trimmedLabel,
      canonicalCode: matchedCode ?? resolved?.loincCode,
      canonicalName: matchedCode != null
          ? matchedName
          : resolved?.canonicalName,
      numericValue: numericValue,
      textValue: normalizedText,
      unit: canonicalUnit,
      refLow: resolvedLow,
      refHigh: resolvedHigh,
      rawReferenceText: normalizedRefText,
      confidence: confidence,
      sourcePage: sourcePage,
      sourceSnippet: sourceSnippet,
      needsReview: false,
      reviewReasons: const [],
      sectionHeading: sectionHeading,
      specimen: specimen,
      printedFlag: printedFlag,
    );
  }

  ObservationInterpretation? evaluateObservationInterpretation(
    ExtractedObservationDraft obs,
  ) {
    final interpretation = draftToFhirMapper.interpretDraft(obs);
    return interpretation == ObservationInterpretation.unknown
        ? null
        : interpretation;
  }

  Future<Result<RenderedPagePreview>> renderSourcePage({
    required Uint8List pdfBytes,
    required int pageNumber,
    int targetDpi = 150,
  }) {
    return pdfIngestionService.renderPreview(
      pdfBytes: pdfBytes,
      pageNumber: pageNumber,
      targetDpi: targetDpi,
    );
  }

  Future<Result<CommittedReportImport>> commitReviewedImport({
    required String patientId,
    required Uint8List pdfBytes,
    required IngestedPdfDocument document,
    required ParsedReportDraft reviewedDraft,
    required bool retainPdf,
    bool learnLayoutTemplate = true,
    String? reportId,
  }) async {
    if (patientId.trim().isEmpty) {
      return const Failure(
        ValidationFailure('Active profile is required before saving.'),
      );
    }

    final title = reviewedDraft.reportTitle.trim();
    if (title.isEmpty) {
      return const Failure(
        ValidationFailure('Please enter a report title before saving.'),
      );
    }

    if (reviewedDraft.observations.isEmpty) {
      return const Failure(
        ValidationFailure('Add at least one test result before saving.'),
      );
    }

    final normalizedObservations = <ExtractedObservationDraft>[];
    for (final obs in reviewedDraft.observations) {
      final label = obs.rawLabel.trim();
      if (label.isEmpty) {
        return const Failure(
          ValidationFailure('Every test result must have a name.'),
        );
      }
      if (!obs.hasValue) {
        return Failure(
          ValidationFailure(
            'Test result "$label" must have a numeric or text value.',
          ),
        );
      }

      normalizedObservations.add(
        _normalizeObservationFields(
          id: obs.id,
          rawLabel: label,
          numericValue: obs.numericValue,
          textValue: obs.textValue,
          unit: obs.unit,
          refLow: obs.refLow,
          refHigh: obs.refHigh,
          rawReferenceText: obs.rawReferenceText,
          confidence: obs.confidence,
          sourcePage: obs.sourcePage,
          sourceSnippet: obs.sourceSnippet,
          sectionHeading: obs.sectionHeading,
          specimen: obs.specimen,
          printedFlag: obs.printedFlag,
          matchedCode: obs.canonicalCode,
          matchedName: obs.canonicalName,
        ).copyWith(automaticMatch: obs.automaticMatch),
      );
    }

    final vendor = reviewedDraft.vendorName.trim().isEmpty
        ? 'Lab Report'
        : reviewedDraft.vendorName.trim();

    final normalizedDraft = reviewedDraft.copyWith(
      reportTitle: title,
      vendorName: vendor,
      observations: normalizedObservations,
    );

    final resolvedReportId = (reportId != null && reportId.trim().isNotEmpty)
        ? reportId.trim()
        : _generateReportId();

    final mapped = draftToFhirMapper.map(
      draft: normalizedDraft,
      patientId: patientId,
      reportId: resolvedReportId,
    );

    final committed = await pdfIngestionService.commitReportWithRetention(
      pdfBytes: pdfBytes,
      report: mapped.report,
      observations: mapped.observations,
      retainPdfOverride: retainPdf,
    );
    if (committed is Failure<FhirDiagnosticReport>) {
      return Failure(committed.error);
    }
    final savedReport = (committed as Success<FhirDiagnosticReport>).value;

    var templateLearned = false;
    String? learnedVendorName;
    String? learningWarning;

    if (learnLayoutTemplate) {
      final learned = await layoutTemplateLearner.learnFromConfirmedDraft(
        document: document,
        confirmedDraft: _withoutRuleCodes(normalizedDraft),
      );
      if (learned is Success<VendorLayoutTemplates>) {
        templateLearned = true;
        learnedVendorName = learned.value.vendorName;
      } else if (learned is Failure<VendorLayoutTemplates>) {
        learningWarning = learned.error.message;
      }
    }

    return Success(
      CommittedReportImport(
        report: savedReport,
        observationCount: mapped.observations.length,
        retainedPdf: savedReport.attachmentSha256 != null,
        templateLearned: templateLearned,
        learnedVendorName: learnedVendorName,
        templateLearningWarning: learningWarning,
      ),
    );
  }

  static String _generateReportId() {
    final micros = DateTime.now().toUtc().microsecondsSinceEpoch;
    final suffix = Random.secure()
        .nextInt(0x10000)
        .toRadixString(16)
        .padLeft(4, '0');
    return 'rep-$micros-$suffix';
  }
}
