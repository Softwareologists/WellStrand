import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/notifications/background_processing_service.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/import_processing_view.dart';
import 'package:phr/features/import/presentation/observation_review_card.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/import/presentation/pending_import_banner.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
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
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class _RecordingNotifications implements BackgroundProcessingService {
  final List<String> events = [];
  final List<({String title, String body})> foregroundTexts = [];
  final List<({String title, String body})> readyTexts = [];
  int permissionRequests = 0;

  @override
  Future<bool> requestNotificationPermission() async {
    permissionRequests++;
    events.add('requestPermission');
    return true;
  }

  @override
  Future<void> startImportForeground({
    required String title,
    required String body,
    required int current,
    required int total,
  }) async {
    events.add('startForeground');
    foregroundTexts.add((title: title, body: body));
  }

  @override
  Future<void> updateImportProgress({
    required String title,
    required String body,
    required int current,
    required int total,
  }) async {
    events.add('updateProgress:$current/$total');
    foregroundTexts.add((title: title, body: body));
  }

  @override
  Future<void> stopImportForeground() async {
    events.add('stopForeground');
  }

  @override
  Future<void> showImportReadyNotification({
    required String title,
    required String body,
  }) async {
    events.add('showReady');
    readyTexts.add((title: title, body: body));
  }

  @override
  Future<void> cancelImportNotifications() async {
    events.add('cancel');
  }
}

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

class _PartialTemplateExtractor implements PartialPageExtractor {
  _PartialTemplateExtractor({required this.coveredPage});

  final int coveredPage;

  @override
  String get extractorId => 'learned_template';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(IngestedPdfDocument doc) async =>
      const Failure(ParsingFailure('Use extractPartial'));

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document,
  ) async {
    final remaining = [
      for (final p in document.pages)
        if (p.pageNumber != coveredPage) p.pageNumber,
    ];
    return Success(
      PartialExtractionResult(
        matchedDraft: ParsedReportDraft(
          reportTitle: 'Lab Report',
          vendorName: 'Acme Lab',
          overallConfidence: 0.92,
          strategyUsed: ExtractionStrategy.learnedTemplate,
          observations: [
            ExtractedObservationDraft(
              id: 'tpl-1',
              rawLabel: 'Hemoglobin',
              numericValue: 13.8,
              unit: 'g/dL',
              confidence: 0.95,
              sourcePage: coveredPage,
            ),
          ],
        ),
        remainingPageNumbers: remaining,
      ),
    );
  }
}

class _StaticHeuristicExtractor implements ReportExtractor {
  _StaticHeuristicExtractor(this.observations);

  final List<ExtractedObservationDraft> observations;

  @override
  String get extractorId => 'heuristic';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    final pages = {for (final p in document.pages) p.pageNumber};
    return Success(
      ParsedReportDraft(
        reportTitle: 'Lab Report',
        vendorName: 'Unknown Lab',
        overallConfidence: 0.72,
        strategyUsed: ExtractionStrategy.heuristic,
        observations: [
          for (final obs in observations)
            if (pages.contains(obs.sourcePage)) obs,
        ],
      ),
    );
  }
}

class _StubAiExtractor implements ReportExtractor {
  _StubAiExtractor({required this.pageHandler});

  final Future<Result<ParsedReportDraft>> Function(int pageNumber) pageHandler;
  final List<int> seenPages = [];

  @override
  String get extractorId => 'local_llm';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.localLlm;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    final page = document.pages.first.pageNumber;
    seenPages.add(page);
    return pageHandler(page);
  }
}

class _FakePdfPicker implements PdfFilePicker {
  @override
  Future<Result<PickedPdfFile?>> pickPdf() async => Success(
    PickedPdfFile(
      fileName: 'bloodwork.pdf',
      bytes: Uint8List.fromList([1, 2, 3]),
    ),
  );
}

class _FakePdfIngestionService extends Fake implements PdfIngestionService {}

class _TwoPassWorkflow extends Fake implements ReportImportWorkflowService {
  final Completer<void> finishAi = Completer<void>();

  @override
  bool get canReadScannedPages => false;

  @override
  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async => const Success((
    document: IngestedPdfDocument(
      fileName: 'bloodwork.pdf',
      sha256: 'abc',
      sizeBytes: 3,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 100,
          height: 100,
          fullText: 'Sodium 140 mmol/L',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    ),
    defaultRetainPdf: true,
  ));

  @override
  Future<Result<FastPassResult>> runFastPass({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async => Success(
    FastPassResult(
      document: document,
      draft: const ParsedReportDraft(
        reportTitle: 'Thyrocare Sensitive Lab',
        vendorName: 'Thyrocare',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.72,
        observations: [
          ExtractedObservationDraft(
            id: 'h-1',
            rawLabel: 'SODIUM I.S.E - INDIRECT',
            numericValue: 140,
            unit: 'mmol/L',
            confidence: 0.72,
            sourcePage: 1,
          ),
        ],
      ),
      aiCandidatePageNumbers: const [1],
    ),
  );

  @override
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
    onProgress(
      initialDraft,
      ImportProcessingProgress(
        phase: ImportProcessingPhase.refiningWithAi,
        totalPages: document.pages.length,
        aiTargetPages: aiCandidatePageNumbers,
        currentAiPage: aiCandidatePageNumbers.isEmpty
            ? null
            : aiCandidatePageNumbers.first,
      ),
    );
    await finishAi.future;
    if (cancelToken.isCancelled) return initialDraft;
    final refined = initialDraft.copyWith(
      strategyUsed: ExtractionStrategy.localLlm,
      observations: const [
        ExtractedObservationDraft(
          id: 'ai-1',
          rawLabel: 'Sodium',
          numericValue: 140,
          unit: 'mmol/L',
          confidence: 0.96,
          sourcePage: 1,
          aiRefinementStatus: AiRefinementStatus.aiRefined,
        ),
      ],
    );
    onProgress(
      refined,
      ImportProcessingProgress(
        phase: ImportProcessingPhase.refiningWithAi,
        totalPages: document.pages.length,
        aiTargetPages: aiCandidatePageNumbers,
        aiCompletedPages: aiCandidatePageNumbers.toSet(),
        refinedCount: 1,
      ),
    );
    return refined;
  }
}

IngestedPdfPage _page(int n, String text) => IngestedPdfPage(
  pageNumber: n,
  width: 600,
  height: 800,
  fullText: text,
  blocks: const [],
  isLikelyScanned: false,
);

void main() {
  test('ExtractionHybridAuditor tags aiVerified, aiRefined, foundByAi, and fastPass', () {
    final normalizer = MetricNormalizer();
    final auditor = ExtractionHybridAuditor(
      normalizer: normalizer,
      heuristicExtractor: HeuristicReportExtractor(normalizer),
    );
    final page = _page(
      1,
      'Test Name                 Result    Units     Reference Range\n'
      'Hemoglobin                13.5      g/dL      12.0 - 16.0\n'
      'Glucose                   95        mg/dL     70 - 100\n'
      'Creatinine                0.9       mg/dL     0.6 - 1.2\n',
    );
    final merge = auditor.mergeAndAuditPage(
      page: page,
      llmObservations: const [
        ExtractedObservationDraft(
          id: '1',
          rawLabel: 'Hemoglobin',
          canonicalCode: '718-7',
          numericValue: 13.5,
          unit: 'g/dL',
          refLow: 12.0,
          refHigh: 16.0,
          confidence: 0.95,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: '2',
          rawLabel: 'Fasting Glucose',
          canonicalCode: '2345-7',
          numericValue: 95,
          unit: 'mg/dL',
          refLow: 70,
          refHigh: 100,
          confidence: 0.95,
          sourcePage: 1,
        ),
        ExtractedObservationDraft(
          id: '3',
          rawLabel: 'Serum Ferritin',
          canonicalCode: '2276-4',
          numericValue: 64,
          unit: 'ng/mL',
          confidence: 0.92,
          sourcePage: 1,
        ),
      ],
      idOffset: 0,
    );

    final byLabel = {for (final o in merge.observations) o.rawLabel: o};
    expect(
      byLabel['Hemoglobin']?.aiRefinementStatus,
      AiRefinementStatus.aiVerified,
    );
    expect(
      byLabel['Fasting Glucose']?.aiRefinementStatus,
      AiRefinementStatus.aiRefined,
    );
    expect(
      byLabel['Serum Ferritin']?.aiRefinementStatus,
      AiRefinementStatus.foundByAi,
    );
    expect(
      byLabel['Creatinine']?.aiRefinementStatus,
      AiRefinementStatus.fastPass,
    );
  });

  test('ReportImportWorkflowService skips learned-template pages and survives single-page AI failure', () async {
    final normalizer = MetricNormalizer();
    final ai = _StubAiExtractor(
      pageHandler: (page) async {
        if (page == 2) {
          return const Failure(ParsingFailure('timeout on page 2'));
        }
        return const Success(
          ParsedReportDraft(
            reportTitle: 'Lab Report',
            vendorName: 'Acme',
            strategyUsed: ExtractionStrategy.localLlm,
            overallConfidence: 0.95,
            observations: [
              ExtractedObservationDraft(
                id: 'ai-p3',
                rawLabel: 'Sodium',
                numericValue: 141,
                unit: 'mmol/L',
                confidence: 0.95,
                sourcePage: 3,
                aiRefinementStatus: AiRefinementStatus.aiRefined,
              ),
            ],
          ),
        );
      },
    );

    final service = ReportImportWorkflowService(
      pdfIngestionService: _FakePdfIngestionService(),
      parsingPipeline: ParsingPipeline(
        extractors: [
          _PartialTemplateExtractor(coveredPage: 1),
          ai,
          _StaticHeuristicExtractor(const [
            ExtractedObservationDraft(
              id: 'h-p2',
              rawLabel: 'Potassium',
              numericValue: 4.2,
              unit: 'mmol/L',
              confidence: 0.72,
              sourcePage: 2,
            ),
            ExtractedObservationDraft(
              id: 'h-p3',
              rawLabel: 'SODIUM I.S.E',
              numericValue: 141,
              unit: 'mmol/L',
              confidence: 0.70,
              sourcePage: 3,
            ),
          ]),
        ],
      ),
      draftToFhirMapper: DraftToFhirMapper(normalizer),
      layoutTemplateLearner: LayoutTemplateLearner(
        fingerprinter: const LayoutFingerprinter(),
        repository: _EmptyTemplateRepo(),
      ),
      retentionSettingsRepository: _InMemoryRetentionRepo(),
      metricNormalizer: normalizer,
    );

    final doc = IngestedPdfDocument(
      fileName: 'multi.pdf',
      sha256: 'hash',
      sizeBytes: 100,
      pages: [
        _page(1, 'Hemoglobin 13.8 g/dL'),
        _page(2, 'Potassium 4.2 mmol/L'),
        _page(3, 'SODIUM I.S.E 141 mmol/L'),
      ],
    );

    final fastResult = await service.runFastPass(
      document: doc,
      pdfBytes: Uint8List.fromList([1]),
    );
    expect(fastResult, isA<Success<FastPassResult>>());
    final fast = (fastResult as Success<FastPassResult>).value;
    expect(fast.aiCandidatePageNumbers, [2, 3]);

    final progressEvents = <ImportProcessingProgress>[];
    final refined = await service.refineDraftWithAi(
      document: fast.document,
      initialDraft: fast.draft,
      aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
      cancelToken: LlmCancelToken(),
      onProgress: (_, p) => progressEvents.add(p),
    );

    expect(ai.seenPages, [2, 3]);
    expect(progressEvents, isNotEmpty);
    expect(progressEvents.last.failedPages, contains(2));
    expect(
      refined.observations.any(
        (o) =>
            o.rawLabel == 'Potassium' &&
            o.aiRefinementStatus == AiRefinementStatus.fastPass,
      ),
      isTrue,
    );
    expect(
      refined.observations.any(
        (o) =>
            o.rawLabel == 'Sodium' &&
            o.aiRefinementStatus == AiRefinementStatus.aiRefined,
      ),
      isTrue,
    );
    expect(
      refined.observations.any(
        (o) => o.rawLabel == 'Hemoglobin' && o.sourcePage == 1,
      ),
      isTrue,
    );
  });

  test('PdfImportController requests notification permission, holds wake lease, and sends privacy-safe notifications', () async {
    final workflow = _TwoPassWorkflow();
    final notifications = _RecordingNotifications();
    var leaseBegun = 0;
    var leaseEnded = 0;
    final container = ProviderContainer(
      overrides: [
        pdfFilePickerPortProvider.overrideWithValue(_FakePdfPicker()),
        reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
        backgroundProcessingServiceProvider.overrideWithValue(notifications),
        importBackgroundWorkLeaseProvider.overrideWithValue((
          begin: () => leaseBegun++,
          end: () async => leaseEnded++,
        )),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(pdfImportControllerProvider.notifier);
    controller.setImportScreenVisible(false);
    final run = controller.pickAndExtract(
      targetProfile: const ProfileSummary(
        patient: FhirPatient(
          id: 'p1',
          displayName: 'Priya',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: 'Manual',
          ),
        ),
        reportCount: 0,
        observationCount: 0,
      ),
    );

    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(pdfImportControllerProvider).stage,
      PdfImportStage.processingAi,
    );
    expect(notifications.permissionRequests, 1);
    expect(leaseBegun, 1);
    expect(leaseEnded, 0);

    for (final msg in notifications.foregroundTexts) {
      expect(msg.title.toLowerCase(), isNot(contains('thyrocare')));
      expect(msg.body.toLowerCase(), isNot(contains('sodium')));
    }

    workflow.finishAi.complete();
    await run;

    expect(
      container.read(pdfImportControllerProvider).stage,
      PdfImportStage.reviewing,
    );
    expect(leaseEnded, 1);
    expect(notifications.events, contains('stopForeground'));
    expect(notifications.readyTexts, hasLength(1));
    expect(
      notifications.readyTexts.single.title.toLowerCase(),
      isNot(contains('thyrocare')),
    );
  });

  testWidgets(
    'ImportProcessingView renders progress, read-only preview, and actions',
    (tester) async {
      var continued = false;
      var skipped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ImportProcessingView(
              fileName: 'lab.pdf',
              draft: const ParsedReportDraft(
                reportTitle: 'Lab',
                vendorName: 'Acme',
                strategyUsed: ExtractionStrategy.heuristic,
                overallConfidence: 0.8,
                observations: [
                  ExtractedObservationDraft(
                    id: '1',
                    rawLabel: 'Hemoglobin',
                    numericValue: 14,
                    unit: 'g/dL',
                    confidence: 0.9,
                    sourcePage: 1,
                    aiRefinementStatus: AiRefinementStatus.aiVerified,
                  ),
                  ExtractedObservationDraft(
                    id: '2',
                    rawLabel: 'Sodium',
                    numericValue: 140,
                    unit: 'mmol/L',
                    confidence: 0.8,
                    sourcePage: 2,
                    aiRefinementStatus: AiRefinementStatus.fastPass,
                  ),
                ],
              ),
              progress: const ImportProcessingProgress(
                phase: ImportProcessingPhase.refiningWithAi,
                totalPages: 2,
                aiTargetPages: [1, 2],
                aiCompletedPages: {1},
                currentAiPage: 2,
                verifiedCount: 1,
              ),
              onContinueInBackground: () => continued = true,
              onSkipAndReview: () => skipped = true,
            ),
          ),
        ),
      );

      expect(find.text('Refining with AI · Page 2 of 2'), findsOneWidget);
      expect(find.text('Live preview (read-only)'), findsOneWidget);
      expect(find.text('Checked by AI'), findsOneWidget);
      expect(find.text('Refining...'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('continue_in_background_button')),
      );
      await tester.tap(find.byKey(const ValueKey('skip_ai_review_button')));
      expect(continued, isTrue);
      expect(skipped, isTrue);
    },
  );

  testWidgets(
    'ObservationReviewCard displays AI provenance labels when enabled',
    (tester) async {
      Widget card(AiRefinementStatus status) => ObservationReviewCard(
        observation: ExtractedObservationDraft(
          id: status.name,
          rawLabel: 'Test ${status.name}',
          numericValue: 10,
          unit: 'mg/dL',
          confidence: 0.95,
          sourcePage: 1,
          aiRefinementStatus: status,
        ),
        interpretation: null,
        showAiProvenance: true,
        onCheck: () {},
        onRemove: () {},
        onApprove: () {},
        onAcceptMatch: (_) {},
        onKeepSeparate: () {},
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                card(AiRefinementStatus.aiVerified),
                card(AiRefinementStatus.aiRefined),
                card(AiRefinementStatus.foundByAi),
                card(AiRefinementStatus.fastPass),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Checked by AI'), findsOneWidget);
      expect(find.text('AI refined'), findsOneWidget);
      expect(find.text('Found by AI'), findsOneWidget);
      expect(find.text('Fast pass'), findsOneWidget);
    },
  );

  testWidgets('PendingImportBanner shows active progress and tap resumes', (
    tester,
  ) async {
    var tapped = false;
    final workflow = _TwoPassWorkflow();
    await tester.pumpWidget(
      PhRProviderScopeTestHelper.wrap(
        overrides: [
          pdfFilePickerPortProvider.overrideWithValue(_FakePdfPicker()),
          reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
          backgroundProcessingServiceProvider.overrideWithValue(
            const NoopBackgroundProcessingService(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                return Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => unawaited(
                        ref
                            .read(pdfImportControllerProvider.notifier)
                            .pickAndExtract(),
                      ),
                      child: const Text('Start'),
                    ),
                    PendingImportBanner(onTap: () => tapped = true),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('pending_import_banner')), findsNothing);
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('pending_import_banner')), findsOneWidget);
    expect(find.text('Processing lab report · Page 1 of 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pending_import_banner')));
    expect(tapped, isTrue);

    workflow.finishAi.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text('Lab report ready to review'), findsOneWidget);
  });

  test('multi-page report skips cover, availability summary, disclaimer, duplicate abnormal summary, and clean fast-pass pages while refining incomplete, dense, and unrecognized pages', () async {
    final normalizer = MetricNormalizer();
    final prompts = <String>[];
    final runtime = _CallbackLocalLlmRuntime((userPrompt) async {
      prompts.add(userPrompt);
      if (userPrompt.contains('--- PAGE 7 ---')) {
        return const Success(
          '{"vendorName":"Acme Labs","reportTitle":"Health Check","reportDate":"2026-01-15","observations":[]}',
        );
      }
      if (userPrompt.contains('--- PAGE 8 CHUNK')) {
        return const Success(
          '{"vendorName":"Acme Labs","reportTitle":"CBC","reportDate":"2026-01-15","observations":['
          '{"label":"HEMOGLOBIN","numericValue":14.0,"unit":"g/dL","refLow":13.0,"refHigh":17.0}'
          ']}',
        );
      }
      return const Success(
        '{"vendorName":"Acme Labs","reportTitle":"Special","reportDate":"2026-01-15","observations":['
        '{"label":"Custom Marker","numericValue":7.2,"unit":"mg/dL","refLow":1.0,"refHigh":10.0}'
        ']}',
      );
    });
    final service = _realWorkflowService(normalizer, runtime);

    final denseRows = [
      'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.',
      for (var i = 1; i <= 24; i++) 'Marker$i   ${10 + i}   mg/dL   5 - 50',
      'HEMOGLOBIN   14.0   g/dL   13.0 - 17.0',
    ].join('\n');
    final summaryLines = [
      'Report Availability Summary',
      'TEST DETAILS   REPORT STATUS',
      for (var i = 1; i <= 10; i++) 'Panel $i   Ready',
    ].join('\n');
    final disclaimerLines = [
      'CONDITIONS OF REPORTING',
      for (var i = 1; i <= 10; i++) 'Condition clause number $i for lab report',
    ].join('\n');

    final doc = IngestedPdfDocument(
      fileName: 'multi_synthetic.pdf',
      sha256: 'hash-real',
      sizeBytes: 2048,
      pages: [
        _page(1, 'SampleCover\nLAB REPORTS'),
        _page(
          2,
          'Patient Name : Jane Doe (30Y/F)\nDate : 15 Jan, 2026\n'
          'Test Asked : Wellness Panel\nReport Status : Complete Report\n'
          '25+ Years of Experience',
        ),
        _page(3, summaryLines),
        _page(
          4,
          'Tests Outside Reference Range\n'
          'Test Name   Observed Value   Units   Bio. Ref. Interval.\n'
          'TRIGLYCERIDES   180   mg/dL   < 150\n'
          'Disclaimer: The above listed is the summary of the parameters. '
          'Refer to the same in subsequent pages.',
        ),
        _page(
          5,
          'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.\n'
          'TRIGLYCERIDES   180   mg/dL   < 150',
        ),
        _page(
          6,
          'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.\n'
          'Custom Marker   7.2   mg/dL   1.0 - 10.0',
        ),
        _page(7, 'Unrecognized addendum notes 123'),
        _page(8, denseRows),
        _page(9, disclaimerLines),
      ],
    );

    final fastResult = await service.runFastPass(
      document: doc,
      pdfBytes: Uint8List.fromList([1]),
    );
    expect(fastResult, isA<Success<FastPassResult>>());
    final fast = (fastResult as Success<FastPassResult>).value;
    expect(fast.aiCandidatePageNumbers, [6, 8, 7]);
    expect(
      fast.draft.observations.where(
        (o) => o.canonicalCode == '2571-8' && o.sourcePage == 4,
      ),
      isEmpty,
    );
    expect(
      fast.draft.observations.where(
        (o) => o.canonicalCode == '2571-8' && o.sourcePage == 5,
      ),
      hasLength(1),
    );

    final progressEvents = <ImportProcessingProgress>[];
    final refined = await service.refineDraftWithAi(
      document: fast.document,
      initialDraft: fast.draft,
      aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
      cancelToken: LlmCancelToken(),
      onProgress: (_, p) => progressEvents.add(p),
    );

    expect(progressEvents.last.failedPages, isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 1 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 2 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 3 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 4 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 5 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 6 ---')), hasLength(1));
    expect(prompts.where((p) => p.contains('--- PAGE 7 ---')), hasLength(1));
    expect(prompts.where((p) => p.contains('--- PAGE 7 CHUNK')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 8 ---')), isEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 8 CHUNK')), isNotEmpty);
    expect(prompts.where((p) => p.contains('--- PAGE 9 ---')), isEmpty);
    expect(refined.reportDate, DateTime.utc(2026, 1, 15));
    expect(
      refined.warnings.any((w) => w.contains('contained no lab observations')),
      isFalse,
    );
  });

  test(
    'standalone single-page abnormal summary is preserved and not discarded',
    () async {
      final normalizer = MetricNormalizer();
      final runtime = _CallbackLocalLlmRuntime(
        (_) async => const Success(
          '{"observations":[{"label":"Triglycerides","numericValue":180,"unit":"mg/dL","refHigh":150}]}',
        ),
      );
      final service = _realWorkflowService(normalizer, runtime);
      final doc = IngestedPdfDocument(
        fileName: 'summary_only.pdf',
        sha256: 'hash-summary-only',
        sizeBytes: 512,
        pages: [
          _page(
            1,
            'Tests Outside Reference Range\n'
            'Test Name   Observed Value   Units   Bio. Ref. Interval.\n'
            'TRIGLYCERIDES   180   mg/dL   < 150',
          ),
        ],
      );

      final fast = (await service.runFastPass(
        document: doc,
        pdfBytes: Uint8List.fromList([1]),
      ) as Success<FastPassResult>).value;
      expect(fast.draft.observations, hasLength(1));
      expect(fast.draft.observations.first.canonicalCode, '2571-8');
    },
  );

  test('digital page with missed measurement row after interleaved prose stays in AI candidates', () async {
    final normalizer = MetricNormalizer();
    final runtime = _CallbackLocalLlmRuntime(
      (_) async => const Success('{"observations":[]}'),
    );
    final service = _realWorkflowService(normalizer, runtime);
    final doc = IngestedPdfDocument(
      fileName: 'interleaved_prose.pdf',
      sha256: 'hash-interleaved-prose',
      sizeBytes: 512,
      pages: [
        _page(
          1,
          'TEST NAME   VALUE   UNITS   Bio. Ref. Interval.\n'
          'TRIGLYCERIDES   180   mg/dL   < 150\n'
          'Method: Enzymatic colorimetric\n'
          'Clinical Significance:\n'
          'Elevated triglycerides may increase cardiovascular risk.\n'
          'Ketones   Dipstick   Negative   Absent',
        ),
      ],
    );

    final fast = (await service.runFastPass(
      document: doc,
      pdfBytes: Uint8List.fromList([1]),
    ) as Success<FastPassResult>).value;
    expect(fast.draft.observations, hasLength(1));
    expect(fast.draft.observations.first.canonicalCode, '2571-8');
    expect(fast.aiCandidatePageNumbers, [1]);
  });

  test('single-page LLM failure with real ExtractionHybridAuditor keeps all fast-pass rows intact', () async {
    final normalizer = MetricNormalizer();
    final runtime = _CallbackLocalLlmRuntime(
      (_) async => const Success('not valid json'),
    );
    final service = _realWorkflowService(normalizer, runtime);

    final doc = IngestedPdfDocument(
      fileName: 'lab.pdf',
      sha256: 'hash-fail',
      sizeBytes: 512,
      pages: [
        _page(
          1,
          'Test Name   Value   Units   Reference Range\n'
          'Hemoglobin   14.1   g/dL   13.0 - 17.0\n'
          'Custom Obscure Marker   7.2   mg/dL   1.0 - 10.0',
        ),
      ],
    );

    final fast = (await service.runFastPass(
      document: doc,
      pdfBytes: Uint8List.fromList([1]),
    ) as Success<FastPassResult>).value;
    expect(fast.draft.observations, hasLength(2));

    final progressEvents = <ImportProcessingProgress>[];
    final refined = await service.refineDraftWithAi(
      document: fast.document,
      initialDraft: fast.draft,
      aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
      cancelToken: LlmCancelToken(),
      onProgress: (_, p) => progressEvents.add(p),
    );

    expect(progressEvents.last.failedPages, {1});
    expect(refined.strategyUsed, ExtractionStrategy.heuristic);
    expect(
      refined.observations.map((o) => o.rawLabel),
      containsAll(['Hemoglobin', 'Custom Obscure Marker']),
    );
    expect(
      refined.observations.any(
        (o) =>
            o.reviewReasons.any((r) => r.contains('spatial table heuristic')),
      ),
      isFalse,
    );
  });

  test('fatal PlatformFailure stops remaining pages without chunk retries and keeps fast-pass rows', () async {
    final normalizer = MetricNormalizer();
    var calls = 0;
    final runtime = _CallbackLocalLlmRuntime((_) async {
      calls++;
      return const Failure(
        PlatformFailure('Failed to load local LLM: out of memory'),
      );
    });
    final service = _realWorkflowService(normalizer, runtime);

    final doc = IngestedPdfDocument(
      fileName: 'multi.pdf',
      sha256: 'hash-oom',
      sizeBytes: 512,
      pages: [
        _page(1, 'Hemoglobin   14.1   g/dL   13.0 - 17.0'),
        _page(2, 'Glucose   95   mg/dL   70 - 99'),
        _page(3, 'Sodium   140   mmol/L   136 - 145'),
      ],
    );

    final fast = (await service.runFastPass(
      document: doc,
      pdfBytes: Uint8List.fromList([1]),
    ) as Success<FastPassResult>).value;
    final progressEvents = <ImportProcessingProgress>[];
    final refined = await service.refineDraftWithAi(
      document: fast.document,
      initialDraft: fast.draft,
      aiCandidatePageNumbers: fast.aiCandidatePageNumbers,
      cancelToken: LlmCancelToken(),
      onProgress: (_, p) => progressEvents.add(p),
    );

    expect(calls, 1);
    expect(progressEvents.last.failedPages, {1, 2, 3});
    expect(progressEvents.last.aiCompletedPages, {1, 2, 3});
    expect(refined.observations, hasLength(fast.draft.observations.length));
    expect(
      refined.warnings.any((w) => w.contains('AI refinement stopped')),
      isTrue,
    );
  });

  test('controller awaits permission before starting foreground, clears matchPending on skip, and guards stale finally', () async {
    final permissionGate = Completer<bool>();
    final events = <String>[];
    final notifications = _SequencedNotifications(
      eventsRef: events,
      permissionGate: permissionGate,
    );
    final workflow = _PendingMatchWorkflow();
    final container = ProviderContainer(
      overrides: [
        pdfFilePickerPortProvider.overrideWithValue(_FakePdfPicker()),
        reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
        backgroundProcessingServiceProvider.overrideWithValue(notifications),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(pdfImportControllerProvider.notifier);
    final run1 = controller.pickAndExtract();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['requestPermission']);

    permissionGate.complete(true);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(events.take(2), ['requestPermission', 'startForeground']);

    final run2 = controller.pickAndExtract();
    while (workflow.refineGates.length < 2) {
      await Future<void>.delayed(Duration.zero);
    }
    workflow.refineGates[0].complete();
    await run1;
    expect(events.where((e) => e == 'stopForeground'), isEmpty);

    controller.skipAiAndReview();
    final state = container.read(pdfImportControllerProvider);
    expect(state.stage, PdfImportStage.reviewing);
    expect(state.draft!.observations.any((o) => o.matchPending), isFalse);
    expect(events.contains('stopForeground'), isTrue);
    workflow.refineGates[1].complete();
    await run2;
  });

  testWidgets(
    'ImportProcessingView and PendingImportBanner show 1-based step index instead of raw PDF page number',
    (tester) async {
      const progress = ImportProcessingProgress(
        phase: ImportProcessingPhase.refiningWithAi,
        totalPages: 20,
        aiTargetPages: [4, 5],
        currentAiPage: 4,
      );
      await tester.pumpWidget(
        PhRProviderScopeTestHelper.wrap(
          overrides: [
            pdfFilePickerPortProvider.overrideWithValue(_FakePdfPicker()),
            reportImportWorkflowServicePortProvider.overrideWithValue(
              _StepIndexWorkflow(),
            ),
            backgroundProcessingServiceProvider.overrideWithValue(
              const NoopBackgroundProcessingService(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: ImportProcessingView(
                      fileName: 'lab.pdf',
                      draft: null,
                      progress: progress,
                      onContinueInBackground: () {},
                      onSkipAndReview: () {},
                    ),
                  ),
                  Consumer(
                    builder: (context, ref, _) => Column(
                      children: [
                        ElevatedButton(
                          onPressed: () => unawaited(
                            ref
                                .read(pdfImportControllerProvider.notifier)
                                .pickAndExtract(),
                          ),
                          child: const Text('Start'),
                        ),
                        PendingImportBanner(onTap: () {}),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Refining with AI · Page 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Processing lab report · Page 1 of 2'), findsOneWidget);
    },
  );
}

ReportImportWorkflowService _realWorkflowService(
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

class _CallbackLocalLlmRuntime implements LocalLlmRuntime {
  _CallbackLocalLlmRuntime(this._handler);

  final Future<Result<String>> Function(String userPrompt) _handler;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) => _handler(userPrompt);

  @override
  Future<void> unload(LlmUnloadReason reason) async {}
}

class _SequencedNotifications extends _RecordingNotifications {
  _SequencedNotifications({
    required this.eventsRef,
    required this.permissionGate,
  });

  final List<String> eventsRef;
  final Completer<bool> permissionGate;

  @override
  Future<bool> requestNotificationPermission() {
    eventsRef.add('requestPermission');
    return permissionGate.future;
  }

  @override
  Future<void> startImportForeground({
    required String title,
    required String body,
    required int current,
    required int total,
  }) async {
    eventsRef.add('startForeground');
  }

  @override
  Future<void> stopImportForeground() async {
    eventsRef.add('stopForeground');
  }
}

class _PendingMatchWorkflow extends _TwoPassWorkflow {
  final List<Completer<void>> refineGates = [];

  @override
  Future<Result<FastPassResult>> runFastPass({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async => Success(
    FastPassResult(
      document: document,
      draft: const ParsedReportDraft(
        reportTitle: 'Lab',
        vendorName: 'Lab',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.72,
        observations: [
          ExtractedObservationDraft(
            id: 'h-1',
            rawLabel: 'Sodium',
            numericValue: 140,
            unit: 'mmol/L',
            confidence: 0.72,
            sourcePage: 1,
            matchPending: true,
          ),
        ],
      ),
      aiCandidatePageNumbers: const [1],
    ),
  );

  @override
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
    final gate = Completer<void>();
    refineGates.add(gate);
    onProgress(
      initialDraft,
      ImportProcessingProgress(
        phase: ImportProcessingPhase.refiningWithAi,
        totalPages: document.pages.length,
        aiTargetPages: aiCandidatePageNumbers,
        currentAiPage: aiCandidatePageNumbers.isEmpty
            ? null
            : aiCandidatePageNumbers.first,
      ),
    );
    await gate.future;
    return initialDraft;
  }
}

class _StepIndexWorkflow extends _TwoPassWorkflow {
  @override
  Future<Result<FastPassResult>> runFastPass({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async => Success(
    FastPassResult(
      document: document,
      draft: const ParsedReportDraft(
        reportTitle: 'Lab',
        vendorName: 'Lab',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.72,
        observations: [
          ExtractedObservationDraft(
            id: 'h-1',
            rawLabel: 'Sodium',
            numericValue: 140,
            unit: 'mmol/L',
            confidence: 0.72,
            sourcePage: 4,
          ),
        ],
      ),
      aiCandidatePageNumbers: const [4, 5],
    ),
  );
}

class PhRProviderScopeTestHelper {
  static Widget wrap({
    required List<Override> overrides,
    required Widget child,
  }) => PhrProviderScope(overrides: overrides, child: child);
}
