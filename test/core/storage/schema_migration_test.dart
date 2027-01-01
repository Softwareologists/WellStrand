import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/data/drift_pending_import_store.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/visit_prep/data/drift_visit_prep_repository.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  setUpAll(verifyHostSqlCipher);

  test('migrates a version 2 database without changing stored codes', () async {
    final tempDir = await Directory.systemTemp.createTemp('phr_v3_mig_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File(p.join(tempDir.path, 'mig.db'));
    const passphrase = 'v3-migration-key';
    const lab = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );

    final v2 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    final repo = DriftFhirRecordRepository(
      db: v2,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    await repo.savePatient(
      const FhirPatient(id: 'p1', displayName: 'Aarav', provenance: lab),
    );
    await repo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r1',
        patientId: 'p1',
        title: 'Urine Routine',
        effectiveDateTime: DateTime.utc(2026, 3, 1),
        observationIds: const ['o-urine-glucose'],
        provenance: lab,
      ),
      observations: [
        FhirObservation(
          id: 'o-urine-glucose',
          patientId: 'p1',
          code: const FhirCodeableConcept(text: 'Glucose'),
          effectiveDateTime: DateTime.utc(2026, 3, 1),
          valueQuantity: const FhirQuantity(value: 0, unit: 'mg/dL'),
          provenance: lab,
        ),
      ],
    );
    await v2.customStatement(
      'ALTER TABLE observations_index DROP COLUMN specimen;',
    );
    await v2.customStatement(
      'ALTER TABLE observations_index DROP COLUMN panel_name;',
    );
    await v2.customStatement('DROP TABLE metric_match_rules;');
    await _addVendorNameColumn(v2);
    await v2.customStatement('PRAGMA user_version = 2;');
    await v2.close();

    final v3 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    addTearDown(v3.close);

    final row = await v3.select(v3.observationsIndex).getSingle();
    expect(row.canonicalCode, '2345-7');
    expect(row.specimen, isNull);
    expect(row.panelName, isNull);
    expect(await v3.select(v3.metricMatchRules).get(), isEmpty);
  });

  test(
    'keeps saved test name matches when a version 4 database upgrades',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('phr_v5_mig_');
      addTearDown(() => tempDir.delete(recursive: true));
      final file = File(p.join(tempDir.path, 'mig.db'));
      const passphrase = 'v5-migration-key';

      final v4 = AppDatabase(
        await openEncryptedExecutor(
          file: file,
          passphrase: passphrase,
          runInBackground: false,
        ),
      );
      await v4.customStatement('DROP TABLE metric_match_rules;');
      await v4.customStatement(
        'CREATE TABLE metric_match_rules (id TEXT NOT NULL PRIMARY KEY, '
        'normalized_label TEXT NOT NULL, specimen TEXT NOT NULL, '
        'target_code TEXT NULL, target_name TEXT NULL, decision TEXT NOT NULL, '
        'source TEXT NOT NULL, created_at INTEGER NOT NULL, '
        'UNIQUE(normalized_label, specimen));',
      );
      await v4.customStatement(
        "INSERT INTO metric_match_rules VALUES ('rule-1', 'hemoglobin total', "
        "'blood', '718-7', 'Hemoglobin', 'accept', 'fuzzy', 0);",
      );
      await _addVendorNameColumn(v4);
      await v4.customStatement('PRAGMA user_version = 4;');
      await v4.close();

      final v5 = AppDatabase(
        await openEncryptedExecutor(
          file: file,
          passphrase: passphrase,
          runInBackground: false,
        ),
      );
      addTearDown(v5.close);

      final repository = MatchRuleRepository(v5);
      final saved = await repository.saveRule(
        MatchRule(
          id: 'rule-2',
          normalizedLabel: 'glucose random',
          printedLabel: 'Glucose Random',
          specimen: Specimen.blood,
          decision: MatchDecision.separate,
          source: MatchSource.fuzzy,
          createdAt: DateTime.utc(2026, 12, 16),
        ),
      );
      expect(saved, isA<Success<void>>());
      final rules =
          (await repository.listRules() as Success<List<MatchRule>>).value;
      expect(
        {for (final r in rules) r.normalizedLabel: r.printedLabel},
        {'hemoglobin total': null, 'glucose random': 'Glucose Random'},
      );
    },
  );

  test('stores visits after a version 5 database upgrades and deletes them with the profile', () async {
    final tempDir = await Directory.systemTemp.createTemp('phr_v6_mig_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File(p.join(tempDir.path, 'mig.db'));
    const passphrase = 'v6-migration-key';

    final v5 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    await v5.customStatement('DROP TABLE visit_preps;');
    await _addVendorNameColumn(v5);
    await v5.customStatement('PRAGMA user_version = 5;');
    await v5.close();

    final v6 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    addTearDown(v6.close);

    await DriftFhirRecordRepository(
      db: v6,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    ).savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Aarav',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
    final repository = DriftVisitPrepRepository(v6);
    final visit = VisitPrep(
      id: 'v1',
      profileId: 'p1',
      visitDate: DateTime(2026, 6, 14),
      periodStart: DateTime(2025, 12, 14),
      periodEnd: DateTime(2026, 6, 14),
      questions: const [],
      notes: 'A note.',
    );
    expect(await repository.save(visit), isA<Success<void>>());
    expect(
      (await repository.lastPrepared(
        'p1',
        today: DateTime(2026, 12, 15),
      ) as Success<VisitPrep?>).value,
      visit,
    );

    final tables = await v6
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect([
      for (final row in tables) row.read<String>('name'),
    ], isNot(contains('generated_texts')));

    await v6.delete(v6.profiles).go();
    expect(
      (await repository.listForProfile('p1') as Success<List<VisitPrep>>).value,
      isEmpty,
    );
  });

  test('stores pending imports after a version 6 database upgrades and deletes them with the profile', () async {
    final tempDir = await Directory.systemTemp.createTemp('phr_v7_mig_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File(p.join(tempDir.path, 'mig.db'));
    const passphrase = 'v7-migration-key';

    final v6 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    await v6.customStatement('DROP TABLE pending_imports;');
    await _addVendorNameColumn(v6);
    await v6.customStatement('PRAGMA user_version = 6;');
    await v6.close();

    final v7 = AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: passphrase,
        runInBackground: false,
      ),
    );
    addTearDown(v7.close);

    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    await DriftFhirRecordRepository(
      db: v7,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    ).savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Aarav',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );

    final store = DriftPendingImportStore(
      db: v7,
      compressionCodec: codec,
      payloadCodec: payloadCodec,
    );
    final session = PendingImportSession(
      profileId: 'p1',
      fileName: 'lab.pdf',
      pdfBytes: Uint8List.fromList([1, 2, 3, 4]),
      document: const IngestedPdfDocument(
        fileName: 'lab.pdf',
        sha256: 'abc123',
        sizeBytes: 4,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Hemoglobin 13.5 g/dL',
            blocks: [],
            isLikelyScanned: false,
          ),
        ],
      ),
      draftState: const PendingImportDraftState(
        draft: ParsedReportDraft(
          reportTitle: 'CBC Report',
          observations: [],
          strategyUsed: ExtractionStrategy.heuristic,
          overallConfidence: 0.9,
        ),
        retainPdf: true,
        filterLowConfidenceOnly: false,
        nextManualIdCounter: 1,
        savedMatchCount: 0,
      ),
      updatedAt: DateTime.utc(2026, 12, 29, 5, 30),
    );
    expect(await store.save(session), isA<Success<void>>());
    expect(
      (await store.load() as Success<PendingImportSession?>).value,
      session,
    );

    await v7.delete(v7.profiles).go();
    expect(
      (await store.load() as Success<PendingImportSession?>).value,
      isNull,
    );
  });

  test('drops stored lab names and keeps learned layouts when a version 7 database upgrades', () async {
    final tempDir = await Directory.systemTemp.createTemp('phr_v8_mig_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File(p.join(tempDir.path, 'mig.db'));
    Future<AppDatabase> open() async => AppDatabase(
      await openEncryptedExecutor(
        file: file,
        passphrase: 'v8-migration-key',
        runInBackground: false,
      ),
    );
    final payloadCodec = CompressedPayloadCodec(HostZstdCompressionCodec());
    final page = LearnedPageTemplate(
      pageLayoutHash: 'aaaabbbbccccddddeeeeffff00001111',
      delimiter: TemplateDelimiter.pipe,
      expectedColumnCount: 2,
      headerColumns: const ['test', 'result'],
      columnBuckets: const [1, 5],
      columnMapping: const TemplateColumnMapping(
        labelColumn: 0,
        valueColumn: 1,
      ),
      confirmedCount: 1,
      updatedAt: DateTime.utc(2026, 4, 1),
    );

    final v7 = await open();
    await DriftLayoutTemplateRepository(
      db: v7,
      payloadCodec: payloadCodec,
    ).upsertVendorPageTemplates(
      vendorSignature: 'city lab',
      pageTemplates: [page],
    );
    await v7.customStatement(
      'INSERT INTO profiles (id, display_name, fhir_payload, created_at, '
      "updated_at) VALUES ('p1', 'Aarav', x'00', 1, 1);",
    );
    for (final (id, type, name) in [
      ('pdf', 'lab_pdf', 'DIAGNOSTIC REPORT'),
      ('phone', 'health_connect', 'Omron Connect'),
    ]) {
      await v7.customStatement(
        'INSERT INTO reports (id, profile_id, title, report_date, source_type, '
        'source_name, fhir_payload, created_at, updated_at) '
        "VALUES ('$id', 'p1', 'CBC', 1, '$type', '$name', x'00', 1, 1);",
      );
      await v7.customStatement(
        'INSERT INTO observations_index (id, profile_id, canonical_code, '
        'display_name, effective_date, source_type, source_name, '
        'fhir_payload, created_at) '
        "VALUES ('$id', 'p1', '718-7', 'Hb', 1, '$type', '$name', x'00', 1);",
      );
    }
    await _addVendorNameColumn(v7);
    await v7.customStatement('PRAGMA user_version = 7;');
    await v7.close();

    final v8 = await open();
    addTearDown(v8.close);

    final layouts =
        (await DriftLayoutTemplateRepository(
                  db: v8,
                  payloadCodec: payloadCodec,
                ).listAllVendors()
                as Success<List<VendorLayoutTemplates>>)
            .value;
    expect(layouts.single.pageTemplates.keys, [page.pageLayoutHash]);
    expect(
      {
        for (final row in await v8.select(v8.reports).get())
          row.id: row.sourceName,
      },
      {'pdf': 'Lab PDF', 'phone': 'Omron Connect'},
    );
    expect(
      {
        for (final row in await v8.select(v8.observationsIndex).get())
          row.id: row.sourceName,
      },
      {'pdf': 'Lab PDF', 'phone': 'Omron Connect'},
    );
  });
}

/// Restores the lab name column that databases before version 8 had.
Future<void> _addVendorNameColumn(AppDatabase db) => db.customStatement(
  "ALTER TABLE layout_templates ADD COLUMN vendor_name TEXT NOT NULL DEFAULT '';",
);
