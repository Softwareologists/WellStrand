import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/security/biometric_auth_client.dart';
import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/core/security/vault_key_manager.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/security/data/secure_app_lock_repository.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/domain/app_lock_service.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';

void main() {
  late Directory tempDir;
  late File dbFile;
  late _FakeSecureKeyStore keyStore;
  late _FakeBiometricAuthClient biometricClient;
  late _RecordingScreenSecurityPort screenSecurity;
  late VaultKeyManager vaultKeyManager;
  late DateTime currentNow;
  late AppLockService service;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_applock_svc_');
    dbFile = File(p.join(tempDir.path, 'vault.db'));
    keyStore = _FakeSecureKeyStore();
    biometricClient = _FakeBiometricAuthClient();
    screenSecurity = _RecordingScreenSecurityPort();
    vaultKeyManager = VaultKeyManager(keyStore: keyStore);
    currentNow = DateTime.utc(2026, 12, 15, 10, 0, 0);
    service = AppLockService(
      repository: SecureAppLockRepository(keyStore),
      vaultKeyManager: vaultKeyManager,
      biometricAuthClient: biometricClient,
      pinCrypto: PinCrypto(iterations: 2000),
      screenSecurity: screenSecurity,
      now: () => currentNow,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('enabling PIN lock starts future launches locked and unlocks with valid PIN', () async {
    final dbKey =
        (await vaultKeyManager.getOrCreateDatabaseKey() as Success<String>)
            .value;

    final initialDisabled =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(initialDisabled.isLockEnabled, isFalse);
    expect(initialDisabled.isLocked, isFalse);

    final enabled = (await service.enablePinLock(
      pin: '135790',
      enableBiometrics: true,
    ) as Success<AppLockState>).value;
    expect(enabled.isLockEnabled, isTrue);
    expect(enabled.isLocked, isFalse);
    expect(enabled.biometricsEnabled, isTrue);

    final relaunched =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(relaunched.isLockEnabled, isTrue);
    expect(relaunched.isLocked, isTrue);

    final unlockedKey =
        (await service.verifyPinAndUnlock('135790') as Success<String>).value;
    expect(unlockedKey, equals(dbKey));
  });

  test('throttles failed attempts progressively and rejects even correct PIN until lockout expires', () async {
    await vaultKeyManager.getOrCreateDatabaseKey();
    await service.enablePinLock(pin: '246810');

    // Attempts 1..4 fail without lockout.
    for (var i = 0; i < 4; i++) {
      final result = await service.verifyPinAndUnlock('000000');
      expect((result as Failure<String>).error, isA<AuthFailure>());
      final config =
          (await service.loadConfig() as Success<AppLockConfig>).value;
      expect(config.failedAttempts, equals(i + 1));
      expect(config.lockoutUntil, isNull);
    }

    // 5th failure triggers 30s lockout.
    final fifth = await service.verifyPinAndUnlock('000000');
    expect((fifth as Failure<String>).error.message, contains('30s'));

    // Even the correct PIN is rejected while locked out.
    currentNow = currentNow.add(const Duration(seconds: 15));
    final duringLockout = await service.verifyPinAndUnlock('246810');
    expect((duringLockout as Failure<String>).error, isA<AuthFailure>());
    expect(duringLockout.error.message, contains('15s'));

    // After 30s passes, 6th failure escalates to 60s lockout.
    currentNow = currentNow.add(const Duration(seconds: 16));
    final sixth = await service.verifyPinAndUnlock('000000');
    expect((sixth as Failure<String>).error.message, contains('60s'));

    // 7th failure -> 5m (300s), 8th failure -> 15m (900s).
    currentNow = currentNow.add(const Duration(seconds: 61));
    final seventh = await service.verifyPinAndUnlock('000000');
    expect((seventh as Failure<String>).error.message, contains('300s'));

    currentNow = currentNow.add(const Duration(minutes: 5, seconds: 1));
    final eighth = await service.verifyPinAndUnlock('000000');
    expect((eighth as Failure<String>).error.message, contains('900s'));

    // Once 15m lockout expires, correct PIN succeeds and resets failure counter.
    currentNow = currentNow.add(const Duration(minutes: 15, seconds: 1));
    final unlocked = await service.verifyPinAndUnlock('246810');
    expect(unlocked, isA<Success<String>>());
    final cleanConfig =
        (await service.loadConfig() as Success<AppLockConfig>).value;
    expect(cleanConfig.failedAttempts, equals(0));
    expect(cleanConfig.lockoutUntil, isNull);
  });

  test(
    'PIN rotation preserves SQLCipher DB readability across re-open',
    () async {
      final dbKey =
          (await vaultKeyManager.getOrCreateDatabaseKey() as Success<String>)
              .value;
      final db = AppDatabase(
        await openEncryptedExecutor(
          file: dbFile,
          passphrase: dbKey,
          runInBackground: false,
        ),
      );
      await db
          .into(db.profiles)
          .insert(
            ProfilesCompanion.insert(
              id: 'p-1',
              displayName: 'Priya Sharma',
              fhirPayload: Uint8List.fromList([1, 2, 3]),
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db.close();

      await service.enablePinLock(pin: '112233');

      final wrongCurrent = await service.rotatePin(
        currentPin: '999999',
        newPin: '445566',
      );
      expect((wrongCurrent as Failure<AppLockState>).error, isA<AuthFailure>());

      final samePin = await service.rotatePin(
        currentPin: '112233',
        newPin: '112233',
      );
      expect(
        (samePin as Failure<AppLockState>).error,
        isA<ValidationFailure>(),
      );

      final rotated = await service.rotatePin(
        currentPin: '112233',
        newPin: '654321',
      );
      expect(rotated, isA<Success<AppLockState>>());

      // Old PIN is rejected; new PIN recovers the exact SQLCipher key.
      expect(
        await service.verifyPinAndUnlock('112233'),
        isA<Failure<String>>(),
      );
      final recoveredKey =
          (await service.verifyPinAndUnlock('654321') as Success<String>).value;
      expect(recoveredKey, equals(dbKey));

      final reopened = AppDatabase(
        await openEncryptedExecutor(
          file: dbFile,
          passphrase: recoveredKey,
          runInBackground: false,
        ),
      );
      final profile = await reopened.select(reopened.profiles).getSingle();
      expect(profile.displayName, equals('Priya Sharma'));
      await reopened.close();
    },
  );

  test('biometric unlock succeeds on match and does not increment PIN failures on cancel', () async {
    await vaultKeyManager.getOrCreateDatabaseKey();
    await service.enablePinLock(pin: '123456', enableBiometrics: true);

    biometricClient.nextOutcome = BiometricAuthOutcome.cancelled;
    final cancelled = await service.unlockWithBiometrics();
    expect((cancelled as Failure<void>).error, isA<AuthFailure>());
    expect(
      (await service.loadConfig() as Success<AppLockConfig>)
          .value
          .failedAttempts,
      equals(0),
    );

    biometricClient.nextOutcome = BiometricAuthOutcome.authenticated;
    final authenticated = await service.unlockWithBiometrics();
    expect(authenticated, isA<Success<void>>());
  });

  test('evaluates background auto-lock timeout across all AutoLockTimeout variants', () {
    final bgTime = DateTime.utc(2026, 12, 15, 10, 0, 0);

    for (final timeout in AutoLockTimeout.values) {
      final config = AppLockConfig(isEnabled: true, autoLockTimeout: timeout);
      switch (timeout) {
        case AutoLockTimeout.immediate:
          currentNow = bgTime;
          expect(
            service.shouldLockAfterBackground(
              config: config,
              backgroundedAt: bgTime,
            ),
            isTrue,
          );
        case AutoLockTimeout.never:
          currentNow = bgTime.add(const Duration(hours: 24));
          expect(
            service.shouldLockAfterBackground(
              config: config,
              backgroundedAt: bgTime,
            ),
            isFalse,
          );
        case AutoLockTimeout.thirtySeconds:
        case AutoLockTimeout.oneMinute:
        case AutoLockTimeout.fiveMinutes:
        case AutoLockTimeout.fifteenMinutes:
          final duration = timeout.duration!;
          currentNow = bgTime.add(duration - const Duration(seconds: 1));
          expect(
            service.shouldLockAfterBackground(
              config: config,
              backgroundedAt: bgTime,
            ),
            isFalse,
          );
          currentNow = bgTime.add(duration);
          expect(
            service.shouldLockAfterBackground(
              config: config,
              backgroundedAt: bgTime,
            ),
            isTrue,
          );
      }
    }
  });

  test('blockScreenshots defaults to true, notifies port on load, and toggles while PIN lock is disabled', () async {
    final initial =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(initial.blockScreenshots, isTrue);
    expect(screenSecurity.calls, equals([true]));

    final updated = (await service.setBlockScreenshots(
      false,
    ) as Success<AppLockConfig>).value;
    expect(updated.blockScreenshots, isFalse);
    expect(updated.isEnabled, isFalse);
    expect(screenSecurity.calls, equals([true, false]));

    final reloaded =
        (await service.loadInitialState() as Success<AppLockState>).value;
    expect(reloaded.blockScreenshots, isFalse);
    expect(screenSecurity.calls, equals([true, false, false]));

    await vaultKeyManager.getOrCreateDatabaseKey();
    final enabled = (await service.enablePinLock(
      pin: '135790',
    ) as Success<AppLockState>).value;
    expect(enabled.blockScreenshots, isFalse);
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

class _FakeSecureKeyStore implements SecureKeyStore {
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

class _FakeBiometricAuthClient implements BiometricAuthClient {
  bool available = true;
  BiometricAuthOutcome nextOutcome = BiometricAuthOutcome.authenticated;

  @override
  Future<Result<BiometricAuthOutcome>> authenticate({
    required String reason,
  }) async {
    return Success(nextOutcome);
  }

  @override
  Future<Result<bool>> isAvailable() async => Success(available);
}
