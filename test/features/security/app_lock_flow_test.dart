import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/app.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/security/biometric_auth_client.dart';
import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/core/security/vault_key_manager.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/security/data/secure_app_lock_repository.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/domain/app_lock_service.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late File dbFile;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;
  late _InMemorySecureKeyStore keyStore;
  late _StubBiometricAuthClient biometricClient;
  late _RecordingScreenSecurityPort screenSecurity;
  late VaultKeyManager vaultKeyManager;
  late DateTime currentNow;
  late AppLockService lockService;
  late String dbKey;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_lock_flow_');
    dbFile = File(p.join(tempDir.path, 'records.db'));
    keyStore = _InMemorySecureKeyStore();
    biometricClient = _StubBiometricAuthClient();
    screenSecurity = _RecordingScreenSecurityPort();
    vaultKeyManager = VaultKeyManager(keyStore: keyStore);
    dbKey = (await vaultKeyManager.getOrCreateDatabaseKey() as Success<String>)
        .value;

    currentNow = DateTime.utc(2026, 12, 15, 12, 0, 0);
    lockService = AppLockService(
      repository: SecureAppLockRepository(keyStore),
      vaultKeyManager: vaultKeyManager,
      biometricAuthClient: biometricClient,
      pinCrypto: PinCrypto(iterations: 1500, useIsolate: false),
      screenSecurity: screenSecurity,
      now: () => currentNow,
    );

    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: dbKey,
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: AttachmentBlobStore(db, codec),
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);

    final profileService = ProfileService(repository: profileRepo);
    final created = (await profileService.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    ) as Success<ProfilesSnapshot>).value;
    final profileId = created.profiles.single.id;
    const apollo = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Apollo Diagnostics',
    );
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-1',
        patientId: profileId,
        title: 'Priya Thyroid Panel',
        effectiveDateTime: DateTime.utc(2026, 11, 14),
        observationIds: const ['obs-1'],
        provenance: apollo,
      ),
      observations: [
        FhirObservation(
          id: 'obs-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'TSH'),
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          valueQuantity: const FhirQuantity(value: 2.4, unit: 'mIU/L'),
          provenance: apollo,
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp() {
    return PhrProviderScope(
      overrides: [
        appLockServicePortProvider.overrideWithValue(lockService),
        appLockClockProvider.overrideWithValue(() => currentNow),
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
      ],
      child: const PhrApp(),
    );
  }

  Future<void> enterPin(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.tap(find.byKey(ValueKey('pin_key_$digit')));
      await tester.pump();
    }
    await tester.pump();
  }

  testWidgets(
    'blocks locked records, throttles failed PINs, re-locks after background timeout, supports biometric unlock, and rotates PIN',
    (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await lockService.enablePinLock(
        pin: '135790',
        enableBiometrics: false,
        autoLockTimeout: AutoLockTimeout.oneMinute,
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // 1. Locked state completely removes records from widget tree.
      expect(find.text('${Brand.name} Locked'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsNothing);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      // 2. Five wrong PIN attempts trigger 30s lockout while keeping records blocked.
      for (var i = 0; i < 4; i++) {
        await enterPin(tester, '000000');
        expect(find.text('Incorrect PIN.'), findsOneWidget);
        expect(find.text('Priya Sharma'), findsNothing);
      }

      await enterPin(tester, '000000');
      expect(find.byKey(const ValueKey('lock_error_banner')), findsOneWidget);
      expect(find.textContaining('30s'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsNothing);

      // Advance clock past 30s lockout and let the periodic timer observe expiry.
      currentNow = currentNow.add(const Duration(seconds: 31));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // 3. Correct PIN unlocks and displays records.
      await enterPin(tester, '135790');
      await tester.pumpAndSettle();
      expect(find.text('${Brand.name} Locked'), findsNothing);
      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);

      // 4. Enable biometrics in Settings -> App Lock, then test background auto-lock.
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
        200,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_app_lock_row')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('biometric_unlock_switch')));
      await tester.pumpAndSettle();

      // Cancel initial biometric prompt on re-lock so we can assert locked UI hides records.
      biometricClient.nextOutcome = BiometricAuthOutcome.cancelled;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      currentNow = currentNow.add(const Duration(seconds: 65));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('${Brand.name} Locked'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsNothing);

      // Authenticate via biometric button.
      biometricClient.nextOutcome = BiometricAuthOutcome.authenticated;
      await tester.tap(find.byKey(const ValueKey('pin_key_biometric')));
      await tester.pumpAndSettle();

      expect(find.text('${Brand.name} Locked'), findsNothing);
      expect(find.text('App Lock'), findsOneWidget);

      // 5. Rotate PIN via Settings -> App Lock -> Change PIN.
      await tester.tap(find.byKey(const ValueKey('change_pin_tile')));
      await tester.pumpAndSettle();

      await enterPin(tester, '135790'); // Current PIN
      await tester.pumpAndSettle();
      await enterPin(tester, '246810'); // New PIN
      await tester.pumpAndSettle();
      await enterPin(tester, '246810'); // Confirm New PIN
      await tester.pumpAndSettle();

      // Lock immediately and verify old PIN fails while new PIN unlocks.
      biometricClient.nextOutcome = BiometricAuthOutcome.cancelled;
      await tester.tap(find.byKey(const ValueKey('lock_now_tile')));
      await tester.pumpAndSettle();
      expect(find.text('${Brand.name} Locked'), findsOneWidget);

      await enterPin(tester, '135790');
      expect(find.text('Incorrect PIN.'), findsOneWidget);

      await enterPin(tester, '246810');
      await tester.pumpAndSettle();

      expect(find.text('${Brand.name} Locked'), findsNothing);
      expect(find.text('App Lock'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);
    },
  );

  testWidgets(
    'enables PIN lock from Settings, updates auto-lock timeout, and turns off App Lock',
    (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
        200,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings_app_lock_row')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('setup_pin_lock_button')));
      await tester.pumpAndSettle();

      await enterPin(tester, '554433');
      await tester.pumpAndSettle();
      await enterPin(tester, '554433');
      await tester.pumpAndSettle();

      expect(find.text('Biometric Unlock'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('auto_lock_timeout_tile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('timeout_option_immediate')));
      await tester.pumpAndSettle();
      expect(find.text('Immediately'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('turn_off_app_lock_tile')));
      await tester.pumpAndSettle();
      await enterPin(tester, '554433');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup_pin_lock_button')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'intercepts system Back while locked and toggles screenshot blocking from App Lock settings',
    (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await lockService.enablePinLock(pin: '135790');
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('${Brand.name} Locked'), findsOneWidget);
      final popped = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(find.text('${Brand.name} Locked'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsNothing);

      await enterPin(tester, '135790');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
        200,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('settings_app_lock_row')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_app_lock_row')));
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('block_screenshots_switch'));
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(screenSecurity.calls.last, isFalse);
    },
  );

  test('blockScreenshots defaults to true, notifies port on load, and persists while PIN lock is disabled', () async {
    final keyStore = _InMemorySecureKeyStore();
    final screenSecurity = _RecordingScreenSecurityPort();
    final service = AppLockService(
      repository: SecureAppLockRepository(keyStore),
      vaultKeyManager: VaultKeyManager(keyStore: keyStore),
      biometricAuthClient: _StubBiometricAuthClient(),
      pinCrypto: PinCrypto(iterations: 2000),
      screenSecurity: screenSecurity,
    );

    final initial =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(initial.blockScreenshots, isTrue);
    expect(screenSecurity.calls, [true]);

    final updated = (await service.setBlockScreenshots(
      false,
    ) as Success<AppLockConfig>).value;
    expect(updated.blockScreenshots, isFalse);
    expect(updated.isEnabled, isFalse);
    expect(screenSecurity.calls, [true, false]);

    final reloaded =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(reloaded.blockScreenshots, isFalse);
    expect(screenSecurity.calls, [true, false, false]);
  });

  test('blockScreenshots defaults to true, notifies port on load, and persists while PIN lock is disabled', () async {
    final keyStore = _InMemorySecureKeyStore();
    final screenSecurity = _RecordingScreenSecurityPort();
    final service = AppLockService(
      repository: SecureAppLockRepository(keyStore),
      vaultKeyManager: VaultKeyManager(keyStore: keyStore),
      biometricAuthClient: _StubBiometricAuthClient(),
      pinCrypto: PinCrypto(iterations: 2000),
      screenSecurity: screenSecurity,
    );

    final initial =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(initial.blockScreenshots, isTrue);
    expect(screenSecurity.calls, [true]);

    final updated = (await service.setBlockScreenshots(
      false,
    ) as Success<AppLockConfig>).value;
    expect(updated.blockScreenshots, isFalse);
    expect(updated.isEnabled, isFalse);
    expect(screenSecurity.calls, [true, false]);

    final reloaded =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(reloaded.blockScreenshots, isFalse);
    expect(screenSecurity.calls, [true, false, false]);
  });
}

class _RecordingScreenSecurityPort implements ScreenSecurityPort {
  final List<bool> calls = <bool>[];

  @override
  Future<Result<void>> setBlockScreenshots(bool enabled) async {
    calls.add(enabled);
    return const Success(null);
  }
}

class _InMemorySecureKeyStore implements SecureKeyStore {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(_store.containsKey(key));

  @override
  Future<Result<void>> delete(String key) async {
    _store.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<String?>> read(String key) async => Success(_store[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    _store[key] = value;
    return const Success(null);
  }
}

class _StubBiometricAuthClient implements BiometricAuthClient {
  BiometricAuthOutcome nextOutcome = BiometricAuthOutcome.authenticated;

  @override
  Future<Result<BiometricAuthOutcome>> authenticate({
    required String reason,
  }) async {
    return Success(nextOutcome);
  }

  @override
  Future<Result<bool>> isAvailable() async => const Success(true);
}
