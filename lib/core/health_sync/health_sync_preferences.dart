import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/core/utils/result.dart';

enum HealthSyncBackfillMode {
  earliestReport,
  days90,
  oneYear,
  twoYears,
  allAvailable,
  customDate,
}

class HealthSyncBackfill extends Equatable {
  const HealthSyncBackfill({required this.mode, this.customSince});

  const HealthSyncBackfill.earliestReport()
    : mode = HealthSyncBackfillMode.earliestReport,
      customSince = null;

  const HealthSyncBackfill.days90()
    : mode = HealthSyncBackfillMode.days90,
      customSince = null;

  const HealthSyncBackfill.oneYear()
    : mode = HealthSyncBackfillMode.oneYear,
      customSince = null;

  const HealthSyncBackfill.twoYears()
    : mode = HealthSyncBackfillMode.twoYears,
      customSince = null;

  const HealthSyncBackfill.allAvailable()
    : mode = HealthSyncBackfillMode.allAvailable,
      customSince = null;

  HealthSyncBackfill.customDate(DateTime date)
    : mode = HealthSyncBackfillMode.customDate,
      customSince = date.toUtc();

  final HealthSyncBackfillMode mode;
  final DateTime? customSince;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    if (customSince != null)
      'customSince': customSince!.toUtc().toIso8601String(),
  };

  static HealthSyncBackfill fromJson(Map<String, Object?> json) {
    final modeName = json['mode'];
    if (modeName is! String) {
      throw const FormatException('Missing backfill mode.');
    }
    final mode = HealthSyncBackfillMode.values.byName(modeName);
    final rawCustom = json['customSince'];
    DateTime? parsedCustom;
    if (rawCustom is String) {
      parsedCustom = DateTime.parse(rawCustom).toUtc();
    }
    if (mode == HealthSyncBackfillMode.customDate && parsedCustom == null) {
      return const HealthSyncBackfill.earliestReport();
    }
    return HealthSyncBackfill(mode: mode, customSince: parsedCustom);
  }

  @override
  List<Object?> get props => [mode, customSince];
}

class HealthSyncToggle extends Equatable {
  const HealthSyncToggle({
    this.importEnabled = false,
    this.exportEnabled = false,
  });

  final bool importEnabled;
  final bool exportEnabled;

  static const HealthSyncToggle off = HealthSyncToggle();

  bool get anyEnabled => importEnabled || exportEnabled;

  bool isEnabled(HealthSyncDirection direction) => switch (direction) {
    HealthSyncDirection.import => importEnabled,
    HealthSyncDirection.export => exportEnabled,
  };

  HealthSyncToggle withDirection(HealthSyncDirection direction, bool enabled) {
    return switch (direction) {
      HealthSyncDirection.import => HealthSyncToggle(
        importEnabled: enabled,
        exportEnabled: exportEnabled,
      ),
      HealthSyncDirection.export => HealthSyncToggle(
        importEnabled: importEnabled,
        exportEnabled: enabled,
      ),
    };
  }

  Map<String, Object?> toJson() => {
    'import': importEnabled,
    'export': exportEnabled,
  };

  static HealthSyncToggle fromJson(Map<String, Object?> json) =>
      HealthSyncToggle(
        importEnabled: json['import'] == true,
        exportEnabled: json['export'] == true,
      );

  @override
  List<Object?> get props => [importEnabled, exportEnabled];
}

class HealthSyncPreferencesRepository {
  HealthSyncPreferencesRepository(this._store);

  final HealthSyncStateStore _store;

  Future<Result<Map<String, HealthSyncToggle>>> load({
    required String profileId,
    required HealthPlatform platform,
  }) async {
    final raw = await _store.read(
      HealthSyncKeys.preferences(profileId, platform),
    );
    switch (raw) {
      case Failure<String?>(:final error):
        return Failure(error);
      case Success<String?>(:final value):
        if (value == null) return const Success({});
        try {
          final decoded = jsonDecode(value) as Map<String, Object?>;
          return Success({
            for (final entry in decoded.entries)
              entry.key: HealthSyncToggle.fromJson(
                entry.value as Map<String, Object?>,
              ),
          });
        } catch (error) {
          return Failure(
            StorageFailure(
              'Health sync preferences are unreadable: $error',
              cause: error,
            ),
          );
        }
    }
  }

  Future<Result<void>> setDirection({
    required String profileId,
    required HealthPlatform platform,
    required String platformKey,
    required HealthSyncDirection direction,
    required bool enabled,
  }) => setDirectionForKeys(
    profileId: profileId,
    platform: platform,
    platformKeys: [platformKey],
    direction: direction,
    enabled: enabled,
  );

  Future<Result<void>> setDirectionForKeys({
    required String profileId,
    required HealthPlatform platform,
    required Iterable<String> platformKeys,
    required HealthSyncDirection direction,
    required bool enabled,
  }) async {
    final keys = platformKeys.toList(growable: false);
    if (keys.isEmpty) return const Success(null);
    final loaded = await load(profileId: profileId, platform: platform);
    if (loaded is Failure<Map<String, HealthSyncToggle>>) {
      return Failure(loaded.error);
    }
    final current = (loaded as Success<Map<String, HealthSyncToggle>>).value;
    final updated = Map<String, HealthSyncToggle>.of(current);
    for (final key in keys) {
      updated[key] = (updated[key] ?? HealthSyncToggle.off).withDirection(
        direction,
        enabled,
      );
    }
    return _store.write(
      HealthSyncKeys.preferences(profileId, platform),
      jsonEncode({
        for (final entry in updated.entries) entry.key: entry.value.toJson(),
      }),
    );
  }

  Future<Result<HealthSyncBackfill>> loadBackfill({
    required String profileId,
    required HealthPlatform platform,
  }) async {
    final raw = await _store.read(HealthSyncKeys.backfill(profileId, platform));
    switch (raw) {
      case Failure<String?>(:final error):
        return Failure(error);
      case Success<String?>(:final value):
        if (value == null) {
          return const Success(HealthSyncBackfill.earliestReport());
        }
        try {
          return Success(
            HealthSyncBackfill.fromJson(
              jsonDecode(value) as Map<String, Object?>,
            ),
          );
        } catch (error) {
          return Failure(
            StorageFailure(
              'Health sync backfill preference is unreadable: $error',
              cause: error,
            ),
          );
        }
    }
  }

  Future<Result<void>> setBackfill({
    required String profileId,
    required HealthPlatform platform,
    required HealthSyncBackfill backfill,
  }) => _store.write(
    HealthSyncKeys.backfill(profileId, platform),
    jsonEncode(backfill.toJson()),
  );
}
