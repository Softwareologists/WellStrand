import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/domain/app_lock_service.dart';

final appLockServicePortProvider = Provider<AppLockService?>((ref) => null);

final appLockClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class AppLockController extends AsyncNotifier<AppLockState> {
  DateTime? _backgroundedAt;

  @override
  Future<AppLockState> build() async {
    final service = ref.watch(appLockServicePortProvider);
    if (service == null) {
      return AppLockState.unlockedDisabled();
    }
    final result = await service.loadInitialState();
    return result.when(
      success: (loaded) => loaded,
      failure: (error) => throw error,
    );
  }

  Future<Result<void>> submitPin(String pin) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.verifyPinAndUnlock(pin);
    final latest = state.value ?? current;
    switch (result) {
      case Success<String>():
        _backgroundedAt = null;
        state = AsyncData(
          latest.copyWith(
            isLocked: false,
            failedAttempts: 0,
            clearLockout: true,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<String>(error: final error):
        await _syncFailureState(service, latest, error);
        return Failure(error);
    }
  }

  Future<Result<void>> authenticateWithBiometrics() async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.unlockWithBiometrics();
    final latest = state.value ?? current;
    switch (result) {
      case Success<void>():
        _backgroundedAt = null;
        state = AsyncData(
          latest.copyWith(
            isLocked: false,
            failedAttempts: 0,
            clearLockout: true,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<void>(error: final error):
        state = AsyncData(
          latest.copyWith(errorMessage: error.message, error: error),
        );
        return Failure(error);
    }
  }

  void lockNow() {
    final current = state.value;
    if (current == null || !current.isLockEnabled) return;
    _backgroundedAt = null;
    state = AsyncData(current.copyWith(isLocked: true, clearError: true));
  }

  void onAppBackgrounded() {
    final current = state.value;
    if (current == null || !current.isLockEnabled || current.isLocked) {
      return;
    }
    _backgroundedAt ??= ref.read(appLockClockProvider)();
  }

  void onAppResumed() {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    final current = state.value;
    final service = ref.read(appLockServicePortProvider);
    if (backgroundedAt == null ||
        current == null ||
        service == null ||
        !current.isLockEnabled ||
        current.isLocked) {
      return;
    }

    final config = AppLockConfig(
      isEnabled: current.isLockEnabled,
      biometricsEnabled: current.biometricsEnabled,
      autoLockTimeout: current.autoLockTimeout,
      failedAttempts: current.failedAttempts,
      lockoutUntilEpochMs: current.lockoutUntil?.millisecondsSinceEpoch,
      blockScreenshots: current.blockScreenshots,
    );
    final now = ref.read(appLockClockProvider)();
    if (service.shouldLockAfterBackground(
      config: config,
      backgroundedAt: backgroundedAt,
      now: now,
    )) {
      state = AsyncData(current.copyWith(isLocked: true, clearError: true));
    }
  }

  Future<Result<void>> enablePinLock({
    required String pin,
    bool enableBiometrics = false,
    AutoLockTimeout autoLockTimeout = AutoLockTimeout.oneMinute,
  }) async {
    final service = ref.read(appLockServicePortProvider);
    if (service == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.enablePinLock(
      pin: pin,
      enableBiometrics: enableBiometrics,
      autoLockTimeout: autoLockTimeout,
    );
    switch (result) {
      case Success<AppLockState>(value: final next):
        _backgroundedAt = null;
        state = AsyncData(next);
        return const Success(null);
      case Failure<AppLockState>(error: final error):
        return Failure(error);
    }
  }

  Future<Result<void>> disablePinLock({required String currentPin}) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.disablePinLock(currentPin: currentPin);
    switch (result) {
      case Success<AppLockState>(value: final next):
        _backgroundedAt = null;
        state = AsyncData(next);
        return const Success(null);
      case Failure<AppLockState>(error: final error):
        await _syncFailureState(service, current, error);
        return Failure(error);
    }
  }

  Future<Result<void>> rotatePin({
    required String currentPin,
    required String newPin,
  }) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.rotatePin(
      currentPin: currentPin,
      newPin: newPin,
    );
    switch (result) {
      case Success<AppLockState>(value: final next):
        state = AsyncData(next);
        return const Success(null);
      case Failure<AppLockState>(error: final error):
        await _syncFailureState(service, current, error);
        return Failure(error);
    }
  }

  Future<Result<void>> setBiometricsEnabled(bool enabled) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.setBiometricsEnabled(enabled);
    final latest = state.value ?? current;
    switch (result) {
      case Success<AppLockConfig>(value: final config):
        state = AsyncData(
          latest.copyWith(
            biometricsEnabled: config.biometricsEnabled,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<AppLockConfig>(error: final error):
        return Failure(error);
    }
  }

  Future<Result<void>> setAutoLockTimeout(AutoLockTimeout timeout) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.setAutoLockTimeout(timeout);
    final latest = state.value ?? current;
    switch (result) {
      case Success<AppLockConfig>(value: final config):
        state = AsyncData(
          latest.copyWith(
            autoLockTimeout: config.autoLockTimeout,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<AppLockConfig>(error: final error):
        return Failure(error);
    }
  }

  Future<Result<void>> setBlockScreenshots(bool enabled) async {
    final service = ref.read(appLockServicePortProvider);
    final current = state.value;
    if (service == null || current == null) {
      return const Failure(
        ValidationFailure(
          'App lock is unavailable.',
          code: AppFailureCode.appLockUnavailable,
        ),
      );
    }

    final result = await service.setBlockScreenshots(enabled);
    final latest = state.value ?? current;
    switch (result) {
      case Success<AppLockConfig>(value: final config):
        state = AsyncData(
          latest.copyWith(
            blockScreenshots: config.blockScreenshots,
            clearError: true,
          ),
        );
        return const Success(null);
      case Failure<AppLockConfig>(error: final error):
        return Failure(error);
    }
  }

  void clearError() {
    final current = state.value;
    if (current == null || current.errorMessage == null) return;
    state = AsyncData(current.copyWith(clearError: true));
  }

  Future<void> _syncFailureState(
    AppLockService service,
    AppLockState current,
    AppFailure error,
  ) async {
    final configResult = await service.loadConfig();
    if (configResult is Success<AppLockConfig>) {
      final config = configResult.value;
      state = AsyncData(
        current.copyWith(
          failedAttempts: config.failedAttempts,
          lockoutUntil: config.lockoutUntil,
          clearLockout: config.lockoutUntil == null,
          errorMessage: error.message,
          error: error,
        ),
      );
      return;
    }
    state = AsyncData(
      current.copyWith(errorMessage: error.message, error: error),
    );
  }
}

final appLockControllerProvider =
    AsyncNotifierProvider<AppLockController, AppLockState>(
      AppLockController.new,
    );
