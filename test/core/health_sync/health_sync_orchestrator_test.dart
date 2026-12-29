import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/health_sync/drift_health_sync_state_store.dart';
import 'package:phr/core/health_sync/health_data_type.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/core/normalization/metric_catalog.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';

import '../../support/fake_health_platform_adapter.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;
  late HealthSyncStateStore stateStore;
  late HealthSyncPreferencesRepository preferences;
  late HealthDataTypeRegistry registry;
  late HealthSyncOrchestrator orchestrator;
  late FakeHealthPlatformAdapter adapter;

  final now = DateTime.utc(2026, 12, 15, 12);
  final yesterday = DateTime.utc(2026, 12, 14, 8, 30);

  setUpAll(verifyHostSqlCipher);

  Future<void> bootstrap({
    HealthDataTypeRegistry? customRegistry,
    MetricNormalizer? normalizer,
  }) async {
    registry = customRegistry ?? HealthDataTypeRegistry.standard();
    if (normalizer != null) {
      repository = DriftFhirRecordRepository(
        db: db,
        payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
        normalizer: normalizer,
      );
    }
    stateStore = DriftHealthSyncStateStore(db);
    preferences = HealthSyncPreferencesRepository(stateStore);
    orchestrator = HealthSyncOrchestrator(
      registry: registry,
      repository: repository,
      store: stateStore,
      preferences: preferences,
      normalizer: normalizer ?? MetricNormalizer(),
      clock: () => now,
    );
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_health_sync_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'sync.db')),
        passphrase: 'health-sync-test-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    for (final id in ['p1', 'p2']) {
      await repository.savePatient(
        FhirPatient(
          id: id,
          displayName: 'Profile $id',
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.manual,
            sourceName: Brand.name,
          ),
        ),
      );
    }
    adapter = FakeHealthPlatformAdapter();
    await bootstrap();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  HealthRecord reading(
    String typeId,
    String id,
    DateTime time,
    double value,
    String unit, {
    String? sourceApp,
    String? clientRecordId,
  }) {
    return HealthRecord(
      typeId: typeId,
      platformRecordId: id,
      time: time,
      value: value,
      unit: unit,
      sourceApp: sourceApp,
      clientRecordId: clientRecordId,
    );
  }

  Future<void> enable(
    String key,
    HealthSyncDirection direction, {
    String profileId = 'p1',
  }) async {
    await preferences.setDirection(
      profileId: profileId,
      platform: adapter.platform,
      platformKey: key,
      direction: direction,
      enabled: true,
    );
  }

  Future<HealthSyncReport> sync({String profileId = 'p1'}) async {
    final result = await orchestrator.sync(
      adapter: adapter,
      profileId: profileId,
    );
    return (result as Success<HealthSyncReport>).value;
  }

  Future<List<ObservationSummary>> summaries(
    String code, {
    String profileId = 'p1',
  }) async {
    final result = await repository.listObservationSummaries(
      profileId: profileId,
      canonicalCode: code,
    );
    return (result as Success<List<ObservationSummary>>).value;
  }

  Future<void> saveManual(
    String id,
    String loinc,
    String name,
    DateTime time,
    double value,
    String unit,
  ) async {
    await repository.saveStandaloneObservation(
      FhirObservation(
        id: id,
        patientId: 'p1',
        code: FhirCodeableConcept(
          coding: [
            FhirCoding(system: 'http://loinc.org', code: loinc, display: name),
          ],
          text: name,
        ),
        effectiveDateTime: time,
        valueQuantity: FhirQuantity(value: value, unit: unit),
        category: 'vital-signs',
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'Home log',
        ),
      ),
    );
  }

  group('import', () {
    test(
      're-syncing the same platform records never duplicates them',
      () async {
        adapter.grantAll(['Weight']);
        await enable('Weight', HealthSyncDirection.import);
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'w1',
            yesterday,
            70.5,
            'kg',
            sourceApp: 'Withings',
          ),
        );

        final first = await sync();
        final second = await sync();
        final third = await sync();

        expect(first.imported, 1);
        expect(second.imported, 0);
        expect(third.imported, 0);
        final stored = await summaries('29463-7');
        expect(stored, hasLength(1));
        expect(stored.single.sourceType, RecordSourceType.healthConnect);
        expect(stored.single.sourceName, 'Withings');
        expect(stored.single.normalizedValue, 70.5);
      },
    );

    test(
      'normalizes platform units onto the canonical metric series',
      () async {
        adapter.grantAll(['BloodGlucose']);
        await enable('BloodGlucose', HealthSyncDirection.import);
        adapter.addRecord(
          'BloodGlucose',
          reading('blood_glucose', 'g1', yesterday, 5.5, 'mmol/L'),
        );

        await sync();

        final stored = await summaries('2345-7');
        expect(stored.single.normalizedUnit, 'mg/dL');
        expect(stored.single.normalizedValue, closeTo(99.1, 0.1));
      },
    );

    test('incremental sync only requests and imports the delta', () async {
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.import);
      for (var i = 0; i < 3; i++) {
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'w$i',
            yesterday.add(Duration(hours: i)),
            70.0 + i,
            'kg',
          ),
        );
      }
      expect((await sync()).imported, 3);
      expect(adapter.readRequests.last.checkpoint, isNull);

      adapter.addRecord(
        'Weight',
        reading(
          'body_weight',
          'w3',
          yesterday.add(const Duration(hours: 5)),
          80,
          'kg',
        ),
      );
      adapter.addRecord(
        'Weight',
        reading(
          'body_weight',
          'w4',
          yesterday.add(const Duration(hours: 6)),
          90,
          'kg',
        ),
      );
      final delta = await sync();

      expect(adapter.readRequests.last.checkpoint, isNotNull);
      expect(delta.imported, 2);
      expect(await summaries('29463-7'), hasLength(5));
    });

    test(
      'pages through large histories and resumes from the last page',
      () async {
        adapter
          ..grantAll(['Weight'])
          ..pageSize = 2;
        await enable('Weight', HealthSyncDirection.import);
        for (var i = 0; i < 5; i++) {
          adapter.addRecord(
            'Weight',
            reading(
              'body_weight',
              'w$i',
              yesterday.add(Duration(hours: i)),
              60.0 + i * 3,
              'kg',
            ),
          );
        }

        final report = await sync();

        expect(report.imported, 5);
        expect(adapter.readRequests, hasLength(3));
        expect(await summaries('29463-7'), hasLength(5));
      },
    );

    test(
      'an edited platform record updates in place and a deleted one is removed',
      () async {
        adapter.grantAll(['Weight']);
        await enable('Weight', HealthSyncDirection.import);
        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 70, 'kg'),
        );
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'w2',
            yesterday.add(const Duration(hours: 3)),
            72,
            'kg',
          ),
        );
        await sync();

        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 68, 'kg'),
        );
        adapter.deleteRecord('Weight', 'w2');
        final report = await sync();

        expect(report.updated, 1);
        expect(report.deleted, 1);
        final stored = await summaries('29463-7');
        expect(stored, hasLength(1));
        expect(stored.single.normalizedValue, 68);
      },
    );

    test(
      'an expired checkpoint triggers a clean full re-read without duplicates',
      () async {
        adapter.grantAll(['Weight']);
        await enable('Weight', HealthSyncDirection.import);
        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 70, 'kg'),
        );
        await sync();

        adapter.expireNextCheckpoint = true;
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'w2',
            yesterday.add(const Duration(hours: 2)),
            71,
            'kg',
          ),
        );
        final report = await sync();

        expect(report.steps.single.status, HealthSyncStepStatus.synced);
        expect(report.imported, 1);
        expect(await summaries('29463-7'), hasLength(2));
        expect(
          adapter.readRequests.where((r) => r.checkpoint == null),
          hasLength(2),
        );
      },
    );

    test('a failing type does not block others and is retried from its old checkpoint', () async {
      adapter.grantAll(['Weight', 'RespiratoryRate']);
      await enable('Weight', HealthSyncDirection.import);
      await enable('RespiratoryRate', HealthSyncDirection.import);
      adapter.addRecord(
        'Weight',
        reading('body_weight', 'w1', yesterday, 70, 'kg'),
      );
      adapter.addRecord(
        'RespiratoryRate',
        reading('respiratory_rate', 'r1', yesterday, 16, '/min'),
      );
      adapter.failingReadKeys.add('Weight');

      final broken = await sync();

      expect(
        broken.stepFor('Weight', HealthSyncDirection.import)!.status,
        HealthSyncStepStatus.failed,
      );
      expect(
        broken.stepFor('RespiratoryRate', HealthSyncDirection.import)!.imported,
        1,
      );

      adapter.failingReadKeys.clear();
      final recovered = await sync();
      expect(recovered.imported, 1);
      expect(await summaries('29463-7'), hasLength(1));
    });

    test('checkpoints and data stay isolated per profile', () async {
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.import);
      await enable('Weight', HealthSyncDirection.import, profileId: 'p2');
      adapter.addRecord(
        'Weight',
        reading('body_weight', 'w1', yesterday, 70, 'kg'),
      );

      await sync();
      final other = await sync(profileId: 'p2');

      expect(other.imported, 1);
      expect(adapter.readRequests.last.checkpoint, isNull);
      expect(await summaries('29463-7'), hasLength(1));
      expect(await summaries('29463-7', profileId: 'p2'), hasLength(1));
    });
  });

  group('cross-source deduplication', () {
    test(
      'skips platform samples that repeat a measurement already in the vault',
      () async {
        await saveManual(
          'm1',
          '8480-6',
          'Systolic Blood Pressure',
          yesterday,
          121,
          'mm[Hg]',
        );
        adapter.grantAll(['BloodPressure']);
        await enable('BloodPressure', HealthSyncDirection.import);
        adapter.addRecord(
          'BloodPressure',
          reading(
            'blood_pressure_systolic',
            'bp1',
            yesterday.add(const Duration(seconds: 20)),
            121,
            'mm[Hg]',
          ),
        );
        adapter.addRecord(
          'BloodPressure',
          reading(
            'blood_pressure_systolic',
            'bp2',
            yesterday.add(const Duration(hours: 5)),
            135,
            'mm[Hg]',
          ),
        );

        final report = await sync();

        expect(report.imported, 1);
        expect(report.duplicatesSkipped, 1);
        final stored = await summaries('8480-6');
        expect(
          stored.map((s) => s.normalizedValue),
          unorderedEquals([121, 135]),
        );
      },
    );

    test(
      'collapses the same reading reported by two apps in one batch',
      () async {
        adapter.grantAll(['Weight']);
        await enable('Weight', HealthSyncDirection.import);
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'fit',
            yesterday,
            70.2,
            'kg',
            sourceApp: 'Google Fit',
          ),
        );
        adapter.addRecord(
          'Weight',
          reading(
            'body_weight',
            'sam',
            yesterday,
            70.2,
            'kg',
            sourceApp: 'Samsung Health',
          ),
        );

        final report = await sync();

        expect(report.imported, 1);
        expect(report.duplicatesSkipped, 1);
        expect(await summaries('29463-7'), hasLength(1));
      },
    );

    test('keeps genuinely different readings taken close together', () async {
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.import);
      adapter.addRecord(
        'Weight',
        reading('body_weight', 'a', yesterday, 70, 'kg'),
      );
      adapter.addRecord(
        'Weight',
        reading('body_weight', 'b', yesterday, 74, 'kg'),
      );

      expect((await sync()).imported, 2);
    });
  });

  group('export and bidirectional sync', () {
    test(
      'writes vault observations once and ignores the echo on the next read',
      () async {
        await saveManual(
          'lab-bp-1',
          '8480-6',
          'Systolic Blood Pressure',
          yesterday,
          118,
          'mm[Hg]',
        );
        adapter.grantAll(['BloodPressure']);
        await enable('BloodPressure', HealthSyncDirection.export);
        await enable('BloodPressure', HealthSyncDirection.import);

        final first = await sync();
        final second = await sync();

        expect(first.exported, 1);
        expect(second.exported, 0);
        expect(adapter.writtenRecords, hasLength(1));
        expect(adapter.writtenRecords.single.clientRecordId, 'lab-bp-1');
        expect(adapter.writtenRecords.single.value, 118);
        expect(first.imported + second.imported, 0);
        expect(
          first.duplicatesSkipped + second.duplicatesSkipped,
          1,
          reason:
              'the platform echo of our own write is recognised, not stored',
        );
        expect(await summaries('8480-6'), hasLength(1));
      },
    );

    test(
      'never exports data that itself came from a health platform',
      () async {
        adapter.grantAll(['Weight']);
        await enable('Weight', HealthSyncDirection.import);
        await enable('Weight', HealthSyncDirection.export);
        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 70, 'kg'),
        );

        final report = await sync();

        expect(report.imported, 1);
        expect(report.exported, 0);
        expect(adapter.writeRequests, isEmpty);
      },
    );

    test('a failed write is retried on the next sync', () async {
      await saveManual('w-1', '29463-7', 'Body Weight', yesterday, 69, 'kg');
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.export);
      adapter.failWrites = true;

      final failed = await sync();
      adapter.failWrites = false;
      final retried = await sync();

      expect(failed.steps.single.status, HealthSyncStepStatus.failed);
      expect(retried.exported, 1);
    });

    test('imports a sleep session and shows it on the sleep trend', () async {
      adapter.grantAll(['Sleep']);
      await enable('Sleep', HealthSyncDirection.import);
      adapter.addRecord(
        'Sleep',
        reading(
          'sleep_duration',
          'sl1',
          DateTime.utc(2026, 12, 13, 23),
          450,
          'min',
        ),
      );

      await sync();

      final overviews = ((await repository.listMetricSeriesOverviews(
        'p1',
      )) as Success<List<ProfileMetricOverview>>).value;
      final sleep = overviews.singleWhere((o) => o.canonicalCode == '93832-4');
      expect(sleep.latestValue, 450);
      expect(sleep.unit, 'min');
    });

    test('contiguous one-minute exercise samples are all imported', () async {
      adapter.grantAll(['Exercise']);
      await enable('Exercise', HealthSyncDirection.import);
      for (var i = 0; i < 30; i++) {
        adapter.addRecord(
          'Exercise',
          reading(
            'exercise_minutes',
            'ex$i',
            DateTime.utc(2026, 12, 14, 7, i),
            1,
            'min',
          ),
        );
      }

      await sync();

      expect(await summaries('55411-3'), hasLength(30));
    });

    test('RMSSD readings carry the local code system, not LOINC', () async {
      adapter.grantAll(['HeartRateVariability']);
      await enable('HeartRateVariability', HealthSyncDirection.import);
      adapter.addRecord(
        'HeartRateVariability',
        reading('hrv_rmssd', 'h1', yesterday, 42, 'ms'),
      );

      await sync();

      final stored = ((await repository.listObservationsForProfile(
        'p1',
      )) as Success<List<IndexedObservation>>).value.single;
      expect(stored.canonicalCode, 'hrv-rmssd');
      expect(stored.observation.code.coding.first.system, 'urn:phr:metric');
      expect(
        stored.observation.code.coding.where(
          (c) => c.system == 'http://loinc.org',
        ),
        isEmpty,
      );
    });

    test('menstrual readings have no trend card', () async {
      adapter.grantAll(['Menstruation', 'Sleep']);
      await enable('Menstruation', HealthSyncDirection.import);
      adapter.addRecord(
        'Menstruation',
        reading('menstrual_period', 'm1', yesterday, 1, '1'),
      );

      final report = await sync();

      expect(report.imported, 1);
      final overviews = ((await repository.listMetricSeriesOverviews(
        'p1',
      )) as Success<List<ProfileMetricOverview>>).value;
      expect(overviews.where((o) => o.canonicalCode == '8665-2'), isEmpty);
      expect(await summaries('8665-2'), hasLength(1));
    });

    test('derived daily aggregates are import-only', () async {
      await saveManual(
        's-1',
        '41950-7',
        'Step Count',
        yesterday,
        9000,
        'steps',
      );
      adapter.grantAll(['Steps']);
      await enable('Steps', HealthSyncDirection.export);

      final report = await sync();

      expect(report.steps, isEmpty);
      expect(adapter.writeRequests, isEmpty);
    });
  });

  group('permission gating and availability', () {
    test(
      'nothing is read or written until the user enables a direction',
      () async {
        adapter.grantAll(['Weight']);
        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 70, 'kg'),
        );

        final report = await sync();

        expect(report.steps, isEmpty);
        expect(adapter.readRequests, isEmpty);
        expect(await summaries('29463-7'), isEmpty);
      },
    );

    test(
      'an enabled type without a platform grant is reported and skipped',
      () async {
        adapter.granted = const HealthPermissionSet(read: {'Weight'});
        await enable('Weight', HealthSyncDirection.import);
        await enable('BloodGlucose', HealthSyncDirection.import);
        adapter.addRecord(
          'Weight',
          reading('body_weight', 'w1', yesterday, 70, 'kg'),
        );
        adapter.addRecord(
          'BloodGlucose',
          reading('blood_glucose', 'g1', yesterday, 95, 'mg/dL'),
        );

        final report = await sync();

        expect(
          report.stepFor('BloodGlucose', HealthSyncDirection.import)!.status,
          HealthSyncStepStatus.permissionRequired,
        );
        expect(adapter.readRequests.map((r) => r.platformKey), ['Weight']);
        expect(await summaries('2345-7'), isEmpty);
        expect(await summaries('29463-7'), hasLength(1));
      },
    );

    test('write access is required separately from read access', () async {
      await saveManual('w-1', '29463-7', 'Body Weight', yesterday, 69, 'kg');
      adapter.granted = const HealthPermissionSet(read: {'Weight'});
      await enable('Weight', HealthSyncDirection.export);

      final report = await sync();

      expect(
        report.steps.single.status,
        HealthSyncStepStatus.permissionRequired,
      );
      expect(adapter.writeRequests, isEmpty);
    });

    test('an unavailable platform degrades to an empty report', () async {
      adapter.availability = HealthPlatformAvailability.notInstalled;
      await enable('Weight', HealthSyncDirection.import);

      final report = await sync();

      expect(report.availability, HealthPlatformAvailability.notInstalled);
      expect(report.steps, isEmpty);
      expect(adapter.readRequests, isEmpty);
    });

    test('remembers the last sync summary for the status screen', () async {
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.import);
      adapter.addRecord(
        'Weight',
        reading('body_weight', 'w1', yesterday, 70, 'kg'),
      );

      expect(
        (await orchestrator.lastSummary(
          profileId: 'p1',
          platform: adapter.platform,
        )) is Success<HealthSyncSummary?>,
        isTrue,
      );
      await sync();

      final summary = (await orchestrator.lastSummary(
        profileId: 'p1',
        platform: adapter.platform,
      ) as Success<HealthSyncSummary?>).value!;
      expect(summary.imported, 1);
      expect(summary.finishedAt, now);
    });
  });

  group('extensibility', () {
    test(
      'a newly registered type syncs end to end without orchestrator changes',
      () async {
        const temperature = HealthDataType(
          id: 'body_temperature',
          displayName: 'Body temperature',
          platformKey: 'BodyTemperature',
          loincCode: '8310-5',
          metricName: 'Body Temperature',
          unit: 'Cel',
        );
        const definition = MetricDefinition(
          loincCode: '8310-5',
          canonicalName: 'Body Temperature',
          canonicalUnit: 'Cel',
          category: 'vital-signs',
          aliases: ['body temperature'],
          toCanonicalConverters: {'Cel': _identity},
          fromCanonicalConverters: {'Cel': _identity},
        );
        final extended = HealthDataTypeRegistry.standard();
        expect(extended.register(temperature), isA<Success<void>>());
        await bootstrap(
          customRegistry: extended,
          normalizer: MetricNormalizer(
            catalog: [...MetricCatalog.builtIn, definition],
          ),
        );
        adapter.grantAll(['BodyTemperature']);
        await enable('BodyTemperature', HealthSyncDirection.import);
        adapter.addRecord(
          'BodyTemperature',
          reading('body_temperature', 't1', yesterday, 36.8, 'Cel'),
        );

        final report = await sync();

        expect(report.imported, 1);
        final stored = await summaries('8310-5');
        expect(stored.single.normalizedValue, 36.8);
      },
    );

    test('rejects duplicate ids and LOINC collisions', () {
      final registry = HealthDataTypeRegistry.standard();
      final clash = registry.register(
        HealthDataTypeRegistry.standardTypes.first,
      );
      final loincClash = registry.register(
        const HealthDataType(
          id: 'weight_alt',
          displayName: 'Weight alt',
          platformKey: 'WeightAlt',
          loincCode: '29463-7',
          metricName: 'Body Weight',
          unit: 'kg',
        ),
      );

      expect(clash, isA<Failure<void>>());
      expect((clash as Failure<void>).error, isA<ValidationFailure>());
      expect(loincClash, isA<Failure<void>>());
    });

    test(
      'every built-in type maps onto a catalog metric with the same unit',
      () {
        final normalizer = MetricNormalizer();
        for (final type in HealthDataTypeRegistry.standardTypes) {
          if (nonTrendMetricCodes.contains(type.loincCode)) continue;
          final definition = normalizer.definitionForCode(type.loincCode);
          expect(definition, isNotNull, reason: type.id);
          expect(definition!.canonicalUnit, type.unit, reason: type.id);
        }
      },
    );

    test(
      'clinical hooks flow through the same dedup and storage path',
      () async {
        final hook = _FakeClinicalHook([
          FhirObservation(
            id: 'clinical-1',
            patientId: 'p1',
            code: const FhirCodeableConcept(
              coding: [
                FhirCoding(
                  system: 'http://loinc.org',
                  code: '2093-3',
                  display: 'Total Cholesterol',
                ),
              ],
              text: 'Total Cholesterol',
            ),
            effectiveDateTime: yesterday,
            valueQuantity: const FhirQuantity(value: 180, unit: 'mg/dL'),
            category: 'laboratory',
            provenance: const SourceProvenance(
              sourceType: RecordSourceType.healthKit,
              sourceName: 'Apple Health Records',
            ),
          ),
        ]);
        adapter.clinicalHooks = [hook];
        await enable('clinical.labs', HealthSyncDirection.import);

        final first = await sync();
        final second = await sync();

        expect(first.imported, 1);
        expect(second.imported, 0);
        expect(await summaries('2093-3'), hasLength(1));
        expect(hook.checkpoints, [null, 'cursor-1']);
      },
    );

    test('fails export step gracefully when stored export ledger JSON is corrupted', () async {
      adapter.grantAll(['Weight']);
      await enable('Weight', HealthSyncDirection.export);
      await saveManual('m-corrupt', '29463-7', 'Weight', yesterday, 72, 'kg');
      await stateStore.write(
        HealthSyncKeys.exportLedger(
          'p1',
          HealthPlatform.healthConnect,
          'Weight',
        ),
        '{not-valid-json',
      );

      final report = await sync();
      final exportStep = report.stepFor('Weight', HealthSyncDirection.export);
      expect(exportStep, isNotNull);
      expect(exportStep!.status, HealthSyncStepStatus.failed);
      expect(exportStep.failure?.message, contains('corrupted JSON'));
    });

    test('earliestReport defaults to 365 days without reports and uses earliest report date once imported', () async {
      adapter.grantAll(['Steps']);
      await enable('Steps', HealthSyncDirection.import);
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-old',
          now.subtract(const Duration(days: 700)),
          5000,
          'steps',
        ),
      );
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-mid',
          now.subtract(const Duration(days: 450)),
          8500,
          'steps',
        ),
      );
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-recent',
          now.subtract(const Duration(days: 10)),
          6000,
          'steps',
        ),
      );

      final first = await sync();
      expect(
        adapter.readRequests.first.since,
        now.subtract(const Duration(days: 365)),
      );
      expect(first.imported, 1);
      expect(await summaries('41950-7'), hasLength(1));

      // Re-syncing without expanding the window stays incremental.
      final incremental = await sync();
      expect(adapter.readRequests.last.checkpoint, isNotNull);
      expect(incremental.imported, 0);

      // Importing an older report expands earliestReport and triggers backfill.
      await repository.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'r-2025-08',
          patientId: 'p1',
          title: 'Baseline Panel',
          effectiveDateTime: now.subtract(const Duration(days: 500)),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
        observations: const [],
      );

      final expanded = await sync();
      expect(
        adapter.readRequests.last.since,
        now.subtract(const Duration(days: 500)),
      );
      expect(adapter.readRequests.last.checkpoint, isNull);
      expect(expanded.imported, 1);
      expect(await summaries('41950-7'), hasLength(2));

      adapter.expireNextCheckpoint = true;
      final rebackfill = await sync();
      expect(
        adapter.readRequests.last.since,
        now.subtract(const Duration(days: 500)),
      );
      expect(adapter.readRequests.last.checkpoint, isNull);
      expect(rebackfill.imported, 0);
      expect(await summaries('41950-7'), hasLength(2));
    });

    test('expanding backfill preference to twoYears or customDate re-backfills without duplicates', () async {
      adapter.grantAll(['Steps']);
      await enable('Steps', HealthSyncDirection.import);
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-very-old',
          now.subtract(const Duration(days: 900)),
          8100,
          'steps',
        ),
      );
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-year-old',
          now.subtract(const Duration(days: 500)),
          7200,
          'steps',
        ),
      );
      adapter.addRecord(
        'Steps',
        reading(
          'steps',
          's-recent',
          now.subtract(const Duration(days: 15)),
          6000,
          'steps',
        ),
      );

      expect((await sync()).imported, 1);

      await preferences.setBackfill(
        profileId: 'p1',
        platform: adapter.platform,
        backfill: const HealthSyncBackfill.twoYears(),
      );
      final twoYears = await sync();
      expect(
        adapter.readRequests.last.since,
        now.subtract(const Duration(days: 730)),
      );
      expect(adapter.readRequests.last.checkpoint, isNull);
      expect(twoYears.imported, 1);
      expect(await summaries('41950-7'), hasLength(2));

      final customStart = now.subtract(const Duration(days: 1000));
      await preferences.setBackfill(
        profileId: 'p1',
        platform: adapter.platform,
        backfill: HealthSyncBackfill.customDate(customStart),
      );
      final custom = await sync();
      expect(adapter.readRequests.last.since, customStart);
      expect(adapter.readRequests.last.checkpoint, isNull);
      expect(custom.imported, 1);
      expect(await summaries('41950-7'), hasLength(3));
    });
  });
}

double _identity(double v) => v;

class _FakeClinicalHook implements HealthClinicalHook {
  _FakeClinicalHook(this.observations);

  final List<FhirObservation> observations;
  final List<String?> checkpoints = [];

  @override
  String get id => 'clinical.labs';

  @override
  Future<Result<HealthClinicalBatch>> fetch({
    required String profileId,
    String? checkpoint,
  }) async {
    checkpoints.add(checkpoint);
    return Success(
      HealthClinicalBatch(
        observations: checkpoint == null ? observations : const [],
        nextCheckpoint: 'cursor-1',
      ),
    );
  }
}
