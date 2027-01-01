import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/app.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/data/backup_providers.dart';
import 'package:phr/features/backup/data/drift_auto_backup_prompt_store.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/observation_review_card.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../support/fake_auto_backup_service.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
import '../../support/test_pdf_engine.dart';

class _QueuedPdfFilePicker implements PdfFilePicker {
  _QueuedPdfFilePicker(this._responses);

  final List<Result<PickedPdfFile?>> _responses;
  var _index = 0;

  @override
  Future<Result<PickedPdfFile?>> pickPdf() async {
    if (_index >= _responses.length) {
      return const Success(null);
    }
    return _responses[_index++];
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late ReportImportWorkflowService workflow;
  late String priyaId;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_import_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'import_ui.db')),
        passphrase: 'import-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    blobStore = AttachmentBlobStore(db, codec);
    final normalizer = MetricNormalizer();
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);

    final ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );
    const fingerprinter = LayoutFingerprinter();
    workflow = ReportImportWorkflowService(
      pdfIngestionService: ingestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [
          LearnedTemplateExtractor(
            fingerprinter: fingerprinter,
            repository: templateRepo,
            normalizer: normalizer,
          ),
          HeuristicReportExtractor(normalizer),
        ],
      ),
      draftToFhirMapper: DraftToFhirMapper(normalizer),
      layoutTemplateLearner: LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: templateRepo,
      ),
      retentionSettingsRepository: retentionRepo,
      metricNormalizer: normalizer,
    );

    final profileService = ProfileService(repository: profileRepo);
    final snapshot = (await profileService.createProfile(
      const ProfileInput(
        displayName: 'Priya Sharma',
        relationship: ProfileRelationship.self,
      ),
    ) as Success<ProfilesSnapshot>).value;
    priyaId = snapshot.profiles.single.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp(PdfFilePicker picker, {List<Override> extra = const []}) {
    return PhrProviderScope(
      overrides: [
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
        pdfFilePickerPortProvider.overrideWithValue(picker),
        reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
        ...extra,
      ],
      child: const PhrApp(),
    );
  }

  Future<void> pumpFlaggedImport(
    WidgetTester tester, {
    ReportExtractor? extractor,
    LoincKnowledgeBase? kb,
    bool waitForReview = true,
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfBytes = await _buildPipeLabPdf(
      vendorHeader: 'Apollo Diagnostics',
      dateLine: 'Date: 2026-10-01',
      rows: const [
        'Test | Result | Unit | Reference Range',
        'Fasting Glucose | 92 | mg/dL | 70 - 99',
        'Hemoglobin | 14.1 | g/dL | 12.0 - 15.5',
        'TSH | 2.4 | mIU/L | 0.4 - 4.0',
      ],
      secondPageRows: const [
        'Test | Result | Unit | Reference Range',
        'Creatinine | | mg/dL | 0.6 - 1.2',
      ],
    );

    final normalizer = MetricNormalizer();
    final ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );
    const fingerprinter = LayoutFingerprinter();
    final flaggedWorkflow = ReportImportWorkflowService(
      pdfIngestionService: ingestionService,
      parsingPipeline: ParsingPipeline(
        extractors: [extractor ?? _StubFlaggedExtractor()],
        minConfidenceThreshold: 0.1,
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

    final picker = _QueuedPdfFilePicker([
      Success(PickedPdfFile(fileName: 'apollo_flagged.pdf', bytes: pdfBytes)),
    ]);

    await tester.pumpWidget(
      PhrProviderScope(
        overrides: [
          profileRepositoryPortProvider.overrideWithValue(profileRepo),
          fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
          layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
          pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
          pdfFilePickerPortProvider.overrideWithValue(picker),
          reportImportWorkflowServicePortProvider.overrideWithValue(
            flaggedWorkflow,
          ),
          matchRuleServiceProvider.overrideWithValue(
            MatchRuleService(
              repository: MatchRuleRepository(db),
              normalizer: normalizer,
              reindex: ({normalizedLabel}) async => const Success(0),
            ),
          ),
        ],
        child: const PhrApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Import PDF'));
    if (waitForReview) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 10; i++) {
        if (find.text('Processing Lab Report').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
    }
  }

  Future<void> scrollToTop(WidgetTester tester) async {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
  }

  Future<void> pumpUntilPageImage(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 20; i++) {
      if (find.byType(RawImage).evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  Finder inCheckPage(Finder finder) => find.descendant(
    of: find.byKey(const ValueKey('observation_check_page')),
    matching: finder,
  );

  Finder cardButtonWithIcon(Finder card, IconData icon) => find
      .ancestor(
        of: find.descendant(of: card, matching: find.byIcon(icon)),
        matching: find.byWidgetPredicate(
          (widget) => widget is ButtonStyleButton || widget is IconButton,
        ),
      )
      .first;

  Finder checkButtonIn(Finder card) =>
      cardButtonWithIcon(card, Icons.fact_check_outlined);

  Finder cardFor(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(ObservationReviewCard),
  );

  Finder approveButtonIn(Finder card) =>
      cardButtonWithIcon(card, Icons.check_rounded);

  Finder undoButtonIn(Finder card) =>
      cardButtonWithIcon(card, Icons.undo_rounded);

  VoidCallback? onPressedOf(WidgetTester tester, Finder button) {
    final widget = tester.widget(button);
    return widget is ButtonStyleButton
        ? widget.onPressed
        : (widget as IconButton).onPressed;
  }

  testWidgets(
    'imports PDF, inspects source on demand, applies user edits/adds/deletes, persists FHIR + learned template, and fast-paths next import',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pdf1 = await _buildPipeLabPdf(
        vendorHeader: 'Metro Diagnostics Lab',
        dateLine: 'Date: 2026-08-15',
        rows: const [
          'Test | Result | Unit | Reference Range',
          'Fasting Glucose | 94 | mg/dL | 70 - 99',
          'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
        ],
      );
      final pdf2 = await _buildPipeLabPdf(
        vendorHeader: 'Metro Diagnostics Lab',
        dateLine: 'Date: 2026-09-18',
        rows: const [
          'Test | Result | Unit | Reference Range',
          'Fasting Glucose | 91 | mg/dL | 70 - 99',
          'Hemoglobin | 14.0 | g/dL | 12.0 - 15.5',
        ],
      );

      final picker = _QueuedPdfFilePicker([
        Success(PickedPdfFile(fileName: 'metro_aug.pdf', bytes: pdf1)),
        Success(PickedPdfFile(fileName: 'metro_sep.pdf', bytes: pdf2)),
      ]);

      await tester.pumpWidget(buildApp(picker));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();

      expect(find.text('Review Lab Report'), findsOneWidget);
      expect(find.text('For Priya Sharma'), findsOneWidget);
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('Hemoglobin'), findsOneWidget);
      expect(find.text('Remember lab format'), findsNothing);

      await tester.tap(checkButtonIn(cardFor('Fasting Glucose')));
      await pumpUntilPageImage(tester);
      expect(find.text('Check result'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('source_highlight_overlay')),
        findsOneWidget,
      );
      expect(find.text('Extracted Text'), findsNothing);
      expect(find.text('Matched source text'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '126',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Check result'), findsNothing);
      expect(find.text('126 mg/dL'), findsOneWidget);

      // Mark Hemoglobin row for deletion.
      await tester.tap(find.byTooltip('Remove result').last);
      await tester.pumpAndSettle();
      expect(find.text('Hemoglobin'), findsOneWidget);
      expect(
        find.descendant(
          of: cardFor('Hemoglobin'),
          matching: find.text('Will remove'),
        ),
        findsOneWidget,
      );
      expect(undoButtonIn(cardFor('Hemoglobin')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Test Results (1)'), findsOneWidget);

      // Add a new result manually.
      await tester.tap(find.text('Add Result'));
      await tester.pumpAndSettle();
      expect(find.text('Add Test Result'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Test Name *'),
        'TSH',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '2.4',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit'),
        'mIU/L',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Ref Low'),
        '0.4',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Ref High'),
        '4.0',
      );
      final addResultBtn = find.widgetWithText(FilledButton, 'Add Result');
      await tester.ensureVisible(addResultBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResultBtn);
      await tester.pumpAndSettle();
      expect(find.text('TSH'), findsOneWidget);
      expect(find.text('2.4 mIU/L'), findsOneWidget);

      // Edit report title and toggle Keep original PDF off.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Report Title *'),
        'August Follow-up Panel',
      );
      final keepPdfLabel = find.text('Keep original PDF');
      await tester.scrollUntilVisible(
        keepPdfLabel,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(keepPdfLabel);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
      await tester.pumpAndSettle();

      // Returns to Overview and refreshes records & metrics.
      expect(find.text('Overview'), findsWidgets);
      expect(find.textContaining('Lab format remembered'), findsOneWidget);
      expect(find.text('August Follow-up Panel'), findsOneWidget);
      expect(find.textContaining('1 Out of Range'), findsOneWidget);
      expect(find.textContaining('1 Normal'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final reports = (await fhirRepo.listReportsForProfile(
        priyaId,
      ) as Success<List<FhirDiagnosticReport>>).value;
      expect(reports, hasLength(1));
      expect(reports.single.title, equals('August Follow-up Panel'));
      expect(reports.single.attachmentSha256, isNull);
      expect(await db.select(db.attachments).get(), isEmpty);

      final loaded = (await fhirRepo.getReportWithObservations(
        reports.single.id,
      ) as Success<ReportWithObservations?>).value!;
      expect(loaded.observations, hasLength(2));
      final glucose = loaded.observations.firstWhere(
        (o) => o.canonicalCode == '2345-7',
      );
      expect(glucose.normalizedValue, closeTo(126, 0.01));
      expect(glucose.interpretation, equals(ObservationInterpretation.high));

      final tsh = loaded.observations.firstWhere(
        (o) => o.canonicalCode == '3016-3',
      );
      expect(tsh.normalizedValue, closeTo(2.4, 0.01));
      expect(tsh.interpretation, equals(ObservationInterpretation.normal));

      // Verify template was learned and appears in Settings -> Learned Lab Formats.
      final learnedVendors =
          (await templateRepo.listAllVendors()
                  as Success<List<VendorLayoutTemplates>>)
              .value;
      expect(learnedVendors, hasLength(1));
      expect(learnedVendors.single.vendorName, equals('Metro Diagnostics Lab'));

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Learned Lab Formats'));
      await tester.pumpAndSettle();
      expect(find.text('Metro Diagnostics Lab'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Second import from same vendor matches learned template fast-path!
      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('August Follow-up Panel'), findsOneWidget);

      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.text('Review Lab Report')),
      );
      expect(
        container.read(pdfImportControllerProvider).draft?.strategyUsed,
        ExtractionStrategy.learnedTemplate,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
      await tester.pumpAndSettle();

      final reportsAfterSecond = (await fhirRepo.listReportsForProfile(
        priyaId,
      ) as Success<List<FhirDiagnosticReport>>).value;
      expect(reportsAfterSecond, hasLength(2));
    },
  );

  testWidgets(
    'discarding review drops all uncommitted edits and leaves DB empty',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pdfBytes = await _buildPipeLabPdf(
        vendorHeader: 'Quest Diagnostics',
        dateLine: 'Date: 2026-08-20',
        rows: const [
          'Test | Result | Unit | Reference Range',
          'Fasting Glucose | 99 | mg/dL | 70 - 99',
        ],
      );

      final picker = _QueuedPdfFilePicker([
        Success(PickedPdfFile(fileName: 'quest_discard.pdf', bytes: pdfBytes)),
        Success(PickedPdfFile(fileName: 'quest_discard.pdf', bytes: pdfBytes)),
      ]);

      await tester.pumpWidget(buildApp(picker));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Report Title *'),
        'Unsaved Temporary Title',
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Discard Import?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsWidgets);
      expect(find.text('Unsaved Temporary Title'), findsNothing);
      expect(
        (await fhirRepo.listReportsForProfile(
          priyaId,
        ) as Success<List<FhirDiagnosticReport>>).value,
        isEmpty,
      );
      expect(await db.select(db.attachments).get(), isEmpty);
      expect(
        (await templateRepo.listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value,
        isEmpty,
      );

      // Re-opening starts fresh without stale uncommitted title.
      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved Temporary Title'), findsNothing);
    },
  );

  testWidgets(
    'handles cancelled picker cleanly and supports manual entry when auto-extraction fails',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final scannedOnlyPdf = await _buildImageOnlyPdf();
      final picker = _QueuedPdfFilePicker([
        const Success(null),
        Success(
          PickedPdfFile(fileName: 'scan_only.pdf', bytes: scannedOnlyPdf),
        ),
      ]);

      await tester.pumpWidget(buildApp(picker));
      await tester.pumpAndSettle();

      // First tap: user cancels OS picker -> cleanly returns to Overview.
      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsWidgets);
      expect(find.text('Review Lab Report'), findsNothing);

      // Second tap: image-only PDF fails extraction -> user chooses Enter Results Manually.
      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to Extract Results'), findsOneWidget);
      expect(
        find.text(ReportImportWorkflowService.scannedPagesUnreadableWarning),
        findsOneWidget,
      );
      expect(find.text('Enter Results Manually'), findsOneWidget);

      await tester.tap(find.text('Enter Results Manually'));
      await tester.pumpAndSettle();
      expect(find.text('No test results yet'), findsOneWidget);
      expect(
        find.textContaining(
          ReportImportWorkflowService.scannedPagesUnreadableWarning,
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Add Result'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Test Name *'),
        'Hemoglobin',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '13.5',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit'),
        'g/dL',
      );
      final addResultBtn = find.widgetWithText(FilledButton, 'Add Result');
      await tester.ensureVisible(addResultBtn);
      await tester.pumpAndSettle();
      await tester.tap(addResultBtn);
      await tester.pumpAndSettle();

      final save = find.widgetWithText(FilledButton, 'Confirm & Save');
      expect(find.text('Report Date *'), findsOneWidget);
      expect(find.text('Pick a report date to save.'), findsOneWidget);
      expect(onPressedOf(tester, save), isNull);

      final dateField = find.byIcon(Icons.calendar_today_outlined);
      await tester.ensureVisible(dateField);
      await tester.pumpAndSettle();
      await tester.tap(dateField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Pick a report date to save.'), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final reports = (await fhirRepo.listReportsForProfile(
        priyaId,
      ) as Success<List<FhirDiagnosticReport>>).value;
      final now = DateTime.now();
      expect(
        reports.single.effectiveDateTime,
        DateTime.utc(now.year, now.month, now.day),
      );
      expect(reports.single.observationIds, hasLength(1));
    },
  );

  testWidgets('highlights low-confidence rows and clears flag after edit', (
    tester,
  ) async {
    await pumpFlaggedImport(tester);

    expect(find.textContaining('Needs check'), findsNothing);
    expect(find.text('Value needs verification'), findsOneWidget);
    expect(
      find.descendant(
        of: cardFor('Hemoglobin'),
        matching: find.text('Check value'),
      ),
      findsOneWidget,
    );
    expect(find.text('Fasting Glucose'), findsOneWidget);
    expect(find.text('Hemoglobin'), findsOneWidget);

    await tester.tap(checkButtonIn(cardFor('Hemoglobin')));
    await pumpUntilPageImage(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Value *'),
      '14.1',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpUntilPageImage(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Value needs verification'), findsNothing);
    expect(
      find.descendant(
        of: cardFor('Hemoglobin'),
        matching: find.text('Check value'),
      ),
      findsNothing,
    );
  });

  testWidgets(
    'approves flagged results from the card and saves them unchanged',
    (tester) async {
      await pumpFlaggedImport(tester);

      expect(find.textContaining('Needs check'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('TSH'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(approveButtonIn(cardFor('TSH')));
      await tester.pumpAndSettle();
      await tester.tap(approveButtonIn(cardFor('TSH')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.descendant(of: cardFor('TSH'), matching: find.text('Check value')),
        findsNothing,
      );
      expect(undoButtonIn(cardFor('TSH')), findsOneWidget);

      await tester.tap(undoButtonIn(cardFor('TSH')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: cardFor('TSH'),
          matching: find.byIcon(Icons.undo_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: cardFor('TSH'), matching: find.text('Check value')),
        findsOneWidget,
      );

      await tester.ensureVisible(approveButtonIn(cardFor('TSH')));
      await tester.pumpAndSettle();
      await tester.tap(approveButtonIn(cardFor('TSH')));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Creatinine'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        onPressedOf(tester, approveButtonIn(cardFor('Creatinine'))),
        isNull,
      );

      final removeCreatinine = find.descendant(
        of: cardFor('Creatinine'),
        matching: find.byTooltip('Remove result'),
      );
      await tester.tap(removeCreatinine);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.descendant(
          of: cardFor('Creatinine'),
          matching: find.text('Will remove'),
        ),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Hemoglobin'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(approveButtonIn(cardFor('Hemoglobin')));
      await tester.pumpAndSettle();
      await tester.tap(approveButtonIn(cardFor('Hemoglobin')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
      await tester.pumpAndSettle();

      final saved = (await fhirRepo.listObservationsForProfile(
        priyaId,
      ) as Success<List<IndexedObservation>>).value;
      expect(saved, hasLength(3));
      expect(
        saved.singleWhere((o) => o.canonicalCode == '718-7').normalizedValue,
        closeTo(14.0, 0.001),
      );
      expect(
        saved.singleWhere((o) => o.canonicalCode == '3016-3').normalizedValue,
        closeTo(2.4, 0.001),
      );
    },
  );

  testWidgets(
    'supports per-card two-step undo for edit then delete and disables save when all rows are marked for deletion',
    (tester) async {
      await pumpFlaggedImport(tester);

      // Edit Fasting Glucose via Check page.
      await tester.tap(checkButtonIn(cardFor('Fasting Glucose')));
      await pumpUntilPageImage(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '105',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('105 mg/dL'), findsOneWidget);
      expect(undoButtonIn(cardFor('Fasting Glucose')), findsOneWidget);

      // Mark edited Fasting Glucose for deletion.
      await tester.tap(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.byTooltip('Remove result'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.text('Will remove'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.byTooltip('Remove result'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.byIcon(Icons.fact_check_outlined),
        ),
        findsNothing,
      );
      expect(find.text('Test Results (3)'), findsOneWidget);

      // First Undo restores the card with its edited value intact.
      await tester.tap(undoButtonIn(cardFor('Fasting Glucose')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.text('Will remove'),
        ),
        findsNothing,
      );
      expect(find.text('105 mg/dL'), findsOneWidget);
      expect(undoButtonIn(cardFor('Fasting Glucose')), findsOneWidget);
      expect(find.text('Test Results (4)'), findsOneWidget);

      // Second Undo reverts the edit back to the original value.
      await tester.tap(undoButtonIn(cardFor('Fasting Glucose')));
      await tester.pumpAndSettle();
      expect(find.text('92 mg/dL'), findsOneWidget);
      expect(find.text('105 mg/dL'), findsNothing);
      expect(
        find.descendant(
          of: cardFor('Fasting Glucose'),
          matching: find.byIcon(Icons.undo_rounded),
        ),
        findsNothing,
      );

      // Mark every observation for deletion and confirm Save is disabled.
      final container = ProviderScope.containerOf(
        tester.element(find.text('Review Lab Report')),
      );
      final controller = container.read(pdfImportControllerProvider.notifier);
      for (final obs
          in container.read(pdfImportControllerProvider).draft!.observations) {
        controller.markObservationForDeletion(obs.id);
      }
      await tester.pumpAndSettle();

      expect(find.text('Test Results (0)'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirm & Save'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'checks flagged results against the page, steps between them, and saves edits',
    (tester) async {
      await pumpFlaggedImport(tester);

      await tester.ensureVisible(checkButtonIn(cardFor('Hemoglobin')));
      await tester.pumpAndSettle();
      await tester.tap(checkButtonIn(cardFor('Hemoglobin')));
      await pumpUntilPageImage(tester);
      expect(find.text('Check result'), findsOneWidget);
      expect(find.text('Review Lab Report'), findsNothing);
      expect(find.byType(RawImage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('source_highlight_overlay')),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextFormField, 'Value *'), findsOneWidget);
      expect(find.text('1 of 3 flagged'), findsOneWidget);
      expect(find.text('Save or discard changes to move on'), findsNothing);

      await tester.tap(find.byTooltip('Next flagged'));
      await pumpUntilPageImage(tester);
      expect(find.widgetWithText(TextFormField, 'TSH'), findsOneWidget);
      expect(find.text('2 of 3 flagged'), findsOneWidget);

      await tester.tap(find.byTooltip('Next flagged'));
      await pumpUntilPageImage(tester);
      expect(find.widgetWithText(TextFormField, 'Creatinine'), findsOneWidget);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              inCheckPage(find.widgetWithText(TextButton, 'Approve')),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.byTooltip('Previous flagged'));
      await pumpUntilPageImage(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '2.5',
      );
      await tester.pump();
      expect(find.text('Save or discard changes to move on'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(
              inCheckPage(find.widgetWithText(TextButton, 'Approve')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('Next flagged'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await pumpUntilPageImage(tester);
      expect(find.widgetWithText(TextFormField, 'Creatinine'), findsOneWidget);
      expect(find.text('2 of 2 flagged'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '0.9',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit'),
        'mg/dL',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await pumpUntilPageImage(tester);
      expect(find.widgetWithText(TextFormField, 'Hemoglobin'), findsOneWidget);
      expect(find.text('1 of 1 flagged'), findsOneWidget);
      await tester.tap(inCheckPage(find.widgetWithText(TextButton, 'Approve')));
      await tester.pumpAndSettle();
      expect(find.text('Check result'), findsNothing);

      await scrollToTop(tester);
      expect(find.text('Test Results (4)'), findsOneWidget);
      expect(find.textContaining('Needs check'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('import_accuracy_disclaimer')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const ValueKey('import_accuracy_disclaimer')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('2.5 mIU/L'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2.5 mIU/L'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('0.9 mg/dL'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('0.9 mg/dL'), findsOneWidget);
    },
  );

  testWidgets(
    'keeps card actions on one row with a readable page label, and the source page visible in the Check page on a small phone with the keyboard open',
    (tester) async {
      await pumpFlaggedImport(tester);
      final hbCard = cardFor('Hemoglobin');
      Finder inHbCard(Finder f) => find.descendant(of: hbCard, matching: f);

      Future<void> showHbCardAt(Size size) async {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          checkButtonIn(hbCard),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }

      void expectActionsOnOneRowWithWholePageLabel() {
        final actionRowY = tester.getCenter(checkButtonIn(hbCard)).dy;
        expect(tester.getCenter(approveButtonIn(hbCard)).dy, actionRowY);
        expect(
          tester.getCenter(inHbCard(find.byTooltip('Remove result'))).dy,
          actionRowY,
        );
        final pageLabel = inHbCard(find.text('Page 1'));
        expect(tester.getCenter(pageLabel).dy, closeTo(actionRowY, 2));
        expect(
          tester.renderObject<RenderParagraph>(pageLabel).didExceedMaxLines,
          isFalse,
        );
      }

      await showHbCardAt(const Size(600, 915));
      expect(inHbCard(find.text('Approve')), findsOneWidget);
      expect(inHbCard(find.text('Check')), findsOneWidget);
      expectActionsOnOneRowWithWholePageLabel();

      await showHbCardAt(const Size(412, 915));
      expectActionsOnOneRowWithWholePageLabel();

      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await showHbCardAt(const Size(360, 640));
      expect(inHbCard(find.text('Approve')), findsNothing);
      expect(inHbCard(find.text('Check')), findsNothing);
      expectActionsOnOneRowWithWholePageLabel();
      await tester.tap(checkButtonIn(hbCard));
      await pumpUntilPageImage(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '14.2',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await pumpUntilPageImage(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(RawImage), findsOneWidget);
      expect(tester.getSize(find.byType(RawImage)).height, greaterThan(60));
      expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    },
  );

  testWidgets('the review screen shows no cloud AI settings', (tester) async {
    await pumpFlaggedImport(tester);

    expect(find.byType(ObservationReviewCard), findsWidgets);
    for (final text in ['Cloud AI', 'AI provider', 'API key', 'BYOK']) {
      expect(find.textContaining(text), findsNothing);
    }
  });

  testWidgets('accepts a suggested match from the card', (tester) async {
    await pumpFlaggedImport(tester, extractor: _StubSuggestionExtractor());

    expect(
      find.text('Looks like: Creatinine (Kidney Function)'),
      findsOneWidget,
    );
    expect(find.byTooltip('Approve'), findsNothing);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Choose match'), findsOneWidget);
    expect(find.text('Check value'), findsNothing);

    await tester.tap(find.byTooltip('Accept'));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ObservationReviewCard)),
    );
    final row = container
        .read(pdfImportControllerProvider)
        .draft!
        .observations
        .single;
    expect(row.canonicalCode, '2160-0');
    expect(find.textContaining('Looks like'), findsNothing);
    expect(observationNeedsAttention(row), isFalse);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing has been saved'), findsNothing);
    expect(find.textContaining('matches you chose stay saved'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final matchesRow = find.byKey(const ValueKey('settings_match_rules_row'));
    await tester.scrollUntilVisible(
      matchesRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(matchesRow);
    await tester.pumpAndSettle();
    await tester.tap(matchesRow);
    await tester.pumpAndSettle();
    expect(find.text('Serum Creat'), findsOneWidget);
  });

  testWidgets(
    'the Check page zooms onto the row, shows long match names whole, and stays until both the match and the value are done',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpFlaggedImport(tester, extractor: _StubMatchAndCheckExtractor());

      await tester.tap(checkButtonIn(cardFor('Hemoglobin')));
      await pumpUntilPageImage(tester);
      await tester.pump();

      final page = find.byType(RawImage);
      expect(
        tester.getRect(page).width / tester.getSize(page).width,
        greaterThan(1.2),
      );
      final viewport = tester.getRect(find.byType(InteractiveViewer));
      final highlight = tester.getRect(
        find.byKey(const ValueKey('source_highlight_overlay')),
      );
      expect(viewport.inflate(1).contains(highlight.topLeft), isTrue);
      expect(viewport.inflate(1).contains(highlight.bottomRight), isTrue);

      for (final candidate in _StubMatchAndCheckExtractor.candidates) {
        final name = inCheckPage(find.text(candidate.name));
        await tester.ensureVisible(name);
        await tester.pumpAndSettle();
        expect(
          tester.renderObject<RenderParagraph>(name).debugHasOverflowShader,
          isFalse,
        );
      }
      final lastChip = inCheckPage(
        find.ancestor(
          of: find.text(_StubMatchAndCheckExtractor.candidates.last.name),
          matching: find.byType(ChoiceChip),
        ),
      );
      await tester.tapAt(
        tester.getRect(lastChip).centerLeft + const Offset(24, 0),
      );
      await tester.pump();
      await tester.tap(inCheckPage(find.text('Accept')));
      await tester.pumpAndSettle();

      expect(find.text('Check result'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Hemoglobin'), findsOneWidget);
      expect(inCheckPage(find.textContaining('Looks like')), findsNothing);

      await tester.tap(inCheckPage(find.text('Approve')));
      await tester.pumpAndSettle();

      expect(find.text('Check result'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ObservationReviewCard)),
      );
      final row = container
          .read(pdfImportControllerProvider)
          .draft!
          .observations
          .single;
      expect(
        row.canonicalCode,
        _StubMatchAndCheckExtractor.candidates.last.code,
      );
      expect(observationNeedsAttention(row), isFalse);
    },
  );

  testWidgets(
    'an automatic match shows its metric and Change opens the chooser',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpFlaggedImport(tester, extractor: _StubAutomaticExtractor());

      expect(find.text('Matched to Creatinine'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Change match for Zzq Marker')),
        findsOneWidget,
      );
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Choose match'), findsNothing);
      expect(find.byTooltip('Accept'), findsNothing);

      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();

      expect(find.text('Matched to Creatinine'), findsNothing);
      expect(find.byTooltip('Accept'), findsOneWidget);
      expect(find.byTooltip('Keep separate'), findsOneWidget);
      expect(find.textContaining('Looks like'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets(
    'exact-name match still shows matched metric and LOINC code on review card',
    (tester) async {
      await pumpFlaggedImport(tester);

      final hbCard = cardFor('Hemoglobin');
      await tester.ensureVisible(hbCard);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: hbCard,
          matching: find.text('Matched to Hemoglobin (718-7)'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'asks before discarding unsaved Check page edits and closes after saving an unflagged result',
    (tester) async {
      await pumpFlaggedImport(tester);

      await tester.ensureVisible(checkButtonIn(cardFor('Hemoglobin')));
      await tester.pumpAndSettle();
      await tester.tap(checkButtonIn(cardFor('Hemoglobin')));
      await pumpUntilPageImage(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '13.1',
      );
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pump();
      await pumpUntilPageImage(tester);
      expect(find.text('Check result'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '13.1'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Check result'), findsNothing);
      expect(find.text('14 g/dL'), findsOneWidget);

      await scrollToTop(tester);
      await tester.tap(checkButtonIn(cardFor('Fasting Glucose')));
      await pumpUntilPageImage(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Value *'),
        '93',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Check result'), findsNothing);
      expect(find.text('93 mg/dL'), findsOneWidget);
    },
  );

  testWidgets('backup prompt shows once after the first import', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfs = [
      for (final date in ['2026-08-15', '2026-09-18'])
        await _buildPipeLabPdf(
          vendorHeader: 'Metro Diagnostics Lab',
          dateLine: 'Date: $date',
          rows: const [
            'Test | Result | Unit | Reference Range',
            'Fasting Glucose | 94 | mg/dL | 70 - 99',
          ],
        ),
    ];
    final picker = _QueuedPdfFilePicker([
      Success(PickedPdfFile(fileName: 'first.pdf', bytes: pdfs[0])),
      Success(PickedPdfFile(fileName: 'second.pdf', bytes: pdfs[1])),
    ]);
    await tester.pumpWidget(
      buildApp(
        picker,
        extra: [
          autoBackupServiceProvider.overrideWithValue(FakeAutoBackupService()),
          autoBackupPromptStoreProvider.overrideWithValue(
            DriftAutoBackupPromptStore(db),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    Future<void> importReport() async {
      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
      await tester.pumpAndSettle();
    }

    await importReport();
    expect(
      find.text('Back up your records to your Google account?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Not now'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await importReport();
    expect(find.textContaining('Back up your records to'), findsNothing);

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    expect(find.text('Not set up'), findsOneWidget);
  });

  testWidgets(
    'returning from check page preserves scroll position instead of jumping to metadata field',
    (tester) async {
      await pumpFlaggedImport(tester, extractor: _StubLongReportExtractor());

      final titleField = find.widgetWithText(TextFormField, 'Report Title *');
      final vendorField = find.widgetWithText(
        TextFormField,
        'Lab / Source Name',
      );
      expect(titleField, findsOneWidget);
      expect(vendorField, findsOneWidget);

      await tester.tap(titleField);
      await tester.enterText(titleField, 'Full Panel Checkup');
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).first;
      const targetLabel = 'Marker 12';
      await tester.scrollUntilVisible(
        find.text(targetLabel),
        300,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();

      final offsetBefore = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(offsetBefore, greaterThan(400));

      await tester.tap(checkButtonIn(cardFor(targetLabel)));
      await pumpUntilPageImage(tester);
      expect(find.text('Check result'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      final offsetAfter = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      expect(offsetAfter, closeTo(offsetBefore, 50));
      expect(offsetAfter, greaterThan(400));
      expect(
        FocusManager.instance.primaryFocus?.context?.widget,
        isNot(isA<EditableText>()),
      );
    },
  );

  for (final leave in ['discard', 'dispose']) {
    test('$leave ignores the result of an in-flight extraction', () async {
      final workflow = _HangingWorkflow();
      final container = ProviderContainer(
        overrides: [
          pdfFilePickerPortProvider.overrideWithValue(_OnePdfPicker()),
          reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(pdfImportControllerProvider, (_, _) {});
      addTearDown(sub.close);

      final extraction = container
          .read(pdfImportControllerProvider.notifier)
          .pickAndExtract();
      await workflow.started.future;

      if (leave == 'discard') {
        container.read(pdfImportControllerProvider.notifier).discard();
      } else {
        container.dispose();
      }

      workflow.release.complete();
      expect(await extraction, isFalse);
      if (leave == 'discard') {
        expect(
          container.read(pdfImportControllerProvider).stage,
          PdfImportStage.idle,
        );
      }
    });
  }
}

class _OnePdfPicker implements PdfFilePicker {
  @override
  Future<Result<PickedPdfFile?>> pickPdf() async => Success(
    PickedPdfFile(fileName: 'report.pdf', bytes: Uint8List.fromList([1, 2, 3])),
  );
}

class _HangingWorkflow extends Fake implements ReportImportWorkflowService {
  final Completer<void> release = Completer<void>();
  final Completer<void> started = Completer<void>();

  @override
  bool get canReadScannedPages => false;

  @override
  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async => const Success((
    document: IngestedPdfDocument(
      fileName: 'report.pdf',
      sha256: 'h',
      sizeBytes: 3,
      pages: [],
    ),
    defaultRetainPdf: false,
  ));

  @override
  Future<Result<({IngestedPdfDocument document, ParsedReportDraft draft})>>
  runExtraction({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
    PatientDemographics? patient,
  }) async {
    started.complete();
    await release.future;
    return const Failure(ParsingFailure('stopped'));
  }
}

class _StubLongReportExtractor implements ReportExtractor {
  @override
  String get extractorId => 'stub_long_report';

  @override
  bool get isAvailable => true;

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return Success(
      ParsedReportDraft(
        reportTitle: 'Apollo Long Checkup',
        vendorName: 'Apollo Diagnostics',
        reportDate: DateTime.utc(2026, 10, 1),
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: [
          for (var i = 1; i <= 14; i++)
            ExtractedObservationDraft(
              id: 'obs-$i',
              rawLabel: 'Marker $i',
              numericValue: 10.0 + i,
              unit: 'mg/dL',
              confidence: 0.95,
              sourcePage: 1,
            ),
        ],
      ),
    );
  }
}

class _StubSuggestionExtractor implements ReportExtractor {
  @override
  String get extractorId => 'stub_suggestion';

  @override
  bool get isAvailable => true;

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return Success(
      ParsedReportDraft(
        reportTitle: 'Apollo Checkup',
        vendorName: 'Apollo Diagnostics',
        reportDate: DateTime.utc(2026, 10, 1),
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: const [
          ExtractedObservationDraft(
            id: 'obs-1',
            rawLabel: 'Serum Creat',
            numericValue: 0.9,
            unit: 'mg/dL',
            confidence: 0.95,
            sourcePage: 1,
            matchSuggestions: [
              MatchCandidate(
                code: '2160-0',
                name: 'Creatinine',
                panelName: 'Kidney Function',
                tier: MatchTier.fuzzy,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StubMatchAndCheckExtractor implements ReportExtractor {
  static const candidates = [
    MatchCandidate(
      code: '718-7',
      name: 'Hemoglobin [Mass/volume] in Blood by calculation from total oxygen capacity',
      tier: MatchTier.fuzzy,
    ),
    MatchCandidate(
      code: '30313-1',
      name: 'Hemoglobin [Mass/volume] in Arterial blood by calculation from total oxygen capacity',
      tier: MatchTier.fuzzy,
    ),
  ];

  @override
  String get extractorId => 'stub_match_and_check';

  @override
  bool get isAvailable => true;

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return Success(
      ParsedReportDraft(
        reportTitle: 'Apollo Checkup',
        vendorName: 'Apollo Diagnostics',
        reportDate: DateTime.utc(2026, 10, 1),
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.6,
        observations: const [
          ExtractedObservationDraft(
            id: 'obs-1',
            rawLabel: 'Hemoglobin',
            numericValue: 14.1,
            unit: 'g/dL',
            confidence: 0.45,
            sourcePage: 1,
            needsReview: true,
            reviewReasons: ['Value needs verification'],
            matchSuggestions: candidates,
          ),
        ],
      ),
    );
  }
}

class _StubAutomaticExtractor implements ReportExtractor {
  @override
  String get extractorId => 'stub_automatic';

  @override
  bool get isAvailable => true;

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return Success(
      ParsedReportDraft(
        reportTitle: 'Apollo Checkup',
        vendorName: 'Apollo Diagnostics',
        reportDate: DateTime.utc(2026, 10, 1),
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: const [
          ExtractedObservationDraft(
            id: 'obs-1',
            rawLabel: 'Zzq Marker',
            canonicalCode: '2160-0',
            canonicalName: 'Creatinine',
            numericValue: 0.9,
            unit: 'mg/dL',
            confidence: 0.95,
            sourcePage: 1,
            automaticMatch: [
              MatchCandidate(
                code: '2160-0',
                name: 'Creatinine',
                tier: MatchTier.fuzzy,
              ),
              MatchCandidate(
                code: '38483-4',
                name: 'Creatinine (blood)',
                tier: MatchTier.fuzzy,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StubFlaggedExtractor implements ReportExtractor {
  @override
  String get extractorId => 'stub_flagged';

  @override
  bool get isAvailable => true;

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return Success(
      ParsedReportDraft(
        reportTitle: 'Apollo Checkup',
        vendorName: 'Apollo Diagnostics',
        reportDate: DateTime.utc(2026, 10, 1),
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.68,
        observations: const [
          ExtractedObservationDraft(
            id: 'obs-1',
            rawLabel: 'Fasting Glucose',
            canonicalCode: '2345-7',
            canonicalName: 'Fasting Glucose',
            numericValue: 92,
            unit: 'mg/dL',
            refLow: 70,
            refHigh: 99,
            confidence: 0.95,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'obs-2',
            rawLabel: 'Hemoglobin',
            canonicalCode: '718-7',
            canonicalName: 'Hemoglobin',
            numericValue: 14.0,
            unit: 'g/dL',
            refLow: 12.0,
            refHigh: 15.5,
            confidence: 0.45,
            sourcePage: 1,
            needsReview: true,
            reviewReasons: ['Value needs verification'],
          ),
          ExtractedObservationDraft(
            id: 'obs-3',
            rawLabel: 'TSH',
            canonicalCode: '3016-3',
            canonicalName: 'TSH',
            numericValue: 2.4,
            unit: 'mIU/L',
            refLow: 0.4,
            refHigh: 4.0,
            confidence: 0.50,
            sourcePage: 1,
          ),
          ExtractedObservationDraft(
            id: 'obs-4',
            rawLabel: 'Creatinine',
            canonicalCode: '2160-0',
            canonicalName: 'Creatinine',
            unit: 'mg/dL',
            refLow: 0.6,
            refHigh: 1.2,
            confidence: 0.40,
            sourcePage: 2,
            needsReview: true,
            reviewReasons: ['Missing value'],
          ),
        ],
      ),
    );
  }
}

Future<Uint8List> _buildPipeLabPdf({
  required String vendorHeader,
  required String dateLine,
  required List<String> rows,
  List<String> secondPageRows = const [],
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
  if (secondPageRows.isNotEmpty) {
    doc.addPage(
      pw.Page(
        pageFormat: pw_pdf.PdfPageFormat.a4,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [for (final row in secondPageRows) pw.Text(row)],
        ),
      ),
    );
  }
  return doc.save();
}

Future<Uint8List> _buildImageOnlyPdf() async {
  final doc = pw.Document();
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
