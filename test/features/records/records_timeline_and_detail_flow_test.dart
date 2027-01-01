import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/app.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/ingestion/domain/pdf_ingestion_service.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/health_sync/drift_health_sync_state_store.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/features/records/domain/report_deletion_service.dart';
import 'package:phr/features/records/presentation/records_controller.dart';

import '../../support/fake_health_platform_adapter.dart';

import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pw_pdf;
import 'package:pdf/widgets.dart' as pw;

import '../../support/explanation_overrides.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';
import '../../support/test_pdf_engine.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late PdfIngestionService ingestionService;
  late String aaravId;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_records_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'records_ui.db')),
        passphrase: 'records-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final normalizer = MetricNormalizer();
    blobStore = AttachmentBlobStore(db, codec);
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
    ingestionService = PdfIngestionService(
      engine: TestPdfEngine(),
      retentionSettings: retentionRepo,
      blobStore: blobStore,
      recordRepository: fhirRepo,
    );

    final profileService = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
    final snapshot = (await profileService.createProfile(
      const ProfileInput(displayName: 'Aarav Sharma'),
    ) as Success<ProfilesSnapshot>).value;
    aaravId = snapshot.profiles.single.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedReports() async {
    final retainedPdfBytes = await _buildTwoPagePdf();
    const thyrocare = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Thyrocare Diagnostics',
    );
    final decDate = DateTime.utc(2026, 12, 12);
    await ingestionService.commitReportWithRetention(
      pdfBytes: retainedPdfBytes,
      retainPdfOverride: true,
      report: FhirDiagnosticReport(
        id: 'rep-thyrocare',
        patientId: aaravId,
        title: 'Metabolic & Lipid Panel',
        effectiveDateTime: decDate,
        observationIds: const ['obs-fbs', 'obs-ldl', 'obs-hdl', 'obs-ketones'],
        provenance: thyrocare,
      ),
      observations: [
        FhirObservation(
          id: 'obs-fbs',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: decDate,
          valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          provenance: thyrocare,
        ),
        FhirObservation(
          id: 'obs-ldl',
          patientId: aaravId,
          code: const FhirCodeableConcept(
            coding: [
              FhirCoding(
                system: MetricNormalizer.loincSystem,
                code: '13457-7',
                display: 'LDL Cholesterol',
              ),
            ],
            text: 'LDL-C Direct',
          ),
          effectiveDateTime: decDate,
          valueQuantity: const FhirQuantity(value: 138, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(high: FhirQuantity(value: 99, unit: 'mg/dL')),
          ],
          provenance: thyrocare,
        ),
        FhirObservation(
          id: 'obs-hdl',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'HDL Cholesterol'),
          effectiveDateTime: decDate,
          valueQuantity: const FhirQuantity(value: 52, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 40, unit: 'mg/dL'),
              high: FhirQuantity(value: 100, unit: 'mg/dL'),
            ),
          ],
          provenance: thyrocare,
        ),
        FhirObservation(
          id: 'obs-ketones',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Urine Ketones'),
          effectiveDateTime: decDate,
          valueString: 'Negative',
          referenceRange: const [FhirReferenceRange(text: 'Negative')],
          interpretation: ObservationInterpretation.normal,
          provenance: thyrocare,
        ),
      ],
    );

    const omron = SourceProvenance(
      sourceType: RecordSourceType.vendorDevice,
      sourceName: 'Omron Connect',
    );
    final novDate = DateTime.utc(2026, 11, 5);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-omron',
        patientId: aaravId,
        title: 'Blood Pressure Log Summary',
        effectiveDateTime: novDate,
        observationIds: const ['obs-sbp'],
        provenance: omron,
      ),
      observations: [
        FhirObservation(
          id: 'obs-sbp',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Systolic BP'),
          effectiveDateTime: novDate,
          valueQuantity: const FhirQuantity(value: 118, unit: 'mm[Hg]'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 90, unit: 'mm[Hg]'),
              high: FhirQuantity(value: 120, unit: 'mm[Hg]'),
            ),
          ],
          provenance: omron,
        ),
      ],
    );

    const lal = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Dr. Lal PathLabs',
    );
    final sepDate = DateTime.utc(2026, 9, 18);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-lal',
        patientId: aaravId,
        title: 'Annual Checkup Panel',
        effectiveDateTime: sepDate,
        observationIds: const ['obs-hb'],
        provenance: lal,
      ),
      observations: [
        FhirObservation(
          id: 'obs-hb',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: sepDate,
          valueQuantity: const FhirQuantity(value: 11.2, unit: 'g/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 12.0, unit: 'g/dL'),
              high: FhirQuantity(value: 17.5, unit: 'g/dL'),
            ),
          ],
          provenance: lal,
        ),
      ],
    );
  }

  Widget buildApp({
    UnitPreferences? preferences,
    ReportDeletionService? deletionService,
  }) {
    return PhrProviderScope(
      overrides: [
        if (deletionService != null)
          reportDeletionServiceProvider.overrideWithValue(deletionService),
        ...explanationOverrides(recordRepository: fhirRepo),
        if (preferences != null)
          effectiveUnitPreferencesProvider.overrideWithValue(preferences),
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
        attachmentStorePortProvider.overrideWithValue(blobStore),
        pdfEnginePortProvider.overrideWithValue(TestPdfEngine()),
        recordsNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 15)),
      ],
      child: const PhrApp(),
    );
  }

  testWidgets(
    'supports Overview latest-report tap, timeline search/filtering, grouped panel detail, retained PDF viewer, and discarded PDF state',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await seedReports();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('latest_report_card_tap')));
      await tester.pumpAndSettle();
      expect(find.text('Report Detail'), findsOneWidget);
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();

      expect(find.text('DECEMBER 2026'), findsOneWidget);
      expect(find.text('NOVEMBER 2026'), findsOneWidget);
      expect(find.text('SEPTEMBER 2026'), findsOneWidget);
      expect(find.text('PDF'), findsNothing);
      expect(find.text('Lab PDF'), findsNWidgets(3));
      expect(find.textContaining('Diagnostics'), findsNothing);
      expect(find.textContaining('PathLabs'), findsNothing);
      expect(find.textContaining('Omron Connect'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('records_search_field')),
        'glucose',
      );
      await tester.pumpAndSettle();
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);
      expect(find.text('Blood Pressure Log Summary'), findsNothing);
      expect(find.textContaining('Matched:'), findsOneWidget);
      expect(find.textContaining('Fasting Glucose'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('records_search_field')),
        'Troponin',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching records'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Blood Pressure Log Summary'), findsOneWidget);

      final deviceChip = find.byKey(
        const ValueKey('records_source_vendor_device'),
      );
      await tester.ensureVisible(deviceChip);
      await tester.pumpAndSettle();
      await tester.tap(deviceChip);
      await tester.pumpAndSettle();
      expect(find.text('Blood Pressure Log Summary'), findsOneWidget);
      expect(find.text('Metabolic & Lipid Panel'), findsNothing);

      final allSourcesChip = find.byKey(const ValueKey('records_source_all'));
      await tester.ensureVisible(allSourcesChip);
      await tester.pumpAndSettle();
      await tester.tap(allSourcesChip);
      await tester.pumpAndSettle();
      final flaggedChip = find.byKey(const ValueKey('records_filter_flagged'));
      await tester.ensureVisible(flaggedChip);
      await tester.pumpAndSettle();
      await tester.tap(flaggedChip);
      await tester.pumpAndSettle();
      expect(find.text('Metabolic & Lipid Panel'), findsOneWidget);
      expect(find.text('Annual Checkup Panel'), findsOneWidget);
      expect(find.text('Blood Pressure Log Summary'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('report_card_rep-thyrocare')));
      await tester.pumpAndSettle();

      final verticalScrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      await tester.scrollUntilVisible(
        find.text('Blood Sugar & Metabolic'),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Blood Sugar & Metabolic'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Lipid Profile'),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Lipid Profile'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Fasting Glucose'),
        -250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('Lab label: FBS'), findsOneWidget);
      expect(find.text('High'), findsNWidgets(2));
      expect(find.text('Normal'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('range_bar_obs-fbs')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('observation_details_obs-fbs')),
      );
      await tester.pumpAndSettle();
      expect(find.text('LOINC Code'), findsOneWidget);
      expect(find.text('2345-7'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Urine Ketones'),
        250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Expected: Negative'), findsOneWidget);
      expect(find.byKey(const ValueKey('range_bar_obs-ketones')), findsNothing);

      final outOfRangeChip = find.text('Out of Range (2)');
      await tester.scrollUntilVisible(
        outOfRangeChip,
        -250,
        scrollable: verticalScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(outOfRangeChip);
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('LDL Cholesterol'), findsOneWidget);
      expect(find.text('HDL Cholesterol'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('view_original_pdf_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _waitForDecodedImage(tester);
      expect(find.text('Original PDF'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _waitForDecodedImage(tester);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      expect(find.byType(RawImage), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      final lalCard = find.byKey(const ValueKey('report_card_rep-lal'));
      await tester.scrollUntilVisible(
        lalCard,
        250,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(lalCard);
      await tester.pumpAndSettle();

      expect(find.text('Annual Checkup Panel'), findsOneWidget);
      expect(find.text('Complete Blood Count'), findsOneWidget);
      expect(find.text('Low'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discarded_pdf_notice')),
        findsOneWidget,
      );
      expect(find.text('Original PDF not kept'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('view_original_pdf_button')),
        findsNothing,
      );
    },
  );

  testWidgets('deletes a report from its detail screen', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await seedReports();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Records').last);
    await tester.pumpAndSettle();
    final thyrocare = find.byKey(const ValueKey('report_card_rep-thyrocare'));
    final lal = find.byKey(const ValueKey('report_card_rep-lal'));
    expect(lal, findsOneWidget);

    Future<void> chooseDelete() async {
      await tester.tap(find.byKey(const ValueKey('report_detail_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report_detail_delete')));
      await tester.pumpAndSettle();
    }

    await tester.tap(thyrocare);
    await tester.pumpAndSettle();
    await chooseDelete();
    expect(find.text('Delete report?'), findsOneWidget);
    expect(
      find.text(
        'Permanently delete Metabolic & Lipid Panel from 12 Dec 2026 and its '
        '4 results? This cannot be undone.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Report Detail'), findsOneWidget);

    await chooseDelete();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Report Detail'), findsNothing);
    expect(find.text('Report deleted.'), findsOneWidget);
    expect(thyrocare, findsNothing);
    expect(lal, findsOneWidget);
  });

  testWidgets('a running report delete ignores a second delete and Back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await seedReports();
    final service = _GatedDeletionService(fhirRepo);
    await tester.pumpWidget(buildApp(deletionService: service));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Records').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report_card_rep-thyrocare')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('report_detail_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report_detail_delete')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report_detail_menu')), findsNothing);

    service.previewGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Delete report?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Report Detail'), findsOneWidget);

    service.deleteGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Report Detail'), findsNothing);
    expect(find.text('Report deleted.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('report_card_rep-thyrocare')),
      findsNothing,
    );
  });

  Future<void> seedIronReport() async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    final date = DateTime.utc(2026, 12, 12);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-iron',
        patientId: aaravId,
        title: 'Iron Panel',
        effectiveDateTime: date,
        observationIds: const ['obs-ferritin', 'obs-custom'],
        provenance: lab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-ferritin',
          patientId: aaravId,
          code: const FhirCodeableConcept(
            coding: [
              FhirCoding(
                system: MetricNormalizer.loincSystem,
                code: '2276-4',
                display: 'Ferritin',
              ),
            ],
            text: 'Ferritin',
          ),
          effectiveDateTime: date,
          valueQuantity: const FhirQuantity(value: 8, unit: 'ng/mL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 15, unit: 'ng/mL'),
              high: FhirQuantity(value: 150, unit: 'ng/mL'),
            ),
          ],
          provenance: lab,
        ),
        FhirObservation(
          id: 'obs-custom',
          patientId: aaravId,
          code: const FhirCodeableConcept(text: 'Custom Marker'),
          effectiveDateTime: date,
          valueQuantity: const FhirQuantity(value: 185, unit: 'U/L'),
          provenance: lab,
        ),
      ],
    );
  }

  Future<void> openIronReport(WidgetTester tester) async {
    await tester.tap(find.text('Records').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report_card_rep-iron')));
    await tester.pumpAndSettle();
  }

  void useTallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'explain this report shows a summary, the disclaimer and attributed MedlinePlus text',
    (tester) async {
      useTallPhone(tester);
      await seedIronReport();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await openIronReport(tester);

      expect(find.byKey(const ValueKey('explain_report_button')), findsNothing);
      expect(
        find.textContaining('outside range — review with your doctor.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Ferritin is below range at 8 ng/mL'),
        findsOneWidget,
      );
      expect(find.text(explanationDisclaimer), findsOneWidget);

      await tester.tap(find.text('Ferritin'));
      await tester.pumpAndSettle();
      expect(find.text('What this test measures'), findsOneWidget);
      expect(
        find.text(
          'Your result is 8 ng/mL, below the reference range of '
          '15 - 150 ng/mL.',
        ),
        findsOneWidget,
      );
      expect(find.text('What results can mean'), findsOneWidget);
      expect(find.text(medlinePlusAttribution), findsOneWidget);
      expect(
        find.text('https://medlineplus.gov/lab-tests/ferritin-blood-test/'),
        findsOneWidget,
      );

      Navigator.of(
        tester.element(find.byKey(const ValueKey('result_explanation_sheet'))),
      ).pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Custom Marker'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Marker'));
      await tester.pumpAndSettle();
      expect(find.text('Your result'), findsOneWidget);
      expect(find.text('What this test measures'), findsNothing);
      expect(find.text(medlinePlusAttribution), findsNothing);
    },
  );

  testWidgets('a report without health data shows no Around this test card', (
    tester,
  ) async {
    useTallPhone(tester);
    await seedIronReport();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openIronReport(tester);

    expect(find.text('Iron Panel'), findsOneWidget);
    expect(find.text('Around this test'), findsNothing);
    expect(find.textContaining('Unable'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'around this test shows weight in pounds when the profile prefers pounds',
    (tester) async {
      useTallPhone(tester);
      await seedIronReport();
      await saveHomeReading(
        fhirRepo,
        aaravId,
        'body_weight',
        DateTime.utc(2026, 12, 10, 8),
        80,
      );
      await tester.pumpWidget(
        buildApp(
          preferences: const UnitPreferences(
            defaultSystem: UnitSystem.si,
            metricUnitOverrides: {'29463-7': 'lb'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openIronReport(tester);

      expect(find.text('Around this test'), findsOneWidget);
      expect(find.text('176.4 lb'), findsOneWidget);
      expect(find.textContaining('80 kg'), findsNothing);
    },
  );

  Future<void> seedHba1cReport(int glucoseDays) async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    final date = DateTime.utc(2026, 12, 12);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-iron',
        patientId: aaravId,
        title: 'Diabetes Panel',
        effectiveDateTime: date,
        observationIds: const ['obs-a1c'],
        provenance: lab,
      ),
      observations: [
        FhirObservation(
          id: 'obs-a1c',
          patientId: aaravId,
          code: const FhirCodeableConcept(
            coding: [
              FhirCoding(
                system: MetricNormalizer.loincSystem,
                code: '4548-4',
                display: 'Hemoglobin A1c',
              ),
            ],
            text: 'HbA1c',
          ),
          effectiveDateTime: date,
          valueQuantity: const FhirQuantity(value: 7.0, unit: '%'),
          provenance: lab,
        ),
      ],
    );
    for (var i = 0; i < glucoseDays; i++) {
      await saveHomeReading(
        fhirRepo,
        aaravId,
        'blood_glucose',
        DateTime.utc(2026, 11, 1 + i, 8),
        120,
      );
    }
  }

  testWidgets('hba1c card compares the estimate with home glucose', (
    tester,
  ) async {
    useTallPhone(tester);
    await seedHba1cReport(14);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openIronReport(tester);

    expect(find.text('HbA1c and home glucose'), findsOneWidget);
    expect(
      find.textContaining('estimated average glucose of 154'),
      findsOneWidget,
    );
    expect(find.textContaining('averaged 120 mg/dL'), findsOneWidget);
  });

  testWidgets('hba1c card is hidden below 14 days of home glucose', (
    tester,
  ) async {
    useTallPhone(tester);
    await seedHba1cReport(13);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openIronReport(tester);

    expect(find.text('Diabetes Panel'), findsOneWidget);
    expect(find.text('HbA1c and home glucose'), findsNothing);
  });

  test('ReportDeletionService preserves shared PDFs, removes unreferenced PDFs, counts export ledger, handles unreadable ledger, and queues failed platform deletes', () async {
    final localDir = await Directory.systemTemp.createTemp('phr_del_mig_');
    addTearDown(() async {
      if (await localDir.exists()) await localDir.delete(recursive: true);
    });
    final localDb = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(localDir.path, 'del.db')),
        passphrase: 'del-test-passphrase',
        runInBackground: false,
      ),
    );
    addTearDown(localDb.close);
    final repo = DriftFhirRecordRepository(
      db: localDb,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    final attachments = AttachmentBlobStore(
      localDb,
      HostZstdCompressionCodec(),
    );
    final syncStore = DriftHealthSyncStateStore(localDb);
    final healthAdapter = FakeHealthPlatformAdapter();
    final deletionService = ReportDeletionService(
      recordRepository: repo,
      attachmentStore: attachments,
      platformCopies: (
        orchestrator: HealthSyncOrchestrator(
          registry: HealthDataTypeRegistry.standard(),
          repository: repo,
          store: syncStore,
          preferences: HealthSyncPreferencesRepository(syncStore),
          normalizer: MetricNormalizer(),
        ),
        adapter: healthAdapter,
      ),
    );
    const prov = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Delete Lab',
    );
    await repo.savePatient(
      const FhirPatient(id: 'pa', displayName: 'A', provenance: prov),
    );
    final sha = (await attachments.put(
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 shared pdf')),
      mimeType: 'application/pdf',
    ) as Success<StoredAttachmentMeta>).value.sha256;

    Future<void> saveRep(String id, int results) => repo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: id,
        patientId: 'pa',
        title: 'Metabolic Panel',
        effectiveDateTime: DateTime.utc(2026, 5, 2),
        observationIds: [for (var i = 0; i < results; i++) '$id-obs-$i'],
        attachmentSha256: sha,
        provenance: prov,
      ),
      observations: [
        for (var i = 0; i < results; i++)
          FhirObservation(
            id: '$id-obs-$i',
            patientId: 'pa',
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
              text: 'Glucose',
            ),
            effectiveDateTime: DateTime.utc(2026, 5, 2),
            valueQuantity: FhirQuantity(value: 90.0 + i, unit: 'mg/dL'),
            provenance: prov,
          ),
      ],
    );

    await saveRep('rep-1', 2);
    await saveRep('rep-2', 1);

    await syncStore.write(
      HealthSyncKeys.exportLedger(
        'pa',
        HealthPlatform.healthConnect,
        'BloodGlucose',
      ),
      jsonEncode(['rep-1-obs-0', 'rep-1-obs-1']),
    );
    final preview = (await deletionService.preview(
      profileId: 'pa',
      reportId: 'rep-1',
    ) as Success<ReportDeletionPreview>).value;
    expect(preview.platformCopies, 2);

    healthAdapter.failDeletes = true;
    final outcome = (await deletionService.delete(
      profileId: 'pa',
      reportId: 'rep-1',
    ) as Success<ReportDeletionOutcome>).value;
    expect(outcome.platformCopiesQueued, 2);
    expect(outcome.platformCopiesDeleted, 0);
    expect(
      (await attachments.getMetadata(
        sha,
      ) as Success<StoredAttachmentMeta?>).value,
      isNotNull,
    );

    await syncStore.write(
      HealthSyncKeys.exportLedger(
        'pa',
        HealthPlatform.healthConnect,
        'BloodGlucose',
      ),
      'not json',
    );
    final fallbackPreview = (await deletionService.preview(
      profileId: 'pa',
      reportId: 'rep-2',
    ) as Success<ReportDeletionPreview>).value;
    expect(fallbackPreview.platformCopies, 0);

    await deletionService.delete(profileId: 'pa', reportId: 'rep-2');
    expect(
      (await attachments.getMetadata(
        sha,
      ) as Success<StoredAttachmentMeta?>).value,
      isNull,
    );
  });
}

Future<void> _waitForDecodedImage(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (find.byType(RawImage).evaluate().isNotEmpty &&
        find.byType(LoadingIndicator).evaluate().isEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

Future<Uint8List> _buildTwoPagePdf() async {
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Text('Page 1: Thyrocare FBS 112 mg/dL'),
    ),
  );
  doc.addPage(
    pw.Page(
      pageFormat: pw_pdf.PdfPageFormat.a4,
      build: (context) => pw.Text('Page 2: Lipid Profile LDL-C 138 mg/dL'),
    ),
  );
  return doc.save();
}

/// Holds preview and delete until the test opens each gate.
class _GatedDeletionService extends ReportDeletionService {
  _GatedDeletionService(FhirRecordRepository repository)
    : super(recordRepository: repository);

  final previewGate = Completer<void>();
  final deleteGate = Completer<void>();

  @override
  Future<Result<ReportDeletionPreview>> preview({
    required String profileId,
    required String reportId,
  }) async {
    await previewGate.future;
    return super.preview(profileId: profileId, reportId: reportId);
  }

  @override
  Future<Result<ReportDeletionOutcome>> delete({
    required String profileId,
    required String reportId,
  }) async {
    await deleteGate.future;
    return super.delete(profileId: profileId, reportId: reportId);
  }
}
