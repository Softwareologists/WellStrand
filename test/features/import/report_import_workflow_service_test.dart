import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/insight_slots.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/features/insights/domain/health_insights_service.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';
import 'package:phr/features/records/domain/records_models.dart';

import '../../support/explanation_overrides.dart';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/notifications/background_processing_service.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/metric_match_ai.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
import '../../support/quorbium_kb.dart';
import '../../support/test_pdf_engine.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late MetricNormalizer normalizer;
  late ReportImportWorkflowService workflow;
  late ReportImportWorkflowService Function(MetricMatchAiAdvisor advisor)
  withAdvisor;
  late ReportImportWorkflowService Function({
    MetricMatchAiAdvisor? advisor,
    LoincKnowledgeBase? kb,
  })
  withMatching;
  late ReportImportWorkflowService Function(LoincKnowledgeBase kb)
  withKnowledgeBase;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_import_wf_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'import_wf.db')),
        passphrase: 'import-wf-test-key',
        runInBackground: false,
      ),
    );
    final zstd = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(zstd);
    blobStore = AttachmentBlobStore(db, zstd);
    normalizer = MetricNormalizer();
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );

    final ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );
    const fingerprinter = LayoutFingerprinter();
    final learnedExtractor = LearnedTemplateExtractor(
      fingerprinter: fingerprinter,
      repository: templateRepo,
      normalizer: normalizer,
    );
    final heuristicExtractor = HeuristicReportExtractor(normalizer);

    ReportImportWorkflowService build({
      MetricMatchAiAdvisor? advisor,
      LoincKnowledgeBase? kb,
    }) => ReportImportWorkflowService(
      pdfIngestionService: ingestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [learnedExtractor, heuristicExtractor],
      ),
      draftToFhirMapper: DraftToFhirMapper(normalizer),
      layoutTemplateLearner: LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: templateRepo,
      ),
      retentionSettingsRepository: retentionRepo,
      metricNormalizer: normalizer,
      matchAdvisor: advisor,
      knowledgeBase: kb == null ? null : () async => kb,
    );
    workflow = build();
    withAdvisor = (advisor) => build(advisor: advisor);
    withKnowledgeBase = (kb) => build(kb: kb);
    withMatching = build;

    await fhirRepo.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Priya Sharma',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('keeps text-page results and says scanned pages were skipped when the build has no OCR', () async {
    final pdf = await _buildTextAndScannedPdf();

    final result = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'mixed.pdf', bytes: pdf),
    );

    expect(result, isA<Success<PreparedPdfImport>>());
    final draft = (result as Success<PreparedPdfImport>).value.initialDraft;
    expect(draft.observations, hasLength(1));
    expect(
      draft.warnings.first,
      ReportImportWorkflowService.scannedPagesUnreadableWarning,
    );
    expect(draft.warnings, isNot(contains(scannedPagesIncompleteTextWarning)));
  });

  test('reads scanned pages through OCR and omits the no-OCR warning when OCR is available', () async {
    final withOcr = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: workflow.parsingPipeline,
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: workflow.metricNormalizer,
      ocrDocumentEnricher: OcrDocumentEnricher(
        pdfEngine: TestPdfEngine(),
        ocrEngine: const _LabTextOcrEngine(),
      ),
    );
    final pdf = await _buildTextAndScannedPdf();

    final result = await withOcr.extractFromPdf(
      file: PickedPdfFile(fileName: 'mixed.pdf', bytes: pdf),
    );

    expect(result, isA<Success<PreparedPdfImport>>());
    final draft = (result as Success<PreparedPdfImport>).value.initialDraft;
    expect(draft.observations, hasLength(2));
    expect(
      draft.warnings,
      isNot(
        contains(ReportImportWorkflowService.scannedPagesUnreadableWarning),
      ),
    );
  });

  test('applies user edits to persisted FHIR records, learns vendor template, and matches second report via learned template', () async {
    final firstPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Diagnostics Lab',
      dateLine: 'Date: 2026-05-10',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 92 | mg/dL | 70 - 99',
        'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
      ],
    );

    final preparedResult = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'metro_may.pdf', bytes: firstPdf),
    );
    expect(preparedResult, isA<Success<PreparedPdfImport>>());
    final prepared = (preparedResult as Success<PreparedPdfImport>).value;
    expect(prepared.initialDraft.observations, hasLength(2));

    // Edit first observation (change value to 118 so it becomes High, and edit title).
    final firstObs = prepared.initialDraft.observations.first;
    final editedFirst = workflow.applyUserEdit(
      id: firstObs.id,
      existing: firstObs,
      input: const ObservationEditInput(
        rawLabel: 'Fasting Blood Sugar',
        numericValue: 118,
        unit: 'mg/dL',
        refLow: 70,
        refHigh: 99,
        rawReferenceText: '70 - 99',
        sourcePage: 1,
      ),
    );
    // Re-resolved LOINC should remain Fasting Glucose (2345-7) via FBS alias.
    expect(editedFirst.canonicalCode, equals('2345-7'));
    expect(editedFirst.confidence, equals(1.0));
    expect(editedFirst.needsReview, isFalse);

    final reviewedDraft = prepared.initialDraft.copyWith(
      reportTitle: 'May Blood Sugar & CBC',
      vendorName: 'Metro Diagnostics Lab',
      observations: [editedFirst, prepared.initialDraft.observations[1]],
    );

    final commitResult = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prepared.pdfBytes,
      document: prepared.document,
      reviewedDraft: reviewedDraft,
      retainPdf: true,
      learnLayoutTemplate: true,
    );
    expect(commitResult, isA<Success<CommittedReportImport>>());
    final committed = (commitResult as Success<CommittedReportImport>).value;
    expect(committed.retainedPdf, isTrue);
    expect(committed.templateLearned, isTrue);
    expect(committed.report.attachmentSha256, isNotNull);

    final loaded = await fhirRepo.getReportWithObservations(
      committed.report.id,
    );
    final reportAndObs = (loaded as Success<ReportWithObservations?>).value!;
    expect(reportAndObs.report.title, equals('May Blood Sugar & CBC'));
    expect(reportAndObs.observations, hasLength(2));

    final glucose = reportAndObs.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.normalizedValue, closeTo(118, 0.01));
    expect(glucose.interpretation, equals(ObservationInterpretation.high));

    // Second report with same layout should match LearnedTemplateExtractor fast-path.
    final secondPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Diagnostics Lab',
      dateLine: 'Date: 2026-06-12',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 88 | mg/dL | 70 - 99',
        'Hemoglobin | 13.9 | g/dL | 12.0 - 15.5',
      ],
    );
    final secondPrepared = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'metro_jun.pdf', bytes: secondPdf),
    );
    expect(secondPrepared, isA<Success<PreparedPdfImport>>());
    final secondDraft =
        (secondPrepared as Success<PreparedPdfImport>).value.initialDraft;
    expect(
      secondDraft.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
    expect(secondDraft.observations, hasLength(2));
  });

  test('a range typed for a lab test fills that test on the next report from the lab and asks for review', () async {
    IngestedPdfDocument thyrocareStyle(String iron) => IngestedPdfDocument(
      fileName: 'metro.pdf',
      sha256: 'metro-$iron',
      sizeBytes: 1,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: [
            'Metro Diagnostics Lab',
            'TEST NAME   TECHNOLOGY   VALUE   UNITS',
            'SODIUM   I.S.E - INDIRECT   141.24   mmol/L',
            'Bio. Ref. Interval. :',
            'Adults: 136-145 mmol/l',
            'IRON   PHOTOMETRY   $iron   ug/dL',
            'Bio. Ref. Interval. :',
            'Male : 65 - 175',
            'Female : 50 - 170',
          ].join('\n'),
          blocks: const [],
          isLikelyScanned: false,
        ),
      ],
    );
    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n'));
    Future<ParsedReportDraft> extract(IngestedPdfDocument document) async {
      final extracted = await workflow.runExtraction(
        document: document,
        pdfBytes: pdfBytes,
      );
      return (extracted
              as Success<
                ({IngestedPdfDocument document, ParsedReportDraft draft})
              >)
          .value
          .draft;
    }

    final firstDocument = thyrocareStyle('73');
    final first = await extract(firstDocument);
    expect(first.observations, hasLength(2));
    final iron = first.observations.last;
    expect(iron.rawLabel, startsWith('IRON'));
    expect((iron.refLow, iron.refHigh), (null, null));

    final typedIron = workflow.applyUserEdit(
      id: iron.id,
      existing: iron,
      input: ObservationEditInput(
        rawLabel: iron.rawLabel,
        numericValue: 73,
        unit: 'ug/dL',
        refLow: 65,
        refHigh: 175,
        rawReferenceText: '65 - 175',
        sourcePage: 1,
      ),
    );
    final committed = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: pdfBytes,
      document: firstDocument,
      reviewedDraft: first.copyWith(
        observations: [first.observations.first, typedIron],
      ),
      retainPdf: false,
    );
    expect(
      (committed as Success<CommittedReportImport>).value.templateLearned,
      isTrue,
    );

    final second = await extract(thyrocareStyle('81'));

    expect(second.strategyUsed, ExtractionStrategy.learnedTemplate);
    expect(second.observations.map((o) => o.rawLabel), ['SODIUM', 'IRON']);
    final sodium = second.observations.first;
    expect((sodium.refLow, sodium.refHigh), (136, 145));
    expect(sodium.needsReview, isFalse);
    final rememberedIron = second.observations.last;
    expect(rememberedIron.numericValue, 81);
    expect((rememberedIron.refLow, rememberedIron.refHigh), (65, 175));
    expect(rememberedIron.rawReferenceText, '65 - 175');
    expect(rememberedIron.needsReview, isTrue);
    expect(
      rememberedIron.reviewReasons,
      contains(ReportImportWorkflowService.rememberedRangeReason),
    );
  });

  test('respects per-import PDF retention overrides in both directions', () async {
    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Quest Diagnostics',
      dateLine: 'Date: 2026-07-01',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Hemoglobin | 14.1 | g/dL | 12.0 - 15.5',
      ],
    );

    // Global keepCompressed -> per-import retainPdf: false discards blob.
    await retentionRepo.setGlobalMode(PdfRetentionMode.keepCompressed);
    final prep1 = (await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'q1.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;
    expect(prep1.defaultRetainPdf, isTrue);

    final commitDiscard = (await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prep1.pdfBytes,
      document: prep1.document,
      reviewedDraft: prep1.initialDraft,
      retainPdf: false,
    ) as Success<CommittedReportImport>).value;
    expect(commitDiscard.retainedPdf, isFalse);
    expect(commitDiscard.report.attachmentSha256, isNull);
    expect(await db.select(db.attachments).get(), isEmpty);

    // Global discardAfterVerification -> per-import retainPdf: true saves blob.
    await retentionRepo.setGlobalMode(
      PdfRetentionMode.discardAfterVerification,
    );
    final prep2 = (await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'q2.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;
    expect(prep2.defaultRetainPdf, isFalse);

    final commitKeep = (await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: prep2.pdfBytes,
      document: prep2.document,
      reviewedDraft: prep2.initialDraft,
      retainPdf: true,
    ) as Success<CommittedReportImport>).value;
    expect(commitKeep.retainedPdf, isTrue);
    expect(commitKeep.report.attachmentSha256, isNotNull);
    expect(await db.select(db.attachments).get(), hasLength(1));
  });

  test('rejects invalid commit drafts before touching DB and still commits when layout learning cannot infer table columns', () async {
    final unstructuredPdf = await _buildUnstructuredPdf();
    final inspected =
        (await workflow.inspectDocument(
              PickedPdfFile(
                fileName: 'manual_note.pdf',
                bytes: unstructuredPdf,
              ),
            ) as Success<
              ({IngestedPdfDocument document, bool defaultRetainPdf})
            >)
            .value;

    final emptyDraft = workflow.createManualDraft(inspected.document);
    final invalidCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: emptyDraft,
      retainPdf: false,
    );
    expect(invalidCommit, isA<Failure<CommittedReportImport>>());
    expect(
      (invalidCommit as Failure<CommittedReportImport>).error,
      isA<ValidationFailure>(),
    );
    final reportsBefore = await fhirRepo.listReportsForProfile('p1');
    expect(
      (reportsBefore as Success<List<FhirDiagnosticReport>>).value,
      isEmpty,
    );

    final manualObs = workflow.applyUserEdit(
      id: 'manual-1',
      input: const ObservationEditInput(
        rawLabel: 'Custom Biomarker XYZ',
        numericValue: 42.5,
        unit: 'U/L',
        refLow: 10,
        refHigh: 50,
        sourcePage: 1,
      ),
    );
    expect(manualObs.canonicalCode, isNull);

    final validManualCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: emptyDraft.copyWith(
        reportTitle: 'Manual Entry Panel',
        vendorName: 'Local Clinic',
        observations: [manualObs],
      ),
      retainPdf: false,
      learnLayoutTemplate: true,
    );
    expect(validManualCommit, isA<Success<CommittedReportImport>>());
    final committed =
        (validManualCommit as Success<CommittedReportImport>).value;
    expect(committed.observationCount, equals(1));
    expect(committed.templateLearned, isFalse);
    expect(committed.templateLearningWarning, isNotNull);
  });

  test('audits missing or unrecognized units during extraction and never silently stamps canonical unit on empty draft unit', () async {
    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Regional Clinic',
      dateLine: 'Date: 2026-08-05',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 5.8 | | 3.9 - 5.5',
        'Hemoglobin | 14.0 | mg/L | 12.0 - 16.0',
      ],
    );

    final preparedResult = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'regional.pdf', bytes: pdfBytes),
    );
    expect(preparedResult, isA<Success<PreparedPdfImport>>());
    final draft =
        (preparedResult as Success<PreparedPdfImport>).value.initialDraft;

    final glucose = draft.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.unit, equals('mmol/L'));
    expect(glucose.needsReview, isTrue);
    expect(
      glucose.reviewReasons.any((r) => r.contains('Unit inferred as mmol/L')),
      isTrue,
    );

    final hb = draft.observations.firstWhere((o) => o.canonicalCode == '718-7');
    expect(hb.unit, equals('mg/L'));
    expect(hb.needsReview, isTrue);
    expect(
      hb.reviewReasons.any((r) => r.contains('Unusual unit "mg/L"')),
      isTrue,
    );

    final mapper = DraftToFhirMapper(normalizer);
    final mapped = mapper.map(
      draft: const ParsedReportDraft(
        reportTitle: 'Missing Unit Check',
        vendorName: 'Regional Clinic',
        observations: [
          ExtractedObservationDraft(
            id: 'obs-no-unit',
            rawLabel: 'Fasting Glucose',
            canonicalCode: '2345-7',
            numericValue: 5.8,
            unit: null,
            confidence: 0.9,
            sourcePage: 1,
          ),
        ],
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
      ),
      patientId: 'p1',
      reportId: 'rep-no-unit',
    );
    expect(mapped.observations.single.valueQuantity?.unit, equals(''));
  });

  test('keeps urine results out of blood metrics', () async {
    final pdfBytes = await _buildPagedLabPdf([
      const [
        'City Diagnostics',
        'Date: 2026-09-12',
        'BIOCHEMISTRY',
        'Test | Result | Unit | Reference Range',
        'Glucose | 92 | mg/dL | 70 - 99',
        'Protein | 7.1 | g/dL | 6.0 - 8.3',
        'URINE EXAMINATION',
        'Glucose | Absent',
      ],
      const ['Protein | Nil', 'Bilirubin | Negative'],
    ]);

    final prepared = await workflow.extractFromPdf(
      file: PickedPdfFile(fileName: 'sections.pdf', bytes: pdfBytes),
    );
    final import = (prepared as Success<PreparedPdfImport>).value;
    final committed = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: import.pdfBytes,
      document: import.document,
      reviewedDraft: import.initialDraft,
      retainPdf: false,
      learnLayoutTemplate: false,
    );
    expect(committed, isA<Success<CommittedReportImport>>());

    final rows = await db.select(db.observationsIndex).get();
    final codeByValue = {
      for (final row in rows)
        row.valueText ?? '${row.originalValue ?? row.valueNumeric}':
            row.canonicalCode,
    };
    expect(codeByValue, {
      '92.0': '2345-7',
      '7.1': 'custom:protein',
      'Absent': 'custom:urine:glucose',
      'Nil': 'custom:urine:protein',
      'Negative': 'custom:urine:bilirubin',
    });
  });

  test(
    'an accepted match on an imported row is undone with its rule',
    () async {
      final pdfBytes = await _buildPagedLabPdf([
        const [
          'City Diagnostics',
          'Date: 2026-09-12',
          'Test | Result | Unit | Reference Range',
          'Creat Enzymatic | 1.0 | mg/dL | 0.6 - 1.2',
        ],
      ]);
      final rules = MatchRuleService(
        repository: MatchRuleRepository(db),
        normalizer: normalizer,
        reindex: fhirRepo.reindexObservationsFromFhirBlobs,
      );
      const creatinine = MatchCandidate(
        code: '2160-0',
        name: 'Creatinine',
        tier: MatchTier.fuzzy,
      );

      final prepared = await workflow.extractFromPdf(
        file: PickedPdfFile(fileName: 'creat.pdf', bytes: pdfBytes),
      );
      final import = (prepared as Success<PreparedPdfImport>).value;
      final row = import.initialDraft.observations.single;
      final accepted = await rules.acceptMatch(
        label: row.rawLabel,
        specimen: row.specimen,
        candidate: creatinine,
      );
      final committed = await workflow.commitReviewedImport(
        patientId: 'p1',
        pdfBytes: import.pdfBytes,
        document: import.document,
        reviewedDraft: import.initialDraft.copyWith(
          observations: [
            row.copyWith(
              canonicalCode: creatinine.code,
              canonicalName: creatinine.name,
            ),
          ],
        ),
        retainPdf: false,
        learnLayoutTemplate: true,
      );
      expect(committed, isA<Success<CommittedReportImport>>());
      Future<List<String>> storedCodes() async => [
        for (final r in await db.select(db.observationsIndex).get())
          r.canonicalCode,
      ];
      expect(await storedCodes(), ['2160-0']);

      await rules.removeRule((accepted as Success<MatchRule>).value.id);
      expect(await storedCodes(), [startsWith('custom:')]);

      final again = await workflow.extractFromPdf(
        file: PickedPdfFile(fileName: 'creat-2.pdf', bytes: pdfBytes),
      );
      final next = (again as Success<PreparedPdfImport>).value;
      await workflow.commitReviewedImport(
        patientId: 'p1',
        pdfBytes: next.pdfBytes,
        document: next.document,
        reviewedDraft: next.initialDraft,
        retainPdf: false,
        learnLayoutTemplate: false,
      );
      expect(await storedCodes(), everyElement(startsWith('custom:')));
    },
  );

  group('import review with a slow model', () {
    late List<Completer<Result<String>>> replies;
    late ProviderContainer container;
    late PdfImportController controller;

    Future<void> open({
      LabelReindexer? reindex,
      LoincKnowledgeBase? kb,
      List<String> lines = const [
        'City Diagnostics',
        'Date: 2026-09-12',
        'Test | Result | Unit | Reference Range',
        'Glucose Post Prandial | 143 | mg/dL | 70 - 140',
      ],
    }) async {
      final pdfBytes = await _buildPagedLabPdf([lines]);
      replies = [];
      Future<Result<String>> model({
        required String systemPrompt,
        required String userPrompt,
        required String jsonSchema,
      }) {
        final reply = Completer<Result<String>>();
        replies.add(reply);
        return reply.future;
      }

      container = ProviderContainer(
        overrides: [
          reportImportWorkflowServicePortProvider.overrideWithValue(
            withMatching(
              advisor: MetricMatchAiAdvisor(generator: () async => model),
              kb: kb,
            ),
          ),
          pdfFilePickerPortProvider.overrideWithValue(
            _FixedPdfFilePicker(pdfBytes),
          ),
          backgroundProcessingServiceProvider.overrideWithValue(
            const NoopBackgroundProcessingService(),
          ),
          matchRuleServiceProvider.overrideWithValue(
            MatchRuleService(
              repository: MatchRuleRepository(db),
              normalizer: normalizer,
              reindex: reindex ?? fhirRepo.reindexObservationsFromFhirBlobs,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        pdfImportControllerProvider,
        (_, _) {},
      );
      addTearDown(keepAlive.close);
      controller = container.read(pdfImportControllerProvider.notifier);
    }

    ExtractedObservationDraft row() =>
        container.read(pdfImportControllerProvider).draft!.observations.single;

    const answer = Success<String>(
      '{"matches":[{"id":"r1","codes":["2345-7"]}]}',
    );

    test(
      'a late answer from an earlier import never lands on the next one',
      () async {
        await open();
        final first = controller.pickAndExtract();
        await pumpEventQueue();
        final second = controller.pickAndExtract();
        await pumpEventQueue();
        expect(replies, hasLength(2));

        replies.first.complete(answer);
        await pumpEventQueue();
        expect(row().matchSuggestions, isEmpty);
        expect(row().matchPending, isTrue);

        replies.last.complete(answer);
        await second;
        await first;
        expect(row().matchSuggestions.single.code, '2345-7');
        expect(row().aiRanked, isTrue);
      },
    );

    test(
      'a failed AI answer leaves the chips as they were, with no AI pick',
      () async {
        await open(kb: quorbiumKb(), lines: _quorbiumPdfLines);
        final run = controller.pickAndExtract();
        await pumpEventQueue();
        final before = row().matchSuggestions;
        expect(before, hasLength(3));

        replies.single.complete(const Failure(StorageFailure('model crashed')));
        await run;

        expect(row().matchSuggestions, before);
        expect(row().aiRanked, isFalse);
        expect(row().matchPending, isFalse);
      },
    );

    test('a match that could not be saved stays a suggestion', () async {
      await open(
        reindex: ({normalizedLabel}) async =>
            const Failure(StorageFailure('disk full')),
      );
      final run = controller.pickAndExtract();
      await pumpEventQueue();
      replies.single.complete(answer);
      await run;
      final suggestion = row().matchSuggestions.single;

      expect(await controller.acceptMatch(row().id, suggestion), isFalse);
      expect(row().canonicalCode, isNull);
      expect(row().matchSuggestions, [suggestion]);
    });
  });

  testWidgets(
    'a confident Ferritin match is stored as 2276-4 without a rule and the report shows the cycle day',
    (tester) async {
      final kb = _ferritinKb();
      final matching = withKnowledgeBase(kb);
      final report = await tester.runAsync(() async {
        final pdfBytes = await _buildPagedLabPdf([
          const [
            'City Diagnostics',
            'Date: 2026-09-12',
            'Test | Result | Unit | Reference Range',
            'Ferritin | 20 | ng/mL | 15 - 150',
          ],
        ]);
        final prepared = await matching.extractFromPdf(
          file: PickedPdfFile(fileName: 'ferritin.pdf', bytes: pdfBytes),
        );
        final import = (prepared as Success<PreparedPdfImport>).value;
        final row = import.initialDraft.observations.single;
        expect(row.automaticMatch.map((c) => c.code), ['2276-4', '20567-4']);
        expect(row.canonicalName, 'Ferritin [Mass/volume] in Serum or Plasma');
        expect(observationNeedsAttention(row), isFalse);
        final committed = await matching.commitReviewedImport(
          patientId: 'p1',
          pdfBytes: import.pdfBytes,
          document: import.document,
          reviewedDraft: import.initialDraft,
          retainPdf: false,
          learnLayoutTemplate: false,
        );
        expect(
          [
            for (final r in await db.select(db.observationsIndex).get())
              r.canonicalCode,
          ],
          ['2276-4'],
        );
        await saveHomeReading(
          fhirRepo,
          'p1',
          'menstrual_period',
          DateTime(2026, 9, 11, 9),
          1,
        );
        expect(await db.select(db.metricMatchRules).get(), isEmpty);
        final stored = (await fhirRepo.listObservationsForProfile(
          'p1',
        ) as Success<List<IndexedObservation>>).value;
        return (
          (committed as Success<CommittedReportImport>).value.report,
          stored.where((o) => o.canonicalCode == '2276-4').toList(),
        );
      });
      final (diagnosticReport, labs) = report!;
      expect(labs.single.canonicalDisplayName, 'Ferritin');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            healthInsightsServicePortProvider.overrideWithValue(
              HealthInsightsService(
                recordRepository: fhirRepo,
                formatter: MetricDisplayFormatter(normalizer),
                preferences: const UnitPreferences(
                  defaultSystem: UnitSystem.si,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: buildReportContextCards(
                'p1',
                ReportDetailData(
                  report: diagnosticReport,
                  observations: labs,
                  panels: const [],
                  normalCount: 1,
                  abnormalCount: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(find.text('Around this test'), findsOneWidget);
      expect(find.text('Day 2'), findsOneWidget);
    },
  );

  test('a layout template never learns an automatic code', () async {
    final matching = withKnowledgeBase(_ferritinKb());
    final pdfBytes = await _buildPagedLabPdf([_ferritinPdfLines]);
    final prepared = await matching.extractFromPdf(
      file: PickedPdfFile(fileName: 'ferritin.pdf', bytes: pdfBytes),
    );
    final import = (prepared as Success<PreparedPdfImport>).value;
    expect(import.initialDraft.observations.single.automaticMatch, isNotEmpty);

    await matching.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: import.pdfBytes,
      document: import.document,
      reviewedDraft: import.initialDraft,
      retainPdf: false,
      learnLayoutTemplate: true,
    );

    final vendors =
        (await templateRepo.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    final rule = vendors.single.labelRules.values.single;
    expect(rule.canonicalCode, isNull);
  });

  test('a row with an unclear specimen gets a suggestion, not a pick', () async {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.83\n'
      'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
      'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK\n'
      '2885-2\tProtein\tSer/Plas\tQn\tCHEM\tProt SerPl-mCnc\t'
      'Protein [Mass/volume] in Serum or Plasma\tTotal protein\tg/dL\t30\n'
      '2884-5\tProtein\tSer/Plas\tQn\tCHEM\tProt Fr SerPl\t'
      'Protein fractions in Serum or Plasma\t\tg/dL\t900\n'
      '2888-6\tProtein\tUrine\tQn\tUA\tProt Ur-mCnc\t'
      'Protein [Mass/volume] in Urine\t\tmg/dL\t60\n',
    );
    final pdfBytes = await _buildPagedLabPdf([
      const [
        'City Diagnostics',
        'Date: 2026-09-12',
        'Test | Result | Unit | Reference Range',
        'Protein | 6.5 | g/dL | 6 - 8',
        'URINE EXAMINATION',
        'Glucose | 5 | mg/dL | 0 - 15',
      ],
    ]);
    Future<Result<String>> model({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) async => const Success('{"matches":[]}');
    final prepared =
        await withMatching(
          advisor: MetricMatchAiAdvisor(generator: () async => model),
          kb: kb,
        ).extractFromPdf(
          file: PickedPdfFile(fileName: 'protein.pdf', bytes: pdfBytes),
        );
    final row = (prepared as Success<PreparedPdfImport>)
        .value
        .initialDraft
        .observations
        .firstWhere((o) => o.rawLabel == 'Protein');

    expect(row.reviewReasons, contains('Specimen unclear'));
    expect(row.automaticMatch, isEmpty);
    expect(row.canonicalCode, isNull);
    expect(row.matchSuggestions.map((c) => c.code), ['2885-2', '2884-5']);
    expect(row.matchPending, isTrue);
  });

  test('a value edit keeps the AI order and its AI pick tag', () {
    const existing = ExtractedObservationDraft(
      id: 'obs-1',
      rawLabel: 'Quorbium',
      numericValue: 12,
      unit: 'ug/dL',
      confidence: 0.95,
      sourcePage: 1,
      matchSuggestions: [
        MatchCandidate(
          code: '94-0',
          name: 'Quorbium 94',
          tier: MatchTier.loinc,
        ),
        MatchCandidate(
          code: '91-0',
          name: 'Quorbium 91',
          tier: MatchTier.loinc,
        ),
      ],
      aiRanked: true,
    );

    final edited = workflow.applyUserEdit(
      id: existing.id,
      existing: existing,
      input: const ObservationEditInput(
        rawLabel: 'Quorbium',
        numericValue: 13,
        unit: 'ug/dL',
      ),
    );

    expect(edited.matchSuggestions, existing.matchSuggestions);
    expect(edited.aiRanked, isTrue);
  });

  group('import review with an automatic match', () {
    late ProviderContainer container;
    late PdfImportController controller;

    Future<void> open({LabelReindexer? reindex}) async {
      final pdfBytes = await _buildPagedLabPdf([_ferritinPdfLines]);
      container = ProviderContainer(
        overrides: [
          reportImportWorkflowServicePortProvider.overrideWithValue(
            withKnowledgeBase(_ferritinKb()),
          ),
          pdfFilePickerPortProvider.overrideWithValue(
            _FixedPdfFilePicker(pdfBytes),
          ),
          backgroundProcessingServiceProvider.overrideWithValue(
            const NoopBackgroundProcessingService(),
          ),
          matchRuleServiceProvider.overrideWithValue(
            MatchRuleService(
              repository: MatchRuleRepository(db),
              normalizer: normalizer,
              reindex: reindex ?? fhirRepo.reindexObservationsFromFhirBlobs,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final keepAlive = container.listen(
        pdfImportControllerProvider,
        (_, _) {},
      );
      addTearDown(keepAlive.close);
      controller = container.read(pdfImportControllerProvider.notifier);
      await controller.pickAndExtract();
      await pumpEventQueue();
    }

    ExtractedObservationDraft row() =>
        container.read(pdfImportControllerProvider).draft!.observations.single;

    Future<List<(String, String?)>> rules() async => [
      for (final r in await db.select(db.metricMatchRules).get())
        (r.decision, r.targetCode),
    ];

    test('starts automatic with no rule saved', () async {
      await open();

      expect(row().canonicalCode, '2276-4');
      expect(row().automaticMatch.map((c) => c.code), ['2276-4', '20567-4']);
      expect(await rules(), isEmpty);
    });

    test('Keep separate clears the code and saves a separate rule', () async {
      await open();

      expect(await controller.keepSeparate(row().id), isTrue);

      expect(row().canonicalCode, isNull);
      expect(row().automaticMatch, isEmpty);
      expect(await rules(), [('separate', null)]);
    });

    test('Accept of an alternative sets its code and saves a rule', () async {
      await open();
      final alternative = row().automaticMatch.last;

      expect(await controller.acceptMatch(row().id, alternative), isTrue);

      expect(row().canonicalCode, '20567-4');
      expect(row().automaticMatch, isEmpty);
      expect(await rules(), [('accept', '20567-4')]);
    });

    test('a rule that fails to save restores the automatic row', () async {
      await open(
        reindex: ({normalizedLabel}) async =>
            const Failure(StorageFailure('disk full')),
      );
      final before = row();

      expect(
        await controller.acceptMatch(before.id, before.automaticMatch.last),
        isFalse,
      );

      expect(row(), before);
      expect(row().canonicalCode, '2276-4');
    });
  });

  test('the AI reorders a row with several names and may bring back one the cap dropped', () async {
    final prompts = <String>[];
    var reply = <String>[];
    Future<Result<String>> model({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) async {
      prompts.add(userPrompt);
      return Success(
        jsonEncode({
          'matches': [
            {'id': 'r1', 'codes': reply},
          ],
        }),
      );
    }

    final matching = withMatching(
      advisor: MetricMatchAiAdvisor(generator: () async => model),
      kb: quorbiumKb(),
    );
    final prepared = await matching.extractFromPdf(
      file: PickedPdfFile(
        fileName: 'q.pdf',
        bytes: await _buildPagedLabPdf([_quorbiumPdfLines]),
      ),
    );
    final draft = (prepared as Success<PreparedPdfImport>).value.initialDraft;
    final row = draft.observations.single;
    final shown = [for (final c in row.matchSuggestions) c.code];
    expect(shown, hasLength(3));
    expect(row.matchPending, isTrue);

    final dropped = quorbiumCodes.firstWhere((c) => !shown.contains(c));
    reply = [dropped, shown[1]];
    final ranked = await matching.suggestMatchesWithAi(draft);

    expect(
      [for (final c in ranked[row.id]!) c.code],
      [dropped, shown[1], shown[0]],
    );
    expect(prompts.single, contains(dropped));
  });

  test('an automatic match is never sent to the AI', () async {
    var calls = 0;
    Future<Result<String>> model({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) async {
      calls++;
      return const Success('{"matches":[]}');
    }

    final matching = withMatching(
      advisor: MetricMatchAiAdvisor(generator: () async => model),
      kb: _ferritinKb(),
    );
    final prepared = await matching.extractFromPdf(
      file: PickedPdfFile(
        fileName: 'ferritin.pdf',
        bytes: await _buildPagedLabPdf([_ferritinPdfLines]),
      ),
    );
    final draft = (prepared as Success<PreparedPdfImport>).value.initialDraft;

    expect(draft.observations.single.matchPending, isFalse);
    expect(await matching.suggestMatchesWithAi(draft), isEmpty);
    expect(calls, 0);
  });

  test('AI suggestions never block review and send no values', () async {
    final pdfBytes = await _buildPagedLabPdf([
      const [
        'City Diagnostics',
        'Patient: Priya Sharma',
        'Date: 2026-09-12',
        'Test | Result | Unit | Reference Range',
        'Glucose Post Prandial | 143 | mg/dL | 70 - 140',
      ],
    ]);
    final prompts = <String>[];
    ReportImportWorkflowService withModel(LlmStructuredJsonGenerator model) =>
        withAdvisor(
          MetricMatchAiAdvisor(
            generator: () async => model,
            timeout: const Duration(milliseconds: 50),
          ),
        );
    Future<Result<String>> silent({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) => Completer<Result<String>>().future;
    Future<Result<String>> answering({
      required String systemPrompt,
      required String userPrompt,
      required String jsonSchema,
    }) async {
      prompts.add(userPrompt);
      return const Success('{"matches":[{"id":"r1","codes":["2345-7"]}]}');
    }

    final hanging = withModel(silent);
    final prepared = await hanging.extractFromPdf(
      file: PickedPdfFile(fileName: 'pp.pdf', bytes: pdfBytes),
    );
    final import = (prepared as Success<PreparedPdfImport>).value;
    final row = import.initialDraft.observations.single;
    expect(row.matchPending, isTrue);
    expect(await hanging.suggestMatchesWithAi(import.initialDraft), {
      row.id: <MatchCandidate>[],
    });
    final committed = await hanging.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: import.pdfBytes,
      document: import.document,
      reviewedDraft: import.initialDraft,
      retainPdf: false,
      learnLayoutTemplate: false,
    );
    expect(committed, isA<Success<CommittedReportImport>>());

    final suggested = await withModel(answering)
        .suggestMatchesWithAi(import.initialDraft);
    expect(suggested[row.id]!.single.code, '2345-7');
    expect(suggested[row.id]!.single.tier, MatchTier.ai);
    expect(prompts.single, contains('Glucose Post Prandial'));
    for (final secret in ['143', '2026', '09-12', 'Priya', 'Sharma']) {
      expect(prompts.single, isNot(contains(secret)));
    }
  });

  test('hybridLoincService auto-matches high-margin unmatched rows, suggests low-margin rows, and skips matched rows', () async {
    final session = _StubOnnxSession(Float32List.fromList([1.0, 0.0]));
    final tokenizer = WordPieceTokenizer(
      vocab: {
        '[PAD]': 0,
        '[UNK]': 1,
        '[CLS]': 2,
        '[SEP]': 3,
        'neutrophils': 4,
        'ambig': 5,
      },
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 0, 100, 0]),
      scalesFloat32: Float32List.fromList([0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '770-8',
          component: 'Neutrophils/100 leukocytes',
          shortName: 'Neutrophils %',
          longCommonName: 'Neutrophils/100 leukocytes in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['%'],
          commonTestRank: 10,
          relatedNames: ['neutrophils'],
        ),
        LoincIndexRecord(
          code: '751-8',
          component: 'Neutrophils',
          shortName: 'Neutrophils #',
          longCommonName: 'Neutrophils [#/volume] in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['10*3/uL'],
          commonTestRank: 12,
          relatedNames: ['neutrophils'],
        ),
      ],
    );
    final hybrid = HybridLoincService(
      normalizer: normalizer,
      encoderSession: session,
      tokenizer: tokenizer,
      index: index,
    );
    final wf = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: workflow.parsingPipeline,
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: normalizer,
      hybridLoincService: () async => hybrid,
    );

    final highMarginPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Lab',
      dateLine: 'Date: 2026-09-12',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
        'Neutrophils | 62 | % | 40 - 70',
      ],
    );
    final res1 = (await wf.extractFromPdf(
      file: PickedPdfFile(fileName: 'h.pdf', bytes: highMarginPdf),
    ) as Success<PreparedPdfImport>).value;
    final hb = res1.initialDraft.observations[0];
    final neut = res1.initialDraft.observations[1];
    expect(hb.canonicalCode, '718-7');
    expect(neut.canonicalCode, '770-8');
    expect(neut.automaticMatch.first.tier, MatchTier.loinc);
    // Only the unmatched row hit the ONNX encoder.
    expect(session.batchSizes, [1]);

    final lowMarginPdf = await _buildPipeLabPdf(
      vendorHeader: 'Metro Lab',
      dateLine: 'Date: 2026-09-12',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Ambig Marker | 5.0 | mg/dL | 1 - 10',
      ],
    );
    final res2 = (await wf.extractFromPdf(
      file: PickedPdfFile(fileName: 'l.pdf', bytes: lowMarginPdf),
    ) as Success<PreparedPdfImport>).value;
    final ambig = res2.initialDraft.observations.single;
    expect(ambig.canonicalCode, isNull);
    expect(ambig.matchSuggestions.map((c) => c.code), ['770-8', '751-8']);
  });

  test('hybrid ML bundle handles box layout, multi-line ranges, header filtering, accept gate, logs without PII, and skips LocalLlmExtractor', () async {
    final mlLogs = <({String event, Map<String, Object?> fields})>[];
    final previousSink = mlLogSink;
    mlLogSink = (event, fields) => mlLogs.add((event: event, fields: fields));
    addTearDown(() => mlLogSink = previousSink);

    final session = _StubOnnxSession(Float32List.fromList([1.0, 0.0]));
    final tokenizer = WordPieceTokenizer(
      vocab: {
        '[PAD]': 0,
        '[UNK]': 1,
        '[CLS]': 2,
        '[SEP]': 3,
        'neutrophils': 4,
        'mystery': 5,
      },
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 0, 100, 0]),
      scalesFloat32: Float32List.fromList([0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '770-8',
          component: 'Neutrophils/100 leukocytes',
          shortName: 'Neutrophils %',
          longCommonName: 'Neutrophils/100 leukocytes in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['%'],
          commonTestRank: 10,
          relatedNames: ['neutrophils'],
        ),
        LoincIndexRecord(
          code: '751-8',
          component: 'Neutrophils',
          shortName: 'Neutrophils #',
          longCommonName: 'Neutrophils [#/volume] in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['10*3/uL'],
          commonTestRank: 12,
          relatedNames: ['neutrophils'],
        ),
      ],
    );
    final hybrid = HybridLoincService(
      normalizer: normalizer,
      encoderSession: session,
      tokenizer: tokenizer,
      index: index,
    );
    // Split on feature 10 (loinc_margin <= 0.5): low margin -> low prob, high margin -> high prob.
    const gate = LgbmTreeEvaluator(
      trees: [
        LgbmTree(
          splitFeature: [10],
          threshold: [0.5],
          leftChild: [-1],
          rightChild: [-2],
          leafValue: [-2.0, 3.0],
          defaultLeft: [true],
        ),
      ],
      plattA: 1.0,
      plattB: 0.0,
      acceptThreshold: 0.89,
    );
    final bundle = LoadedMlBundle(loincService: hybrid, acceptGate: gate);

    final stubLlm = _NeverCallLocalLlmExtractor();
    final wf = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [HeuristicReportExtractor(normalizer), stubLlm],
      ),
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: normalizer,
      mlBundle: () async => bundle,
    );

    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    IngestedPdfPage labPage(int number, {bool includeRows = true}) =>
        IngestedPdfPage(
          pageNumber: number,
          width: 595,
          height: 842,
          fullText: 'CIN U00000XX2000PLC000001\nPatient: Priya Sharma',
          isLikelyScanned: false,
          blocks: [
            blk('CIN U00000XX2000PLC000001', 40, 20, 220, 32),
            blk('Page Footer Chrome', 40, 810, 220, 822),
            if (includeRows) ...[
              blk('Test Name', 40, 120, 130, 132),
              blk('Result', 220, 120, 260, 132),
              blk('Unit', 310, 120, 340, 132),
              blk('Bio. Ref. Interval', 400, 120, 510, 132),
              blk('Hemoglobin', 40, 150, 120, 162),
              blk('14.2', 220, 150, 250, 162),
              blk('g/dL', 310, 150, 340, 162),
              blk('Male: 13.0 - 17.0', 400, 164, 510, 176),
              blk('Female: 12.0 - 15.5', 400, 178, 510, 190),
              blk('Neutrophils', 40, 210, 120, 222),
              blk('62', 220, 210, 240, 222),
              blk('%', 310, 210, 325, 222),
              blk('40 - 70', 400, 210, 450, 222),
              blk('Mystery Marker', 40, 240, 135, 252),
              blk('5.0', 220, 240, 240, 252),
              blk('mg/dL', 310, 240, 345, 252),
              blk('1 - 10', 400, 240, 440, 252),
            ],
          ],
        );

    final doc = IngestedPdfDocument(
      fileName: 'box_report.pdf',
      sha256: 'box-sha',
      sizeBytes: 1024,
      pages: [
        labPage(1),
        labPage(2, includeRows: false),
        labPage(3, includeRows: false),
      ],
    );

    final fastRes = (await wf.runFastPass(
      document: doc,
      pdfBytes: Uint8List(0),
    ) as Success<FastPassResult>).value;

    expect(fastRes.aiCandidatePageNumbers, isEmpty);
    expect(stubLlm.calls, 0);

    final rows = fastRes.draft.observations;
    expect(rows.any((o) => o.rawLabel.contains('CIN')), isFalse);
    expect(rows.any((o) => o.rawLabel.contains('Footer')), isFalse);
    expect(rows.every((o) => !o.matchPending), isTrue);

    final hb = rows.firstWhere((o) => o.rawLabel == 'Hemoglobin');
    expect(hb.canonicalCode, '718-7');
    expect(hb.colAligned, isTrue);
    expect(hb.refIsMultiline, isTrue);
    expect(hb.refAmbiguous, isTrue);
    expect(hb.rawReferenceText, isNotNull);
    expect(hb.confidence, greaterThan(0.89));
    expect(hb.needsReview, isTrue);

    final neut = rows.firstWhere((o) => o.rawLabel == 'Neutrophils');
    expect(neut.canonicalCode, '770-8');
    expect(neut.automaticMatch.first.tier, MatchTier.loinc);
    expect(neut.confidence, greaterThan(0.89));
    expect(neut.needsReview, isFalse);

    final mystery = rows.firstWhere((o) => o.rawLabel == 'Mystery Marker');
    expect(mystery.canonicalCode, isNull);
    expect(mystery.matchSuggestions.map((c) => c.code), ['770-8', '751-8']);
    expect(mystery.confidence, lessThan(0.89));
    expect(mystery.needsReview, isTrue);

    final eventNames = mlLogs.map((e) => e.event).toSet();
    expect(
      eventNames,
      containsAll(['loinc_match', 'accept_gate', 'fast_pass']),
    );
    final serialized = mlLogs.map((e) => '${e.event}:${e.fields}').join('\n');
    for (final pii in [
      'Priya',
      'Sharma',
      'Hemoglobin',
      'Mystery',
      '14.2',
      '62',
      '5.0',
    ]) {
      expect(serialized, isNot(contains(pii)));
    }

    // Also verify runExtraction applies the calibrated accept gate and never calls LLM.
    final extRes =
        (await wf.runExtraction(document: doc, pdfBytes: Uint8List(0))
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;
    expect(stubLlm.calls, 0);
    expect(
      extRes.draft.observations
          .firstWhere((o) => o.rawLabel == 'Mystery Marker')
          .needsReview,
      isTrue,
    );
  });
}

class _NeverCallLocalLlmExtractor extends Fake implements LocalLlmExtractor {
  int calls = 0;

  @override
  String get extractorId => 'local_llm_stub';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.localLlm;

  @override
  bool get isAvailable => true;

  @override
  Future<void> ensureReady() async {}

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    calls++;
    throw StateError(
      'LocalLlmExtractor must not be invoked when hybrid ML bundle is active',
    );
  }

  @override
  Future<Result<LlmPageExtractionOutput>> extractPage(
    IngestedPdfDocument document,
    IngestedPdfPage page, {
    int observationIdOffset = 0,
  }) async {
    calls++;
    throw StateError(
      'LocalLlmExtractor.extractPage must not be invoked when hybrid ML bundle is active',
    );
  }
}

class _StubOnnxSession implements OnnxSessionPort {
  _StubOnnxSession(this._embedding);

  final Float32List _embedding;
  final List<int> batchSizes = [];

  @override
  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> inputs) async {
    final batchSize = inputs['input_ids']!.shape.first;
    batchSizes.add(batchSize);
    final out = Float32List(batchSize * _embedding.length);
    for (var i = 0; i < batchSize; i++) {
      out.setAll(i * _embedding.length, _embedding);
    }
    return {
      'embedding': OnnxTensor.float32(out, [batchSize, _embedding.length]),
    };
  }

  @override
  Future<void> dispose() async {}
}

Future<Uint8List> _buildPagedLabPdf(List<List<String>> pages) async {
  final doc = pw.Document();
  for (final lines in pages) {
    doc.addPage(
      pw.Page(
        pageFormat: pw_pdf.PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [for (final line in lines) pw.Text(line)],
        ),
      ),
    );
  }
  return doc.save();
}

Future<Uint8List> _buildPipeLabPdf({
  required String vendorHeader,
  required String dateLine,
  required List<String> rows,
}) async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(vendorHeader),
          pw.Text('Patient: Priya Sharma'),
          pw.Text(dateLine),
          for (final row in rows) pw.Text(row),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<Uint8List> _buildUnstructuredPdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Local Clinic Narrative Discharge Summary'),
          pw.Text('Patient seen for routine annual physical examination.'),
          pw.Text('No structured laboratory table is present in this note.'),
        ],
      ),
    ),
  );
  return doc.save();
}

Future<Uint8List> _buildTextAndScannedPdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('Metro Diagnostics Lab'),
          pw.Text('Patient: Priya Sharma'),
          pw.Text('Date: 2026-05-10'),
          pw.Text('Test | Result | Unit | Reference Range'),
          pw.Text('Hemoglobin | 14.2 | g/dL | 12.0 - 15.5'),
        ],
      ),
    ),
  );
  final rawImg = pw_pdf.PdfImage(
    doc.document,
    image: Uint8List(4 * 4 * 4),
    width: 4,
    height: 4,
  );
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Center(child: pw.Image(pw.ImageProxy(rawImg))),
    ),
  );
  return doc.save();
}

class _LabTextOcrEngine implements OcrEngine {
  const _LabTextOcrEngine();

  @override
  bool get isAvailable => true;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    return const Success(
      'Test | Result | Unit | Reference Range\n'
      'Fasting Glucose | 92 | mg/dL | 70 - 99',
    );
  }
}

class _FixedPdfFilePicker implements PdfFilePicker {
  _FixedPdfFilePicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<Result<PickedPdfFile?>> pickPdf() async =>
      Success(PickedPdfFile(fileName: 'pp.pdf', bytes: bytes));
}

LoincKnowledgeBase _ferritinKb() => LoincKnowledgeBase.parseTsv(
  '#LOINC\t2.83\n'
  'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
  'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK\n'
  '20567-4\tFerritin\tSer/Plas\tQn\tCHEM\tFerritin SerPl IA-mCnc\t'
  'Ferritin [Mass/volume] in Serum or Plasma by Immunoassay\t'
  'Ferr\tng/mL\t772\n'
  '2276-4\tFerritin\tSer/Plas\tQn\tCHEM\tFerritin SerPl-mCnc\t'
  'Ferritin [Mass/volume] in Serum or Plasma\tFerr\tng/mL\t151\n',
);

const _ferritinPdfLines = [
  'City Diagnostics',
  'Date: 2026-09-12',
  'Test | Result | Unit | Reference Range',
  'Ferritin | 20 | ng/mL | 15 - 150',
];

const _quorbiumPdfLines = [
  'City Diagnostics',
  'Date: 2026-09-12',
  'Test | Result | Unit | Reference Range',
  'Quorbium | 12 | ug/dL | 10 - 20',
];
