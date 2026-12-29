import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/app.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/drift_unit_preferences_repository.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:phr/features/records/presentation/metrics_to_watch_card.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';
import 'package:phr/features/trends/presentation/trends_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/explanation_overrides.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late DriftUnitPreferencesRepository unitPrefsRepo;
  late String profileId;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_trends_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'trends_ui.db')),
        passphrase: 'trends-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final normalizer = MetricNormalizer();
    final blobStore = AttachmentBlobStore(db, codec);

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
    unitPrefsRepo = DriftUnitPreferencesRepository(
      db,
      fallbackSystem: UnitSystem.conventional,
    );

    final profileService = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
    final snapshot = await profileService.createProfile(
      const ProfileInput(displayName: 'Parijat Khan'),
    );
    snapshot.when(
      success: (s) => profileId = s.profiles.single.id,
      failure: (err) => fail('Failed to seed profile: ${err.message}'),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> seedMetrics() async {
    const thyrocare = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Thyrocare Diagnostics',
    );
    const apollo = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo Diagnostics',
    );
    const lal = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Dr Lal PathLabs',
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-old',
        patientId: profileId,
        title: 'Annual Metabolic Check',
        effectiveDateTime: DateTime.utc(2025, 4, 10),
        observationIds: const ['obs-glu-1', 'obs-urine-1', 'obs-custom-1'],
        provenance: thyrocare,
      ),
      observations: [
        FhirObservation(
          id: 'obs-glu-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: DateTime.utc(2025, 4, 10),
          valueQuantity: const FhirQuantity(value: 88, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          provenance: thyrocare,
        ),
        FhirObservation(
          id: 'obs-urine-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Urine Protein'),
          effectiveDateTime: DateTime.utc(2025, 4, 10),
          valueString: 'Trace',
          referenceRange: const [FhirReferenceRange(text: 'Negative')],
          interpretation: ObservationInterpretation.abnormal,
          provenance: thyrocare,
        ),
        FhirObservation(
          id: 'obs-custom-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Custom Marker'),
          effectiveDateTime: DateTime.utc(2025, 4, 10),
          valueQuantity: const FhirQuantity(value: 175, unit: 'U/L'),
          provenance: thyrocare,
        ),
      ],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-apollo',
        patientId: profileId,
        title: 'Metabolic Follow-up',
        effectiveDateTime: DateTime.utc(2026, 2, 18),
        observationIds: const ['obs-glu-2', 'obs-glu-bad'],
        provenance: apollo,
      ),
      observations: [
        FhirObservation(
          id: 'obs-glu-2',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 2, 18),
          valueQuantity: const FhirQuantity(value: 5.8, unit: 'mmol/L'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
              high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
            ),
          ],
          provenance: apollo,
        ),
        FhirObservation(
          id: 'obs-glu-bad',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 2, 18),
          valueQuantity: const FhirQuantity(value: 104, unit: 'mg%'),
          provenance: apollo,
        ),
      ],
    );

    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-latest',
        patientId: profileId,
        title: 'Diabetes & Lipid Screen',
        effectiveDateTime: DateTime.utc(2026, 9, 23),
        observationIds: const [
          'obs-glu-3',
          'obs-ldl-1',
          'obs-vitd-1',
          'obs-urine-2',
          'obs-custom-2',
        ],
        provenance: lal,
      ),
      observations: [
        FhirObservation(
          id: 'obs-glu-3',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 74, unit: 'mg/dL'),
              high: FhirQuantity(value: 106, unit: 'mg/dL'),
            ),
          ],
          provenance: lal,
        ),
        FhirObservation(
          id: 'obs-ldl-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 88, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(high: FhirQuantity(value: 99, unit: 'mg/dL')),
          ],
          provenance: lal,
        ),
        FhirObservation(
          id: 'obs-vitd-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Vitamin D'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 31, unit: 'ng/mL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 30, unit: 'ng/mL'),
              high: FhirQuantity(value: 100, unit: 'ng/mL'),
            ),
          ],
          provenance: lal,
        ),
        FhirObservation(
          id: 'obs-urine-2',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Urine Protein'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueString: 'Negative',
          referenceRange: const [FhirReferenceRange(text: 'Negative')],
          interpretation: ObservationInterpretation.normal,
          provenance: lal,
        ),
        FhirObservation(
          id: 'obs-custom-2',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Custom Marker'),
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          valueQuantity: const FhirQuantity(value: 185, unit: 'U/L'),
          provenance: lal,
        ),
      ],
    );
  }

  Widget buildApp() {
    return PhrProviderScope(
      overrides: [
        ...explanationOverrides(recordRepository: fhirRepo),
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
        unitPreferencesRepositoryPortProvider.overrideWithValue(unitPrefsRepo),
        deviceDefaultUnitSystemProvider.overrideWithValue(
          UnitSystem.conventional,
        ),
        trendsNowProvider.overrideWithValue(() => DateTime.utc(2026, 12, 15)),
      ],
      child: const PhrApp(),
    );
  }

  testWidgets(
    'navigates from Overview Metrics to Watch and Trends tab into interactive Metric Detail, toggles units, inspects source report, handles degraded metrics, and applies Settings unit switch',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await seedMetrics();
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Overview Metrics to Watch tap opens Metric Detail directly.
      await tester.tap(find.byKey(const ValueKey('watch_metric_row_2345-7')));
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.byType(MetricTrendChart), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open Trends tab and verify panel grouping + filter.
      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('BLOOD SUGAR & METABOLIC'), findsOneWidget);
      expect(find.text('LIPID PROFILE'), findsOneWidget);
      expect(find.text('OTHER RESULTS'), findsOneWidget);
      expect(find.text('Import more reports to see a trend'), findsWidgets);
      expect(find.byType(TrendSparkline), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey('trends_filter_out_of_range')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('LDL Cholesterol'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('trends_filter_all')));
      await tester.pumpAndSettle();
      expect(find.text('LDL Cholesterol'), findsOneWidget);

      // Open Fasting Glucose detail.
      await tester.tap(find.byKey(const ValueKey('trend_metric_card_2345-7')));
      await tester.pumpAndSettle();

      expect(find.text('reported 5.8 mmol/L'), findsOneWidget);
      final unplottedCard = find.byKey(const ValueKey('trend_unplotted_card'));
      await tester.scrollUntilVisible(
        unplottedCard,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(unplottedCard, findsOneWidget);
      expect(find.text('104 mg%'), findsOneWidget);

      // Scroll back up to top for range & unit controls.
      final range6M = find.byKey(const ValueKey('trend_range_6M'));
      await tester.scrollUntilVisible(
        range6M,
        -200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();

      // Filter to 6M then back to All.
      await tester.tap(range6M);
      await tester.pumpAndSettle();
      expect(find.text('reported 5.8 mmol/L'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('trend_range_All')));
      await tester.pumpAndSettle();

      // Switch unit to mmol/L and verify conversion + persistence across back navigation.
      await tester.tap(find.byKey(const ValueKey('trend_unit_mmol/L')));
      await tester.pumpAndSettle();
      expect(find.text('reported 112 mg/dL'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('trend_metric_card_2345-7')));
      await tester.pumpAndSettle();
      expect(find.text('reported 112 mg/dL'), findsOneWidget);

      // Tap a reading row -> inspect bottom sheet -> Open report to T11 ReportDetailScreen.
      final readingRow = find.byKey(
        const ValueKey('trend_reading_row_obs-glu-2'),
      );
      await tester.ensureVisible(readingRow);
      await tester.pumpAndSettle();
      await tester.tap(readingRow);
      await tester.pumpAndSettle();
      expect(find.text('As reported'), findsOneWidget);
      expect(find.text('Metabolic Follow-up'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('inspect_open_report_button')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('inspect_open_report_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Report Detail'), findsOneWidget);
      expect(find.text('Metabolic Follow-up'), findsOneWidget);

      // Navigate back to Trends and test degraded states.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      final vitDCard = find.byKey(
        const ValueKey('trend_metric_card_custom:vitamin_d'),
      );
      await tester.scrollUntilVisible(
        vitDCard,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(vitDCard);
      await tester.pumpAndSettle();
      expect(find.textContaining('Only one reading so far'), findsOneWidget);
      expect(find.text('Sep 26'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final urineCard = find.byKey(
        const ValueKey('trend_metric_card_custom:urine_protein'),
      );
      await tester.scrollUntilVisible(
        urineCard,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(urineCard);
      await tester.pumpAndSettle();
      expect(find.byType(MetricTrendChart), findsOneWidget);
      expect(find.textContaining('Text results aren\'t plotted'), findsNothing);
      final traceRow = find.byKey(
        const ValueKey('trend_reading_row_obs-urine-1'),
      );
      await tester.ensureVisible(traceRow);
      await tester.pumpAndSettle();
      await tester.tap(traceRow);
      await tester.pumpAndSettle();
      expect(find.text('Annual Metabolic Check'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      final customCard = find.byKey(
        const ValueKey('trend_metric_card_custom:custom_marker'),
      );
      await tester.scrollUntilVisible(
        customCard,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(customCard);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('didn\'t include a reference range'),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Switch global unit system to SI in Settings and verify Report Detail updates.
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      final resetCustomUnits = find.byKey(
        const ValueKey('settings_reset_custom_units'),
      );
      await tester.scrollUntilVisible(
        resetCustomUnits,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(resetCustomUnits, findsOneWidget);
      final siSegment = find.text('SI (Metric)');
      await tester.ensureVisible(siSegment);
      await tester.pumpAndSettle();
      await tester.tap(siSegment);
      await tester.pumpAndSettle();
      await tester.ensureVisible(resetCustomUnits);
      await tester.pumpAndSettle();
      await tester.tap(resetCustomUnits);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(resetCustomUnits, findsOneWidget);
      await tester.tap(resetCustomUnits);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Diabetes & Lipid Screen'));
      await tester.pumpAndSettle();
      expect(find.text('Reported: 112 mg/dL'), findsOneWidget);
    },
  );

  testWidgets(
    'headlines show status results as abnormal and skip readings that cannot be plotted',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Diagnostics',
      );
      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-sep',
          patientId: profileId,
          title: 'September Check',
          effectiveDateTime: DateTime.utc(2026, 9, 23),
          observationIds: const ['obs-hb-1'],
          provenance: lab,
        ),
        observations: [
          FhirObservation(
            id: 'obs-hb-1',
            patientId: profileId,
            code: const FhirCodeableConcept(text: 'Hemoglobin'),
            effectiveDateTime: DateTime.utc(2026, 9, 23),
            valueQuantity: const FhirQuantity(value: 13.5, unit: 'g/dL'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 12, unit: 'g/dL'),
                high: FhirQuantity(value: 15, unit: 'g/dL'),
              ),
            ],
            interpretation: ObservationInterpretation.normal,
            provenance: lab,
          ),
        ],
      );
      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-dec',
          patientId: profileId,
          title: 'December Check',
          effectiveDateTime: DateTime.utc(2026, 12, 10),
          observationIds: const ['obs-hb-2', 'obs-protein-1'],
          provenance: lab,
        ),
        observations: [
          FhirObservation(
            id: 'obs-hb-2',
            patientId: profileId,
            code: const FhirCodeableConcept(text: 'Hemoglobin'),
            effectiveDateTime: DateTime.utc(2026, 12, 10),
            valueQuantity: const FhirQuantity(value: 14, unit: 'mg/L'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 120, unit: 'mg/L'),
                high: FhirQuantity(value: 150, unit: 'mg/L'),
              ),
            ],
            interpretation: ObservationInterpretation.low,
            provenance: lab,
          ),
          FhirObservation(
            id: 'obs-protein-1',
            patientId: profileId,
            code: const FhirCodeableConcept(text: 'Urine Protein'),
            effectiveDateTime: DateTime.utc(2026, 12, 10),
            valueString: '2+',
            referenceRange: const [FhirReferenceRange(text: 'Negative')],
            interpretation: ObservationInterpretation.abnormal,
            provenance: lab,
          ),
        ],
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      final watchCard = find.byType(MetricsToWatchCard);
      expect(
        find.descendant(of: watchCard, matching: find.text('Abnormal')),
        findsOneWidget,
      );
      expect(find.text('Above range'), findsNothing);
      expect(
        find.byKey(const ValueKey('watch_metric_row_718-7')),
        findsNothing,
      );

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      final hemoglobinCard = find.byKey(
        const ValueKey('trend_metric_card_718-7'),
      );
      await tester.scrollUntilVisible(
        hemoglobinCard,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: hemoglobinCard,
          matching: find.textContaining('13.5 g/dL', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hemoglobinCard,
          matching: find.textContaining('mg/L', findRichText: true),
        ),
        findsNothing,
      );
    },
  );

  Future<void> seedLdl() async {
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    for (final (id, date, value) in [
      ('ldl-1', DateTime.utc(2026, 9, 23), 150.0),
      ('ldl-2', DateTime.utc(2026, 12, 10), 130.0),
    ]) {
      await fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: id,
          patientId: profileId,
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
          effectiveDateTime: date,
          valueQuantity: FhirQuantity(value: value, unit: 'mg/dL'),
          provenance: lab,
        ),
      );
    }
  }

  Future<void> openLdlTrend(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trends').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trend_metric_card_13457-7')));
    await tester.pumpAndSettle();
  }

  int chartSeries(WidgetTester tester) =>
      tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData.length;

  testWidgets('compare with adds the weight line to the LDL chart', (
    tester,
  ) async {
    await seedLdl();
    for (final (day, kg) in [
      (DateTime.utc(2026, 9, 20), 84.0),
      (DateTime.utc(2026, 10, 15), 82.0),
      (DateTime.utc(2026, 12, 8), 80.0),
    ]) {
      await saveHomeReading(fhirRepo, profileId, 'body_weight', day, kg);
    }
    await openLdlTrend(tester);

    expect(find.text('Compare with'), findsOneWidget);
    final seriesBefore = chartSeries(tester);
    expect(find.text('Between your last two tests'), findsOneWidget);
    expect(find.text('84 kg to 80 kg'), findsNothing);
    expect(find.text('185.2 lb to 176.4 lb'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('compare_chip_body_weight')));
    await tester.pumpAndSettle();
    expect(chartSeries(tester), seriesBefore + 1);
    expect(find.textContaining('right axis'), findsOneWidget);
  });

  testWidgets('a lab-only profile shows no chips and no lifestyle section', (
    tester,
  ) async {
    await seedLdl();
    await openLdlTrend(tester);

    expect(find.text('LDL Cholesterol'), findsWidgets);
    expect(find.text('Compare with'), findsNothing);
    expect(find.text('Between your last two tests'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the second line disappears when a range change drops its metric',
    (tester) async {
      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      );
      for (final (id, date) in [
        ('ldl-a', DateTime.utc(2025, 6, 20)),
        ('ldl-b', DateTime.utc(2026, 12, 10)),
      ]) {
        await fhirRepo.saveStandaloneObservation(
          FhirObservation(
            id: id,
            patientId: profileId,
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
            effectiveDateTime: date,
            valueQuantity: const FhirQuantity(value: 130, unit: 'mg/dL'),
            provenance: lab,
          ),
        );
      }
      await saveHomeReading(
        fhirRepo,
        profileId,
        'body_weight',
        DateTime.utc(2025, 7, 1),
        80,
      );
      await openLdlTrend(tester);

      await tester.tap(find.byKey(const ValueKey('compare_chip_body_weight')));
      await tester.pumpAndSettle();
      expect(find.textContaining('right axis'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trend_range_6M')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('compare_chip_body_weight')),
        findsNothing,
      );
      expect(find.textContaining('right axis'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('trend_range_All')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('compare_chip_body_weight')),
        findsOneWidget,
      );
      expect(find.textContaining('right axis'), findsNothing);
    },
  );

  testWidgets(
    'hides crowded overlay dots and shows date range for narrow steps overlay on multi-year chart',
    (tester) async {
      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      );
      for (final (id, date, value) in [
        ('ldl-y1', DateTime.utc(2024, 1, 10), 140.0),
        ('ldl-y2', DateTime.utc(2026, 12, 10), 125.0),
      ]) {
        await fhirRepo.saveStandaloneObservation(
          FhirObservation(
            id: id,
            patientId: profileId,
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
            effectiveDateTime: date,
            valueQuantity: FhirQuantity(value: value, unit: 'mg/dL'),
            provenance: lab,
          ),
        );
      }
      for (var d = 1; d <= 10; d++) {
        await saveHomeReading(
          fhirRepo,
          profileId,
          'steps',
          DateTime(2026, 12, d, 12),
          5000.0 + d * 300,
        );
      }

      await openLdlTrend(tester);
      await tester.tap(find.byKey(const ValueKey('compare_chip_steps')));
      await tester.pumpAndSettle();

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final overlayBar = chart.data.lineBarsData.last;
      expect(overlayBar.dotData.show, isFalse);
      expect(
        find.textContaining('right axis · 1 Dec – 10 Dec'),
        findsOneWidget,
      );
    },
  );

  testWidgets('shows dots for a well-spaced or single-point overlay', (
    tester,
  ) async {
    await seedLdl();
    for (final (day, kg) in [
      (DateTime(2026, 9, 25, 12), 84.0),
      (DateTime(2026, 10, 25, 12), 82.0),
      (DateTime(2026, 12, 5, 12), 80.0),
    ]) {
      await saveHomeReading(fhirRepo, profileId, 'body_weight', day, kg);
    }

    await openLdlTrend(tester);
    await tester.tap(find.byKey(const ValueKey('compare_chip_body_weight')));
    await tester.pumpAndSettle();

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData.last.dotData.show, isTrue);
    expect(find.textContaining('right axis · 25 Sep – 5 Dec'), findsOneWidget);
  });

  testWidgets(
    'shows overlay legend even when the lab metric has no reference range',
    (tester) async {
      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      );
      for (final (id, date, value) in [
        ('cm-1', DateTime.utc(2025, 11, 10), 42.0),
        ('cm-2', DateTime.utc(2026, 12, 10), 50.0),
      ]) {
        await fhirRepo.saveStandaloneObservation(
          FhirObservation(
            id: id,
            patientId: profileId,
            code: const FhirCodeableConcept(text: 'Custom Marker'),
            effectiveDateTime: date,
            valueQuantity: FhirQuantity(value: value, unit: 'U/L'),
            provenance: lab,
          ),
        );
      }
      await saveHomeReading(
        fhirRepo,
        profileId,
        'steps',
        DateTime(2026, 12, 5, 12),
        7500,
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('trend_metric_card_custom:custom_marker')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('compare_chip_steps')));
      await tester.pumpAndSettle();

      final chart = tester.widget<LineChart>(find.byType(LineChart));
      expect(chart.data.lineBarsData.last.dotData.show, isTrue);
      expect(find.textContaining('right axis · 05 Dec 2026'), findsOneWidget);
      expect(find.text('In range'), findsNothing);
    },
  );
}
