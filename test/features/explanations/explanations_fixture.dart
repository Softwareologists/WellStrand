import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_record_mapper.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/insights/domain/health_insights_service.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class FakeKnowledge implements LabTestKnowledgeRepository {
  @override
  Future<LabTestEntry?> forLoinc(String code) async => null;

  @override
  Map<String, String> get loincToPageMap => const {};
}

/// A real encrypted database and repositories. Only the LLM runtime is a
/// stub.
class ExplanationsFixture {
  ExplanationsFixture._(
    this._dir,
    this.db,
    this.repo,
    this.builder,
    this.knowledge,
  );

  static const profileId = 'p1';
  static const lab = SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'City Lab',
  );

  final Directory _dir;
  final AppDatabase db;
  final DriftFhirRecordRepository repo;
  final FactsDocumentBuilder builder;
  final FakeKnowledge knowledge;
  var _seq = 0;

  static Future<ExplanationsFixture> create({
    UnitSystem system = UnitSystem.conventional,
  }) async {
    verifyHostSqlCipher();
    final dir = await Directory.systemTemp.createTemp('phr_expl_');
    final db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(dir.path, 'expl.db')),
        passphrase: 'explanations-test-key',
        runInBackground: false,
      ),
    );
    final normalizer = MetricNormalizer();
    final repo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: normalizer,
    );
    final formatter = MetricDisplayFormatter(normalizer);
    final preferences = UnitPreferences(defaultSystem: system);
    await repo.savePatient(
      const FhirPatient(
        id: profileId,
        displayName: 'Aarav',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
    final knowledge = FakeKnowledge();
    return ExplanationsFixture._(
      dir,
      db,
      repo,
      FactsDocumentBuilder(
        recordRepository: repo,
        insights: HealthInsightsService(
          recordRepository: repo,
          formatter: formatter,
          preferences: preferences,
        ),
        knowledge: knowledge,
        formatter: formatter,
        preferences: preferences,
      ),
      knowledge,
    );
  }

  Future<void> close() async {
    await db.close();
    if (await _dir.exists()) await _dir.delete(recursive: true);
  }

  FhirObservation labObservation(
    String name,
    DateTime date,
    double value,
    String unit, {
    double? low,
    double? high,
    ObservationInterpretation? interpretation,
    String? reportId,
    String? loinc,
    Specimen? specimen,
    String? rangeText,
  }) => FhirObservation(
    id: 'lab-${_seq++}',
    patientId: profileId,
    reportId: reportId,
    code: FhirCodeableConcept(
      text: name,
      coding: [
        if (loinc != null)
          FhirCoding(system: MetricNormalizer.loincSystem, code: loinc),
      ],
    ),
    specimen: specimen,
    effectiveDateTime: date,
    valueQuantity: FhirQuantity(value: value, unit: unit),
    referenceRange: [
      if (low != null || high != null || rangeText != null)
        FhirReferenceRange(
          text: rangeText,
          low: low == null ? null : FhirQuantity(value: low, unit: unit),
          high: high == null ? null : FhirQuantity(value: high, unit: unit),
        ),
    ],
    interpretation: interpretation,
    provenance: lab,
  );

  Future<void> labResult(
    String name,
    DateTime date,
    double value,
    String unit, {
    double? low,
    double? high,
    String? loinc,
    Specimen? specimen,
  }) => repo.saveStandaloneObservation(
    labObservation(
      name,
      date,
      value,
      unit,
      low: low,
      high: high,
      loinc: loinc,
      specimen: specimen,
    ),
  );

  Future<void> qualitativeResult(
    String name,
    DateTime date,
    String text, {
    ObservationInterpretation? interpretation,
  }) => repo.saveStandaloneObservation(
    FhirObservation(
      id: 'lab-${_seq++}',
      patientId: profileId,
      code: FhirCodeableConcept(text: name),
      effectiveDateTime: date,
      valueString: text,
      interpretation: interpretation,
      provenance: lab,
    ),
  );

  Future<void> report(
    String id,
    DateTime date,
    List<FhirObservation> Function(String reportId) observations,
  ) {
    final items = observations(id);
    return repo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: id,
        patientId: profileId,
        title: 'Blood panel',
        effectiveDateTime: date,
        observationIds: [for (final o in items) o.id],
        provenance: lab,
      ),
      observations: items,
    );
  }

  Future<void> home(String typeId, DateTime time, double value) {
    final type = HealthDataTypeRegistry.standardTypes.firstWhere(
      (t) => t.id == typeId,
    );
    return repo.saveStandaloneObservation(
      const HealthRecordMapper().toObservation(
        profileId: profileId,
        platform: HealthPlatform.healthConnect,
        type: type,
        record: HealthRecord(
          typeId: typeId,
          platformRecordId: 'rec-${_seq++}',
          time: time,
          value: value,
          unit: type.unit,
        ),
      ),
    );
  }

  Future<VisitFacts> visit(DateTime start, DateTime end) async {
    final result = await builder.forVisit(
      profileId: profileId,
      start: start,
      end: end,
    );
    return (result as Success<VisitFacts>).value;
  }

  Future<ReportFacts> reportFacts(String reportId) async {
    final result = await builder.forReport(
      profileId: profileId,
      reportId: reportId,
    );
    return (result as Success<ReportFacts>).value;
  }
}
