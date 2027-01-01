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
import 'package:phr/features/import/domain/section_annotator.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:phr/features/parsing/domain/accept_gate_scorer.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/loinc_alias_fast_path.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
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
    PatientDemographics? patient,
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

    final extracted = await parsingPipeline.extract(
      effectiveDocument,
      patient: patient,
    );
    if (extracted is Failure<ParsedReportDraft>) {
      return Failure(
        skipsScannedPages
            ? const ParsingFailure(scannedPagesUnreadableWarning)
            : extracted.error,
      );
    }
    final (kb, bundle) = await (_loadKnowledgeBase(), _loadMlBundle()).wait;
    var draft = await _finalizeDraft(
      document: effectiveDocument,
      rawDraft: (extracted as Success<ParsedReportDraft>).value,
      kb: kb,
      skipsScannedPages: skipsScannedPages,
      ocrWarnings: ocrWarnings,
      mlBundle: bundle,
    );
    draft = _removeDuplicateAbnormalSummaryRows(effectiveDocument, draft);
    sw.stop();
    logMl('extract', {
      'pages': effectiveDocument.pages.length,
      'rows': draft.observations.length,
      'bundle_active': bundle != null,
      'ms': sw.elapsedMilliseconds,
    });

    return Success((document: effectiveDocument, draft: draft));
  }

  static final RegExp _abnormalSummaryHeadingRegex = RegExp(
    r'\b(tests?\s+outside\s+reference\s+range|out[\s\-]+of[\s\-]+range\s+summary|'
    r'abnormal\s+results?\s+summary|summary\s+of\s+abnormal)\b',
    caseSensitive: false,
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

  static Set<int> _summaryHeadingPages(IngestedPdfDocument document) => {
    for (final page in document.pages)
      if (_hasAbnormalSummaryHeading(
        SpatialPageTextFormatter.formatPageText(page),
      ))
        page.pageNumber,
  };

  static ParsedReportDraft _removeDuplicateAbnormalSummaryRows(
    IngestedPdfDocument document,
    ParsedReportDraft draft,
  ) {
    if (document.pages.length <= 1) return draft;
    final summaryHeadingPages = _summaryHeadingPages(document);
    if (summaryHeadingPages.isEmpty) return draft;

    final detailKeys = <String>{};
    final initialObsByPage = <int, List<ExtractedObservationDraft>>{};
    for (final obs in draft.observations) {
      initialObsByPage.putIfAbsent(obs.sourcePage, () => []).add(obs);
      if (!summaryHeadingPages.contains(obs.sourcePage)) {
        detailKeys.add(_observationDedupKey(obs));
      }
    }
    if (detailKeys.isEmpty) return draft;

    final duplicateSummaryPages = <int>{};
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
    if (duplicateSummaryPages.isEmpty) return draft;

    final keptObservations = [
      for (final obs in draft.observations)
        if (!(duplicateSummaryPages.contains(obs.sourcePage) &&
            detailKeys.contains(_observationDedupKey(obs))))
          obs,
    ];
    if (keptObservations.length == draft.observations.length) return draft;

    final nextConfidence = keptObservations.isEmpty
        ? 0.0
        : keptObservations.fold<double>(0, (s, o) => s + o.confidence) /
              keptObservations.length;
    return draft.copyWith(
      observations: keptObservations,
      overallConfidence: double.parse(nextConfidence.toStringAsFixed(3)),
    );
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
    final annotated = annotateSections(
      draft,
      document,
      classifier: classifier,
      skipCarryPages: _summaryHeadingPages(document),
    );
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

  /// Runs deterministic matching and (when active) the hybrid ML LOINC
  /// matcher on every row.
  Future<({ParsedReportDraft draft, Map<String, LoincGateMeta> loincMetaById})>
  _applyMatching(
    ParsedReportDraft draft,
    LoincKnowledgeBase? kb, {
    LoadedMlBundle? mlBundle,
  }) async {
    final resolver = await _resolver(kb);
    final mlService = mlBundle?.loincService ?? await _loadHybridLoincService();
    final updated = <ExtractedObservationDraft>[];
    final keptSeparateIndices = <int>{};
    final loincMetaById = <String, LoincGateMeta>{};
    var aliasHits = 0;
    final frameWatch = Stopwatch()..start();
    for (var i = 0; i < draft.observations.length; i++) {
      final obs = draft.observations[i];
      final isStatus = obs.numericValue == null;
      final unclearSpecimen = obs.reviewReasons.contains(specimenUnclearReason);
      final outcome = resolver.resolve(
        label: obs.rawLabel,
        specimen: obs.specimen,
        unit: obs.unit,
        isStatus: isStatus,
      );
      if (outcome is NoMatchOutcome && outcome.keptSeparate) {
        keptSeparateIndices.add(i);
        updated.add(
          obs.copyWith(clearCanonicalCode: true, clearCanonicalName: true),
        );
        continue;
      }
      final isRuleOrOverlay =
          outcome is MatchedOutcome &&
          (outcome.candidate.tier == MatchTier.rule ||
              outcome.candidate.tier == MatchTier.overlay);
      if (!isRuleOrOverlay &&
          !unclearSpecimen &&
          mlService != null &&
          mlService.enableAliasFastPath) {
        final fastCode = LoincAliasFastPath.resolve(
          label: obs.rawLabel,
          unit: obs.unit,
          specimen: obs.specimen,
        );
        final normUnit = obs.unit == null
            ? ''
            : LoincInt8Index.normalizeUnitToken(obs.unit!);
        final isMicroscopy = normUnit == '/hpf' || normUnit == '/lpf';
        final hasExactStatusLoinc =
            isStatus &&
            !isMicroscopy &&
            ((outcome is MatchedOutcome &&
                    outcome.candidate.tier == MatchTier.loinc) ||
                (outcome is AutoMatchedOutcome &&
                    outcome.candidate.tier == MatchTier.loinc));
        if (fastCode != null &&
            !hasExactStatusLoinc &&
            (mlService.index.codeToIndex.containsKey(fastCode) ||
                metricNormalizer.definitionForCode(fastCode) != null)) {
          final candidate = _matchCandidateForLoinc(
            fastCode,
            kb: kb,
            index: mlService.index,
          );
          aliasHits++;
          loincMetaById[obs.id] = (isAlias: true, margin: 1.0);
          updated.add(
            obs.copyWith(
              canonicalCode: candidate.code,
              canonicalName: candidate.name,
              automaticMatch: [candidate],
              matchSuggestions: const [],
            ),
          );
          continue;
        }
      }
      if (outcome is MatchedOutcome ||
          (outcome is AutoMatchedOutcome && !unclearSpecimen)) {
        aliasHits++;
        loincMetaById[obs.id] = (isAlias: true, margin: 1.0);
      }
      updated.add(switch (outcome) {
        AutoMatchedOutcome(:final candidates) when unclearSpecimen =>
          obs.copyWith(matchSuggestions: candidates),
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
        ),
        NoMatchOutcome(keptSeparate: true) => obs.copyWith(
          clearCanonicalCode: true,
          clearCanonicalName: true,
        ),
        NoMatchOutcome() => obs,
      });
      if (i + 1 < draft.observations.length &&
          frameWatch.elapsedMilliseconds >= 8) {
        await Future<void>.delayed(Duration.zero);
        frameWatch.reset();
      }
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
            if (!unclearSpecimen &&
                (isAlias || ml.margin >= _hybridAutoMatchMargin)) {
              autoMatched++;
              updated[idx] = obs.copyWith(
                canonicalCode: candidates.first.code,
                canonicalName: candidates.first.name,
                automaticMatch: candidates,
                matchSuggestions: const [],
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
        (kbTerm != null && kbTerm.longCommonName.isNotEmpty
            ? kbTerm.longCommonName
            : null) ??
        (kbTerm != null && kbTerm.shortName.isNotEmpty
            ? kbTerm.shortName
            : null) ??
        (idxRec != null && idxRec.longCommonName.isNotEmpty
            ? idxRec.longCommonName
            : null) ??
        (idxRec != null && idxRec.shortName.isNotEmpty
            ? idxRec.shortName
            : null) ??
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
    PatientDemographics? patient,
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
      patient: patient,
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
      reportTitle: ReportTextUtils.stemFromFileName(document.fileName),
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
      refAmbiguous:
          existing != null &&
          existing.refAmbiguous &&
          existing.rawReferenceText?.trim() == input.rawReferenceText?.trim(),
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
    bool refAmbiguous = false,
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
    final hasUnclearRange =
        refAmbiguous && resolvedLow == null && resolvedHigh == null;
    if (resolvedLow == null &&
        resolvedHigh == null &&
        !hasUnclearRange &&
        normalizedRefText != null) {
      final parsedRange = ReportTextUtils.parseReferenceRange(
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
      refAmbiguous: hasUnclearRange,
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
        ValidationFailure(
          'Active profile is required before saving.',
          code: AppFailureCode.importActiveProfileRequired,
        ),
      );
    }

    final title = reviewedDraft.reportTitle.trim();
    if (title.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Please enter a report title before saving.',
          code: AppFailureCode.importReportTitleRequired,
        ),
      );
    }

    final reportDate = reviewedDraft.reportDate;
    if (reportDate == null) {
      return const Failure(
        ValidationFailure(
          'Pick a report date to save.',
          code: AppFailureCode.importReportDateRequired,
        ),
      );
    }

    if (reviewedDraft.observations.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Add at least one test result before saving.',
          code: AppFailureCode.importAtLeastOneResult,
        ),
      );
    }

    final normalizedObservations = <ExtractedObservationDraft>[];
    for (final obs in reviewedDraft.observations) {
      final label = obs.rawLabel.trim();
      if (label.isEmpty) {
        return const Failure(
          ValidationFailure(
            'Every test result must have a name.',
            code: AppFailureCode.importTestNameRequired,
          ),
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
          refAmbiguous: obs.refAmbiguous,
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
      reportDate: reportDate,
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
