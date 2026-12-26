import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/metric_match_ai.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';

import '../../support/ffi_local_llm_runtime.dart';

void main() {
  final libPath = Platform.environment['PHR_LLM_E2E_LIB'] ?? '';
  final modelPath = Platform.environment['PHR_LLM_E2E_MODEL'] ?? '';
  final configured =
      libPath.isNotEmpty &&
      modelPath.isNotEmpty &&
      File(libPath).existsSync() &&
      File(modelPath).existsSync();
  final skipReason = configured
      ? null
      : 'Set PHR_LLM_E2E_LIB and PHR_LLM_E2E_MODEL '
            '(or run bash tool/llm/run-e2e-test.sh)';
  final runCorpus = Platform.environment['PHR_LLM_E2E_CORPUS'] == '1';

  group('native libphr_llm end-to-end pipeline', skip: skipReason, () {
    late FfiLocalLlmRuntime runtime;
    late MetricNormalizer normalizer;
    late ReportImportWorkflowService service;

    setUpAll(() async {
      runtime = FfiLocalLlmRuntime(libraryPath: libPath, modelPath: modelPath);
      final loaded = await runtime.ensureLoaded();
      expect(loaded, isA<Success<void>>());
      // ignore: avoid_print
      print('E2E backend=${runtime.backendInfo}');
      normalizer = MetricNormalizer();
      service = _buildWorkflowService(normalizer, runtime);
    });

    setUp(() {
      runtime.calls.clear();
    });

    tearDownAll(() async {
      await runtime.unload(LlmUnloadReason.idle);
    });

    test('multi-page import filters non-data pages, compacts prose, reuses KV cache, and parses real native JSON', () async {
      final doc = IngestedPdfDocument(
        fileName: 'synthetic_multi_panel.pdf',
        sha256: 'hash-e2e-multi',
        sizeBytes: 4096,
        pages: [
          _page(
            1,
            'SampleCover\n'
            'Patient Name : Jane Doe (30Y/F)\n'
            'Date : 15 Jan, 2026\n'
            'Test Asked : Wellness Panel\n'
            'Report Status : Complete Report\n'
            '25+ Years of Experience',
          ),
          _page(
            2,
            'Report Availability Summary\n'
            'TEST DETAILS   REPORT STATUS\n'
            'Lipids   Ready\n'
            'Metabolic   Ready',
          ),
          _page(
            3,
            'Tests Outside Reference Range\n'
            'Test Name   Observed Value   Units   Bio. Ref. Interval.\n'
            'TRIGLYCERIDES   180   mg/dL   < 150\n'
            'Disclaimer: The above listed is the summary of the parameters. '
            'Refer to the same in subsequent pages.',
          ),
          _page(
            4,
            'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.\n'
            'TRIGLYCERIDES   180   mg/dL   < 150\n'
            'HEMOGLOBIN   14.2   g/dL   13.0 - 17.0',
          ),
          _page(
            5,
            'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.\n'
            'Custom Marker   7.2   mg/dL   1.0 - 10.0\n'
            'Method: Immunoassay\n'
            'Clinical Significance:\n'
            'This explanatory paragraph should be stripped before LLM decoding.\n'
            'Scan QR to verify(valid for 30 days)',
          ),
          _page(
            6,
            'Clinical Chemistry Panel\n'
            'Glucose 96 mg/dL (70 - 99)\n'
            'Creatinine 0.9 mg/dL (0.6 - 1.2)',
          ),
          _page(
            7,
            'CONDITIONS OF REPORTING\n'
            'Condition clause 1\n'
            'Condition clause 2',
          ),
        ],
      );

      final fastResult = await service.runFastPass(
        document: doc,
        pdfBytes: Uint8List.fromList([1]),
      );
      expect(fastResult, isA<Success<FastPassResult>>());
      final fast = (fastResult as Success<FastPassResult>).value;
      expect(fast.aiCandidatePageNumbers, [5, 6]);
      expect(runtime.backendInfo, isNotEmpty);

      final token = LlmCancelToken();
      final refined = await token.run(
        () => service.refineDraftWithAi(
          document: doc,
          initialDraft: fast.draft,
          aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
          cancelToken: token,
          onProgress: (_, _) {},
        ),
      );

      expect(runtime.calls, hasLength(2));
      expect(runtime.calls[0].error, isNull);
      expect(runtime.calls[1].error, isNull);
      expect(runtime.calls[1].cachedPromptTokens, greaterThan(0));
      expect(
        refined.observations.where((o) => o.canonicalCode == '2571-8'),
        hasLength(1),
      );
      expect(
        refined.observations.where((o) => o.canonicalCode == '718-7'),
        hasLength(1),
      );
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('MetricMatchAiAdvisor executes schema-constrained match ranking and cancels native decode on timeout', () async {
      Future<Result<String>> generate({
        required String systemPrompt,
        required String userPrompt,
        required String jsonSchema,
      }) => runtime.generateStructuredJson(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        jsonSchema: jsonSchema,
      );

      const singleQuery = AiMatchQuery(
        rowId: 'row-1',
        label: 'Hemoglobin',
        specimen: Specimen.blood,
        unit: 'g/dL',
        candidates: [
          MatchCandidate(
            code: '718-7',
            name: 'Hemoglobin',
            tier: MatchTier.fuzzy,
          ),
          MatchCandidate(
            code: '4544-3',
            name: 'Hematocrit',
            tier: MatchTier.fuzzy,
          ),
        ],
      );

      final normalAdvisor = MetricMatchAiAdvisor(
        timeout: const Duration(seconds: 60),
        generator: () async => generate,
      );
      await normalAdvisor.rank([singleQuery]);
      expect(runtime.calls, isNotEmpty);
      expect(runtime.calls.last.error, isNull);

      final largeQueries = [
        for (var i = 0; i < 15; i++)
          AiMatchQuery(
            rowId: 'row-$i',
            label: 'Synthetic Analyte $i Panel Variant',
            specimen: Specimen.blood,
            unit: 'mg/dL',
            candidates: [
              for (var j = 0; j < 4; j++)
                MatchCandidate(
                  code: '10$i-$j',
                  name: 'Candidate Metric $i Option $j Description',
                  tier: MatchTier.fuzzy,
                ),
            ],
          ),
      ];

      final callsBeforeTimeout = runtime.calls.length;
      final shortTimeoutAdvisor = MetricMatchAiAdvisor(
        timeout: const Duration(milliseconds: 200),
        generator: () async => generate,
      );
      final stopwatch = Stopwatch()..start();
      final timedOut = await shortTimeoutAdvisor.rank(largeQueries);
      stopwatch.stop();
      await runtime.idle;

      expect(timedOut, isEmpty);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(runtime.calls, hasLength(callsBeforeTimeout + 1));
      expect(runtime.calls.last.cancelled, isTrue);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
      'LlmCancelToken aborts multi-page AI refinement promptly mid-generation',
      () async {
        String longPageText(int pageNumber) => [
          'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.',
          for (var i = 1; i <= 16; i++)
            'Panel${pageNumber}Marker$i   ${10 + i}.5   mg/dL   5 - 50',
        ].join('\n');

        final doc = IngestedPdfDocument(
          fileName: 'cancel_multi.pdf',
          sha256: 'hash-e2e-cancel',
          sizeBytes: 4096,
          pages: [
            _page(1, longPageText(1)),
            _page(2, longPageText(2)),
            _page(3, longPageText(3)),
          ],
        );

        final fast = (await service.runFastPass(
          document: doc,
          pdfBytes: Uint8List.fromList([1]),
        ) as Success<FastPassResult>).value;
        expect(fast.aiCandidatePageNumbers, [1, 2, 3]);

        final token = LlmCancelToken();
        final timer = Timer(const Duration(milliseconds: 150), token.cancel);
        final stopwatch = Stopwatch()..start();
        try {
          await token.run(
            () => service.refineDraftWithAi(
              document: doc,
              initialDraft: fast.draft,
              aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
              cancelToken: token,
              onProgress: (_, _) {},
            ),
          );
        } finally {
          timer.cancel();
        }
        stopwatch.stop();

        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 8)));
        expect(runtime.calls.length, lessThan(3));
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test(
      'corpus accuracy benchmark across digital lab reports',
      skip: runCorpus ? null : 'Set PHR_LLM_E2E_CORPUS=1 (or pass --corpus)',
      () async {
        final raw = await File(
          'tool/benchmark/corpus/real_digital_lab_reports.json',
        ).readAsString();
        final decoded = jsonDecode(raw) as Map<String, Object?>;
        final cases = (decoded['cases'] as List).cast<Map<String, Object?>>();
        const targetIds = [
          'india_labsmart_lft',
          'au_une_lft_si',
          'uk_randox_si_cards',
        ];

        var totalExpected = 0;
        var totalMatched = 0;

        for (final id in targetIds) {
          final entry = cases.firstWhere((c) => c['id'] == id);
          final rawPages = (entry['pages'] as List)
              .cast<Map<String, Object?>>();
          final expected = (entry['expectedObservations'] as List)
              .cast<Map<String, Object?>>();
          final pages = [
            for (final p in rawPages)
              _page(
                p['pageNumber']! as int,
                (p['layoutText'] ?? p['fullText'] ?? '') as String,
              ),
          ];
          final doc = IngestedPdfDocument(
            fileName: '${entry['fileName'] ?? '$id.pdf'}',
            sha256: 'corpus-$id',
            sizeBytes: 2048,
            pages: pages,
          );

          final beforeCalls = runtime.calls.length;
          final stopwatch = Stopwatch()..start();
          final fast = (await service.runFastPass(
            document: doc,
            pdfBytes: Uint8List.fromList([1]),
          ) as Success<FastPassResult>).value;
          final token = LlmCancelToken();
          final refined = await token.run(
            () => service.refineDraftWithAi(
              document: doc,
              initialDraft: fast.draft,
              aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
              cancelToken: token,
              onProgress: (_, _) {},
            ),
          );
          stopwatch.stop();

          final caseCalls = runtime.calls.sublist(beforeCalls);
          final cachedTokens = caseCalls.fold<int>(
            0,
            (sum, c) => sum + c.cachedPromptTokens,
          );
          final extractedValues = [
            for (final o in refined.observations)
              if (o.numericValue != null) o.numericValue!,
          ];
          var matched = 0;
          for (final exp in expected) {
            final numVal = exp['numericValue'];
            if (numVal is num) {
              final target = numVal.toDouble();
              final tol = target.abs() * 0.01 < 0.01
                  ? 0.01
                  : target.abs() * 0.01;
              if (extractedValues.any((v) => (v - target).abs() <= tol)) {
                matched++;
              }
            }
          }
          totalExpected += expected.length;
          totalMatched += matched;
          final recall = expected.isEmpty ? 1.0 : matched / expected.length;
          // ignore: avoid_print
          print(
            'CORPUS $id: recall=${(recall * 100).toStringAsFixed(1)}% '
            '($matched/${expected.length}) calls=${caseCalls.length} '
            'cachedTokens=$cachedTokens ms=${stopwatch.elapsedMilliseconds}',
          );
        }

        final aggregateRecall = totalExpected == 0
            ? 1.0
            : totalMatched / totalExpected;
        // ignore: avoid_print
        print(
          'CORPUS AGGREGATE: recall=${(aggregateRecall * 100).toStringAsFixed(1)}% '
          '($totalMatched/$totalExpected)',
        );
        expect(aggregateRecall, greaterThanOrEqualTo(0.75));
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  });
}

IngestedPdfPage _page(int pageNumber, String text) => IngestedPdfPage(
  pageNumber: pageNumber,
  width: 612,
  height: 792,
  fullText: text,
  blocks: const [],
  isLikelyScanned: false,
);

ReportImportWorkflowService _buildWorkflowService(
  MetricNormalizer normalizer,
  LocalLlmRuntime runtime,
) {
  final heuristic = HeuristicReportExtractor(normalizer);
  final localLlm = LocalLlmExtractor(
    runtime: runtime,
    jsonParser: LlmExtractionJsonParser(normalizer),
    hybridAuditor: ExtractionHybridAuditor(
      normalizer: normalizer,
      heuristicExtractor: heuristic,
    ),
  );
  return ReportImportWorkflowService(
    pdfIngestionService: _FakePdfIngestionService(),
    parsingPipeline: ParsingPipeline(extractors: [localLlm, heuristic]),
    draftToFhirMapper: DraftToFhirMapper(normalizer),
    layoutTemplateLearner: LayoutTemplateLearner(
      fingerprinter: const LayoutFingerprinter(),
      repository: _EmptyTemplateRepo(),
    ),
    retentionSettingsRepository: _InMemoryRetentionRepo(),
    metricNormalizer: normalizer,
  );
}

class _FakePdfIngestionService extends Fake implements PdfIngestionService {}

class _InMemoryRetentionRepo implements PdfRetentionSettingsRepository {
  @override
  Future<Result<PdfRetentionMode>> getGlobalMode() async =>
      const Success(PdfRetentionMode.keepCompressed);

  @override
  Future<Result<void>> setGlobalMode(PdfRetentionMode mode) async =>
      const Success(null);
}

class _EmptyTemplateRepo implements LayoutTemplateRepository {
  @override
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  ) async => const Success(null);

  @override
  Future<Result<List<VendorLayoutTemplates>>> listAllVendors() async =>
      const Success([]);

  @override
  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required String vendorName,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  }) => throw UnimplementedError();

  @override
  Future<Result<void>> deletePageTemplate({
    required String vendorId,
    required String pageLayoutHash,
  }) async => const Success(null);

  @override
  Future<Result<void>> deleteVendor(String vendorId) async =>
      const Success(null);

  @override
  Future<Result<void>> deleteAll() async => const Success(null);
}
