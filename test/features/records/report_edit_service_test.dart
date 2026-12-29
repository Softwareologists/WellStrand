import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';
import 'package:phr/features/records/domain/report_edit_service.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late MetricNormalizer normalizer;
  late DriftFhirRecordRepository repo;
  late MatchRuleService matchRuleService;
  late LoincKnowledgeBase kb;
  late RecordsService recordsService;
  late ReportEditService editService;
  const profileId = 'p-edit';
  const reportId = 'rep-edit-1';

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_report_edit_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'report_edit.db')),
        passphrase: 'report-edit-test-key',
        runInBackground: false,
      ),
    );
    normalizer = MetricNormalizer();
    repo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: normalizer,
    );
    matchRuleService = MatchRuleService(
      repository: MatchRuleRepository(db),
      normalizer: normalizer,
      reindex: ({normalizedLabel}) => repo.reindexObservationsFromFhirBlobs(
        normalizedLabel: normalizedLabel,
      ),
    );
    kb = LoincKnowledgeBase.parseTsv(
      [
        '#LOINC\t2.78',
        'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\tLONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK',
        '2951-2\tSodium\tSer/Plas\tQn\tCHEM\tSodium SerPl-sCnc\tSodium [Moles/volume] in Serum or Plasma\tNa;Serum\tmmol/L\t20',
        '14749-6\tGlucose\tSer/Plas\tQn\tCHEM\tGlucose SerPl-sCnc\tGlucose [Moles/volume] in Serum or Plasma\tGlu;Fasting\tmmol/L\t15',
      ].join('\n'),
    );
    recordsService = RecordsService(
      recordRepository: repo,
      metricNormalizer: normalizer,
      knowledgeBase: kb,
    );
    editService = ReportEditService(
      recordRepository: repo,
      metricNormalizer: normalizer,
      knowledgeBase: kb,
      matchRuleService: matchRuleService,
    );

    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Initial Lab',
    );
    await repo.savePatient(
      const FhirPatient(
        id: profileId,
        displayName: 'Test User',
        provenance: provenance,
      ),
    );
    final reportDate = DateTime.utc(2026, 6, 1);
    await repo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: reportId,
        patientId: profileId,
        title: 'Original Panel',
        effectiveDateTime: reportDate,
        observationIds: const ['obs-glu', 'obs-tsh'],
        provenance: provenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-glu',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'Fasting Glucose'),
          effectiveDateTime: reportDate,
          valueQuantity: const FhirQuantity(value: 92, unit: 'mg/dL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 70, unit: 'mg/dL'),
              high: FhirQuantity(value: 99, unit: 'mg/dL'),
            ),
          ],
          provenance: provenance,
        ),
        FhirObservation(
          id: 'obs-tsh',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'TSH'),
          effectiveDateTime: reportDate,
          valueQuantity: const FhirQuantity(value: 2.1, unit: 'uIU/mL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 0.4, unit: 'uIU/mL'),
              high: FhirQuantity(value: 4.0, unit: 'uIU/mL'),
            ),
          ],
          provenance: provenance,
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('edits report title, source name, and date', () async {
    final detail = (await recordsService.loadReportDetail(
      profileId: profileId,
      reportId: reportId,
    ) as Success<ReportDetailData?>).value!;
    final draft = editService
        .fromDetail(detail)
        .copyWith(
          title: 'Updated Annual Panel',
          sourceName: 'Metro Diagnostics',
          effectiveDateTime: DateTime.utc(2026, 6, 10),
        );

    final result = await editService.saveEditedReport(draft);
    expect(result, isA<Success<FhirDiagnosticReport>>());

    final reloaded = (await repo.getReportWithObservations(
      reportId,
      profileId: profileId,
    ) as Success<ReportWithObservations?>).value!;
    expect(reloaded.report.title, 'Updated Annual Panel');
    expect(reloaded.report.provenance.sourceName, 'Metro Diagnostics');
    expect(reloaded.report.effectiveDateTime, DateTime.utc(2026, 6, 10));
    expect(reloaded.observations, hasLength(2));
  });

  test('edits observation numeric value, unit (µU/mL and mmol/L), and reference range', () async {
    final detail = (await recordsService.loadReportDetail(
      profileId: profileId,
      reportId: reportId,
    ) as Success<ReportDetailData?>).value!;
    final draft = editService.fromDetail(detail);
    final updatedObs = [
      for (final obs in draft.observations)
        if (obs.id == 'obs-glu')
          obs.copyWith(
            numericValue: 7.0,
            unit: 'mmol/L',
            refLow: 3.9,
            refHigh: 5.5,
          )
        else if (obs.id == 'obs-tsh')
          obs.copyWith(numericValue: 3.2, unit: 'µU/mL'),
    ];

    final result = await editService.saveEditedReport(
      draft.copyWith(observations: updatedObs),
    );
    expect(result, isA<Success<FhirDiagnosticReport>>());

    final reloaded = (await repo.getReportWithObservations(
      reportId,
      profileId: profileId,
    ) as Success<ReportWithObservations?>).value!;
    final glu = reloaded.observations.firstWhere(
      (o) => o.observation.id == 'obs-glu',
    );
    expect(glu.originalValue, 7.0);
    expect(glu.originalUnit, 'mmol/L');
    expect(glu.normalizedUnit, 'mg/dL');
    expect(glu.normalizedValue, closeTo(126.13, 0.2));
    expect(glu.interpretation, ObservationInterpretation.high);

    final tsh = reloaded.observations.firstWhere(
      (o) => o.observation.id == 'obs-tsh',
    );
    expect(tsh.originalUnit, 'uIU/mL');
    expect(tsh.normalizedValue, closeTo(3.2, 0.01));
    expect(tsh.normalizationStatus, ValueNormalizationStatus.normalized);
  });

  test('switches observation between numeric and qualitative', () async {
    final detail = (await recordsService.loadReportDetail(
      profileId: profileId,
      reportId: reportId,
    ) as Success<ReportDetailData?>).value!;
    final draft = editService.fromDetail(detail);
    final updatedObs = [
      for (final obs in draft.observations)
        if (obs.id == 'obs-tsh')
          obs.copyWith(
            isNumeric: false,
            clearNumericValue: true,
            clearUnit: true,
            clearRefLow: true,
            clearRefHigh: true,
            textValue: 'Normal',
          )
        else
          obs,
    ];

    final result = await editService.saveEditedReport(
      draft.copyWith(observations: updatedObs),
    );
    expect(result, isA<Success<FhirDiagnosticReport>>());

    final reloaded = (await repo.getReportWithObservations(
      reportId,
      profileId: profileId,
    ) as Success<ReportWithObservations?>).value!;
    final tsh = reloaded.observations.firstWhere(
      (o) => o.observation.id == 'obs-tsh',
    );
    expect(tsh.observation.valueQuantity, isNull);
    expect(tsh.observation.valueString, 'Normal');
    expect(tsh.normalizationStatus, ValueNormalizationStatus.qualitative);
    expect(tsh.interpretation, ObservationInterpretation.normal);
  });

  test(
    'changes code match to catalog metric, LOINC KB term, and unmatched/custom',
    () async {
      final detail = (await recordsService.loadReportDetail(
        profileId: profileId,
        reportId: reportId,
      ) as Success<ReportDetailData?>).value!;
      final draft = editService.fromDetail(detail);

      // Re-match Fasting Glucose to Total Cholesterol (catalog)
      final rematchedCatalog = draft.copyWith(
        observations: [
          for (final obs in draft.observations)
            if (obs.id == 'obs-glu')
              obs.copyWith(
                matchedCode: '2093-3',
                matchedName: 'Total Cholesterol',
                codeMatchChanged: true,
                rememberMatchRule: true,
              )
            else if (obs.id == 'obs-tsh')
              obs.copyWith(
                clearMatchedCode: true,
                clearMatchedName: true,
                codeMatchChanged: true,
                rememberMatchRule: true,
              ),
        ],
      );
      expect(
        await editService.saveEditedReport(rematchedCatalog),
        isA<Success<FhirDiagnosticReport>>(),
      );

      final reloaded1 = (await repo.getReportWithObservations(
        reportId,
        profileId: profileId,
      ) as Success<ReportWithObservations?>).value!;
      final glu1 = reloaded1.observations.firstWhere(
        (o) => o.observation.id == 'obs-glu',
      );
      expect(glu1.canonicalCode, '2093-3');
      final tsh1 = reloaded1.observations.firstWhere(
        (o) => o.observation.id == 'obs-tsh',
      );
      expect(tsh1.canonicalCode, startsWith('custom:'));

      final rules =
          (await matchRuleService.listRules() as Success).value as List;
      expect(rules, hasLength(2));

      // Search LOINC KB term and match a newly added observation to it
      final sodiumResults = editService.searchMetrics('sodium');
      expect(sodiumResults.any((c) => c.code == '2951-2'), isTrue);

      final draft2 = editService.fromDetail(
        (await recordsService.loadReportDetail(
          profileId: profileId,
          reportId: reportId,
        ) as Success<ReportDetailData?>).value!,
      );
      final withLoinc = draft2.copyWith(
        observations: [
          ...draft2.observations,
          const EditableObservation(
            id: '',
            rawLabel: 'Na Serum',
            isNumeric: true,
            numericValue: 140,
            unit: 'mmol/L',
            matchedCode: '2951-2',
            matchedName: 'Sodium SerPl-sCnc',
            codeMatchChanged: true,
            rememberMatchRule: false,
            specimen: Specimen.blood,
          ),
        ],
      );
      expect(
        await editService.saveEditedReport(withLoinc),
        isA<Success<FhirDiagnosticReport>>(),
      );

      final reloaded2 = (await repo.getReportWithObservations(
        reportId,
        profileId: profileId,
      ) as Success<ReportWithObservations?>).value!;
      final na = reloaded2.observations.firstWhere(
        (o) => o.observation.code.text == 'Na Serum',
      );
      expect(na.canonicalCode, '2951-2');
    },
  );

  test('adds a new observation and removes an existing observation', () async {
    final detail = (await recordsService.loadReportDetail(
      profileId: profileId,
      reportId: reportId,
    ) as Success<ReportDetailData?>).value!;
    final draft = editService.fromDetail(detail);
    final updated = draft.copyWith(
      observations: [
        draft.observations.firstWhere((o) => o.id == 'obs-glu'),
        const EditableObservation(
          id: '',
          rawLabel: 'Creatinine',
          isNumeric: true,
          numericValue: 0.9,
          unit: 'mg/dL',
          matchedCode: '2160-0',
          matchedName: 'Creatinine',
        ),
      ],
    );

    final result = await editService.saveEditedReport(updated);
    expect(result, isA<Success<FhirDiagnosticReport>>());

    final reloaded = (await repo.getReportWithObservations(
      reportId,
      profileId: profileId,
    ) as Success<ReportWithObservations?>).value!;
    expect(reloaded.observations, hasLength(2));
    expect(
      reloaded.observations.map((o) => o.canonicalCode),
      unorderedEquals(['2345-7', '2160-0']),
    );
  });

  test(
    'validates required fields and returns Failure on invalid draft',
    () async {
      final detail = (await recordsService.loadReportDetail(
        profileId: profileId,
        reportId: reportId,
      ) as Success<ReportDetailData?>).value!;
      final base = editService.fromDetail(detail);

      final emptyTitle = await editService.saveEditedReport(
        base.copyWith(title: '   '),
      );
      expect(emptyTitle, isA<Failure<FhirDiagnosticReport>>());
      expect(
        (emptyTitle as Failure<FhirDiagnosticReport>).error,
        isA<ValidationFailure>(),
      );

      final noObs = await editService.saveEditedReport(
        base.copyWith(observations: const []),
      );
      expect(noObs, isA<Failure<FhirDiagnosticReport>>());

      final missingValue = await editService.saveEditedReport(
        base.copyWith(
          observations: [
            base.observations.first.copyWith(clearNumericValue: true),
          ],
        ),
      );
      expect(missingValue, isA<Failure<FhirDiagnosticReport>>());
    },
  );

  test(
    'unitValidationWarning flags incompatible units for catalog metrics',
    () {
      expect(
        editService.unitValidationWarning(
          unit: 'mg/dL',
          matchedCode: '2345-7',
          numericValue: 90,
        ),
        isNull,
      );
      expect(
        editService.unitValidationWarning(
          unit: 'µU/mL',
          matchedCode: '3016-3',
          numericValue: 2.5,
        ),
        isNull,
      );
      expect(
        editService.unitValidationWarning(
          unit: 'xyz/foo',
          matchedCode: '2345-7',
          numericValue: 90,
        ),
        isNotNull,
      );
    },
  );
}
