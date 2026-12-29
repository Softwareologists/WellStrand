import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:phr/app/app.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/metric_resolver.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/security/biometric_auth_client.dart';
import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/core/security/vault_key_manager.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/data/drift_pending_import_store.dart';
import 'package:phr/features/import/domain/pending_import_codec.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';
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
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/security/data/secure_app_lock_repository.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/domain/app_lock_service.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
import '../../support/test_pdf_engine.dart';

class _QueuedPdfFilePicker implements PdfFilePicker {
  _QueuedPdfFilePicker(this._responses);

  final List<Result<PickedPdfFile?>> _responses;
  var _index = 0;

  @override
  Future<Result<PickedPdfFile?>> pickPdf() async {
    if (_index >= _responses.length) return const Success(null);
    return _responses[_index++];
  }
}

class _InMemorySecureKeyStore implements SecureKeyStore {
  final _values = <String, String>{};

  @override
  Future<Result<String?>> read(String key) async => Success(_values[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    _values[key] = value;
    return const Success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    _values.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(_values.containsKey(key));
}

class _UnavailableBiometricClient implements BiometricAuthClient {
  @override
  Future<Result<bool>> isAvailable() async => const Success(false);

  @override
  Future<Result<BiometricAuthOutcome>> authenticate({
    required String reason,
  }) async => const Success(BiometricAuthOutcome.notAvailable);
}

class _NoopScreenSecurity implements ScreenSecurityPort {
  @override
  Future<Result<void>> setBlockScreenshots(bool enabled) async =>
      const Success(null);
}

PendingImportDraftState _fullDraftState() => PendingImportDraftState(
  retainPdf: false,
  filterLowConfidenceOnly: true,
  nextManualIdCounter: 4,
  savedMatchCount: 2,
  markedForDeletionIds: const {'obs-1'},
  undoSnapshots: const {
    'obs-1': ExtractedObservationDraft(
      id: 'obs-1',
      rawLabel: 'Fasting Glucose',
      numericValue: 90.0,
      unit: 'mg/dL',
      confidence: 0.80,
      sourcePage: 1,
    ),
  },
  draft: ParsedReportDraft(
    reportTitle: 'Edited Metabolic Panel',
    vendorName: 'Quest Lab',
    reportDate: DateTime.utc(2026, 11, 2),
    strategyUsed: ExtractionStrategy.learnedTemplate,
    overallConfidence: 0.875,
    warnings: const ['Check unit'],
    observations: const [
      ExtractedObservationDraft(
        id: 'obs-1',
        rawLabel: 'Fasting Glucose',
        canonicalCode: '1558-6',
        canonicalName: 'Glucose [Mass/volume] in Serum or Plasma --fasting',
        numericValue: 94.5,
        textValue: null,
        unit: 'mg/dL',
        refLow: 70,
        refHigh: 99,
        rawReferenceText: '70 - 99',
        confidence: 0.92,
        sourcePage: 1,
        sourceSnippet: 'Fasting Glucose 94.5 mg/dL 70 - 99',
        needsReview: true,
        reviewReasons: ['Low contrast'],
        userConfirmed: true,
        sectionHeading: 'Biochemistry',
        specimen: Specimen.blood,
        printedFlag: 'H',
        matchSuggestions: [
          MatchCandidate(
            code: '2345-7',
            name: 'Glucose',
            panelName: 'BMP',
            tier: MatchTier.fuzzy,
          ),
        ],
        automaticMatch: [
          MatchCandidate(
            code: '1558-6',
            name: 'Glucose fasting',
            panelName: 'BMP',
            tier: MatchTier.ai,
          ),
        ],
        aiRanked: true,
        colAligned: true,
        refIsMultiline: true,
        refAmbiguous: true,
      ),
    ],
  ),
);

IngestedPdfDocument _fullDocument() => const IngestedPdfDocument(
  fileName: 'lab_report.pdf',
  sha256: 'deadbeef',
  sizeBytes: 1234,
  pages: [
    IngestedPdfPage(
      pageNumber: 1,
      width: 595,
      height: 842,
      fullText: 'Fasting Glucose 94.5 mg/dL',
      isLikelyScanned: true,
      blocks: [
        PdfTextBlock(
          text: 'Fasting Glucose',
          left: 10,
          top: 20,
          right: 120,
          bottom: 34,
        ),
      ],
    ),
  ],
);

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

void main() {
  setUpAll(verifyHostSqlCipher);

  group('pending import codec', () {
    test('round-trips every document and draft state field', () {
      final doc = _fullDocument();
      final decodedDoc = decodeIngestedPdfDocument(
        encodeIngestedPdfDocument(doc),
      );
      expect(decodedDoc, doc);

      final draftState = _fullDraftState();
      final decodedDraftState = decodePendingImportDraftState(
        encodePendingImportDraftState(draftState),
      );
      expect(decodedDraftState, draftState);

      final origObs = draftState.draft.observations.single;
      final restoredObs = decodedDraftState.draft.observations.single;
      expect(restoredObs.colAligned, origObs.colAligned);
      expect(restoredObs.refIsMultiline, origObs.refIsMultiline);
      expect(restoredObs.refAmbiguous, origObs.refAmbiguous);
    });

    test('defaults missing deletion and undo fields for older payloads', () {
      final legacyJson = encodePendingImportDraftState(_fullDraftState())
        ..remove('markedForDeletionIds')
        ..remove('undoSnapshots');
      final decoded = decodePendingImportDraftState(legacyJson);
      expect(decoded.markedForDeletionIds, isEmpty);
      expect(decoded.undoSnapshots, isEmpty);
    });

    test('throws FormatException on malformed payloads', () {
      expect(
        () => decodeIngestedPdfDocument({'fileName': 'a.pdf'}),
        throwsFormatException,
      );
      expect(
        () => decodePendingImportDraftState({
          'retainPdf': true,
          'filterLowConfidenceOnly': false,
          'nextManualIdCounter': 1,
          'savedMatchCount': 0,
          'draft': {
            'reportTitle': 'x',
            'vendorName': 'y',
            'strategyUsed': 'unknown_strategy',
            'overallConfidence': 0.5,
            'warnings': <Object?>[],
            'observations': <Object?>[],
          },
        }),
        throwsFormatException,
      );
    });
  });

  group('DriftPendingImportStore', () {
    late Directory tempDir;
    late AppDatabase db;
    late DriftPendingImportStore store;
    late String profileId;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phr_pending_store_');
      db = AppDatabase(
        await openEncryptedExecutor(
          file: File(p.join(tempDir.path, 'pending.db')),
          passphrase: 'pending-store-test-key',
          runInBackground: false,
        ),
      );
      final codec = HostZstdCompressionCodec();
      final payloadCodec = CompressedPayloadCodec(codec);
      final profileRepo = DriftProfileRepository(
        db: db,
        payloadCodec: payloadCodec,
        attachmentStore: AttachmentBlobStore(db, codec),
      );
      final snapshot =
          (await ProfileService(repository: profileRepo).createProfile(
            const ProfileInput(displayName: 'Priya Sharma'),
          ) as Success<ProfilesSnapshot>).value;
      profileId = snapshot.profiles.single.id;
      store = DriftPendingImportStore(
        db: db,
        compressionCodec: codec,
        payloadCodec: payloadCodec,
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('saves, updates draft, overwrites, clears, and cascades', () async {
      expect(
        (await store.load() as Success<PendingImportSession?>).value,
        isNull,
      );

      final initial = PendingImportSession(
        profileId: profileId,
        fileName: 'lab_report.pdf',
        pdfBytes: Uint8List.fromList([10, 20, 30, 40]),
        document: _fullDocument(),
        draftState: _fullDraftState(),
        updatedAt: DateTime.utc(2026, 12, 29, 5, 0),
      );
      expect(await store.save(initial), isA<Success<void>>());
      expect(
        (await store.load() as Success<PendingImportSession?>).value,
        initial,
      );

      final editedDraftState = PendingImportDraftState(
        draft: initial.draftState.draft.copyWith(reportTitle: 'Updated Title'),
        retainPdf: true,
        filterLowConfidenceOnly: false,
        nextManualIdCounter: 5,
        savedMatchCount: 3,
      );
      expect(await store.updateDraft(editedDraftState), isA<Success<void>>());
      final afterUpdate =
          (await store.load() as Success<PendingImportSession?>).value!;
      expect(afterUpdate.draftState, editedDraftState);
      expect(afterUpdate.pdfBytes, initial.pdfBytes);
      expect(afterUpdate.document, initial.document);

      final replacement = PendingImportSession(
        profileId: profileId,
        fileName: 'second.pdf',
        pdfBytes: Uint8List.fromList([9, 8, 7]),
        document: const IngestedPdfDocument(
          fileName: 'second.pdf',
          sha256: 'feedface',
          sizeBytes: 3,
          pages: [],
        ),
        draftState: editedDraftState,
        updatedAt: DateTime.utc(2026, 12, 29, 6, 0),
      );
      expect(await store.save(replacement), isA<Success<void>>());
      expect(
        (await store.load() as Success<PendingImportSession?>).value,
        replacement,
      );

      expect(await store.clear(), isA<Success<void>>());
      expect(
        (await store.load() as Success<PendingImportSession?>).value,
        isNull,
      );

      expect(await store.save(replacement), isA<Success<void>>());
      await db.delete(db.profiles).go();
      expect(
        (await store.load() as Success<PendingImportSession?>).value,
        isNull,
      );
    });
  });

  group('stateful PDF import review across app restarts', () {
    late Directory tempDir;
    late AppDatabase db;
    late AttachmentBlobStore blobStore;
    late DriftFhirRecordRepository fhirRepo;
    late DriftProfileRepository profileRepo;
    late DriftLayoutTemplateRepository templateRepo;
    late DriftPdfRetentionSettingsRepository retentionRepo;
    late DriftPendingImportStore pendingStore;
    late ReportImportWorkflowService workflow;
    late String priyaId;
    late Uint8List pdfBytes;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phr_import_restart_');
      db = AppDatabase(
        await openEncryptedExecutor(
          file: File(p.join(tempDir.path, 'restart.db')),
          passphrase: 'restart-test-key',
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
      pendingStore = DriftPendingImportStore(
        db: db,
        compressionCodec: codec,
        payloadCodec: payloadCodec,
      );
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

      final snapshot =
          (await ProfileService(repository: profileRepo).createProfile(
            const ProfileInput(
              displayName: 'Priya Sharma',
              relationship: ProfileRelationship.self,
            ),
          ) as Success<ProfilesSnapshot>).value;
      priyaId = snapshot.profiles.single.id;

      pdfBytes = await _buildPipeLabPdf(
        vendorHeader: 'Apollo Diagnostics',
        dateLine: 'Date: 2026-10-01',
        rows: const [
          'Test | Result | Unit | Reference Range',
          'Fasting Glucose | 92 | mg/dL | 70 - 99',
          'Hemoglobin | 14.1 | g/dL | 12.0 - 15.5',
        ],
      );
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
          pendingImportStorePortProvider.overrideWithValue(pendingStore),
          ...extra,
        ],
        child: const PhrApp(),
      );
    }

    Future<void> startImportAndMakeEdits(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildApp(
          _QueuedPdfFilePicker([
            Success(PickedPdfFile(fileName: 'apollo.pdf', bytes: pdfBytes)),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Import PDF'));
      await tester.pumpAndSettle();
      expect(find.text('Review Lab Report'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Report Title *'),
        'Edited Annual Panel',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Lab / Source Name'),
        'Apollo Central',
      );

      final keepPdfSwitch = find.byType(SwitchListTile);
      await tester.scrollUntilVisible(
        keepPdfSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(keepPdfSwitch);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(keepPdfSwitch);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PhrApp)),
      );
      await tester.runAsync(
        () =>
            container.read(pdfImportControllerProvider.notifier).pendingWrites,
      );
    }

    Future<void> restartApp(
      WidgetTester tester, {
      List<Override> extra = const [],
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        buildApp(_QueuedPdfFilePicker(const []), extra: extra),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 20; i++) {
        if (find.text('Unfinished lab import').evaluate().isNotEmpty ||
            find
                .byKey(const ValueKey('pending_import_banner'))
                .evaluate()
                .isNotEmpty ||
            find.byKey(const ValueKey('pin_key_1')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pumpAndSettle();
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'restores edited review on Continue, commits changes, and clears after restart',
      (tester) async {
        await startImportAndMakeEdits(tester);
        await restartApp(tester);

        expect(find.text('Unfinished lab import'), findsOneWidget);
        expect(find.textContaining('Edited Annual Panel'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('resume_import_continue_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Review Lab Report'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Report Title *'),
              )
              .controller
              ?.text,
          'Edited Annual Panel',
        );
        expect(
          tester
              .widget<TextFormField>(
                find.widgetWithText(TextFormField, 'Lab / Source Name'),
              )
              .controller
              ?.text,
          'Apollo Central',
        );
        expect(find.byType(ObservationReviewCard), findsNWidgets(2));

        final keepPdfSwitch = find.byType(SwitchListTile);
        await tester.scrollUntilVisible(
          keepPdfSwitch,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(keepPdfSwitch).value, isFalse);

        await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(PhrApp)),
        );
        await tester.runAsync(
          () => container
              .read(pdfImportControllerProvider.notifier)
              .pendingWrites,
        );

        final reports = (await fhirRepo.listReportsForProfile(
          priyaId,
        ) as Success<List<FhirDiagnosticReport>>).value;
        expect(reports, hasLength(1));
        expect(reports.single.title, 'Edited Annual Panel');
        expect(reports.single.provenance.sourceName, 'Apollo Central');
        expect(reports.single.attachmentSha256, isNull);

        await restartApp(tester);
        expect(find.text('Unfinished lab import'), findsNothing);
        expect(
          find.byKey(const ValueKey('pending_import_banner')),
          findsNothing,
        );
      },
    );

    testWidgets('discards unfinished import from resume dialog', (
      tester,
    ) async {
      await startImportAndMakeEdits(tester);
      await restartApp(tester);

      expect(find.text('Unfinished lab import'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('resume_import_discard_button')),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PhrApp)),
      );
      await tester.runAsync(
        () =>
            container.read(pdfImportControllerProvider.notifier).pendingWrites,
      );

      expect(
        (await pendingStore.load() as Success<PendingImportSession?>).value,
        isNull,
      );
      expect(
        (await fhirRepo.listReportsForProfile(
          priyaId,
        ) as Success<List<FhirDiagnosticReport>>).value,
        isEmpty,
      );

      await restartApp(tester);
      expect(find.text('Unfinished lab import'), findsNothing);
      expect(find.byKey(const ValueKey('pending_import_banner')), findsNothing);
    });

    testWidgets(
      'dismissing resume dialog keeps banner with Continue and Discard',
      (tester) async {
        await startImportAndMakeEdits(tester);
        await restartApp(tester);

        expect(find.text('Unfinished lab import'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(find.text('Unfinished lab import'), findsNothing);
        expect(
          find.byKey(const ValueKey('pending_import_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pending_import_continue_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pending_import_discard_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('pending_import_discard_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Discard Import?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(PhrApp)),
        );
        await tester.runAsync(
          () => container
              .read(pdfImportControllerProvider.notifier)
              .pendingWrites,
        );
        expect(
          (await pendingStore.load() as Success<PendingImportSession?>).value,
          isNull,
        );
        expect(
          find.byKey(const ValueKey('pending_import_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'persists marked-for-deletion state across restart and excludes it on commit',
      (tester) async {
        await startImportAndMakeEdits(tester);

        await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
        await tester.pumpAndSettle();
        final hbCard = find.ancestor(
          of: find.text('Hemoglobin'),
          matching: find.byType(ObservationReviewCard),
        );
        await tester.ensureVisible(
          find.descendant(
            of: hbCard,
            matching: find.byTooltip('Remove result'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: hbCard,
            matching: find.byTooltip('Remove result'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Will remove'), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(PhrApp)),
        );
        await tester.runAsync(
          () => container
              .read(pdfImportControllerProvider.notifier)
              .pendingWrites,
        );

        await restartApp(tester);
        expect(find.text('Unfinished lab import'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('resume_import_continue_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hemoglobin'), findsOneWidget);
        expect(find.text('Will remove'), findsOneWidget);
        expect(find.text('Test Results (1)'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Confirm & Save'));
        await tester.pumpAndSettle();

        final saved = (await fhirRepo.listObservationsForProfile(
          priyaId,
        ) as Success<List<IndexedObservation>>).value;
        expect(saved, hasLength(1));
        expect(saved.single.canonicalCode, '2345-7');
      },
    );

    testWidgets(
      'defers resume dialog while app is locked and shows it after unlock',
      (tester) async {
        await startImportAndMakeEdits(tester);

        final keyStore = _InMemorySecureKeyStore();
        final vaultKeyManager = VaultKeyManager(keyStore: keyStore);
        await vaultKeyManager.getOrCreateDatabaseKey();
        final lockService = AppLockService(
          repository: SecureAppLockRepository(keyStore),
          vaultKeyManager: vaultKeyManager,
          biometricAuthClient: _UnavailableBiometricClient(),
          pinCrypto: PinCrypto(iterations: 1500, useIsolate: false),
          screenSecurity: _NoopScreenSecurity(),
        );
        expect(
          await lockService.enablePinLock(
            pin: '135790',
            autoLockTimeout: AutoLockTimeout.immediate,
          ),
          isA<Success<AppLockState>>(),
        );

        await restartApp(
          tester,
          extra: [appLockServicePortProvider.overrideWithValue(lockService)],
        );

        expect(find.text('Unfinished lab import'), findsNothing);

        for (final digit in ['1', '3', '5', '7', '9', '0']) {
          await tester.tap(find.byKey(ValueKey('pin_key_$digit')));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('Unfinished lab import'), findsOneWidget);
      },
    );
  });
}
