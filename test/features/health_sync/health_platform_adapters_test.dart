import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/health_sync/data/health_connect_adapter.dart';
import 'package:phr/features/health_sync/data/health_kit_adapter.dart';
import 'package:phr/features/health_sync/data/method_channel_health_bridge.dart';
import 'package:phr/features/health_sync/data/unsupported_health_platform_adapter.dart';
import 'package:phr/features/health_sync/domain/health_sync_service.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _MockPlatformBridgeHost {
  String availability = 'available';
  Set<String> grantedRead = {};
  Set<String> grantedWrite = {};
  Set<String> deniedReadKeys = {};
  Set<String> deniedWriteKeys = {};
  bool throwPermissionDeniedOnRead = false;
  bool failPermissionRequests = false;
  bool denyPermissionRequests = false;
  final List<HealthPermissionSet> permissionRequests = [];
  bool throwPlatformErrorOnAvailability = false;
  bool throwUnsupportedOnClinical = false;
  bool returnMalformedRecord = false;
  final Map<String, List<Map<String, Object?>>> recordsByKey = {};
  final List<Map<String, Object?>> clinicalObservations = [];
  final List<Map<String, Object?>> capturedWritePayloads = [];
  final List<Map<String, Object?>> capturedDeletePayloads = [];
  bool failDelete = false;
  Completer<void>? readGate;

  Future<Object?> handle(MethodCall call) async {
    final args = call.arguments as Map<Object?, Object?>?;
    switch (call.method) {
      case 'checkAvailability':
        if (throwPlatformErrorOnAvailability) {
          throw PlatformException(code: 'INTERNAL', message: 'IPC failure');
        }
        return availability;
      case 'grantedPermissions':
        final reqRead = _strList(args?['read']).toSet();
        final reqWrite = _strList(args?['write']).toSet();
        return {
          'read': reqRead.intersection(grantedRead).toList(),
          'write': reqWrite.intersection(grantedWrite).toList(),
        };
      case 'requestPermissions':
        final reqRead = _strList(args?['read']).toSet();
        final reqWrite = _strList(args?['write']).toSet();
        permissionRequests.add(
          HealthPermissionSet(read: reqRead, write: reqWrite),
        );
        if (failPermissionRequests) {
          throw PlatformException(
            code: 'INTERNAL',
            message: 'Cannot launch health authorization.',
          );
        }
        if (!denyPermissionRequests) {
          grantedRead = {...grantedRead, ...reqRead.difference(deniedReadKeys)};
          grantedWrite = {
            ...grantedWrite,
            ...reqWrite.difference(deniedWriteKeys),
          };
        }
        return {
          'read': grantedRead.intersection(reqRead).toList(),
          'write': grantedWrite.intersection(reqWrite).toList(),
        };
      case 'read':
        await readGate?.future;
        if (throwPermissionDeniedOnRead) {
          throw PlatformException(
            code: 'PERMISSION_DENIED',
            message: 'Missing health read permission.',
          );
        }
        if (returnMalformedRecord) {
          return {
            'records': [
              {'typeId': 'body_weight'},
            ],
          };
        }
        final key = args?['platformKey'] as String;
        final items = recordsByKey[key] ?? const [];
        return {
          'records': items,
          'deletedPlatformRecordIds': const <String>[],
          'nextCheckpoint': 'cp-$key-1',
          'hasMore': false,
          'checkpointExpired': false,
        };
      case 'write':
        final key = args?['platformKey'] as String;
        final rawRecords = args?['records'] as List<Object?>? ?? const [];
        final writtenIds = <String>[];
        for (final item in rawRecords) {
          final map = Map<String, Object?>.from(item! as Map);
          capturedWritePayloads.add({'platformKey': key, ...map});
          final clientId = map['clientRecordId'] as String?;
          if (clientId != null) {
            writtenIds.add(clientId);
            recordsByKey.putIfAbsent(key, () => []).add({
              ...map,
              'platformRecordId': 'native-$clientId',
            });
          }
        }
        return {'writtenClientRecordIds': writtenIds};
      case 'delete':
        if (failDelete) {
          throw PlatformException(
            code: 'PERMISSION_DENIED',
            message: 'Missing health write permission.',
          );
        }
        final key = args?['platformKey'] as String;
        final rawRecords = args?['records'] as List<Object?>? ?? const [];
        final deletedIds = <String>[];
        for (final item in rawRecords) {
          final map = Map<String, Object?>.from(item! as Map);
          capturedDeletePayloads.add({'platformKey': key, ...map});
          final clientId = map['clientRecordId'] as String;
          recordsByKey[key]?.removeWhere(
            (stored) => stored['clientRecordId'] == clientId,
          );
          deletedIds.add(clientId);
        }
        return {'deletedClientRecordIds': deletedIds};
      case 'readClinical':
        if (throwUnsupportedOnClinical) {
          throw PlatformException(
            code: 'UNSUPPORTED',
            message: 'Clinical records unsupported.',
          );
        }
        return {
          'observations': clinicalObservations,
          'nextCheckpoint': 'clinical-cp-1',
        };
      default:
        throw MissingPluginException('Unknown method ${call.method}');
    }
  }

  static List<String> _strList(Object? raw) {
    if (raw is! List) return const [];
    return raw.whereType<String>().toList();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;
  late HealthSyncPreferencesRepository preferences;
  late HealthSyncOrchestrator orchestrator;
  late DriftHealthSyncStateStore store;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_adapters_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'adapters.db')),
        passphrase: 'adapters-test-passphrase',
        runInBackground: false,
      ),
    );
    repository = DriftFhirRecordRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
      normalizer: MetricNormalizer(),
    );
    await repository.savePatient(
      const FhirPatient(
        id: 'p1',
        displayName: 'Test Patient',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
    store = DriftHealthSyncStateStore(db);
    preferences = HealthSyncPreferencesRepository(store);
    orchestrator = HealthSyncOrchestrator(
      registry: HealthDataTypeRegistry.standard(),
      repository: repository,
      store: store,
      preferences: preferences,
      normalizer: MetricNormalizer(),
      clock: () => DateTime.utc(2026, 12, 15, 10),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  for (final platform in HealthPlatform.values) {
    group('${platform.displayName} adapter contract', () {
      late MethodChannel channel;
      late _MockPlatformBridgeHost host;
      late HealthPlatformAdapter adapter;

      setUp(() {
        channel = MethodChannel(
          'tech.softwareologists.phr/${platform.wireValue}_test',
        );
        host = _MockPlatformBridgeHost();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, host.handle);
        adapter = switch (platform) {
          HealthPlatform.healthConnect => HealthConnectAdapter(
            channel: channel,
          ),
          HealthPlatform.healthKit => HealthKitAdapter(channel: channel),
        };
      });

      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      HealthSyncService service() => HealthSyncService(
        adapter: adapter,
        registry: HealthDataTypeRegistry.standard(),
        preferences: preferences,
        orchestrator: orchestrator,
      );

      test('enabling import requests only selected read permission and allows native data import', () async {
        final syncService = service();
        final initial = await syncService.loadState(profileId: 'p1');
        expect(initial, isA<Success<HealthSyncPlatformState>>());
        expect(host.permissionRequests, isEmpty);

        final enabled = await syncService.setDirection(
          profileId: 'p1',
          platformKey: 'Weight',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        expect(enabled, isA<Success<HealthSyncPlatformState>>());
        expect(host.permissionRequests.single.read, {'Weight'});
        expect(host.permissionRequests.single.write, isEmpty);
        host.recordsByKey['Weight'] = [
          {
            'typeId': 'body_weight',
            'platformRecordId': 'permission-weight',
            'time': '2026-12-14T08:00:00Z',
            'value': 67.5,
            'unit': 'kg',
          },
        ];
        final synced = await syncService.syncNow(profileId: 'p1');
        final state = (synced as Success<HealthSyncPlatformState>).value;
        expect(state.lastReport!.imported, 1);
        expect(
          (await repository.listObservationsForProfile('p1')
                  as Success<List<IndexedObservation>>)
              .value
              .single
              .observation
              .valueQuantity!
              .value,
          67.5,
        );
      });

      test('native authorization launch failure is surfaced and retry preserves opt-in', () async {
        host.failPermissionRequests = true;
        final syncService = service();
        final failed = await syncService.setDirection(
          profileId: 'p1',
          platformKey: 'Weight',
          direction: HealthSyncDirection.export,
          enabled: true,
        );
        expect(failed, isA<Failure<HealthSyncPlatformState>>());
        expect(
          (failed as Failure<HealthSyncPlatformState>).error.message,
          'Cannot launch health authorization.',
        );
        host.failPermissionRequests = false;
        final retried = await syncService.requestMissingPermissions(
          profileId: 'p1',
        );
        final state = (retried as Success<HealthSyncPlatformState>).value;
        expect(state.missingPermissions.read, isEmpty);
        expect(state.missingPermissions.write, isEmpty);
        expect(host.permissionRequests.last.write, {'Weight'});
        expect(host.permissionRequests.last.read, isEmpty);
      });

      test('denial turns the import toggle off and imports nothing', () async {
        host.denyPermissionRequests = true;
        final syncService = service();
        final enabled = await syncService.setDirection(
          profileId: 'p1',
          platformKey: 'Weight',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        final state = (enabled as Success<HealthSyncPlatformState>).value;
        expect(
          state.types
              .singleWhere((t) => t.platformKey == 'Weight')
              .importEnabled,
          isFalse,
        );
        expect(state.missingPermissions.read, isEmpty);
        final synced = await syncService.syncNow(profileId: 'p1');
        expect(
          (synced as Success<HealthSyncPlatformState>)
              .value
              .lastReport!
              .imported,
          0,
        );
        expect(
          (await repository.listObservationsForProfile(
            'p1',
          ) as Success<List<IndexedObservation>>).value,
          isEmpty,
        );
      });

      test('setAllDirection import batches all read permissions, leaves exports and clinical hooks untouched, and disables without requesting permissions', () async {
        final registry = HealthDataTypeRegistry.standard();
        final allKeys = registry.platformKeysFor(platform).toSet();
        final syncService = service();

        final enabled = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        final enabledState =
            (enabled as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, hasLength(1));
        expect(host.permissionRequests.single.read, allKeys);
        expect(host.permissionRequests.single.write, isEmpty);
        expect(enabledState.allImportsEnabled, isTrue);
        expect(enabledState.enabledImportCount, allKeys.length);
        expect(enabledState.enabledExportCount, 0);
        expect(enabledState.allExportsEnabled, isFalse);
        expect(
          enabledState.clinicalHooks.every((hook) => !hook.importEnabled),
          isTrue,
        );

        final disabled = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.import,
          enabled: false,
        );
        final disabledState =
            (disabled as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, hasLength(1));
        expect(disabledState.allImportsEnabled, isFalse);
        expect(disabledState.enabledImportCount, 0);
      });

      test('setAllDirection export requests only exportable write keys and leaves imports untouched', () async {
        final exportableKeys = {
          'BloodPressure',
          'Weight',
          'BloodGlucose',
          'OxygenSaturation',
          'RespiratoryRate',
        };
        final syncService = service();

        final enabledImport = await syncService.setDirection(
          profileId: 'p1',
          platformKey: 'Steps',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        expect(enabledImport, isA<Success<HealthSyncPlatformState>>());
        host.permissionRequests.clear();

        final enabled = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.export,
          enabled: true,
        );
        final enabledState =
            (enabled as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, hasLength(1));
        expect(host.permissionRequests.single.read, isEmpty);
        expect(host.permissionRequests.single.write, exportableKeys);
        expect(enabledState.allExportsEnabled, isTrue);
        expect(enabledState.enabledExportCount, exportableKeys.length);
        expect(enabledState.enabledImportCount, 1);
        expect(
          enabledState.types
              .singleWhere((t) => t.platformKey == 'Steps')
              .importEnabled,
          isTrue,
        );

        final disabled = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.export,
          enabled: false,
        );
        final disabledState =
            (disabled as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, hasLength(1));
        expect(disabledState.allExportsEnabled, isFalse);
        expect(disabledState.enabledExportCount, 0);
        expect(disabledState.enabledImportCount, 1);
      });

      test('setAllDirection keeps granted keys and turns off newly enabled refused keys on partial grant', () async {
        final registry = HealthDataTypeRegistry.standard();
        final allKeys = registry.platformKeysFor(platform).toSet();
        host.deniedReadKeys = {'Steps', 'Menstruation'};
        final syncService = service();

        final result = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        final state = (result as Success<HealthSyncPlatformState>).value;
        expect(state.allImportsEnabled, isFalse);
        expect(state.enabledImportCount, allKeys.length - 2);
        expect(state.missingPermissions.read, isEmpty);
        expect(state.missingPermissions.write, isEmpty);
        expect(
          state.types
              .singleWhere((t) => t.platformKey == 'Steps')
              .importEnabled,
          isFalse,
        );
        expect(
          state.types
              .singleWhere((t) => t.platformKey == 'Menstruation')
              .importEnabled,
          isFalse,
        );
        expect(
          state.types
              .singleWhere((t) => t.platformKey == 'Weight')
              .importEnabled,
          isTrue,
        );
      });

      test('setAllDirection omits already granted keys, skips request when all granted, and preserves previously enabled revoked opt-ins on refusal', () async {
        final registry = HealthDataTypeRegistry.standard();
        final allKeys = registry.platformKeysFor(platform).toSet();
        final syncService = service();

        // Pre-enable Weight with permission, then revoke it.
        await syncService.setDirection(
          profileId: 'p1',
          platformKey: 'Weight',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        host.grantedRead = {'HeartRate'};
        host.denyPermissionRequests = true;
        host.permissionRequests.clear();

        final refused = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        final refusedState =
            (refused as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, hasLength(1));
        expect(
          host.permissionRequests.single.read,
          allKeys.difference({'HeartRate'}),
        );
        expect(
          refusedState.types
              .singleWhere((t) => t.platformKey == 'Weight')
              .importEnabled,
          isTrue,
        );
        expect(refusedState.missingPermissions.read, {'Weight'});
        expect(
          refusedState.types
              .singleWhere((t) => t.platformKey == 'HeartRate')
              .importEnabled,
          isTrue,
        );
        expect(
          refusedState.types
              .singleWhere((t) => t.platformKey == 'Steps')
              .importEnabled,
          isFalse,
        );

        // When all permissions are already granted, no request is launched.
        host.denyPermissionRequests = false;
        host.grantedRead = allKeys;
        host.permissionRequests.clear();

        final allGranted = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.import,
          enabled: true,
        );
        final allGrantedState =
            (allGranted as Success<HealthSyncPlatformState>).value;
        expect(host.permissionRequests, isEmpty);
        expect(allGrantedState.allImportsEnabled, isTrue);
        expect(allGrantedState.missingPermissions.read, isEmpty);
      });

      test('setAllDirection surfaces authorization launch failure and preserves opt-in for retry', () async {
        final exportableKeys = {
          'BloodPressure',
          'Weight',
          'BloodGlucose',
          'OxygenSaturation',
          'RespiratoryRate',
        };
        host.failPermissionRequests = true;
        final syncService = service();

        final failed = await syncService.setAllDirection(
          profileId: 'p1',
          direction: HealthSyncDirection.export,
          enabled: true,
        );
        expect(failed, isA<Failure<HealthSyncPlatformState>>());
        expect(
          (failed as Failure<HealthSyncPlatformState>).error.message,
          'Cannot launch health authorization.',
        );

        host.failPermissionRequests = false;
        final retried = await syncService.requestMissingPermissions(
          profileId: 'p1',
        );
        final state = (retried as Success<HealthSyncPlatformState>).value;
        expect(state.allExportsEnabled, isTrue);
        expect(state.missingPermissions.write, isEmpty);
        expect(host.permissionRequests.last.write, exportableKeys);
        expect(host.permissionRequests.last.read, isEmpty);
      });

      test('maps all core vitals, glucose, and steps to canonical FHIR Observations with provenance', () async {
        final keys = [
          'HeartRate',
          'BloodPressure',
          'Weight',
          'Steps',
          'BloodGlucose',
          'OxygenSaturation',
          'RespiratoryRate',
        ];
        host.grantedRead = keys.toSet();
        for (final key in keys) {
          await preferences.setDirection(
            profileId: 'p1',
            platform: platform,
            platformKey: key,
            direction: HealthSyncDirection.import,
            enabled: true,
          );
        }

        const ts = '2026-12-14T08:00:00Z';
        host.recordsByKey['HeartRate'] = [
          {
            'typeId': 'heart_rate',
            'platformRecordId': 'hr-1',
            'time': ts,
            'value': 68,
            'unit': 'bpm',
            'sourceApp': 'WatchApp',
          },
        ];
        host.recordsByKey['BloodPressure'] = [
          {
            'typeId': 'blood_pressure_systolic',
            'platformRecordId': 'bp-1',
            'time': ts,
            'value': 118,
            'unit': 'mmHg',
          },
          {
            'typeId': 'blood_pressure_diastolic',
            'platformRecordId': 'bp-1',
            'time': ts,
            'value': 76,
            'unit': 'mmHg',
          },
        ];
        host.recordsByKey['Weight'] = [
          {
            'typeId': 'body_weight',
            'platformRecordId': 'wt-1',
            'time': ts,
            'value': 154.32358,
            'unit': 'lb',
          },
        ];
        host.recordsByKey['Steps'] = [
          {
            'typeId': 'steps',
            'platformRecordId': 'st-1',
            'time': ts,
            'value': 8420,
            'unit': 'steps',
          },
        ];
        host.recordsByKey['BloodGlucose'] = [
          {
            'typeId': 'blood_glucose',
            'platformRecordId': 'bg-1',
            'time': ts,
            'value': 5.5,
            'unit': 'mmol/L',
          },
        ];
        host.recordsByKey['OxygenSaturation'] = [
          {
            'typeId': 'oxygen_saturation',
            'platformRecordId': 'ox-1',
            'time': ts,
            'value': 98,
            'unit': '%',
          },
        ];
        host.recordsByKey['RespiratoryRate'] = [
          {
            'typeId': 'respiratory_rate',
            'platformRecordId': 'rr-1',
            'time': ts,
            'value': 15,
            'unit': '/min',
          },
        ];

        final syncResult = await orchestrator.sync(
          adapter: adapter,
          profileId: 'p1',
        );
        final report = (syncResult as Success<HealthSyncReport>).value;
        expect(report.imported, 8);
        expect(report.issues, isEmpty);

        final obsResult = await repository.listObservationsForProfile('p1');
        final obs = (obsResult as Success<List<IndexedObservation>>).value;
        expect(obs, hasLength(8));

        final byCode = {for (final item in obs) item.canonicalCode: item};
        expect(byCode['8867-4']!.normalizedValue, 68);
        expect(byCode['8867-4']!.observation.provenance.sourceName, 'WatchApp');
        expect(
          byCode['8867-4']!.observation.provenance.sourceType,
          platform.sourceType,
        );
        expect(byCode['8480-6']!.normalizedValue, 118);
        expect(byCode['8462-4']!.normalizedValue, 76);
        expect(byCode['29463-7']!.normalizedUnit, 'kg');
        expect(byCode['29463-7']!.normalizedValue, closeTo(70.0, 0.05));
        expect(byCode['41950-7']!.normalizedValue, 8420);
        expect(byCode['2345-7']!.normalizedUnit, 'mg/dL');
        expect(byCode['2345-7']!.normalizedValue, closeTo(99.1, 0.1));
        expect(byCode['59408-5']!.normalizedValue, 98);
        expect(byCode['9279-1']!.normalizedValue, 15);
      });

      test(
        'gates ungranted permissions and maps PERMISSION_DENIED to AuthFailure',
        () async {
          host.grantedRead = {'Weight'};
          await preferences.setDirection(
            profileId: 'p1',
            platform: platform,
            platformKey: 'Weight',
            direction: HealthSyncDirection.import,
            enabled: true,
          );
          await preferences.setDirection(
            profileId: 'p1',
            platform: platform,
            platformKey: 'BloodGlucose',
            direction: HealthSyncDirection.import,
            enabled: true,
          );

          final report = (await orchestrator.sync(
            adapter: adapter,
            profileId: 'p1',
          ) as Success<HealthSyncReport>).value;
          expect(
            report.stepFor('BloodGlucose', HealthSyncDirection.import)!.status,
            HealthSyncStepStatus.permissionRequired,
          );

          host.throwPermissionDeniedOnRead = true;
          final denied = await adapter.read(
            HealthReadRequest(
              platformKey: 'Weight',
              since: DateTime.utc(2026, 12, 1),
            ),
          );
          expect(denied, isA<Failure<HealthReadBatch>>());
          expect(
            (denied as Failure<HealthReadBatch>).error,
            isA<AuthFailure>(),
          );
        },
      );

      test('writes exported observations with clientRecordId and suppresses echo on re-read', () async {
        await repository.saveStandaloneObservation(
          FhirObservation(
            id: 'manual-wt-1',
            patientId: 'p1',
            code: const FhirCodeableConcept(
              coding: [
                FhirCoding(
                  system: 'http://loinc.org',
                  code: '29463-7',
                  display: 'Body Weight',
                ),
              ],
              text: 'Body Weight',
            ),
            effectiveDateTime: DateTime.utc(2026, 12, 14, 9),
            valueQuantity: const FhirQuantity(value: 71.5, unit: 'kg'),
            category: 'vital-signs',
            provenance: const SourceProvenance(
              sourceType: RecordSourceType.manual,
              sourceName: 'Manual Entry',
            ),
          ),
        );

        host.grantedRead = {'Weight'};
        host.grantedWrite = {'Weight'};
        await preferences.setDirection(
          profileId: 'p1',
          platform: platform,
          platformKey: 'Weight',
          direction: HealthSyncDirection.export,
          enabled: true,
        );
        await preferences.setDirection(
          profileId: 'p1',
          platform: platform,
          platformKey: 'Weight',
          direction: HealthSyncDirection.import,
          enabled: true,
        );

        final firstReport = (await orchestrator.sync(
          adapter: adapter,
          profileId: 'p1',
        ) as Success<HealthSyncReport>).value;
        final secondReport = (await orchestrator.sync(
          adapter: adapter,
          profileId: 'p1',
        ) as Success<HealthSyncReport>).value;

        expect(firstReport.exported, 1);
        expect(secondReport.exported, 0);
        expect(firstReport.imported + secondReport.imported, 0);
        expect(secondReport.duplicatesSkipped, 1);
        expect(host.capturedWritePayloads, hasLength(1));
        expect(
          host.capturedWritePayloads.single['clientRecordId'],
          'manual-wt-1',
        );
      });

      group('deleting a report', () {
        const labProvenance = SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'Lab',
        );

        Future<void> saveWeightReport() async {
          final date = DateTime.utc(2026, 12, 14, 9);
          await repository.saveDiagnosticReport(
            report: FhirDiagnosticReport(
              id: 'rep-wt',
              patientId: 'p1',
              title: 'Checkup',
              effectiveDateTime: date,
              observationIds: const ['rep-wt-obs-0'],
              provenance: labProvenance,
            ),
            observations: [
              FhirObservation(
                id: 'rep-wt-obs-0',
                patientId: 'p1',
                code: const FhirCodeableConcept(
                  coding: [
                    FhirCoding(
                      system: 'http://loinc.org',
                      code: '29463-7',
                      display: 'Body Weight',
                    ),
                  ],
                  text: 'Body Weight',
                ),
                effectiveDateTime: date,
                valueQuantity: const FhirQuantity(value: 71.5, unit: 'kg'),
                category: 'vital-signs',
                provenance: labProvenance,
              ),
            ],
          );
        }

        Future<void> enableWeightSync() async {
          host.grantedRead = {'Weight'};
          host.grantedWrite = {'Weight'};
          for (final direction in HealthSyncDirection.values) {
            await preferences.setDirection(
              profileId: 'p1',
              platform: platform,
              platformKey: 'Weight',
              direction: direction,
              enabled: true,
            );
          }
        }

        Future<HealthSyncReport> sync() async => (await orchestrator.sync(
          adapter: adapter,
          profileId: 'p1',
        ) as Success<HealthSyncReport>).value;

        Future<HealthCopyDeletion> deleteReport() async {
          final deleted = await repository.deleteReport(
            profileId: 'p1',
            reportId: 'rep-wt',
          );
          final result = await orchestrator.deleteExportedCopies(
            adapter: adapter,
            profileId: 'p1',
            observations:
                (deleted as Success<DeletedReport>).value.observations,
          );
          return (result as Success<HealthCopyDeletion>).value;
        }

        Future<int> storedObservations() async =>
            (await db.select(db.observationsIndex).get()).length;

        test('removes the platform copy of an exported result', () async {
          await saveWeightReport();
          await enableWeightSync();
          expect((await sync()).exported, 1);
          final count = await orchestrator.exportedCopyCount(
            platform: platform,
            profileId: 'p1',
            observationIds: const ['rep-wt-obs-0'],
          );
          expect((count as Success<int>).value, 1);

          final outcome = await deleteReport();

          expect(outcome, const HealthCopyDeletion(deleted: 1));
          expect(
            host.capturedDeletePayloads.single['clientRecordId'],
            'rep-wt-obs-0',
          );
          expect(host.recordsByKey['Weight'], isEmpty);
          await sync();
          expect(await storedObservations(), 0);
        });

        test('retries a failed platform delete at the next sync and never re-imports the copy', () async {
          await saveWeightReport();
          await enableWeightSync();
          await sync();
          host.failDelete = true;

          expect(await deleteReport(), const HealthCopyDeletion(queued: 1));
          await sync();
          expect(await storedObservations(), 0);
          expect(host.recordsByKey['Weight'], hasLength(1));

          host.failDelete = false;
          await sync();

          expect(host.recordsByKey['Weight'], isEmpty);
          expect(await storedObservations(), 0);
          final pending = await store.read(
            HealthSyncKeys.pendingDeletes('p1', platform, 'Weight'),
          );
          expect((pending as Success<String?>).value ?? '[]', '[]');
        });

        test(
          'keeps the copy on the export ledger when queuing it fails',
          () async {
            await saveWeightReport();
            await enableWeightSync();
            await sync();
            host.failDelete = true;
            final failing = HealthSyncOrchestrator(
              registry: HealthDataTypeRegistry.standard(),
              repository: repository,
              store: _PendingWriteFailingStore(store),
              preferences: preferences,
              normalizer: MetricNormalizer(),
            );
            final deleted = await repository.deleteReport(
              profileId: 'p1',
              reportId: 'rep-wt',
            );

            final result = await failing.deleteExportedCopies(
              adapter: adapter,
              profileId: 'p1',
              observations:
                  (deleted as Success<DeletedReport>).value.observations,
            );

            expect(result, isA<Failure<HealthCopyDeletion>>());
            final count = await orchestrator.exportedCopyCount(
              platform: platform,
              profileId: 'p1',
              observationIds: const ['rep-wt-obs-0'],
            );
            expect((count as Success<int>).value, 1);
          },
        );

        test(
          'waits for a running sync before deleting platform copies',
          () async {
            await saveWeightReport();
            await enableWeightSync();
            await sync();
            host.readGate = Completer<void>();

            final running = orchestrator.sync(
              adapter: adapter,
              profileId: 'p1',
            );
            await pumpEventQueue();
            final deleting = deleteReport();
            await pumpEventQueue();
            expect(host.capturedDeletePayloads, isEmpty);

            host.readGate!.complete();
            await running;
            expect(await deleting, const HealthCopyDeletion(deleted: 1));
          },
        );

        test(
          'does not call the platform for results that were never exported',
          () async {
            await saveWeightReport();

            expect(await deleteReport(), const HealthCopyDeletion());
            expect(host.capturedDeletePayloads, isEmpty);
          },
        );
      });

      test('clinical hook parses FHIR observations and degrades cleanly when unsupported', () async {
        final HealthPlatformAdapter hookAdapter;
        if (platform == HealthPlatform.healthConnect) {
          expect(adapter.clinicalHooks, isEmpty);
          hookAdapter = HealthConnectAdapter(
            channel: channel,
            additionalClinicalHooks: [
              HealthConnectClinicalHook(
                bridge: MethodChannelHealthBridge(channel),
              ),
            ],
          );
        } else {
          hookAdapter = adapter;
        }
        final hook = hookAdapter.clinicalHooks.single;
        host.clinicalObservations.add(
          FhirObservation(
            id: 'clin-hba1c-1',
            patientId: 'p1',
            code: const FhirCodeableConcept(
              coding: [
                FhirCoding(
                  system: 'http://loinc.org',
                  code: '4548-4',
                  display: 'Hemoglobin A1c',
                ),
              ],
              text: 'Hemoglobin A1c',
            ),
            effectiveDateTime: DateTime.utc(2026, 12, 10),
            valueQuantity: const FhirQuantity(value: 5.4, unit: '%'),
            category: 'laboratory',
            provenance: SourceProvenance(
              sourceType: platform.sourceType,
              sourceName: '${platform.displayName} Clinical',
            ),
          ).toJson(),
        );
        await preferences.setDirection(
          profileId: 'p1',
          platform: platform,
          platformKey: hook.id,
          direction: HealthSyncDirection.import,
          enabled: true,
        );

        final report = (await orchestrator.sync(
          adapter: hookAdapter,
          profileId: 'p1',
        ) as Success<HealthSyncReport>).value;
        expect(report.imported, 1);

        host.throwUnsupportedOnClinical = true;
        final fallback = await hook.fetch(profileId: 'p1');
        expect(fallback, isA<Success<HealthClinicalBatch>>());
        expect(
          (fallback as Success<HealthClinicalBatch>).value.observations,
          isEmpty,
        );
      });

      test('degrades cleanly on not_installed, update_required, malformed payloads, and missing plugin', () async {
        host.availability = 'not_installed';
        expect(
          (await adapter.checkAvailability()
                  as Success<HealthPlatformAvailability>)
              .value,
          HealthPlatformAvailability.notInstalled,
        );

        host.availability = 'update_required';
        expect(
          (await adapter.checkAvailability()
                  as Success<HealthPlatformAvailability>)
              .value,
          HealthPlatformAvailability.updateRequired,
        );

        host.throwPlatformErrorOnAvailability = true;
        final failedAvail = await adapter.checkAvailability();
        expect(failedAvail, isA<Failure<HealthPlatformAvailability>>());
        expect(
          (failedAvail as Failure<HealthPlatformAvailability>).error,
          isA<PlatformFailure>(),
        );

        host.returnMalformedRecord = true;
        final malformed = await adapter.read(
          HealthReadRequest(
            platformKey: 'Weight',
            since: DateTime.utc(2026, 12, 1),
          ),
        );
        expect(malformed, isA<Failure<HealthReadBatch>>());
        expect(
          (malformed as Failure<HealthReadBatch>).error,
          isA<ParsingFailure>(),
        );

        final missingChannel = MethodChannel(
          'tech.softwareologists.phr/${platform.wireValue}_missing',
        );
        final missingAdapter = switch (platform) {
          HealthPlatform.healthConnect => HealthConnectAdapter(
            channel: missingChannel,
          ),
          HealthPlatform.healthKit => HealthKitAdapter(channel: missingChannel),
        };
        expect(
          (await missingAdapter.checkAvailability()
                  as Success<HealthPlatformAvailability>)
              .value,
          HealthPlatformAvailability.unsupported,
        );
      });
    });
  }

  test(
    'UnsupportedHealthPlatformAdapter reports unsupported without throwing',
    () async {
      const adapter = UnsupportedHealthPlatformAdapter();
      expect(
        (await adapter.checkAvailability()
                as Success<HealthPlatformAvailability>)
            .value,
        HealthPlatformAvailability.unsupported,
      );
      expect(
        (await adapter.grantedPermissions(
          const HealthPermissionSet(read: {'Weight'}),
        ) as Success<HealthPermissionSet>).value,
        HealthPermissionSet.none,
      );
    },
  );
}

/// Delegates to [_inner] but fails every write to a pending-deletion key.
class _PendingWriteFailingStore implements HealthSyncStateStore {
  _PendingWriteFailingStore(this._inner);

  final HealthSyncStateStore _inner;

  @override
  Future<Result<String?>> read(String key) => _inner.read(key);

  @override
  Future<Result<void>> write(String key, String value) async =>
      key.contains('.pending_delete.')
      ? const Failure(StorageFailure('Disk full.'))
      : _inner.write(key, value);

  @override
  Future<Result<void>> delete(String key) => _inner.delete(key);
}
