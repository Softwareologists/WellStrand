import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/insight_slots.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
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
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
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
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/page_labeler.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../explanations/explanations_fixture.dart' show FakeKnowledge;
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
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
  late ReportImportWorkflowService Function({LoincKnowledgeBase? kb})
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

    ReportImportWorkflowService build({LoincKnowledgeBase? kb}) =>
        ReportImportWorkflowService(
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
          knowledgeBase: kb == null ? null : () async => kb,
        );
    workflow = build();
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

  test('a picked file that is not a PDF is refused by name', () async {
    final result = await workflow.extractFromPdf(
      file: PickedPdfFile(
        fileName: 'photo.pdf',
        bytes: Uint8List.fromList('JFIF not a pdf'.codeUnits),
      ),
    );
    expect(
      (result as Failure<PreparedPdfImport>).error.code,
      AppFailureCode.pdfInvalidHeader,
    );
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
        reportDate: DateTime.utc(2026, 5, 10),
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

    final undatedDraft = emptyDraft.copyWith(
      reportTitle: 'Manual Entry Panel',
      vendorName: 'Local Clinic',
      observations: [
        manualObs,
        const ExtractedObservationDraft(
          id: 'unclear-range',
          rawLabel: 'Unclear Range Marker',
          numericValue: 42.5,
          unit: 'U/L',
          rawReferenceText: 'Low: < 40 Borderline: 40 - 59 High: >= 60',
          refAmbiguous: true,
          confidence: 1,
          sourcePage: 1,
        ),
      ],
    );
    final undatedCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: undatedDraft,
      retainPdf: false,
    );
    expect(undatedCommit, isA<Failure<CommittedReportImport>>());

    final validManualCommit = await workflow.commitReviewedImport(
      patientId: 'p1',
      pdfBytes: unstructuredPdf,
      document: inspected.document,
      reviewedDraft: undatedDraft.copyWith(
        reportDate: DateTime.utc(2026, 10, 1),
      ),
      retainPdf: false,
      learnLayoutTemplate: true,
    );
    expect(validManualCommit, isA<Success<CommittedReportImport>>());
    final committed =
        (validManualCommit as Success<CommittedReportImport>).value;
    expect(committed.observationCount, equals(2));
    final saved = (await fhirRepo.listObservationsForProfile(
      'p1',
    ) as Success<List<IndexedObservation>>).value;
    final unclear = saved.firstWhere(
      (o) => o.observation.code.text == 'Unclear Range Marker',
    );
    expect(unclear.observation.referenceRange.single.low, isNull);
    expect(unclear.observation.referenceRange.single.high, isNull);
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
      reportDate: DateTime.utc(2026, 10, 1),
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

  test('a test name that states its specimen wins over the heading, also from a learned layout', () async {
    final pdfBytes = await _buildPagedLabPdf([
      const [
        'City Diagnostics',
        'Reported : 20/Jan/2025 08:30AM',
        'CBC, LIPID PROFILE, URINE ROUTINE',
        'Test | Result | Unit | Reference Range',
        'Glucose | 92 | mg/dL | 70 - 99',
        'BIOCHEMISTRY',
        'Creatinine | 1.0 | mg/dL | 0.6 - 1.2',
        'Urine Creatinine | 95 | mg/dL | 20 - 320',
        'Hemoglobin, Plasma | 3 | mg/dL | 0 - 5',
        'URINE BIOCHEMISTRY',
        'Chloride | 120 | mmol/L | 110 - 250',
        'Serum Creatinine | 1.1 | mg/dL | 0.6 - 1.2',
      ],
    ]);

    for (final strategy in [
      ExtractionStrategy.heuristic,
      ExtractionStrategy.learnedTemplate,
    ]) {
      final import = (await workflow.extractFromPdf(
        file: PickedPdfFile(fileName: 'names.pdf', bytes: pdfBytes),
      ) as Success<PreparedPdfImport>).value;
      expect(import.initialDraft.strategyUsed, strategy);
      expect(
        [
          for (final o in import.initialDraft.observations)
            (o.rawLabel, o.specimen == Specimen.urine, o.canonicalCode),
        ],
        [
          ('Glucose', false, '2345-7'),
          ('Creatinine', false, '2160-0'),
          ('Urine Creatinine', true, null),
          ('Hemoglobin, Plasma', false, null),
          ('Chloride', true, null),
          ('Serum Creatinine', false, '2160-0'),
        ],
        reason: '$strategy',
      );
      await workflow.commitReviewedImport(
        patientId: 'p1',
        pdfBytes: import.pdfBytes,
        document: import.document,
        reviewedDraft: import.initialDraft,
        retainPdf: false,
      );
    }
  });

  test('a mixed blood and urine report keeps its date and raises a critical serum potassium, also from a learned layout', () async {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.83\n'
      'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
      'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\t'
      'COMMON_TEST_RANK\n'
      '2823-3\tPotassium\tSer/Plas\tQn\tCHEM\tPotassium SerPl-sCnc\t'
      'Potassium [Moles/volume] in Serum or Plasma\tK\tmmol/L\t2\n'
      '39789-3\tPotassium\tBldV\tQn\tCHEM\tPotassium BldV-sCnc\t'
      'Potassium [Moles/volume] in Venous blood\tK\tmmol/L\t900\n'
      '2828-2\tPotassium\tUrine\tQn\tCHEM\tPotassium Ur-sCnc\t'
      'Potassium [Moles/volume] in Urine\tK\tmmol/L\t700\n',
    );
    final matching = withKnowledgeBase(kb);
    final pdfBytes = await _buildPagedLabPdf([
      const [
        'City Diagnostics',
        'Reported : 20/Jan/2025 08:30AM',
        'ELECTROLYTES - SERUM',
        'Test | Result | Unit | Reference Range',
        'Potassium | 6.8 | mmol/L | 3.5 - 5.1',
        'VITAMIN PROFILE WITH URINE IODINE',
        'Magnesium | 2.1 | mg/dL | 1.7 - 2.4',
        'URINE EXAMINATION',
        'Protein | Nil',
      ],
    ]);

    for (final strategy in [
      ExtractionStrategy.heuristic,
      ExtractionStrategy.learnedTemplate,
    ]) {
      final import = (await matching.extractFromPdf(
        file: PickedPdfFile(fileName: 'mixed.pdf', bytes: pdfBytes),
      ) as Success<PreparedPdfImport>).value;
      expect(import.initialDraft.strategyUsed, strategy);
      expect(import.initialDraft.reportDate, DateTime.utc(2025, 1, 20));
      expect(
        import.initialDraft.observations
            .firstWhere((o) => o.rawLabel == 'Magnesium')
            .specimen,
        isNot(Specimen.urine),
      );

      final saved = (await matching.commitReviewedImport(
        patientId: 'p1',
        pdfBytes: import.pdfBytes,
        document: import.document,
        reviewedDraft: import.initialDraft,
        retainPdf: false,
      ) as Success<CommittedReportImport>).value;
      const preferences = UnitPreferences(
        defaultSystem: UnitSystem.conventional,
      );
      final formatter = MetricDisplayFormatter(normalizer);
      final facts =
          (await FactsDocumentBuilder(
                    recordRepository: fhirRepo,
                    insights: HealthInsightsService(
                      recordRepository: fhirRepo,
                      formatter: formatter,
                      preferences: preferences,
                    ),
                    knowledge: FakeKnowledge(),
                    formatter: formatter,
                    preferences: preferences,
                  ).forReport(profileId: 'p1', reportId: saved.report.id)
                  as Success<ReportFacts>)
              .value;
      final potassium = normalizeReportResult(
        facts.results.firstWhere((r) => r.test.startsWith('Potassium')),
      );
      expect(potassium.canonicalCode, '2823-3');
      expect(potassium.severity, Severity.critical);
    }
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
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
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
    final prepared = await withMatching(kb: kb).extractFromPdf(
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

  test('hybrid ML bundle handles box layout, multi-line ranges, header filtering, accept gate, and logs without PII', () async {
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

    final wf = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [HeuristicReportExtractor(normalizer)],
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

    final extRes =
        (await wf.runExtraction(document: doc, pdfBytes: Uint8List(0))
                as Success<
                  ({IngestedPdfDocument document, ParsedReportDraft draft})
                >)
            .value;

    final rows = extRes.draft.observations;
    expect(rows.any((o) => o.rawLabel.contains('CIN')), isFalse);
    expect(rows.any((o) => o.rawLabel.contains('Footer')), isFalse);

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
    expect(eventNames, containsAll(['loinc_match', 'accept_gate', 'extract']));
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
  });

  group('a page the layout model labels', () {
    final document = IngestedPdfDocument(
      fileName: 'report.pdf',
      sha256: 'layout-model',
      sizeBytes: 1,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 600,
          height: 842,
          fullText: '',
          isLikelyScanned: false,
          blocks: [
            for (final (row, cells) in const [
              ['Test', 'Result', 'Range'],
              ['Protein', 'Negative', 'Negative'],
              ['Turbidity', 'Hazy', 'Clear'],
              ['Crystals', 'Brickdust', 'Absent'],
              ['pH', '6.5', '5.0-8.0'],
            ].indexed)
              for (final (column, text) in cells.indexed)
                PdfTextBlock(
                  text: text,
                  left: 40.0 + 200 * column,
                  top: 60.0 + 20 * row,
                  right: 40.0 + 200 * column + 5 * text.length,
                  bottom: 70.0 + 20 * row,
                ),
          ],
        ),
      ],
    );

    Future<List<String>> read(OnnxSessionPort? session) async {
      final bundle = LoadedMlBundle(
        loincService: HybridLoincService(
          normalizer: normalizer,
          encoderSession: _StubOnnxSession(Float32List(2)),
          tokenizer: WordPieceTokenizer(
            vocab: const {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3},
          ),
          index: LoincInt8Index(
            dim: 2,
            vectorsInt8: Int8List(0),
            scalesFloat32: Float32List(0),
            records: const [],
          ),
        ),
        acceptGate: const LgbmTreeEvaluator(trees: []),
        pageLabeler: session == null
            ? null
            : PageLabeler(
                session: session,
                roleTemperature: 1,
                knownUnits: const {},
              ),
      );
      final service = ReportImportWorkflowService(
        pdfIngestionService: workflow.pdfIngestionService,
        parsingPipeline: workflow.parsingPipeline,
        draftToFhirMapper: workflow.draftToFhirMapper,
        layoutTemplateLearner: workflow.layoutTemplateLearner,
        retentionSettingsRepository: workflow.retentionSettingsRepository,
        metricNormalizer: normalizer,
        mlBundle: () async => bundle,
      );
      final result = await service.runExtraction(
        document: document,
        pdfBytes: Uint8List(0),
      );
      final draft =
          (result
                  as Success<
                    ({IngestedPdfDocument document, ParsedReportDraft draft})
                  >)
              .value
              .draft;
      return [
        for (final row in draft.observations)
          '${row.rawLabel}: ${row.textValue ?? row.numericValue}',
      ];
    }

    test('gives the results whose words the app does not know', () async {
      final rows = await read(
        _StubLayoutSession(
          (center) => switch (center) {
            < 0.3 => WordRole.testName,
            < 0.6 => WordRole.value,
            _ => WordRole.refRange,
          },
        ),
      );
      expect(await read(null), isNot(contains('Crystals: Brickdust')));
      expect(rows, contains('Crystals: Brickdust'));
    });

    test('keeps the results the model takes for an explanation', () async {
      expect(
        await read(_StubLayoutSession((_) => WordRole.interpretationTable)),
        await read(null),
      );
    });

    test('is read by position when the model fails', () async {
      final rows = await read(_StubLayoutSession((_) => throw StateError('')));
      expect(rows, contains('pH: 6.5'));
      expect(rows, await read(null));
    });
  });

  test('abnormal summary page does not leak LIPID heading onto subsequent CBC page', () async {
    final session = _StubOnnxSession(Float32List.fromList([1.0, 0.0]));
    final tokenizer = WordPieceTokenizer(
      vocab: {
        '[PAD]': 0,
        '[UNK]': 1,
        '[CLS]': 2,
        '[SEP]': 3,
        'total': 4,
        'rbc': 5,
      },
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 0, 100, 0, 100, 0]),
      scalesFloat32: Float32List.fromList([0.01, 0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '787-2',
          component: 'Observation',
          shortName: 'MCV RBC Auto',
          longCommonName:
              'MCV [Entitic mean volume] in Red Blood Cells by Automated count',
          system: 'RBC',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['fL'],
          commonTestRank: 14,
          relatedNames: [],
        ),
        LoincIndexRecord(
          code: '786-4',
          component: 'Hemoglobin',
          shortName: 'MCHC RBC Auto-EntMCnc',
          longCommonName: 'MCHC [Entitic Mass/volume] in Red Blood Cells by Automated count',
          system: 'RBC',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['g/dL'],
          commonTestRank: 13,
          relatedNames: [],
        ),
        LoincIndexRecord(
          code: '789-8',
          component: 'Erythrocytes',
          shortName: 'RBC # Bld Auto',
          longCommonName: 'Erythrocytes [#/volume] in Blood by Automated count',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['10*6/uL'],
          commonTestRank: 16,
          relatedNames: [],
        ),
      ],
    );
    final hybrid = HybridLoincService(
      normalizer: normalizer,
      encoderSession: session,
      tokenizer: tokenizer,
      index: index,
      enableAliasFastPath: true,
    );
    final wf = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [HeuristicReportExtractor(normalizer)],
      ),
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: normalizer,
      hybridLoincService: () async => hybrid,
    );

    final pdfBytes = await _buildPagedLabPdf([
      [
        'Tests Outside Reference Range',
        'Test Name | Observed Value | Units | Bio. Ref. Interval.',
        'LIPID',
        'Triglycerides | 184 | mg/dL | < 150',
      ],
      [
        'Sample Type | Barcode : EDTA Whole Blood',
        'Test Name | Result | Unit | Bio. Ref. Interval.',
        'Total RBC | 5.04 | X 10^6/uL | 4.5 - 5.5',
        'Mean Corpuscular Volume (MCV) | 90.7 | fL | 83 - 101',
        'Mean Corp.Hemo. Conc (MCHC) | 30.9 | g/dL | 31.5 - 34.5',
      ],
    ]);

    final res = (await wf.extractFromPdf(
      file: PickedPdfFile(fileName: 'summary_and_cbc.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;

    final rows = res.initialDraft.observations;
    final rbc = rows.firstWhere((o) => o.rawLabel == 'Total RBC');
    final mcv = rows.firstWhere(
      (o) => o.rawLabel == 'Mean Corpuscular Volume (MCV)',
    );
    final mchc = rows.firstWhere(
      (o) => o.rawLabel == 'Mean Corp.Hemo. Conc (MCHC)',
    );

    expect(rbc.sectionHeading, isNull);
    expect(mcv.sectionHeading, isNull);
    expect(mchc.sectionHeading, isNull);

    expect(rbc.canonicalCode, '789-8');
    expect(mcv.canonicalCode, '787-2');
    expect(mcv.canonicalName, contains('MCV'));
    expect(mcv.canonicalName, isNot('Observation'));
    expect(mchc.canonicalCode, '786-4');
    expect(mchc.canonicalName, contains('MCHC'));
    expect(mchc.canonicalName, isNot('Hemoglobin'));
  });

  test('Stage 3a alias fast path overrides deceptive LOINC RELATEDNAMES2 exact matches for PCV and NEUTROPHILS', () async {
    final kb = LoincKnowledgeBase.parseTsv(
      '#LOINC\t2.83\n'
      'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
      'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK\n'
      '31111-8\tReticulocytes/Erythrocytes^^hematocrit adjusted\tBld\tQn\tHEM/BC\t'
      'Reticulocyte production index\tReticulocyte production index\tPCV\t%\t1470\n'
      '85376-2\tNeutrophil.PMA stimulated.DHR/Neutrophil.PMA stimulated.total\tBld\tQn\tHEM/BC\t'
      'Neut PMA DHR/Neut PMA NFr Bld FC\tNeutrophil.PMA stimulated.DHR/Neutrophil.PMA stimulated.total in Blood by Flow cytometry (FC)\t'
      'Neutrophils\t%\t6662\n'
      '4544-3\tErythrocyte/Blood\tBld\tQn\tHEM/BC\tHct VFr Bld Auto\t'
      'Hematocrit [Volume Fraction] of Blood by Automated count\tHct\t%\t28\n'
      '770-8\tNeutrophils/Leukocytes\tBld\tQn\tHEM/BC\tNeutrophils NFr Bld Auto\t'
      'Neutrophils/Leukocytes in Blood by Automated count\tNeut\t%\t35\n',
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 0, 100, 0]),
      scalesFloat32: Float32List.fromList([0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '4544-3',
          component: 'Erythrocyte/Blood',
          shortName: 'Hct VFr Bld Auto',
          longCommonName:
              'Hematocrit [Volume Fraction] of Blood by Automated count',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['%'],
          commonTestRank: 28,
          relatedNames: [],
        ),
        LoincIndexRecord(
          code: '770-8',
          component: 'Neutrophils/Leukocytes',
          shortName: 'Neutrophils NFr Bld Auto',
          longCommonName: 'Neutrophils/Leukocytes in Blood by Automated count',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['%'],
          commonTestRank: 35,
          relatedNames: [],
        ),
      ],
    );
    final session = _StubOnnxSession(Float32List.fromList([1.0, 0.0]));
    final hybrid = HybridLoincService(
      normalizer: normalizer,
      encoderSession: session,
      tokenizer: WordPieceTokenizer(
        vocab: {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3},
      ),
      index: index,
      enableAliasFastPath: true,
    );
    final wf = ReportImportWorkflowService(
      pdfIngestionService: workflow.pdfIngestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [HeuristicReportExtractor(normalizer)],
      ),
      draftToFhirMapper: workflow.draftToFhirMapper,
      layoutTemplateLearner: workflow.layoutTemplateLearner,
      retentionSettingsRepository: workflow.retentionSettingsRepository,
      metricNormalizer: normalizer,
      knowledgeBase: () async => kb,
      hybridLoincService: () async => hybrid,
    );

    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Apollo Diagnostics',
      dateLine: 'Date: 2025-01-20',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'PCV | 41.60 | % | 40 - 50',
        'NEUTROPHILS | 55 | % | 40 - 80',
        'GLUCOSE, FASTING , NAF PLASMA | 88 | mg/dL | 70 - 99',
        'EST. GLOMERULAR FILTRATION RATE (eGFR) | 96 | mL/min/1.73m2 | 90 - 120',
      ],
    );
    final res = (await wf.extractFromPdf(
      file: PickedPdfFile(fileName: 'apollo_cbc.pdf', bytes: pdfBytes),
    ) as Success<PreparedPdfImport>).value;

    final pcv = res.initialDraft.observations.firstWhere(
      (o) => o.rawLabel == 'PCV',
    );
    final neut = res.initialDraft.observations.firstWhere(
      (o) => o.rawLabel == 'NEUTROPHILS',
    );
    expect(pcv.canonicalCode, '4544-3');
    expect(pcv.canonicalName, contains('Hematocrit'));
    expect(neut.canonicalCode, '770-8');
    expect(neut.canonicalName, contains('Neutrophils/Leukocytes'));
    expect(
      [for (final o in res.initialDraft.observations.skip(2)) o.canonicalCode],
      ['2345-7', '33914-3'],
    );
    expect(session.batchSizes, isEmpty);
  });
}

/// Gives every word the role [roleAt] names for its horizontal centre, which
/// runs from 0 to 1 across the page.
class _StubLayoutSession implements OnnxSessionPort {
  _StubLayoutSession(this.roleAt);

  final WordRole Function(double center) roleAt;

  @override
  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> inputs) async {
    final centers = inputs['coords']!.float32Data!;
    final count = inputs['coords']!.shape[1];
    final roles = WordRole.values.length;
    final scores = Float32List(count * roles);
    for (var i = 0; i < count; i++) {
      scores[i * roles + roleAt(centers[i * 4]).index] = 9;
    }
    return {
      'role_logits': OnnxTensor.float32(scores, [1, count, roles]),
    };
  }

  @override
  Future<void> dispose() async {}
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
