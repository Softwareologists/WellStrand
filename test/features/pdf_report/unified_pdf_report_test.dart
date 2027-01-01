import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/data/pw_pdf_report_renderer.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_service.dart';
import 'package:phr/features/pdf_report/domain/unified_report_aggregator.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _PdfTestHarness {
  _PdfTestHarness({
    required this.tempDir,
    required this.db,
    required this.fhirRepo,
    required this.profileRepo,
    required this.aggregator,
    required this.service,
  });

  final Directory tempDir;
  final AppDatabase db;
  final DriftFhirRecordRepository fhirRepo;
  final DriftProfileRepository profileRepo;
  final UnifiedReportAggregator aggregator;
  final PdfReportService service;

  static Future<_PdfTestHarness> open({
    DateTime Function()? nowProvider,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('phr_t18_');
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'pdf_vault.db')),
        passphrase: 'pdf-test-passphrase',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    final normalizer = MetricNormalizer();
    final formatter = MetricDisplayFormatter(normalizer);
    final fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    final profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    final aggregator = UnifiedReportAggregator(
      recordRepository: fhirRepo,
      profileRepository: profileRepo,
      metricNormalizer: normalizer,
      formatter: formatter,
      nowProvider: nowProvider,
    );
    final service = PdfReportService(
      aggregator: aggregator,
      renderer: const PwPdfReportRenderer(),
    );
    return _PdfTestHarness(
      tempDir: tempDir,
      db: db,
      fhirRepo: fhirRepo,
      profileRepo: profileRepo,
      aggregator: aggregator,
      service: service,
    );
  }

  Future<void> dispose() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  group('UnifiedReportAggregator & PwPdfReportRenderer', () {
    test('aggregates lab PDF, device, and Health Connect records with cross-source unit normalization and valid PDF output', () async {
      final now = DateTime.utc(2026, 6, 15, 10, 0);
      final harness = await _PdfTestHarness.open(nowProvider: () => now);
      addTearDown(harness.dispose);

      await harness.profileRepo.createProfile(
        const FhirPatient(
          id: 'p-maya',
          displayName: 'Maya Lin',
          birthDate: '1991-04-12',
          gender: 'female',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: '${Brand.name} Profile',
          ),
        ),
      );

      // Lab PDF: Fasting Glucose in mmol/L (5.0 mmol/L -> ~90 mg/dL)
      const labProv = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      );
      await harness.fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-quest-1',
          patientId: 'p-maya',
          title: 'Metabolic Panel',
          effectiveDateTime: DateTime.utc(2026, 2, 10, 8, 30),
          observationIds: const ['obs-glu-lab', 'obs-urine'],
          provenance: labProv,
        ),
        observations: [
          FhirObservation(
            id: 'obs-glu-lab',
            patientId: 'p-maya',
            reportId: 'rep-quest-1',
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
              text: 'Fasting Glucose',
            ),
            effectiveDateTime: DateTime.utc(2026, 2, 10, 8, 30),
            valueQuantity: const FhirQuantity(value: 5.0, unit: 'mmol/L'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 3.9, unit: 'mmol/L'),
                high: FhirQuantity(value: 5.5, unit: 'mmol/L'),
              ),
            ],
            interpretation: ObservationInterpretation.normal,
            provenance: labProv,
          ),
          // Qualitative observation with no reference range
          FhirObservation(
            id: 'obs-urine',
            patientId: 'p-maya',
            reportId: 'rep-quest-1',
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '5778-6')],
              text: 'Urine Ketones',
            ),
            effectiveDateTime: DateTime.utc(2026, 2, 10, 8, 30),
            valueString: 'Negative',
            provenance: labProv,
          ),
        ],
      );

      // Health Connect: Glucose in mg/dL (112 mg/dL, high) + Resting Heart Rate
      const hcProv = SourceProvenance(
        sourceType: RecordSourceType.healthConnect,
        sourceName: 'Health Connect',
      );
      await harness.fhirRepo.saveStandaloneObservations([
        FhirObservation(
          id: 'obs-glu-hc',
          patientId: 'p-maya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Blood Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 5, 20, 7, 45),
          valueQuantity: const FhirQuantity(value: 112, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          interpretation: ObservationInterpretation.high,
          provenance: hcProv,
        ),
        FhirObservation(
          id: 'obs-hr-1',
          patientId: 'p-maya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '8867-4')],
            text: 'Heart Rate',
          ),
          effectiveDateTime: DateTime.utc(2026, 4, 1, 7, 0),
          valueQuantity: const FhirQuantity(value: 64, unit: '/min'),
          provenance: hcProv,
        ),
        FhirObservation(
          id: 'obs-hr-2',
          patientId: 'p-maya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '8867-4')],
            text: 'Heart Rate',
          ),
          effectiveDateTime: DateTime.utc(2026, 6, 1, 7, 0),
          valueQuantity: const FhirQuantity(value: 68, unit: '/min'),
          provenance: hcProv,
        ),
      ]);

      // Vendor Device: Omron BP Monitor (Systolic BP)
      const omronProv = SourceProvenance(
        sourceType: RecordSourceType.vendorDevice,
        sourceName: 'Omron Evolv BP',
      );
      await harness.fhirRepo.saveStandaloneObservations([
        FhirObservation(
          id: 'obs-bp-1',
          patientId: 'p-maya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '8480-6')],
            text: 'Systolic BP',
          ),
          effectiveDateTime: DateTime.utc(2026, 3, 15, 9, 0),
          valueQuantity: const FhirQuantity(value: 118, unit: 'mm[Hg]'),
          provenance: omronProv,
        ),
        FhirObservation(
          id: 'obs-bp-2',
          patientId: 'p-maya',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '8480-6')],
            text: 'Systolic BP',
          ),
          effectiveDateTime: DateTime.utc(2026, 6, 5, 9, 0),
          valueQuantity: const FhirQuantity(value: 136, unit: 'mm[Hg]'),
          interpretation: ObservationInterpretation.high,
          provenance: omronProv,
        ),
      ]);

      // 1. Verify Conventional unit normalization across mixed sources.
      final convAgg = (await harness.aggregator.aggregate(
        filter: const PdfReportFilter(
          profileId: 'p-maya',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.last12Months,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<UnifiedReportData>).value;

      expect(convAgg.sources.length, 3);
      expect(convAgg.totalMetricCount, 4);
      expect(convAgg.flaggedMetricCount, 2); // Glucose + Systolic BP

      final glucoseSection = convAgg.panels
          .expand((p) => p.metrics)
          .firstWhere((m) => m.canonicalCode == '2345-7');
      expect(glucoseSection.unit, 'mg/dL');
      expect(glucoseSection.hasMixedUnitSources, isTrue);
      expect(glucoseSection.points.length, 2);
      // 5.0 mmol/L * 18.0182 = ~90.09 mg/dL; 112 mg/dL stays 112.
      expect(glucoseSection.stats.min!, closeTo(90.09, 0.2));
      expect(glucoseSection.stats.max!, closeTo(112.0, 0.01));
      expect(glucoseSection.stats.latest!, closeTo(112.0, 0.01));
      expect(glucoseSection.points.first.wasConverted, isTrue);
      expect(glucoseSection.points.last.wasConverted, isFalse);

      // 2. Verify SI unit normalization reverses conversion direction cleanly.
      final siAgg = (await harness.aggregator.aggregate(
        filter: const PdfReportFilter(
          profileId: 'p-maya',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.last12Months,
        ),
        preferences: const UnitPreferences(defaultSystem: UnitSystem.si),
      ) as Success<UnifiedReportData>).value;
      final siGlucose = siAgg.panels
          .expand((p) => p.metrics)
          .firstWhere((m) => m.canonicalCode == '2345-7');
      expect(siGlucose.unit, 'mmol/L');
      expect(siGlucose.stats.min!, closeTo(5.0, 0.05));
      expect(siGlucose.stats.max!, closeTo(112 / 18.0182, 0.1));

      // 3. Verify PDF generation for both Trend Summary and Latest Snapshot.
      final trendPdfRes = await harness.service.generateReport(
        filter: const PdfReportFilter(
          profileId: 'p-maya',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.last12Months,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      );
      expect(
        trendPdfRes,
        isA<Success<GeneratedPdfReport>>(),
        reason: trendPdfRes is Failure<GeneratedPdfReport>
            ? trendPdfRes.error.message
            : null,
      );
      final trendPdf = (trendPdfRes as Success<GeneratedPdfReport>).value;
      expect(utf8.decode(trendPdf.bytes.sublist(0, 5)), '%PDF-');
      expect(trendPdf.pageCount, greaterThanOrEqualTo(1));
      expect(trendPdf.fileName, contains('maya-lin-trends'));

      final snapshotPdfRes = await harness.service.generateReport(
        filter: const PdfReportFilter(
          profileId: 'p-maya',
          mode: PdfReportMode.latestSnapshot,
          dateRange: PdfReportDateRange.last12Months,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      );
      expect(
        snapshotPdfRes,
        isA<Success<GeneratedPdfReport>>(),
        reason: snapshotPdfRes is Failure<GeneratedPdfReport>
            ? snapshotPdfRes.error.message
            : null,
      );
      final snapshotPdf = (snapshotPdfRes as Success<GeneratedPdfReport>).value;
      expect(utf8.decode(snapshotPdf.bytes.sublist(0, 5)), '%PDF-');
      expect(snapshotPdf.pageCount, greaterThanOrEqualTo(1));
      expect(snapshotPdf.fileName, contains('maya-lin-snapshot'));
      expect(
        snapshotPdf.data.totalReadingCount,
        snapshotPdf.data.totalMetricCount,
      );
      expect(trendPdf.data.totalReadingCount, 7);
      expect(trendPdf.data.totalFlaggedReadingCount, 2);

      // 4. Verify source + out-of-range filtering.
      final deviceOnlyOutOfRange = (await harness.aggregator.aggregate(
        filter: const PdfReportFilter(
          profileId: 'p-maya',
          mode: PdfReportMode.latestSnapshot,
          dateRange: PdfReportDateRange.allTime,
          includedSourceTypes: {RecordSourceType.vendorDevice},
          includeOutOfRangeOnly: true,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<UnifiedReportData>).value;
      expect(deviceOnlyOutOfRange.totalMetricCount, 1);
      expect(
        deviceOnlyOutOfRange.panels.single.metrics.single.canonicalCode,
        '8480-6',
      );
    });

    test('renders cleanly when profile has sparse, single-point, or zero observations', () async {
      final now = DateTime.utc(2026, 6, 15, 10, 0);
      final harness = await _PdfTestHarness.open(nowProvider: () => now);
      addTearDown(harness.dispose);

      await harness.profileRepo.createProfile(
        const FhirPatient(
          id: 'p-empty',
          displayName: 'Samir Patel',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: '${Brand.name} Profile',
          ),
        ),
      );

      final emptyPdf = (await harness.service.generateReport(
        filter: const PdfReportFilter(
          profileId: 'p-empty',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.last90Days,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<GeneratedPdfReport>).value;
      expect(utf8.decode(emptyPdf.bytes.sublist(0, 5)), '%PDF-');
      expect(emptyPdf.data.isEmpty, isTrue);
      expect(emptyPdf.pageCount, 1);

      // Add single reading with Unicode units & missing reference range.
      await harness.fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: 'obs-tsh-1',
          patientId: 'p-empty',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '3016-3')],
            text: 'TSH',
          ),
          effectiveDateTime: DateTime.utc(2026, 6, 10, 9, 0),
          valueQuantity: const FhirQuantity(value: 2.1, unit: 'µIU/mL'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: 'Manual Log',
          ),
        ),
      );

      final singlePdf = (await harness.service.generateReport(
        filter: const PdfReportFilter(
          profileId: 'p-empty',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.last90Days,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<GeneratedPdfReport>).value;
      expect(utf8.decode(singlePdf.bytes.sublist(0, 5)), '%PDF-');
      expect(singlePdf.data.totalMetricCount, 1);
    });

    test('handles identical timestamps, custom local date bounds, one-sided & changing ranges, >8 readings, >10 flagged metrics, missingUnit exclusion, snapshot out-of-range filter, and profile isolation', () async {
      final now = DateTime.utc(2026, 6, 15, 10, 0);
      final harness = await _PdfTestHarness.open(nowProvider: () => now);
      addTearDown(harness.dispose);

      await harness.profileRepo.createProfile(
        const FhirPatient(
          id: 'p-a',
          displayName: 'Profile A',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: '${Brand.name} Profile',
          ),
        ),
      );
      await harness.profileRepo.createProfile(
        const FhirPatient(
          id: 'p-b',
          displayName: 'Profile B',
          provenance: SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: '${Brand.name} Profile',
          ),
        ),
      );

      const manualProv = SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: 'Clinic Log',
      );

      // Profile B data must never leak into Profile A reports.
      await harness.fhirRepo.saveStandaloneObservation(
        FhirObservation(
          id: 'b-only',
          patientId: 'p-b',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Fasting Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 6, 1, 9, 0),
          valueQuantity: const FhirQuantity(value: 250, unit: 'mg/dL'),
          interpretation: ObservationInterpretation.criticalHigh,
          provenance: manualProv,
        ),
      );

      // Identical timestamps + changing/one-sided reference ranges.
      final identicalTs = DateTime.utc(2026, 5, 10, 8, 0);
      await harness.fhirRepo.saveStandaloneObservations([
        FhirObservation(
          id: 'same-ts-1',
          patientId: 'p-a',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2085-9')],
            text: 'HDL Cholesterol',
          ),
          effectiveDateTime: identicalTs,
          valueQuantity: const FhirQuantity(value: 48, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(low: FhirQuantity(value: 40, unit: 'mg/dL')),
          ],
          provenance: manualProv,
        ),
        FhirObservation(
          id: 'same-ts-2',
          patientId: 'p-a',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2085-9')],
            text: 'HDL Cholesterol',
          ),
          effectiveDateTime: identicalTs,
          valueQuantity: const FhirQuantity(value: 52, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(high: FhirQuantity(value: 90, unit: 'mg/dL')),
          ],
          provenance: manualProv,
        ),
      ]);

      // Historical abnormal glucose followed by normal latest glucose + missingUnit reading.
      await harness.fhirRepo.saveStandaloneObservations([
        FhirObservation(
          id: 'glu-old-high',
          patientId: 'p-a',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Fasting Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 5, 1, 8, 0),
          valueQuantity: const FhirQuantity(value: 140, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          interpretation: ObservationInterpretation.high,
          provenance: manualProv,
        ),
        FhirObservation(
          id: 'glu-missing-unit',
          patientId: 'p-a',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Fasting Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 5, 15, 8, 0),
          valueQuantity: const FhirQuantity(value: 999, unit: ''),
          provenance: manualProv,
        ),
        FhirObservation(
          id: 'glu-latest-normal',
          patientId: 'p-a',
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
            text: 'Fasting Glucose',
          ),
          effectiveDateTime: DateTime.utc(2026, 6, 5, 23, 30),
          valueQuantity: const FhirQuantity(value: 90, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          interpretation: ObservationInterpretation.normal,
          provenance: manualProv,
        ),
      ]);

      // 12 readings for Heart Rate (>8 table truncation) + 12 distinct flagged custom metrics (>10 callout pagination).
      final batch = <FhirObservation>[
        for (var i = 0; i < 12; i++)
          FhirObservation(
            id: 'hr-$i',
            patientId: 'p-a',
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '8867-4')],
              text: 'Heart Rate',
            ),
            effectiveDateTime: DateTime.utc(2026, 5, 20 + (i ~/ 2), 9, i),
            valueQuantity: FhirQuantity(value: 60 + i.toDouble(), unit: '/min'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 60, unit: '/min'),
                high: FhirQuantity(value: 100, unit: '/min'),
              ),
            ],
            provenance: manualProv,
          ),
        for (var i = 0; i < 12; i++)
          FhirObservation(
            id: 'flag-$i',
            patientId: 'p-a',
            code: FhirCodeableConcept(
              coding: [
                FhirCoding(system: 'urn:custom', code: 'custom-flag-$i'),
              ],
              text: 'Biomarker $i\nLine2',
            ),
            effectiveDateTime: DateTime.utc(2026, 6, 4, 10, i),
            valueQuantity: FhirQuantity(value: 200 + i.toDouble(), unit: 'U/L'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 10, unit: 'U/L'),
                high: FhirQuantity(value: 50, unit: 'U/L'),
              ),
            ],
            interpretation: ObservationInterpretation.high,
            provenance: manualProv,
          ),
      ];
      await harness.fhirRepo.saveStandaloneObservations(batch);

      final customTrendRes = (await harness.service.generateReport(
        filter: PdfReportFilter(
          profileId: 'p-a',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.custom,
          customStart: DateTime(2026, 5, 1),
          customEnd: DateTime(2026, 6, 5),
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<GeneratedPdfReport>).value;
      expect(utf8.decode(customTrendRes.bytes.sublist(0, 5)), '%PDF-');
      expect(customTrendRes.data.dateRangeLabel, '2026-05-01 to 2026-06-05');

      final allMetrics = customTrendRes.data.panels
          .expand((p) => p.metrics)
          .toList();
      final glu = allMetrics.firstWhere((m) => m.canonicalCode == '2345-7');
      expect(glu.stats.max, closeTo(140.0, 0.01));
      expect(glu.stats.latest, closeTo(90.0, 0.01));
      expect(glu.points.length, 3);

      final hr = allMetrics.firstWhere((m) => m.canonicalCode == '8867-4');
      expect(hr.points.length, 12);
      expect(hr.stats.min, closeTo(60.0, 0.01));
      expect(hr.stats.max, closeTo(71.0, 0.01));

      final snapFlagged = (await harness.aggregator.aggregate(
        filter: const PdfReportFilter(
          profileId: 'p-a',
          mode: PdfReportMode.latestSnapshot,
          dateRange: PdfReportDateRange.allTime,
          includeOutOfRangeOnly: true,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<UnifiedReportData>).value;
      expect(
        snapFlagged.panels
            .expand((p) => p.metrics)
            .any((m) => m.canonicalCode == '2345-7'),
        isFalse,
      );
      expect(snapFlagged.flaggedMetricCount, 12);

      final trendFlagged = (await harness.aggregator.aggregate(
        filter: const PdfReportFilter(
          profileId: 'p-a',
          mode: PdfReportMode.trendSummary,
          dateRange: PdfReportDateRange.allTime,
          includeOutOfRangeOnly: true,
        ),
        preferences: const UnitPreferences(
          defaultSystem: UnitSystem.conventional,
        ),
      ) as Success<UnifiedReportData>).value;
      expect(
        trendFlagged.panels
            .expand((p) => p.metrics)
            .any((m) => m.canonicalCode == '2345-7'),
        isTrue,
      );
    });
  });
}
