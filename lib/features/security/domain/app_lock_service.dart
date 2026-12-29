import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/security/biometric_auth_client.dart';
import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/security/vault_key_manager.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/domain/app_lock_repository.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';

class AppLockService {
  AppLockService({
    required this._repository,
    required this._vaultKeyManager,
    required this._biometricAuthClient,
    PinCrypto? pinCrypto,
    this._screenSecurity,
    DateTime Function()? now,
  }) : _pinCrypto = pinCrypto ?? PinCrypto(),
       _now = now ?? DateTime.now;

  final AppLockRepository _repository;
  final VaultKeyManager _vaultKeyManager;
  final BiometricAuthClient _biometricAuthClient;
  final PinCrypto _pinCrypto;
  final ScreenSecurityPort? _screenSecurity;
  final DateTime Function() _now;

  static Duration? lockoutDurationForFailedAttempts(int failedAttempts) {
    if (failedAttempts < 5) return null;
    if (failedAttempts == 5) return const Duration(seconds: 30);
    if (failedAttempts == 6) return const Duration(minutes: 1);
    if (failedAttempts == 7) return const Duration(minutes: 5);
    return const Duration(minutes: 15);
  }

  Future<Result<AppLockConfig>> loadConfig() => _repository.loadConfig();

  Future<Result<AppLockState>> loadInitialState() async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    await _screenSecurity?.setBlockScreenshots(config.blockScreenshots);
    final biometricsAvailable = await _checkBiometricsAvailable();

    return Success(
      AppLockState(
        isLockEnabled: config.isEnabled,
        isLocked: config.isEnabled,
        biometricsEnabled: config.biometricsEnabled,
        biometricsAvailable: biometricsAvailable,
        autoLockTimeout: config.autoLockTimeout,
        failedAttempts: config.failedAttempts,
        blockScreenshots: config.blockScreenshots,
        lockoutUntil: config.lockoutUntil,
      ),
    );
  }

  Future<Result<AppLockState>> enablePinLock({
    required String pin,
    bool enableBiometrics = false,
    AutoLockTimeout autoLockTimeout = AutoLockTimeout.oneMinute,
  }) async {
    final pinError = validateAppLockPin(pin);
    if (pinError != null) {
      return Failure(
        ValidationFailure(
          pinError,
          code: AppFailureCode.appLockPinLength,
          params: const {'length': appLockPinLength},
        ),
      );
    }

    final biometricsAvailable = await _checkBiometricsAvailable();
    if (enableBiometrics && !biometricsAvailable) {
      return const Failure(
        PlatformFailure(
          'Biometric authentication is not available on this device.',
          code: AppFailureCode.appLockBiometricsUnavailable,
        ),
      );
    }

    final existingConfigResult = await _repository.loadConfig();
    final blockScreenshots = existingConfigResult is Success<AppLockConfig>
        ? existingConfigResult.value.blockScreenshots
        : true;

    final dbKeyResult = await _vaultKeyManager.readDatabaseKey();
    if (dbKeyResult is Failure<String>) {
      return Failure(dbKeyResult.error);
    }
    final dbKey = (dbKeyResult as Success<String>).value;

    final envelope = await _pinCrypto.wrapDatabaseKeyAsync(
      pin: pin,
      databaseKey: dbKey,
    );
    final saveEnvelopeResult = await _repository.savePinEnvelope(envelope);
    if (saveEnvelopeResult is Failure<void>) {
      return Failure(saveEnvelopeResult.error);
    }

    final config = AppLockConfig(
      isEnabled: true,
      biometricsEnabled: enableBiometrics,
      autoLockTimeout: autoLockTimeout,
      failedAttempts: 0,
      blockScreenshots: blockScreenshots,
    );
    final saveConfigResult = await _repository.saveConfig(config);
    if (saveConfigResult is Failure<void>) {
      return Failure(saveConfigResult.error);
    }

    return Success(
      AppLockState(
        isLockEnabled: true,
        isLocked: false,
        biometricsEnabled: enableBiometrics,
        biometricsAvailable: biometricsAvailable,
        autoLockTimeout: autoLockTimeout,
        failedAttempts: 0,
        blockScreenshots: blockScreenshots,
      ),
    );
  }

  Future<Result<AppLockState>> disablePinLock({
    required String currentPin,
  }) async {
    final verifyResult = await verifyPinAndUnlock(currentPin);
    if (verifyResult is Failure<String>) {
      return Failure(verifyResult.error);
    }

    final existingConfigResult = await _repository.loadConfig();
    final blockScreenshots = existingConfigResult is Success<AppLockConfig>
        ? existingConfigResult.value.blockScreenshots
        : true;

    final deleteResult = await _repository.deletePinEnvelope();
    if (deleteResult is Failure<void>) {
      return Failure(deleteResult.error);
    }

    final disabledConfig = AppLockConfig(blockScreenshots: blockScreenshots);
    final saveConfigResult = await _repository.saveConfig(disabledConfig);
    if (saveConfigResult is Failure<void>) {
      return Failure(saveConfigResult.error);
    }

    final biometricsAvailable = await _checkBiometricsAvailable();
    return Success(
      AppLockState.unlockedDisabled(
        biometricsAvailable: biometricsAvailable,
        blockScreenshots: blockScreenshots,
      ),
    );
  }

  Future<Result<AppLockState>> rotatePin({
    required String currentPin,
    required String newPin,
  }) async {
    final newPinError = validateAppLockPin(newPin);
    if (newPinError != null) {
      return Failure(
        ValidationFailure(
          newPinError,
          code: AppFailureCode.appLockPinLength,
          params: const {'length': appLockPinLength},
        ),
      );
    }
    if (currentPin == newPin) {
      return const Failure(
        ValidationFailure(
          'New PIN must be different from current PIN.',
          code: AppFailureCode.appLockPinSameAsCurrent,
        ),
      );
    }

    final verifyResult = await verifyPinAndUnlock(currentPin);
    if (verifyResult is Failure<String>) {
      return Failure(verifyResult.error);
    }
    final dbKey = (verifyResult as Success<String>).value;

    final updatedEnvelope = await _pinCrypto.wrapDatabaseKeyAsync(
      pin: newPin,
      databaseKey: dbKey,
    );
    final saveEnvelopeResult = await _repository.savePinEnvelope(
      updatedEnvelope,
    );
    if (saveEnvelopeResult is Failure<void>) {
      return Failure(saveEnvelopeResult.error);
    }

    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final currentConfig = (configResult as Success<AppLockConfig>).value;
    final cleanConfig = currentConfig.copyWith(
      failedAttempts: 0,
      clearLockout: true,
    );
    final saveConfigResult = await _repository.saveConfig(cleanConfig);
    if (saveConfigResult is Failure<void>) {
      return Failure(saveConfigResult.error);
    }

    final biometricsAvailable = await _checkBiometricsAvailable();
    return Success(
      AppLockState(
        isLockEnabled: cleanConfig.isEnabled,
        isLocked: false,
        biometricsEnabled: cleanConfig.biometricsEnabled,
        biometricsAvailable: biometricsAvailable,
        autoLockTimeout: cleanConfig.autoLockTimeout,
        failedAttempts: 0,
        blockScreenshots: cleanConfig.blockScreenshots,
      ),
    );
  }

  Future<Result<String>> verifyPinAndUnlock(String pin) async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    if (!config.isEnabled) {
      return const Failure(
        ValidationFailure(
          'App lock is not enabled.',
          code: AppFailureCode.appLockNotEnabled,
        ),
      );
    }

    final currentNow = _now();
    final lockoutUntil = config.lockoutUntil;
    if (lockoutUntil != null && currentNow.isBefore(lockoutUntil)) {
      final remainingSeconds = _ceilSeconds(
        lockoutUntil.difference(currentNow),
      );
      return Failure(
        AuthFailure(
          'Too many failed attempts. Try again in ${remainingSeconds}s.',
          code: AppFailureCode.appLockTooManyAttempts,
          params: {'seconds': remainingSeconds},
        ),
      );
    }

    final pinError = validateAppLockPin(pin);
    if (pinError != null) {
      return Failure(
        ValidationFailure(
          pinError,
          code: AppFailureCode.appLockPinLength,
          params: const {'length': appLockPinLength},
        ),
      );
    }

    final envelopeResult = await _repository.loadPinEnvelope();
    if (envelopeResult is Failure<PinEnvelope?>) {
      return Failure(envelopeResult.error);
    }
    final envelope = (envelopeResult as Success<PinEnvelope?>).value;
    if (envelope == null) {
      return const Failure(
        StorageFailure(
          'PIN credentials could not be found.',
          code: AppFailureCode.appLockCredentialsNotFound,
        ),
      );
    }

    final unwrappedKey = await _pinCrypto.unwrapDatabaseKeyAsync(
      pin: pin,
      envelope: envelope,
    );
    var isMatch = unwrappedKey != null && unwrappedKey.isNotEmpty;
    if (isMatch) {
      final storedKeyResult = await _vaultKeyManager.readDatabaseKey();
      if (storedKeyResult is Success<String> &&
          storedKeyResult.value != unwrappedKey) {
        isMatch = false;
      }
    }

    if (!isMatch) {
      final nextAttempts = config.failedAttempts + 1;
      final lockoutDuration = lockoutDurationForFailedAttempts(nextAttempts);
      final nextLockoutUntil = lockoutDuration == null
          ? null
          : currentNow.add(lockoutDuration);
      final failedConfig = config.copyWith(
        failedAttempts: nextAttempts,
        lockoutUntilEpochMs: nextLockoutUntil?.millisecondsSinceEpoch,
        clearLockout: nextLockoutUntil == null,
      );
      final saveResult = await _repository.saveConfig(failedConfig);
      if (saveResult is Failure<void>) {
        return Failure(saveResult.error);
      }

      if (lockoutDuration != null) {
        return Failure(
          AuthFailure(
            'Too many failed attempts. Try again in ${lockoutDuration.inSeconds}s.',
            code: AppFailureCode.appLockTooManyAttempts,
            params: {'seconds': lockoutDuration.inSeconds},
          ),
        );
      }
      return const Failure(
        AuthFailure('Incorrect PIN.', code: AppFailureCode.appLockIncorrectPin),
      );
    }

    if (config.failedAttempts != 0 || config.lockoutUntilEpochMs != null) {
      final cleanConfig = config.copyWith(
        failedAttempts: 0,
        clearLockout: true,
      );
      final saveResult = await _repository.saveConfig(cleanConfig);
      if (saveResult is Failure<void>) {
        return Failure(saveResult.error);
      }
    }

    return Success(unwrappedKey!);
  }

  Future<Result<void>> unlockWithBiometrics({
    String reason = 'Unlock ${Brand.name}',
  }) async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    if (!config.isEnabled || !config.biometricsEnabled) {
      return const Failure(
        ValidationFailure(
          'Biometric unlock is not enabled.',
          code: AppFailureCode.appLockBiometricsNotEnabled,
        ),
      );
    }

    final currentNow = _now();
    final lockoutUntil = config.lockoutUntil;
    if (lockoutUntil != null && currentNow.isBefore(lockoutUntil)) {
      final remainingSeconds = _ceilSeconds(
        lockoutUntil.difference(currentNow),
      );
      return Failure(
        AuthFailure(
          'Too many failed attempts. Try again in ${remainingSeconds}s.',
          code: AppFailureCode.appLockTooManyAttempts,
          params: {'seconds': remainingSeconds},
        ),
      );
    }

    final authResult = await _biometricAuthClient.authenticate(reason: reason);
    if (authResult is Failure<BiometricAuthOutcome>) {
      return Failure(authResult.error);
    }
    final outcome = (authResult as Success<BiometricAuthOutcome>).value;

    switch (outcome) {
      case BiometricAuthOutcome.authenticated:
        if (config.failedAttempts != 0 || config.lockoutUntilEpochMs != null) {
          final cleanConfig = config.copyWith(
            failedAttempts: 0,
            clearLockout: true,
          );
          final saveResult = await _repository.saveConfig(cleanConfig);
          if (saveResult is Failure<void>) {
            return Failure(saveResult.error);
          }
        }
        return const Success(null);
      case BiometricAuthOutcome.cancelled:
        return const Failure(
          AuthFailure(
            'Biometric unlock cancelled.',
            code: AppFailureCode.appLockBiometricsCancelled,
          ),
        );
      case BiometricAuthOutcome.lockedOut:
        return const Failure(
          AuthFailure(
            'Biometric unlock is temporarily locked. Use your PIN instead.',
            code: AppFailureCode.appLockBiometricsFailed,
          ),
        );
      case BiometricAuthOutcome.notAvailable:
        return const Failure(
          AuthFailure(
            'Biometric unlock is unavailable on this device. Use your PIN instead.',
            code: AppFailureCode.appLockBiometricsUnavailable,
          ),
        );
      case BiometricAuthOutcome.failed:
        return const Failure(
          AuthFailure(
            'Biometric recognition failed. Try again or use your PIN.',
            code: AppFailureCode.appLockBiometricsFailed,
          ),
        );
    }
  }

  Future<Result<AppLockConfig>> setBiometricsEnabled(bool enabled) async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    if (!config.isEnabled) {
      return const Failure(
        ValidationFailure(
          'Enable PIN lock first.',
          code: AppFailureCode.appLockEnablePinFirst,
        ),
      );
    }

    if (enabled) {
      final available = await _checkBiometricsAvailable();
      if (!available) {
        return const Failure(
          PlatformFailure(
            'Biometric authentication is not available on this device.',
            code: AppFailureCode.appLockBiometricsUnavailable,
          ),
        );
      }
    }

    final updated = config.copyWith(biometricsEnabled: enabled);
    final saveResult = await _repository.saveConfig(updated);
    if (saveResult is Failure<void>) {
      return Failure(saveResult.error);
    }
    return Success(updated);
  }

  Future<Result<AppLockConfig>> setAutoLockTimeout(
    AutoLockTimeout timeout,
  ) async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    if (!config.isEnabled) {
      return const Failure(
        ValidationFailure(
          'Enable PIN lock first.',
          code: AppFailureCode.appLockEnablePinFirst,
        ),
      );
    }

    final updated = config.copyWith(autoLockTimeout: timeout);
    final saveResult = await _repository.saveConfig(updated);
    if (saveResult is Failure<void>) {
      return Failure(saveResult.error);
    }
    return Success(updated);
  }

  Future<Result<AppLockConfig>> setBlockScreenshots(bool enabled) async {
    final configResult = await _repository.loadConfig();
    if (configResult is Failure<AppLockConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<AppLockConfig>).value;
    final updated = config.copyWith(blockScreenshots: enabled);
    final saveResult = await _repository.saveConfig(updated);
    if (saveResult is Failure<void>) {
      return Failure(saveResult.error);
    }
    await _screenSecurity?.setBlockScreenshots(enabled);
    return Success(updated);
  }

  bool shouldLockAfterBackground({
    required AppLockConfig config,
    required DateTime backgroundedAt,
    DateTime? now,
  }) {
    if (!config.isEnabled) return false;
    final timeoutDuration = config.autoLockTimeout.duration;
    if (timeoutDuration == null) return false;
    if (timeoutDuration == Duration.zero) return true;
    final effectiveNow = now ?? _now();
    return effectiveNow.difference(backgroundedAt) >= timeoutDuration;
  }

  Future<bool> _checkBiometricsAvailable() async {
    final result = await _biometricAuthClient.isAvailable();
    return switch (result) {
      Success<bool>(value: final available) => available,
      Failure<bool>() => false,
    };
  }

  static int _ceilSeconds(Duration duration) {
    final ms = duration.inMilliseconds;
    if (ms <= 0) return 0;
    return (ms + 999) ~/ 1000;
  }
}
