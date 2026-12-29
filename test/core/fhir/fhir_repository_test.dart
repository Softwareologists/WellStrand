import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_fhir_repo_');
    final dbFile = File(p.join(tempDir.path, 'fhir.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'fhir-repo-test-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('aggregates normalized observations across labs and health platform sources while preserving provenance', () async {
    await repository.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Alice',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
    await repository.savePatient(
      const FhirPatient(
        id: 'p2',
        displayName: 'Bob',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );

    final questProvenance = const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Quest Diagnostics',
    );
    final labCorpProvenance = const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'LabCorp',
    );
    final hcProvenance = const SourceProvenance(
      sourceType: RecordSourceType.healthConnect,
      sourceName: 'Health Connect',
      sourceRecordId: 'hc-123',
    );

    await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-quest',
        patientId: 'p1',
        title: 'Quest Metabolic',
        effectiveDateTime: DateTime.utc(2026, 1, 15),
        observationIds: const ['obs-quest-glu'],
        provenance: questProvenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-quest-glu',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'FBS'),
          effectiveDateTime: DateTime.utc(2026, 1, 15),
          valueQuantity: const FhirQuantity(value: 90, unit: 'mg/dL'),
          provenance: questProvenance,
        ),
      ],
    );

    await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-labcorp',
        patientId: 'p1',
        title: 'LabCorp Followup',
        effectiveDateTime: DateTime.utc(2026, 3, 20),
        observationIds: const ['obs-lc-glu'],
        provenance: labCorpProvenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-lc-glu',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: DateTime.utc(2026, 3, 20),
          valueQuantity: const FhirQuantity(value: 6.1, unit: 'mmol/L'),
          provenance: labCorpProvenance,
        ),
      ],
    );

    await repository.saveStandaloneObservation(
      FhirObservation(
        id: 'obs-hc-glu',
        patientId: 'p1',
        code: const FhirCodeableConcept(text: 'Blood Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 10),
        valueQuantity: const FhirQuantity(value: 95, unit: 'mg/dL'),
        category: 'vital-signs',
        provenance: hcProvenance,
      ),
    );

    await repository.saveStandaloneObservation(
      FhirObservation(
        id: 'obs-p2-glu',
        patientId: 'p2',
        code: const FhirCodeableConcept(text: 'Fasting Glucose'),
        effectiveDateTime: DateTime.utc(2026, 2, 11),
        valueQuantity: const FhirQuantity(value: 85, unit: 'mg/dL'),
        provenance: hcProvenance,
      ),
    );

    final seriesResult = await repository.getObservationsByCanonicalCode(
      profileId: 'p1',
      canonicalCode: '2345-7',
    );
    expect(seriesResult, isA<Success<List<IndexedObservation>>>());
    final series = (seriesResult as Success<List<IndexedObservation>>).value;

    expect(series, hasLength(3));
    expect(series[0].observation.id, equals('obs-quest-glu'));
    expect(series[0].normalizedValue, closeTo(90.0, 0.01));
    expect(
      series[0].observation.provenance.sourceName,
      equals('Quest Diagnostics'),
    );

    expect(series[1].observation.id, equals('obs-hc-glu'));
    expect(series[1].normalizedValue, closeTo(95.0, 0.01));
    expect(
      series[1].observation.provenance.sourceType,
      equals(RecordSourceType.healthConnect),
    );

    expect(series[2].observation.id, equals('obs-lc-glu'));
    expect(series[2].normalizedValue, closeTo(109.91, 0.1));
    expect(series[2].interpretation, equals(ObservationInterpretation.high));
    expect(series[2].observation.provenance.sourceName, equals('LabCorp'));

    final bundleResult = await repository.exportProfileBundle('p1');
    expect(bundleResult, isA<Success<FhirBundle>>());
    final bundle = (bundleResult as Success<FhirBundle>).value;
    expect(bundle.entries.whereType<FhirPatient>(), hasLength(1));
    expect(bundle.entries.whereType<FhirDiagnosticReport>(), hasLength(2));
    expect(bundle.entries.whereType<FhirObservation>(), hasLength(3));
    expect(bundle.entries.any((e) => e.id == 'obs-p2-glu'), isFalse);

    final roundTripped = FhirBundle.fromJson(bundle.toJson());
    expect(roundTripped, isA<Success<FhirBundle>>());
    expect((roundTripped as Success<FhirBundle>).value, equals(bundle));
  });

  test('rolls back saveDiagnosticReport transaction when profile foreign key is missing', () async {
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Missing Profile Lab',
    );

    final result = await repository.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-orphan',
        patientId: 'nonexistent-profile',
        title: 'Orphan Panel',
        effectiveDateTime: DateTime.utc(2026, 4, 1),
        observationIds: const ['obs-orphan'],
        provenance: provenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-orphan',
          patientId: 'nonexistent-profile',
          code: const FhirCodeableConcept(text: 'Hemoglobin'),
          effectiveDateTime: DateTime.utc(2026, 4, 1),
          valueQuantity: const FhirQuantity(value: 14.0, unit: 'g/dL'),
          provenance: provenance,
        ),
      ],
    );

    expect(result, isA<Failure<void>>());
    expect((result as Failure<void>).error, isA<StorageFailure>());
    expect(await db.select(db.reports).get(), isEmpty);
    expect(await db.select(db.observationsIndex).get(), isEmpty);
  });

  test('upgrades v1 schema to v2 and backfills index from FHIR blobs to quarantine legacy unconvertible rows', () async {
    final legacyFile = File(p.join(tempDir.path, 'legacy_v1.db'));
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );

    final legacyPatient = const FhirPatient(
      id: 'p-v1',
      displayName: 'Legacy User',
      provenance: provenance,
    );
    final legacyGlucoseSi = FhirObservation(
      id: 'obs-v1-si',
      patientId: 'p-v1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2025, 1, 10),
      valueQuantity: const FhirQuantity(value: 5.8, unit: 'mmol/L'),
      provenance: provenance,
    );
    final legacyUnconv = FhirObservation(
      id: 'obs-v1-bad',
      patientId: 'p-v1',
      code: const FhirCodeableConcept(text: 'Fasting Glucose'),
      effectiveDateTime: DateTime.utc(2025, 2, 10),
      valueQuantity: const FhirQuantity(value: 104, unit: 'mg%'),
      provenance: provenance,
    );

    final patientBlob = (await payloadCodec.encodeJson(
      legacyPatient.toJson(),
    ) as Success<Uint8List>).value;
    final siBlob = (await payloadCodec.encodeJson(
      legacyGlucoseSi.toJson(),
    ) as Success<Uint8List>).value;
    final badBlob = (await payloadCodec.encodeJson(
      legacyUnconv.toJson(),
    ) as Success<Uint8List>).value;

    final rawDb = sqlite.sqlite3.open(legacyFile.path);
    try {
      rawDb.execute("PRAGMA key = 'v1-upgrade-passphrase';");
      rawDb.execute('''
        CREATE TABLE profiles (
          id TEXT NOT NULL PRIMARY KEY,
          display_name TEXT NOT NULL,
          birth_date TEXT NULL,
          fhir_payload BLOB NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE attachments (
          sha256 TEXT NOT NULL PRIMARY KEY,
          mime_type TEXT NOT NULL,
          original_size_bytes INTEGER NOT NULL,
          compressed_size_bytes INTEGER NOT NULL,
          compression_algo TEXT NOT NULL,
          compressed_data BLOB NOT NULL,
          created_at INTEGER NOT NULL
        );
        CREATE TABLE reports (
          id TEXT NOT NULL PRIMARY KEY,
          profile_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
          title TEXT NOT NULL,
          report_date INTEGER NOT NULL,
          source_type TEXT NOT NULL,
          source_name TEXT NOT NULL,
          attachment_sha256 TEXT NULL REFERENCES attachments(sha256) ON DELETE SET NULL,
          fhir_payload BLOB NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE observations_index (
          id TEXT NOT NULL PRIMARY KEY,
          profile_id TEXT NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
          report_id TEXT NULL REFERENCES reports(id) ON DELETE CASCADE,
          canonical_code TEXT NOT NULL,
          display_name TEXT NOT NULL,
          value_numeric REAL NULL,
          value_text TEXT NULL,
          unit TEXT NULL,
          ref_low REAL NULL,
          ref_high REAL NULL,
          interpretation TEXT NULL,
          effective_date INTEGER NOT NULL,
          source_type TEXT NOT NULL,
          source_name TEXT NOT NULL,
          fhir_payload BLOB NOT NULL,
          created_at INTEGER NOT NULL
        );
        CREATE TABLE layout_templates (
          id TEXT NOT NULL PRIMARY KEY,
          vendor_name TEXT NOT NULL,
          layout_hash TEXT NOT NULL UNIQUE,
          template_payload BLOB NOT NULL,
          confirmed_count INTEGER NOT NULL DEFAULT 1,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE sync_state (
          key TEXT NOT NULL PRIMARY KEY,
          value TEXT NOT NULL,
          updated_at INTEGER NOT NULL
        );
        PRAGMA user_version = 1;
      ''');

      rawDb.execute(
        'INSERT INTO profiles (id, display_name, fhir_payload, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
        ['p-v1', 'Legacy User', patientBlob, 1000, 1000],
      );
      rawDb.execute(
        'INSERT INTO observations_index (id, profile_id, canonical_code, display_name, value_numeric, unit, effective_date, source_type, source_name, fhir_payload, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'obs-v1-si',
          'p-v1',
          '2345-7',
          'Fasting Glucose',
          104.5,
          'mg/dL',
          legacyGlucoseSi.effectiveDateTime.millisecondsSinceEpoch,
          'lab_pdf',
          'City Lab',
          siBlob,
          1000,
        ],
      );
      // Legacy unconvertible row erroneously stored 104 mg% in value_numeric.
      rawDb.execute(
        'INSERT INTO observations_index (id, profile_id, canonical_code, display_name, value_numeric, unit, effective_date, source_type, source_name, fhir_payload, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'obs-v1-bad',
          'p-v1',
          '2345-7',
          'Fasting Glucose',
          104.0,
          'mg%',
          legacyUnconv.effectiveDateTime.millisecondsSinceEpoch,
          'lab_pdf',
          'City Lab',
          badBlob,
          1000,
        ],
      );
    } finally {
      rawDb.close();
    }

    final upgradedDb = AppDatabase(
      await openEncryptedExecutor(
        file: legacyFile,
        passphrase: 'v1-upgrade-passphrase',
        runInBackground: false,
      ),
    );
    addTearDown(upgradedDb.close);

    final upgradedRepo = DriftFhirRecordRepository(
      db: upgradedDb,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );

    final series = (await upgradedRepo.getObservationsByCanonicalCode(
      profileId: 'p-v1',
      canonicalCode: '2345-7',
    ) as Success<List<IndexedObservation>>).value;
    expect(series, hasLength(2));

    final siItem = series.firstWhere((o) => o.observation.id == 'obs-v1-si');
    expect(
      siItem.normalizationStatus,
      equals(ValueNormalizationStatus.normalized),
    );
    expect(siItem.normalizedValue, closeTo(104.5, 0.1));
    expect(siItem.normalizedUnit, equals('mg/dL'));
    expect(siItem.originalValue, equals(5.8));
    expect(siItem.originalUnit, equals('mmol/L'));

    final badItem = series.firstWhere((o) => o.observation.id == 'obs-v1-bad');
    expect(
      badItem.normalizationStatus,
      equals(ValueNormalizationStatus.unconvertible),
    );
    expect(badItem.normalizedValue, isNull);
    expect(badItem.normalizedUnit, isNull);
    expect(badItem.originalValue, equals(104));
    expect(badItem.originalUnit, equals('mg%'));
  });

  group('deleteReport', () {
    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Delete Lab',
    );

    Future<void> saveProfile(String id) => repository.savePatient(
      FhirPatient(id: id, displayName: id, provenance: provenance),
    );

    Future<void> saveReport(String profileId, String reportId) async {
      final date = DateTime.utc(2026, 5, 2);
      final ids = ['$reportId-obs-0', '$reportId-obs-1'];
      final saved = await repository.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: reportId,
          patientId: profileId,
          title: 'Metabolic Panel',
          effectiveDateTime: date,
          observationIds: ids,
          provenance: provenance,
        ),
        observations: [
          for (final (index, id) in ids.indexed)
            FhirObservation(
              id: id,
              patientId: profileId,
              code: FhirCodeableConcept(
                text: index == 0 ? 'Glucose' : 'Hemoglobin',
              ),
              effectiveDateTime: date,
              valueQuantity: FhirQuantity(
                value: index == 0 ? 90 : 14,
                unit: index == 0 ? 'mg/dL' : 'g/dL',
              ),
              provenance: provenance,
            ),
        ],
      );
      expect(saved, isA<Success<void>>());
    }

    Future<List<String>> observationIdsOf(String profileId) async => [
      for (final row in await (db.select(
        db.observationsIndex,
      )..where((o) => o.profileId.equals(profileId))).get())
        row.id,
    ];

    test('removes the report and its results and leaves the profile\'s other report', () async {
      await saveProfile('pa');
      await saveReport('pa', 'rep-1');
      await saveReport('pa', 'rep-2');

      final result = await repository.deleteReport(
        profileId: 'pa',
        reportId: 'rep-1',
      );

      expect(result, isA<Success<DeletedReport>>());
      final deleted = (result as Success<DeletedReport>).value;
      expect(
        deleted.observations.map((o) => o.id),
        unorderedEquals(['rep-1-obs-0', 'rep-1-obs-1']),
      );
      final gone = await repository.getReportWithObservations('rep-1');
      expect((gone as Success<ReportWithObservations?>).value, isNull);
      expect(
        await observationIdsOf('pa'),
        unorderedEquals(['rep-2-obs-0', 'rep-2-obs-1']),
      );
    });

    test('leaves another profile\'s matching report', () async {
      await saveProfile('pa');
      await saveProfile('pb');
      await saveReport('pa', 'rep-a');
      await saveReport('pb', 'rep-b');

      await repository.deleteReport(profileId: 'pa', reportId: 'rep-a');

      final kept = await repository.getReportWithObservations('rep-b');
      expect((kept as Success<ReportWithObservations?>).value, isNotNull);
      expect(
        await observationIdsOf('pb'),
        unorderedEquals(['rep-b-obs-0', 'rep-b-obs-1']),
      );
    });

    test('deletes nothing for a missing or other-profile report', () async {
      await saveProfile('pa');
      await saveProfile('pb');
      await saveReport('pa', 'rep-a');

      final missing = await repository.deleteReport(
        profileId: 'pa',
        reportId: 'nope',
      );
      final wrongProfile = await repository.deleteReport(
        profileId: 'pb',
        reportId: 'rep-a',
      );

      expect((missing as Failure<DeletedReport>).error, isA<StorageFailure>());
      expect(
        (wrongProfile as Failure<DeletedReport>).error,
        isA<StorageFailure>(),
      );
      expect(await observationIdsOf('pa'), hasLength(2));
    });

    test('re-saving a diagnostic report prunes removed observations and keeps updated/added ones', () async {
      await saveProfile('pa');
      await saveReport('pa', 'rep-edit');

      final updatedDate = DateTime.utc(2026, 5, 3);
      final updatedReport = FhirDiagnosticReport(
        id: 'rep-edit',
        patientId: 'pa',
        title: 'Updated Metabolic Panel',
        effectiveDateTime: updatedDate,
        observationIds: const ['rep-edit-obs-0', 'rep-edit-obs-2'],
        provenance: provenance,
      );
      final updatedObservations = [
        FhirObservation(
          id: 'rep-edit-obs-0',
          patientId: 'pa',
          code: const FhirCodeableConcept(text: 'Glucose'),
          effectiveDateTime: updatedDate,
          valueQuantity: const FhirQuantity(value: 105, unit: 'mg/dL'),
          provenance: provenance,
        ),
        FhirObservation(
          id: 'rep-edit-obs-2',
          patientId: 'pa',
          code: const FhirCodeableConcept(text: 'Creatinine'),
          effectiveDateTime: updatedDate,
          valueQuantity: const FhirQuantity(value: 1.0, unit: 'mg/dL'),
          provenance: provenance,
        ),
      ];

      final saveResult = await repository.saveDiagnosticReport(
        report: updatedReport,
        observations: updatedObservations,
      );
      expect(saveResult, isA<Success<void>>());

      final reloaded = await repository.getReportWithObservations('rep-edit');
      expect(reloaded, isA<Success<ReportWithObservations?>>());
      final detail = (reloaded as Success<ReportWithObservations?>).value!;
      expect(detail.report.title, 'Updated Metabolic Panel');
      expect(
        detail.observations.map((o) => o.observation.id),
        unorderedEquals(['rep-edit-obs-0', 'rep-edit-obs-2']),
      );
      expect(await observationIdsOf('pa'), hasLength(2));
    });
  });
}
