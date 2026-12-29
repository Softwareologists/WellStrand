import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:path/path.dart' as p;
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/health_sync/drift_health_sync_state_store.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/health_sync/domain/health_sync_service.dart';
import 'package:phr/features/health_sync/presentation/health_sync_controller.dart';
import 'package:phr/features/health_sync/presentation/health_sync_screen.dart';

import '../../support/fake_health_platform_adapter.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository repository;
  late FakeHealthPlatformAdapter adapter;
  late HealthSyncService service;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_health_sync_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'sync_ui.db')),
        passphrase: 'health-sync-ui-passphrase',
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
        id: 'p-ui-1',
        displayName: 'Ananya Rao',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: Brand.name,
        ),
      ),
    );
    adapter = FakeHealthPlatformAdapter();
    final registry = HealthDataTypeRegistry.standard();
    final stateStore = DriftHealthSyncStateStore(db);
    final preferences = HealthSyncPreferencesRepository(stateStore);
    final orchestrator = HealthSyncOrchestrator(
      registry: registry,
      repository: repository,
      store: stateStore,
      preferences: preferences,
      normalizer: MetricNormalizer(),
      clock: () => DateTime.utc(2026, 12, 15, 14, 30),
    );
    service = HealthSyncService(
      adapter: adapter,
      registry: registry,
      preferences: preferences,
      orchestrator: orchestrator,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildScreen({Future<void> Function()? onDataSynced}) {
    return PhrProviderScope(
      overrides: [healthSyncServicePortProvider.overrideWithValue(service)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: HealthSyncScreen(profileId: 'p-ui-1', onDataSynced: onDataSynced),
      ),
    );
  }

  testWidgets(
    'renders health types, toggles import/export, syncs records to DB, and updates status',
    (tester) async {
      adapter.addRecord(
        'Weight',
        HealthRecord(
          typeId: 'body_weight',
          platformRecordId: 'w-ui-1',
          time: DateTime.utc(2026, 12, 14, 8),
          value: 67.4,
          unit: 'kg',
          sourceApp: 'Withings',
        ),
      );
      var syncedCallbacks = 0;

      await tester.pumpWidget(
        buildScreen(onDataSynced: () async => syncedCallbacks++),
      );
      await tester.pumpAndSettle();

      expect(find.text('Health Connect'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Not synced yet'), findsOneWidget);
      expect(find.text('Heart rate'), findsOneWidget);
      expect(find.text('Blood pressure'), findsOneWidget);
      expect(find.text('Body weight'), findsOneWidget);
      expect(find.text('Steps'), findsOneWidget);
      expect(find.text('Import only'), findsNWidgets(9));
      expect(
        find.text(
          'Used only to show the cycle day next to hormone and iron results. '
          'Stays on this device.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('health_sync_export_BloodPressure')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('health_sync_export_Steps')),
        findsNothing,
      );

      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);

      final weightImportSwitch = find.byKey(
        const ValueKey('health_sync_import_Weight'),
      );
      await tester.ensureVisible(weightImportSwitch);
      await tester.tap(weightImportSwitch);
      await tester.pumpAndSettle();

      await tester.ensureVisible(syncButton);
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNotNull);
      await tester.tap(syncButton);
      await tester.pumpAndSettle();

      expect(syncedCallbacks, 1);
      expect(find.textContaining('1 imported'), findsWidgets);

      final stored = (await repository.listObservationsForProfile(
        'p-ui-1',
      ) as Success<List<dynamic>>).value;
      expect(stored, hasLength(1));
    },
  );

  testWidgets(
    'turns a toggle back off when its permission request is refused',
    (tester) async {
      adapter.denyPermissionRequests = true;

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final weightImportSwitch = find.byKey(
        const ValueKey('health_sync_import_Weight'),
      );
      await tester.ensureVisible(weightImportSwitch);
      await tester.tap(weightImportSwitch);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(weightImportSwitch).value, isFalse);
      expect(find.text('Permission needed'), findsNothing);
      expect(
        find.byKey(const ValueKey('health_sync_grant_permissions_button')),
        findsNothing,
      );

      final exportSwitch = find.byKey(
        const ValueKey('health_sync_export_BloodPressure'),
      );
      await tester.ensureVisible(exportSwitch);
      await tester.tap(exportSwitch);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(exportSwitch).value, isFalse);
      expect(find.text('Permission needed'), findsNothing);
    },
  );

  testWidgets(
    'shows Permission needed badge and Grant Permissions button when a permission is revoked, keeps the toggle on when the grant is refused, then recovers when granted',
    (tester) async {
      adapter.addRecord(
        'Weight',
        HealthRecord(
          typeId: 'body_weight',
          platformRecordId: 'w-ui-2',
          time: DateTime.utc(2026, 12, 14, 9),
          value: 72.0,
          unit: 'kg',
        ),
      );

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final weightImportSwitch = find.byKey(
        const ValueKey('health_sync_import_Weight'),
      );
      await tester.ensureVisible(weightImportSwitch);
      await tester.tap(weightImportSwitch);
      await tester.pumpAndSettle();
      expect(find.text('Permission needed'), findsNothing);

      adapter.granted = HealthPermissionSet.none;
      adapter.denyPermissionRequests = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('Permission needed'), findsOneWidget);
      final grantButton = find.byKey(
        const ValueKey('health_sync_grant_permissions_button'),
      );
      expect(grantButton, findsOneWidget);

      await tester.ensureVisible(grantButton);
      await tester.tap(grantButton);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(weightImportSwitch).value, isTrue);
      expect(find.text('Permission needed'), findsOneWidget);

      adapter.denyPermissionRequests = false;
      await tester.ensureVisible(grantButton);
      await tester.tap(grantButton);
      await tester.pumpAndSettle();

      expect(find.text('Permission needed'), findsNothing);
      expect(grantButton, findsNothing);

      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      await tester.ensureVisible(syncButton);
      await tester.tap(syncButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('1 imported'), findsWidgets);
    },
  );

  for (final platform in HealthPlatform.values) {
    testWidgets(
      '${platform.displayName}: an enabled import that brings in nothing '
      '${platform == HealthPlatform.healthKit ? 'shows' : 'does not show'} '
      'the Apple Health access hint',
      (tester) async {
        adapter = FakeHealthPlatformAdapter(platform: platform);
        service = HealthSyncService(
          adapter: adapter,
          registry: service.registry,
          preferences: service.preferences,
          orchestrator: service.orchestrator,
        );
        adapter.addRecord(
          'Weight',
          HealthRecord(
            typeId: 'body_weight',
            platformRecordId: 'w-ui-3',
            time: DateTime.utc(2026, 12, 14, 9),
            value: 70.0,
            unit: 'kg',
          ),
        );

        await tester.pumpWidget(buildScreen());
        await tester.pumpAndSettle();

        for (final key in ['Weight', 'HeartRate']) {
          final toggle = find.byKey(ValueKey('health_sync_import_$key'));
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
        }
        final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
        await tester.ensureVisible(syncButton);
        await tester.tap(syncButton);
        await tester.pumpAndSettle();

        expect(find.textContaining('1 imported'), findsWidgets);
        expect(
          find.textContaining('Data Access & Devices'),
          platform == HealthPlatform.healthKit ? findsOneWidget : findsNothing,
        );
      },
    );
  }

  testWidgets(
    'shows degraded guidance and disables Sync Now when platform is not installed',
    (tester) async {
      adapter.availability = HealthPlatformAvailability.notInstalled;

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('Not installed'), findsOneWidget);
      expect(
        find.textContaining('Health Connect is not installed on this device'),
        findsOneWidget,
      );
      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);
    },
  );

  testWidgets(
    'Import all enables all 14 import switches in one batch request, leaves exports off, and toggles all off',
    (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final importAll = find.byKey(const ValueKey('health_sync_import_all'));
      final exportAll = find.byKey(const ValueKey('health_sync_export_all'));
      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(find.text('All metrics'), findsOneWidget);
      expect(find.text('0 of 14 importing • 0 of 5 exporting'), findsOneWidget);
      expect(tester.widget<Switch>(importAll).value, isFalse);
      expect(tester.widget<Switch>(exportAll).value, isFalse);
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);

      await tester.ensureVisible(importAll);
      await tester.tap(importAll);
      await tester.pumpAndSettle();

      final allKeys = HealthDataTypeRegistry.standard().platformKeysFor(
        HealthPlatform.healthConnect,
      );
      expect(adapter.permissionRequests, hasLength(1));
      expect(adapter.permissionRequests.single.read, allKeys.toSet());
      expect(adapter.permissionRequests.single.write, isEmpty);
      expect(tester.widget<Switch>(importAll).value, isTrue);
      expect(tester.widget<Switch>(exportAll).value, isFalse);
      expect(
        find.text('14 of 14 importing • 0 of 5 exporting'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNotNull);
      for (final key in allKeys) {
        expect(
          tester
              .widget<Switch>(find.byKey(ValueKey('health_sync_import_$key')))
              .value,
          isTrue,
          reason: key,
        );
      }

      await tester.ensureVisible(importAll);
      await tester.tap(importAll);
      await tester.pumpAndSettle();

      expect(adapter.permissionRequests, hasLength(1));
      expect(tester.widget<Switch>(importAll).value, isFalse);
      expect(find.text('0 of 14 importing • 0 of 5 exporting'), findsOneWidget);
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);
    },
  );

  testWidgets(
    'Export all enables only the 5 exportable switches and tracks single-metric changes',
    (tester) async {
      const exportableKeys = {
        'BloodPressure',
        'Weight',
        'BloodGlucose',
        'OxygenSaturation',
        'RespiratoryRate',
      };

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final exportAll = find.byKey(const ValueKey('health_sync_export_all'));
      await tester.ensureVisible(exportAll);
      await tester.tap(exportAll);
      await tester.pumpAndSettle();

      expect(adapter.permissionRequests, hasLength(1));
      expect(adapter.permissionRequests.single.read, isEmpty);
      expect(adapter.permissionRequests.single.write, exportableKeys);
      expect(tester.widget<Switch>(exportAll).value, isTrue);
      expect(find.text('0 of 14 importing • 5 of 5 exporting'), findsOneWidget);
      for (final key in exportableKeys) {
        expect(
          tester
              .widget<Switch>(find.byKey(ValueKey('health_sync_export_$key')))
              .value,
          isTrue,
          reason: key,
        );
      }

      final weightExport = find.byKey(
        const ValueKey('health_sync_export_Weight'),
      );
      await tester.ensureVisible(weightExport);
      await tester.tap(weightExport);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(exportAll).value, isFalse);
      expect(find.text('0 of 14 importing • 4 of 5 exporting'), findsOneWidget);

      await tester.tap(weightExport);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(exportAll).value, isTrue);
      expect(find.text('0 of 14 importing • 5 of 5 exporting'), findsOneWidget);
    },
  );

  testWidgets(
    'Import all keeps granted metrics enabled and reverts refused metrics on partial grant',
    (tester) async {
      adapter.deniedReadKeys.addAll({'Steps', 'Menstruation'});

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final importAll = find.byKey(const ValueKey('health_sync_import_all'));
      await tester.ensureVisible(importAll);
      await tester.tap(importAll);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(importAll).value, isFalse);
      expect(
        find.text('12 of 14 importing • 0 of 5 exporting'),
        findsOneWidget,
      );
      expect(find.text('Permission needed'), findsNothing);
      expect(
        find.byKey(const ValueKey('health_sync_grant_permissions_button')),
        findsNothing,
      );
      expect(
        tester
            .widget<Switch>(
              find.byKey(const ValueKey('health_sync_import_Steps')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<Switch>(
              find.byKey(const ValueKey('health_sync_import_Menstruation')),
            )
            .value,
        isFalse,
      );
      expect(
        tester
            .widget<Switch>(
              find.byKey(const ValueKey('health_sync_import_Weight')),
            )
            .value,
        isTrue,
      );
    },
  );

  testWidgets(
    'Import all reverts all switches on full refusal and skips permission prompt when unavailable',
    (tester) async {
      adapter.denyPermissionRequests = true;

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final importAll = find.byKey(const ValueKey('health_sync_import_all'));
      await tester.ensureVisible(importAll);
      await tester.tap(importAll);
      await tester.pumpAndSettle();

      expect(adapter.permissionRequests, hasLength(1));
      expect(tester.widget<Switch>(importAll).value, isFalse);
      expect(find.text('0 of 14 importing • 0 of 5 exporting'), findsOneWidget);
      expect(find.text('Permission needed'), findsNothing);

      adapter.permissionRequests.clear();
      adapter.availability = HealthPlatformAvailability.notInstalled;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      await tester.ensureVisible(importAll);
      await tester.tap(importAll);
      await tester.pumpAndSettle();

      expect(adapter.permissionRequests, isEmpty);
      expect(tester.widget<Switch>(importAll).value, isTrue);
      expect(
        find.text('14 of 14 importing • 0 of 5 exporting'),
        findsOneWidget,
      );
      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      expect(tester.widget<FilledButton>(syncButton).onPressed, isNull);
    },
  );

  testWidgets(
    'shows earliest imported report as default backfill and persists user selection for sync',
    (tester) async {
      await repository.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-earliest',
          patientId: 'p-ui-1',
          title: 'Baseline Lab',
          effectiveDateTime: DateTime.utc(2025, 3, 10),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
        observations: const [],
      );
      adapter.grantAll(['Steps']);

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      final backfillTile = find.byKey(
        const ValueKey('health_sync_backfill_tile'),
      );
      expect(backfillTile, findsOneWidget);
      expect(find.textContaining('10 Mar 2025'), findsOneWidget);

      await tester.tap(backfillTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('health_sync_backfill_option_twoYears')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Last 2 years'), findsOneWidget);

      final stepsImport = find.byKey(
        const ValueKey('health_sync_import_Steps'),
      );
      await tester.ensureVisible(stepsImport);
      await tester.tap(stepsImport);
      await tester.pumpAndSettle();

      final syncButton = find.byKey(const ValueKey('health_sync_now_button'));
      await tester.ensureVisible(syncButton);
      await tester.tap(syncButton);
      await tester.pumpAndSettle();

      expect(adapter.readRequests, isNotEmpty);
      expect(
        adapter.readRequests.last.since,
        DateTime.utc(2026, 12, 15, 14, 30).subtract(const Duration(days: 730)),
      );
    },
  );

  test('enforces clean architecture boundaries in health_sync feature', () {
    final domainFile = File(
      'lib/features/health_sync/domain/health_sync_service.dart',
    ).readAsStringSync();
    expect(domainFile, isNot(contains('package:flutter')));
    expect(domainFile, isNot(contains('package:drift')));
    expect(domainFile, isNot(contains('/data/')));

    for (final path in [
      'lib/features/health_sync/presentation/health_sync_controller.dart',
      'lib/features/health_sync/presentation/health_sync_screen.dart',
    ]) {
      final contents = File(path).readAsStringSync();
      expect(contents, isNot(contains('/data/')), reason: path);
    }
  });
}
