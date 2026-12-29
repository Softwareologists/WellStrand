import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';

const int appLockPinLength = 6;

String? validateAppLockPin(String pin) {
  if (pin.length != appLockPinLength) {
    return 'PIN must be $appLockPinLength digits.';
  }
  for (var i = 0; i < pin.length; i++) {
    final code = pin.codeUnitAt(i);
    if (code < 0x30 || code > 0x39) {
      return 'PIN must be $appLockPinLength digits.';
    }
  }
  return null;
}

enum AutoLockTimeout {
  immediate,
  thirtySeconds,
  oneMinute,
  fiveMinutes,
  fifteenMinutes,
  never;

  Duration? get duration {
    return switch (this) {
      AutoLockTimeout.immediate => Duration.zero,
      AutoLockTimeout.thirtySeconds => const Duration(seconds: 30),
      AutoLockTimeout.oneMinute => const Duration(minutes: 1),
      AutoLockTimeout.fiveMinutes => const Duration(minutes: 5),
      AutoLockTimeout.fifteenMinutes => const Duration(minutes: 15),
      AutoLockTimeout.never => null,
    };
  }

  String get label {
    return switch (this) {
      AutoLockTimeout.immediate => 'Immediately',
      AutoLockTimeout.thirtySeconds => 'After 30 seconds',
      AutoLockTimeout.oneMinute => 'After 1 minute',
      AutoLockTimeout.fiveMinutes => 'After 5 minutes',
      AutoLockTimeout.fifteenMinutes => 'After 15 minutes',
      AutoLockTimeout.never => 'Never',
    };
  }

  String get storageValue {
    return switch (this) {
      AutoLockTimeout.immediate => 'immediate',
      AutoLockTimeout.thirtySeconds => '30s',
      AutoLockTimeout.oneMinute => '1m',
      AutoLockTimeout.fiveMinutes => '5m',
      AutoLockTimeout.fifteenMinutes => '15m',
      AutoLockTimeout.never => 'never',
    };
  }

  static AutoLockTimeout fromStorageValue(String? raw) {
    for (final value in AutoLockTimeout.values) {
      if (value.storageValue == raw) {
        return value;
      }
    }
    return AutoLockTimeout.oneMinute;
  }
}

class AppLockConfig extends Equatable {
  const AppLockConfig({
    this.isEnabled = false,
    this.biometricsEnabled = false,
    this.autoLockTimeout = AutoLockTimeout.oneMinute,
    this.failedAttempts = 0,
    this.lockoutUntilEpochMs,
    this.blockScreenshots = true,
  });

  factory AppLockConfig.fromJson(Map<String, Object?> json) {
    final isEnabled = json['isEnabled'];
    final biometricsEnabled = json['biometricsEnabled'];
    final autoLockTimeout = json['autoLockTimeout'];
    final failedAttempts = json['failedAttempts'];
    final lockoutUntil = json['lockoutUntilEpochMs'];
    final blockScreenshots = json['blockScreenshots'];
    return AppLockConfig(
      isEnabled: isEnabled is bool ? isEnabled : false,
      biometricsEnabled: biometricsEnabled is bool ? biometricsEnabled : false,
      autoLockTimeout: AutoLockTimeout.fromStorageValue(
        autoLockTimeout is String ? autoLockTimeout : null,
      ),
      failedAttempts: failedAttempts is int && failedAttempts >= 0
          ? failedAttempts
          : 0,
      lockoutUntilEpochMs: lockoutUntil is int ? lockoutUntil : null,
      blockScreenshots: blockScreenshots is bool ? blockScreenshots : true,
    );
  }

  final bool isEnabled;
  final bool biometricsEnabled;
  final AutoLockTimeout autoLockTimeout;
  final int failedAttempts;
  final int? lockoutUntilEpochMs;
  final bool blockScreenshots;

  DateTime? get lockoutUntil => lockoutUntilEpochMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(lockoutUntilEpochMs!);

  AppLockConfig copyWith({
    bool? isEnabled,
    bool? biometricsEnabled,
    AutoLockTimeout? autoLockTimeout,
    int? failedAttempts,
    int? lockoutUntilEpochMs,
    bool? blockScreenshots,
    bool clearLockout = false,
  }) {
    return AppLockConfig(
      isEnabled: isEnabled ?? this.isEnabled,
      biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      autoLockTimeout: autoLockTimeout ?? this.autoLockTimeout,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      lockoutUntilEpochMs: clearLockout
          ? null
          : (lockoutUntilEpochMs ?? this.lockoutUntilEpochMs),
      blockScreenshots: blockScreenshots ?? this.blockScreenshots,
    );
  }

  Map<String, Object?> toJson() => {
    'isEnabled': isEnabled,
    'biometricsEnabled': biometricsEnabled,
    'autoLockTimeout': autoLockTimeout.storageValue,
    'failedAttempts': failedAttempts,
    'blockScreenshots': blockScreenshots,
    if (lockoutUntilEpochMs != null) 'lockoutUntilEpochMs': lockoutUntilEpochMs,
  };

  @override
  List<Object?> get props => [
    isEnabled,
    biometricsEnabled,
    autoLockTimeout,
    failedAttempts,
    lockoutUntilEpochMs,
    blockScreenshots,
  ];
}

class AppLockState extends Equatable {
  const AppLockState({
    required this.isLockEnabled,
    required this.isLocked,
    required this.biometricsEnabled,
    required this.biometricsAvailable,
    required this.autoLockTimeout,
    required this.failedAttempts,
    this.blockScreenshots = true,
    this.lockoutUntil,
    this.errorMessage,
    this.error,
  });

  factory AppLockState.unlockedDisabled({
    bool biometricsAvailable = false,
    bool blockScreenshots = true,
  }) {
    return AppLockState(
      isLockEnabled: false,
      isLocked: false,
      biometricsEnabled: false,
      biometricsAvailable: biometricsAvailable,
      autoLockTimeout: AutoLockTimeout.oneMinute,
      failedAttempts: 0,
      blockScreenshots: blockScreenshots,
    );
  }

  final bool isLockEnabled;
  final bool isLocked;
  final bool biometricsEnabled;
  final bool biometricsAvailable;
  final AutoLockTimeout autoLockTimeout;
  final int failedAttempts;
  final bool blockScreenshots;
  final DateTime? lockoutUntil;
  final String? errorMessage;
  final AppFailure? error;

  bool isLockedOutAt(DateTime now) {
    final until = lockoutUntil;
    return until != null && now.isBefore(until);
  }

  Duration remainingLockoutAt(DateTime now) {
    final until = lockoutUntil;
    if (until == null || !now.isBefore(until)) {
      return Duration.zero;
    }
    return until.difference(now);
  }

  AppLockState copyWith({
    bool? isLockEnabled,
    bool? isLocked,
    bool? biometricsEnabled,
    bool? biometricsAvailable,
    AutoLockTimeout? autoLockTimeout,
    int? failedAttempts,
    bool? blockScreenshots,
    DateTime? lockoutUntil,
    String? errorMessage,
    AppFailure? error,
    bool clearLockout = false,
    bool clearError = false,
  }) {
    return AppLockState(
      isLockEnabled: isLockEnabled ?? this.isLockEnabled,
      isLocked: isLocked ?? this.isLocked,
      biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      biometricsAvailable: biometricsAvailable ?? this.biometricsAvailable,
      autoLockTimeout: autoLockTimeout ?? this.autoLockTimeout,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      blockScreenshots: blockScreenshots ?? this.blockScreenshots,
      lockoutUntil: clearLockout ? null : (lockoutUntil ?? this.lockoutUntil),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [
    isLockEnabled,
    isLocked,
    biometricsEnabled,
    biometricsAvailable,
    autoLockTimeout,
    failedAttempts,
    blockScreenshots,
    lockoutUntil,
    errorMessage,
    error,
  ];
}
