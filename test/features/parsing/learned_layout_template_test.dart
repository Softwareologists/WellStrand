import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftLayoutTemplateRepository repository;
  late LayoutFingerprinter fingerprinter;
  late LayoutTemplateLearner learner;
  late MetricNormalizer normalizer;
  late LearnedTemplateExtractor templateExtractor;
  late _CountingFallbackExtractor llmRuntime;
  late ParsingPipeline pipeline;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_tpl_test_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'templates.db')),
        passphrase: 'template-test-passphrase',
        runInBackground: false,
      ),
    );
    final payloadCodec = CompressedPayloadCodec(HostZstdCompressionCodec());
    repository = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    fingerprinter = const LayoutFingerprinter();
    learner = LayoutTemplateLearner(
      fingerprinter: fingerprinter,
      repository: repository,
    );
    normalizer = MetricNormalizer();
    templateExtractor = LearnedTemplateExtractor(
      fingerprinter: fingerprinter,
      repository: repository,
      normalizer: normalizer,
    );
    llmRuntime = _CountingFallbackExtractor();
    pipeline = ParsingPipeline(extractors: [templateExtractor, llmRuntime]);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('learns non-standard column layout + custom alias, extracts next report with zero LLM calls, and increments confirmation count', () async {
    const report1 = IngestedPdfDocument(
      fileName: 'metro_panel_jan.pdf',
      sha256: 'hash-r1',
      sizeBytes: 1000,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Metro Diagnostics Lab
Patient: Alice Doe
Date: 2026-01-15
Analyte | Reference | Result | Unit
Hb-A | 12.0 - 15.5 | 13.8 | g/dL
FBS | 70 - 99 | 96 | mg/dL
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final confirmedDraft1 = ParsedReportDraft(
      reportTitle: 'Metabolic & CBC',
      vendorName: 'Metro Diagnostics Lab',
      reportDate: DateTime.utc(2026, 1, 15),
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.94,
      observations: const [
        ExtractedObservationDraft(
          id: 'c1',
          rawLabel: 'Hb-A',
          canonicalCode: '718-7',
          canonicalName: 'Hemoglobin',
          numericValue: 13.8,
          unit: 'g/dL',
          refLow: 12.0,
          refHigh: 15.5,
          rawReferenceText: '12.0 - 15.5',
          confidence: 0.95,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: 'c2',
          rawLabel: 'FBS',
          canonicalCode: '2345-7',
          canonicalName: 'Glucose [Mass/volume] in Serum or Plasma',
          numericValue: 96,
          unit: 'mg/dL',
          refLow: 70,
          refHigh: 99,
          rawReferenceText: '70 - 99',
          confidence: 0.94,
          sourcePage: 1,
        ),
      ],
    );

    final learnResult = await learner.learnFromConfirmedDraft(
      document: report1,
      confirmedDraft: confirmedDraft1,
    );
    expect(learnResult, isA<Success<VendorLayoutTemplates>>());
    final learnedVendor = (learnResult as Success<VendorLayoutTemplates>).value;
    expect(learnedVendor.confirmedCount, equals(1));
    expect(learnedVendor.templatesList, hasLength(1));
    final pageTpl = learnedVendor.templatesList.single;
    expect(pageTpl.columnMapping.labelColumn, equals(0));
    expect(pageTpl.columnMapping.referenceColumn, equals(1));
    expect(pageTpl.columnMapping.valueColumn, equals(2));
    expect(pageTpl.columnMapping.unitColumn, equals(3));

    const report2 = IngestedPdfDocument(
      fileName: 'metro_panel_mar.pdf',
      sha256: 'hash-r2',
      sizeBytes: 1050,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Metro Diagnostics Lab
Patient: Bob Smith
Date: 2026-03-20
Analyte | Reference | Result | Unit
Hb-A | 12.0 - 15.5 | 14.6 | g/dL
Creatinine | 0.6 - 1.3 | 0.95 | mg/dL
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final fastResult = await pipeline.extract(report2);
    expect(llmRuntime.callCount, equals(0));
    expect(fastResult, isA<Success<ParsedReportDraft>>());
    final draft2 = (fastResult as Success<ParsedReportDraft>).value;
    expect(draft2.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(draft2.vendorName, equals('Metro Diagnostics Lab'));
    expect(draft2.reportDate, equals(DateTime.utc(2026, 3, 20)));
    expect(draft2.observations, hasLength(2));

    final hb = draft2.observations.firstWhere((o) => o.rawLabel == 'Hb-A');
    expect(hb.canonicalCode, equals('718-7'));
    expect(hb.canonicalName, equals('Hemoglobin'));
    expect(hb.numericValue, equals(14.6));
    expect(hb.unit, equals('g/dL'));
    expect(hb.refLow, equals(12.0));
    expect(hb.refHigh, equals(15.5));

    final cr = draft2.observations.firstWhere(
      (o) => o.rawLabel == 'Creatinine',
    );
    expect(cr.canonicalCode, equals('2160-0'));
    expect(cr.numericValue, equals(0.95));

    final relearnResult = await learner.learnFromConfirmedDraft(
      document: report2,
      confirmedDraft: draft2,
    );
    expect(relearnResult, isA<Success<VendorLayoutTemplates>>());
    final updatedVendor =
        (relearnResult as Success<VendorLayoutTemplates>).value;
    expect(updatedVendor.confirmedCount, equals(2));
    expect(updatedVendor.templatesList.single.confirmedCount, equals(2));

    final allVendors =
        (await repository.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    expect(allVendors, hasLength(1));
    expect(allVendors.single.labelRules.containsKey('creatinine'), isTrue);
    expect(allVendors.single.labelRules.containsKey('hb a'), isTrue);
  });

  test('falls back to LLM on header mutation, delimiter change, silent body drift, and >20% spatial shift', () async {
    const baseReport = IngestedPdfDocument(
      fileName: 'apex_base.pdf',
      sha256: 'hash-apex-base',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 190,
              top: 80,
              right: 240,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 290,
              top: 80,
              right: 330,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 390,
              top: 80,
              right: 450,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 190,
              top: 110,
              right: 220,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 290,
              top: 110,
              right: 325,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 390,
              top: 110,
              right: 460,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'Glucose',
              left: 40,
              top: 130,
              right: 100,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '92',
              left: 190,
              top: 130,
              right: 210,
              bottom: 142,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 290,
              top: 130,
              right: 330,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '70 - 99',
              left: 390,
              top: 130,
              right: 450,
              bottom: 142,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );

    await learner.learnFromConfirmedDraft(
      document: baseReport,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Panel',
        vendorName: 'Apex Pathology',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.92,
        observations: [
          ExtractedObservationDraft(
            id: 'a1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.2,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.92,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'a2',
            rawLabel: 'Glucose',
            canonicalCode: '2345-7',
            numericValue: 92,
            unit: 'mg/dL',
            refLow: 70,
            refHigh: 99,
            confidence: 0.92,
            sourcePage: 1,
          ),
        ],
      ),
    );

    // 1-2pt spatial jitter still hits the learned template without invoking LLM.
    const jitteredReport = IngestedPdfDocument(
      fileName: 'apex_jitter.pdf',
      sha256: 'hash-jitter',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 41,
              top: 40,
              right: 161,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 42,
              top: 80,
              right: 82,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 192,
              top: 80,
              right: 242,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 291,
              top: 80,
              right: 331,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 392,
              top: 80,
              right: 452,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 42,
              top: 110,
              right: 122,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.5',
              left: 192,
              top: 110,
              right: 222,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 291,
              top: 110,
              right: 326,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 392,
              top: 110,
              right: 462,
              bottom: 122,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final jitterRes = await pipeline.extract(jitteredReport);
    expect(llmRuntime.callCount, equals(0));
    expect(
      (jitterRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );

    // 1. Header column reorder / extra column -> LLM fallback.
    const reorderedHeaderDoc = IngestedPdfDocument(
      fileName: 'apex_reordered.pdf',
      sha256: 'hash-reordered',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: 'Apex Pathology\nTest   Units   Result   Reference   Flag\nHemoglobin   g/dL   14.2   12.0 - 15.5   N',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final reorderedRes = await pipeline.extract(reorderedHeaderDoc);
    expect(llmRuntime.callCount, equals(1));
    expect(
      (reorderedRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );

    // 2. Delimiter change -> LLM fallback.
    const colonDoc = IngestedPdfDocument(
      fileName: 'apex_colon.pdf',
      sha256: 'hash-colon',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: 'Apex Pathology\nHemoglobin: 14.2 g/dL (12.0 - 15.5)',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final colonRes = await pipeline.extract(colonDoc);
    expect(llmRuntime.callCount, equals(2));
    expect(
      (colonRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );

    // 3. Silent body drift (header identical so hash matches, but body swaps unit and value columns).
    const silentDriftDoc = IngestedPdfDocument(
      fileName: 'apex_silent_drift.pdf',
      sha256: 'hash-silent',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 190,
              top: 80,
              right: 240,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 290,
              top: 80,
              right: 330,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 390,
              top: 80,
              right: 450,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 190,
              top: 110,
              right: 225,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 290,
              top: 110,
              right: 320,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 390,
              top: 110,
              right: 460,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'Glucose',
              left: 40,
              top: 130,
              right: 100,
              bottom: 142,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 190,
              top: 130,
              right: 230,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '92',
              left: 290,
              top: 130,
              right: 310,
              bottom: 142,
            ),
            PdfTextBlock(
              text: '70 - 99',
              left: 390,
              top: 130,
              right: 450,
              bottom: 142,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final silentRes = await pipeline.extract(silentDriftDoc);
    expect(llmRuntime.callCount, equals(3));
    expect(
      (silentRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );

    // 4. Spatial horizontal column shift > 20% page width changes columnBuckets -> LLM fallback.
    const shiftedDoc = IngestedPdfDocument(
      fileName: 'apex_shifted.pdf',
      sha256: 'hash-shifted',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 500,
          height: 800,
          fullText: '',
          blocks: [
            PdfTextBlock(
              text: 'Apex Pathology',
              left: 40,
              top: 40,
              right: 160,
              bottom: 54,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 80,
              right: 80,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 320,
              top: 80,
              right: 370,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 390,
              top: 80,
              right: 430,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 445,
              top: 80,
              right: 495,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 110,
              right: 120,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '14.2',
              left: 320,
              top: 110,
              right: 350,
              bottom: 122,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 390,
              top: 110,
              right: 425,
              bottom: 122,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 445,
              top: 110,
              right: 495,
              bottom: 122,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );
    final shiftedRes = await pipeline.extract(shiftedDoc);
    expect(llmRuntime.callCount, equals(4));
    expect(
      (shiftedRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );
  });

  test('supports multi-page continuations, colon key-value layouts, and granular page/vendor deletion', () async {
    const multiPageTabDoc = IngestedPdfDocument(
      fileName: 'multipage_tab.pdf',
      sha256: 'hash-mp',
      sizeBytes: 1200,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'North Lab\nTest\tResult\tUnit\tRange\nHemoglobin\t13.9\tg/dL\t12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose\t98\tmg/dL\t70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    await learner.learnFromConfirmedDraft(
      document: multiPageTabDoc,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Multi',
        vendorName: 'North Lab',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.95,
        observations: [
          ExtractedObservationDraft(
            id: 'm1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 13.9,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.95,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'm2',
            rawLabel: 'Glucose',
            canonicalCode: '2345-7',
            numericValue: 98,
            unit: 'mg/dL',
            refLow: 70,
            refHigh: 99,
            confidence: 0.95,
            sourcePage: 2,
          ),
        ],
      ),
    );

    final mpResult = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(0));
    final mpDraft = (mpResult as Success<ParsedReportDraft>).value;
    expect(mpDraft.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(mpDraft.observations, hasLength(2));
    expect(mpDraft.observations[0].sourcePage, equals(1));
    expect(mpDraft.observations[1].sourcePage, equals(2));

    const kvDoc1 = IngestedPdfDocument(
      fileName: 'clinic_kv_1.pdf',
      sha256: 'hash-kv1',
      sizeBytes: 500,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'City Clinic\nHemoglobin: 14.1 g/dL (12.0 - 15.5)\nUrine Ketones: Negative',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final kvLearn = await learner.learnFromConfirmedDraft(
      document: kvDoc1,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Clinic Check',
        vendorName: 'City Clinic',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.90,
        observations: [
          ExtractedObservationDraft(
            id: 'kv1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.1,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.92,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'kv2',
            rawLabel: 'Urine Ketones',
            textValue: 'Negative',
            confidence: 0.90,
            sourcePage: 1,
          ),
        ],
      ),
    );
    expect(kvLearn, isA<Success<VendorLayoutTemplates>>());
    final kvVendor = (kvLearn as Success<VendorLayoutTemplates>).value;

    const kvDoc2 = IngestedPdfDocument(
      fileName: 'clinic_kv_2.pdf',
      sha256: 'hash-kv2',
      sizeBytes: 500,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText:
              'City Clinic\nGlucose: 101 mg/dL (70 - 99)\nUrine Ketones: Trace',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final kvResult = await pipeline.extract(kvDoc2);
    expect(llmRuntime.callCount, equals(0));
    final kvDraft = (kvResult as Success<ParsedReportDraft>).value;
    expect(kvDraft.strategyUsed, equals(ExtractionStrategy.learnedTemplate));
    expect(kvDraft.observations, hasLength(2));
    expect(kvDraft.observations[0].numericValue, equals(101));
    expect(kvDraft.observations[1].textValue, equals('Trace'));

    // Deleting City Clinic's only page template removes the vendor row automatically.
    await repository.deletePageTemplate(
      vendorId: kvVendor.id,
      pageLayoutHash: kvVendor.templatesList.single.pageLayoutHash,
    );
    await pipeline.extract(kvDoc2);
    expect(llmRuntime.callCount, equals(1));

    final mpStillFast = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(1));
    expect(
      (mpStillFast as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );

    // Resetting all templates clears DB and forces LLM fallback on North Lab too.
    await repository.deleteAll();
    final remaining =
        (await repository.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    expect(remaining, isEmpty);

    final resetFallback = await pipeline.extract(multiPageTabDoc);
    expect(llmRuntime.callCount, equals(2));
    expect(
      (resetFallback as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.heuristic),
    );
  });

  test('extracts vendor signature past panel titles printed above the lab or clinic name', () async {
    const questCbc = IngestedPdfDocument(
      fileName: 'quest_cbc.pdf',
      sha256: 'hash-q-cbc',
      sizeBytes: 800,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
COMPLETE BLOOD COUNT
Quest Diagnostics
Test | Result | Unit | Reference
Hemoglobin | 14.0 | g/dL | 12.0 - 15.5
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    const questThyroid = IngestedPdfDocument(
      fileName: 'quest_thyroid.pdf',
      sha256: 'hash-q-tsh',
      sizeBytes: 800,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
THYROID PROFILE
Quest Diagnostics
Test | Result | Unit | Reference
TSH | 2.1 | mIU/L | 0.4 - 4.0
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final fpCbc = fingerprinter.fingerprint(questCbc)!;
    final fpThyroid = fingerprinter.fingerprint(questThyroid)!;
    expect(fpCbc.vendorSignature, equals('quest diagnostics'));
    expect(fpThyroid.vendorSignature, equals('quest diagnostics'));
    expect(fpCbc.layoutHash, equals(fpThyroid.layoutHash));

    await learner.learnFromConfirmedDraft(
      document: questCbc,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'COMPLETE BLOOD COUNT',
        vendorName: 'Quest Diagnostics',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.94,
        observations: [
          ExtractedObservationDraft(
            id: 'q1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.0,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.94,
            sourcePage: 1,
          ),
        ],
      ),
    );

    final thyroidRes = await pipeline.extract(questThyroid);
    expect(llmRuntime.callCount, equals(0));
    final thyroidDraft = (thyroidRes as Success<ParsedReportDraft>).value;
    expect(
      thyroidDraft.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
    expect(thyroidDraft.observations.single.rawLabel, equals('TSH'));

    // Boutique clinic without generic lab keyword still skips panel titles via Pass 2.
    const boutiqueLipid = IngestedPdfDocument(
      fileName: 'northstar_lipid.pdf',
      sha256: 'hash-ns-lipid',
      sizeBytes: 700,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
LIPID PANEL
Northstar Care
Test | Result | Unit | Reference
Total Cholesterol | 185 | mg/dL | < 200
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    const boutiqueLft = IngestedPdfDocument(
      fileName: 'northstar_lft.pdf',
      sha256: 'hash-ns-lft',
      sizeBytes: 700,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
LIVER FUNCTION TEST
Northstar Care
Test | Result | Unit | Reference
ALT | 24 | U/L | 7 - 56
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final fpLipid = fingerprinter.fingerprint(boutiqueLipid)!;
    final fpLft = fingerprinter.fingerprint(boutiqueLft)!;
    expect(fpLipid.vendorSignature, equals('northstar care'));
    expect(fpLft.vendorSignature, equals('northstar care'));
    expect(fpLipid.layoutHash, equals(fpLft.layoutHash));

    await learner.learnFromConfirmedDraft(
      document: boutiqueLipid,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'LIPID PANEL',
        vendorName: 'Northstar Care',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.93,
        observations: [
          ExtractedObservationDraft(
            id: 'b1',
            rawLabel: 'Total Cholesterol',
            canonicalCode: '2093-3',
            numericValue: 185,
            unit: 'mg/dL',
            refHigh: 200,
            confidence: 0.93,
            sourcePage: 1,
          ),
        ],
      ),
    );

    final lftRes = await pipeline.extract(boutiqueLft);
    expect(llmRuntime.callCount, equals(0));
    expect(
      (lftRes as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
  });

  test('appends new page templates to existing vendor mapping, shares vendor labelRules, and isolates page removal', () async {
    const chemBaseline = IngestedPdfDocument(
      fileName: 'harmony_chem.pdf',
      sha256: 'hash-harmony-1',
      sizeBytes: 900,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Harmony Diagnostics
Test | Result | Unit | Reference
Hb-X | 14.1 | g/dL | 12.0 - 15.5
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final initialLearn = await learner.learnFromConfirmedDraft(
      document: chemBaseline,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'Chemistry',
        vendorName: 'Harmony Diagnostics',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.94,
        observations: [
          ExtractedObservationDraft(
            id: 'h1',
            rawLabel: 'Hb-X',
            canonicalCode: '718-7',
            canonicalName: 'Hemoglobin',
            numericValue: 14.1,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.94,
            sourcePage: 1,
          ),
        ],
      ),
    );
    expect(initialLearn, isA<Success<VendorLayoutTemplates>>());
    expect(
      (initialLearn as Success<VendorLayoutTemplates>).value.pageTemplates,
      hasLength(1),
    );

    llmRuntime.responseBuilder = (_) => const ParsedReportDraft(
      vendorName: 'Harmony Diagnostics',
      reportTitle: 'Urinalysis',
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.9,
      observations: [
        ExtractedObservationDraft(
          id: 'h-1',
          rawLabel: 'Urine Ketones',
          textValue: 'Negative',
          confidence: 0.9,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: 'h-2',
          rawLabel: 'Urine Glucose',
          textValue: 'Negative',
          confidence: 0.9,
          sourcePage: 1,
        ),
      ],
    );

    const mixedDoc1 = IngestedPdfDocument(
      fileName: 'harmony_mixed_1.pdf',
      sha256: 'hash-harmony-mix1',
      sizeBytes: 1800,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Harmony Diagnostics
Test | Result | Unit | Reference
Glucose | 94 | mg/dL | 70 - 99
''',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Creatinine | 0.9 | mg/dL | 0.6 - 1.3',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 3,
          width: 595,
          height: 842,
          fullText: '''
Parameter | Result
Urine Ketones | Negative
Urine Glucose | Negative
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final mixedResult = await pipeline.extract(mixedDoc1);
    expect(mixedResult, isA<Success<ParsedReportDraft>>());
    final mixedDraft = (mixedResult as Success<ParsedReportDraft>).value;

    expect(llmRuntime.callCount, equals(1));
    expect(llmRuntime.recordedPrompts.single, contains('Urine Ketones'));
    expect(llmRuntime.recordedPrompts.single, isNot(contains('Glucose | 94')));
    expect(llmRuntime.recordedPrompts.single, isNot(contains('Creatinine')));
    expect(mixedDraft.observations, hasLength(4));

    // Confirming the mixed draft appends the 2-col layout into the SAME vendor row.
    final updatedLearn = await learner.learnFromConfirmedDraft(
      document: mixedDoc1,
      confirmedDraft: mixedDraft,
    );
    expect(updatedLearn, isA<Success<VendorLayoutTemplates>>());
    final harmonyVendor =
        (updatedLearn as Success<VendorLayoutTemplates>).value;
    expect(harmonyVendor.pageTemplates, hasLength(2));
    expect(harmonyVendor.labelRules.containsKey('hb x'), isTrue);

    final allVendors =
        (await repository.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    expect(allVendors, hasLength(1));
    expect(allVendors.single.pageTemplates, hasLength(2));

    // Second mixed PDF (including vendor-level custom alias 'Hb-X' on the 2-col page)
    // executes with 0 LLM calls and shares vendor labelRules across page templates.
    const mixedDoc2 = IngestedPdfDocument(
      fileName: 'harmony_mixed_2.pdf',
      sha256: 'hash-harmony-mix2',
      sizeBytes: 1400,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Harmony Diagnostics
Test | Result | Unit | Reference
TSH | 1.8 | mIU/L | 0.4 - 4.0
''',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: '''
Parameter | Result
Urine Ketones | Trace
Hb-X | 13.7
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final secondMixed = await pipeline.extract(mixedDoc2);
    expect(llmRuntime.callCount, equals(1));
    expect(secondMixed, isA<Success<ParsedReportDraft>>());
    final secondDraft = (secondMixed as Success<ParsedReportDraft>).value;
    expect(
      secondDraft.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
    expect(secondDraft.observations, hasLength(3));
    final sharedAliasObs = secondDraft.observations.firstWhere(
      (o) => o.rawLabel == 'Hb-X',
    );
    expect(sharedAliasObs.canonicalCode, equals('718-7'));
    expect(sharedAliasObs.canonicalName, equals('Hemoglobin'));
    expect(sharedAliasObs.unit, equals('g/dL'));

    // Deleting only the 2-col page template keeps the 4-col template intact on the vendor.
    final twoColHash = fingerprinter.fingerprintPages(mixedDoc2)[2]!.layoutHash;
    await repository.deletePageTemplate(
      vendorId: harmonyVendor.id,
      pageLayoutHash: twoColHash,
    );
    final afterOneRemoved =
        (await repository.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    expect(afterOneRemoved, hasLength(1));
    expect(afterOneRemoved.single.pageTemplates, hasLength(1));

    // Page 1 still fast-paths, only Page 2 escalates to LLM.
    await pipeline.extract(mixedDoc2);
    expect(llmRuntime.callCount, equals(2));
    expect(llmRuntime.recordedPrompts.last, contains('Urine Ketones'));
    expect(llmRuntime.recordedPrompts.last, isNot(contains('TSH')));
  });

  test('isolates silent body drift per page and handles unmatched cover pages gracefully', () async {
    const baseline = IngestedPdfDocument(
      fileName: 'zenith_base.pdf',
      sha256: 'hash-zenith-1',
      sizeBytes: 800,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Zenith Clinical Labs
Test | Result | Unit | Reference
Hemoglobin | 14.0 | g/dL | 12.0 - 15.5
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    await learner.learnFromConfirmedDraft(
      document: baseline,
      confirmedDraft: const ParsedReportDraft(
        reportTitle: 'CBC',
        vendorName: 'Zenith Clinical Labs',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.94,
        observations: [
          ExtractedObservationDraft(
            id: 'z1',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            numericValue: 14.0,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.94,
            sourcePage: 1,
          ),
        ],
      ),
    );

    // Page 1 has 4 valid rows; Page 2 swaps Result and Unit columns.
    const partialDriftDoc = IngestedPdfDocument(
      fileName: 'zenith_partial_drift.pdf',
      sha256: 'hash-zenith-drift',
      sizeBytes: 1500,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Zenith Clinical Labs
Test | Result | Unit | Reference
Hemoglobin | 14.2 | g/dL | 12.0 - 15.5
Glucose | 92 | mg/dL | 70 - 99
Creatinine | 0.9 | mg/dL | 0.6 - 1.3
TSH | 2.0 | mIU/L | 0.4 - 4.0
''',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: '''
Test | Result | Unit | Reference
Total Cholesterol | mg/dL | 188 | < 200
Triglycerides | mg/dL | 135 | < 150
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    llmRuntime.responseBuilder = (_) => const ParsedReportDraft(
      vendorName: 'Zenith Clinical Labs',
      reportTitle: 'Lipids',
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.9,
      observations: [
        ExtractedObservationDraft(
          id: 'z-1',
          rawLabel: 'Total Cholesterol',
          numericValue: 188,
          unit: 'mg/dL',
          refHigh: 200,
          confidence: 0.9,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: 'z-2',
          rawLabel: 'Triglycerides',
          numericValue: 135,
          unit: 'mg/dL',
          refHigh: 150,
          confidence: 0.9,
          sourcePage: 1,
        ),
      ],
    );

    final driftRes = await pipeline.extract(partialDriftDoc);
    expect(driftRes, isA<Success<ParsedReportDraft>>());
    final driftDraft = (driftRes as Success<ParsedReportDraft>).value;
    expect(llmRuntime.callCount, equals(1));
    expect(llmRuntime.recordedPrompts.single, contains('Total Cholesterol'));
    expect(llmRuntime.recordedPrompts.single, isNot(contains('Hemoglobin')));
    expect(driftDraft.observations, hasLength(6));
    expect(
      driftDraft.observations.where((o) => o.sourcePage == 2),
      hasLength(2),
    );

    // Cover letter on Page 1 (LLM yields 0 observations) + matching Page 2 succeeds cleanly.
    llmRuntime.responseBuilder = (_) => const ParsedReportDraft(
      vendorName: 'Zenith Clinical Labs',
      reportTitle: 'Cover',
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.9,
      observations: [],
    );

    const coverPlusTemplateDoc = IngestedPdfDocument(
      fileName: 'zenith_cover_plus_results.pdf',
      sha256: 'hash-zenith-cover',
      sizeBytes: 1100,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Zenith Clinical Labs\nThank you for choosing our clinic.',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: '''
Test | Result | Unit | Reference
Hemoglobin | 14.4 | g/dL | 12.0 - 15.5
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final coverRes = await pipeline.extract(coverPlusTemplateDoc);
    expect(coverRes, isA<Success<ParsedReportDraft>>());
    final coverDraft = (coverRes as Success<ParsedReportDraft>).value;
    expect(llmRuntime.callCount, equals(2));
    expect(coverDraft.observations, hasLength(1));
    expect(coverDraft.observations.single.sourcePage, equals(2));
    expect(coverDraft.observations.single.numericValue, equals(14.4));
  });
}

class _CountingFallbackExtractor implements ReportExtractor {
  int callCount = 0;
  final List<String> recordedPrompts = [];
  ParsedReportDraft Function(String prompt)? responseBuilder;

  @override
  String get extractorId => 'fallback_extractor';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    callCount++;
    final prompt = document.pages
        .map((p) => '--- PAGE ${p.pageNumber} ---\n${p.fullText}')
        .join('\n');
    recordedPrompts.add(prompt);
    if (responseBuilder != null) {
      final raw = responseBuilder!(prompt);
      final pageNumbers = [for (final p in document.pages) p.pageNumber];
      final mapped = [
        for (final obs in raw.observations)
          obs.copyWith(
            sourcePage:
                obs.sourcePage >= 1 && obs.sourcePage <= pageNumbers.length
                ? pageNumbers[obs.sourcePage - 1]
                : pageNumbers.first,
          ),
      ];
      return Success(raw.copyWith(observations: mapped));
    }
    return const Success(
      ParsedReportDraft(
        vendorName: 'Fallback Lab',
        reportTitle: 'Fallback Panel',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: [
          ExtractedObservationDraft(
            id: 'fb-1',
            rawLabel: 'Hemoglobin',
            numericValue: 14.2,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.9,
            sourcePage: 1,
          ),
        ],
      ),
    );
  }
}
