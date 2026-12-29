import 'package:equatable/equatable.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/utils/result.dart';

class HealthSyncTypeStatus extends Equatable {
  const HealthSyncTypeStatus({
    required this.platformKey,
    required this.label,
    required this.supportsExport,
    required this.importEnabled,
    required this.exportEnabled,
    required this.readGranted,
    required this.writeGranted,
    this.lastImportStatus,
    this.lastExportStatus,
    this.lastImportFoundNothing = false,
  });

  final String platformKey;
  final String label;
  final bool supportsExport;
  final bool importEnabled;
  final bool exportEnabled;
  final bool readGranted;
  final bool writeGranted;
  final HealthSyncStepStatus? lastImportStatus;
  final HealthSyncStepStatus? lastExportStatus;
  final bool lastImportFoundNothing;

  @override
  List<Object?> get props => [
    platformKey,
    label,
    supportsExport,
    importEnabled,
    exportEnabled,
    readGranted,
    writeGranted,
    lastImportStatus,
    lastExportStatus,
    lastImportFoundNothing,
  ];
}

class HealthSyncClinicalHookStatus extends Equatable {
  const HealthSyncClinicalHookStatus({
    required this.id,
    required this.label,
    required this.importEnabled,
    this.lastStatus,
  });

  final String id;
  final String label;
  final bool importEnabled;
  final HealthSyncStepStatus? lastStatus;

  @override
  List<Object?> get props => [id, label, importEnabled, lastStatus];
}

class HealthSyncPlatformState extends Equatable {
  const HealthSyncPlatformState({
    required this.profileId,
    required this.platform,
    required this.availability,
    required this.types,
    this.clinicalHooks = const [],
    this.lastSummary,
    this.lastReport,
    this.backfill = const HealthSyncBackfill.earliestReport(),
    this.earliestReportDate,
    this.resolvedBackfillSince,
  });

  final String profileId;
  final HealthPlatform platform;
  final HealthPlatformAvailability availability;
  final List<HealthSyncTypeStatus> types;
  final List<HealthSyncClinicalHookStatus> clinicalHooks;
  final HealthSyncSummary? lastSummary;
  final HealthSyncReport? lastReport;
  final HealthSyncBackfill backfill;
  final DateTime? earliestReportDate;
  final DateTime? resolvedBackfillSince;

  bool get hasEnabledTypes =>
      types.any((t) => t.importEnabled || t.exportEnabled) ||
      clinicalHooks.any((h) => h.importEnabled);

  List<HealthSyncTypeStatus> get exportableTypes =>
      types.where((t) => t.supportsExport).toList(growable: false);

  int get enabledImportCount => types.where((t) => t.importEnabled).length;

  int get enabledExportCount =>
      types.where((t) => t.supportsExport && t.exportEnabled).length;

  bool get allImportsEnabled =>
      types.isNotEmpty && types.every((t) => t.importEnabled);

  bool get allExportsEnabled {
    final exportable = exportableTypes;
    return exportable.isNotEmpty && exportable.every((t) => t.exportEnabled);
  }

  HealthPermissionSet get missingPermissions {
    final read = <String>{};
    final write = <String>{};
    for (final type in types) {
      if (type.importEnabled && !type.readGranted) {
        read.add(type.platformKey);
      }
      if (type.exportEnabled && type.supportsExport && !type.writeGranted) {
        write.add(type.platformKey);
      }
    }
    return HealthPermissionSet(read: read, write: write);
  }

  @override
  List<Object?> get props => [
    profileId,
    platform,
    availability,
    types,
    clinicalHooks,
    lastSummary,
    lastReport,
    backfill,
    earliestReportDate,
    resolvedBackfillSince,
  ];
}

class HealthSyncService {
  HealthSyncService({
    required this.adapter,
    required this.registry,
    required this.preferences,
    required this.orchestrator,
  });

  final HealthPlatformAdapter adapter;
  final HealthDataTypeRegistry registry;
  final HealthSyncPreferencesRepository preferences;
  final HealthSyncOrchestrator orchestrator;

  Future<Result<HealthSyncPlatformState>> loadState({
    required String profileId,
    HealthSyncReport? lastReport,
  }) async {
    final platform = adapter.platform;

    final availabilityResult = await adapter.checkAvailability();
    if (availabilityResult is Failure<HealthPlatformAvailability>) {
      return Failure(availabilityResult.error);
    }
    final availability =
        (availabilityResult as Success<HealthPlatformAvailability>).value;

    final prefsResult = await preferences.load(
      profileId: profileId,
      platform: platform,
    );
    if (prefsResult is Failure<Map<String, HealthSyncToggle>>) {
      return Failure(prefsResult.error);
    }
    final toggles =
        (prefsResult as Success<Map<String, HealthSyncToggle>>).value;

    final summaryResult = await orchestrator.lastSummary(
      profileId: profileId,
      platform: platform,
    );
    if (summaryResult is Failure<HealthSyncSummary?>) {
      return Failure(summaryResult.error);
    }
    final lastSummary = (summaryResult as Success<HealthSyncSummary?>).value;

    final backfillResult = await preferences.loadBackfill(
      profileId: profileId,
      platform: platform,
    );
    if (backfillResult is Failure<HealthSyncBackfill>) {
      return Failure(backfillResult.error);
    }
    final backfill = (backfillResult as Success<HealthSyncBackfill>).value;

    final earliestResult = await orchestrator.earliestReportDate(profileId);
    if (earliestResult is Failure<DateTime?>) {
      return Failure(earliestResult.error);
    }
    final earliestReportDate = (earliestResult as Success<DateTime?>).value;

    final sinceResult = await orchestrator.resolveBackfillSince(
      profileId: profileId,
      platform: platform,
      backfill: backfill,
    );
    if (sinceResult is Failure<DateTime>) {
      return Failure(sinceResult.error);
    }
    final resolvedBackfillSince = (sinceResult as Success<DateTime>).value;

    final keys = registry.platformKeysFor(platform);
    var grants = HealthPermissionSet.none;
    if (availability.isAvailable && keys.isNotEmpty) {
      final exportableKeys = {
        for (final key in keys)
          if (registry.keySupportsExport(platform, key)) key,
      };
      final grantedResult = await adapter.grantedPermissions(
        HealthPermissionSet(read: keys.toSet(), write: exportableKeys),
      );
      if (grantedResult is Failure<HealthPermissionSet>) {
        return Failure(grantedResult.error);
      }
      grants = (grantedResult as Success<HealthPermissionSet>).value;
    }

    final typeStatuses = <HealthSyncTypeStatus>[];
    for (final key in keys) {
      final supportsExport = registry.keySupportsExport(platform, key);
      final toggle = toggles[key] ?? HealthSyncToggle.off;
      final importStep = lastReport?.stepFor(key, HealthSyncDirection.import);
      typeStatuses.add(
        HealthSyncTypeStatus(
          platformKey: key,
          label: registry.labelForKey(platform, key),
          supportsExport: supportsExport,
          importEnabled: toggle.importEnabled,
          exportEnabled: supportsExport && toggle.exportEnabled,
          readGranted: grants.read.contains(key),
          writeGranted: supportsExport && grants.write.contains(key),
          lastImportStatus: importStep?.status,
          lastExportStatus: lastReport
              ?.stepFor(key, HealthSyncDirection.export)
              ?.status,
          lastImportFoundNothing:
              importStep?.status == HealthSyncStepStatus.synced &&
              importStep!.imported +
                      importStep.updated +
                      importStep.duplicatesSkipped +
                      importStep.echoesSkipped +
                      importStep.deleted ==
                  0,
        ),
      );
    }

    final hookStatuses = <HealthSyncClinicalHookStatus>[
      for (final hook in adapter.clinicalHooks)
        HealthSyncClinicalHookStatus(
          id: hook.id,
          label: _clinicalHookLabel(hook.id),
          importEnabled: toggles[hook.id]?.importEnabled ?? false,
          lastStatus: lastReport
              ?.stepFor(hook.id, HealthSyncDirection.import)
              ?.status,
        ),
    ];

    return Success(
      HealthSyncPlatformState(
        profileId: profileId,
        platform: platform,
        availability: availability,
        types: typeStatuses,
        clinicalHooks: hookStatuses,
        lastSummary: lastSummary,
        lastReport: lastReport,
        backfill: backfill,
        earliestReportDate: earliestReportDate,
        resolvedBackfillSince: resolvedBackfillSince,
      ),
    );
  }

  Future<Result<HealthSyncPlatformState>> setBackfill({
    required String profileId,
    required HealthSyncBackfill backfill,
  }) async {
    final saved = await preferences.setBackfill(
      profileId: profileId,
      platform: adapter.platform,
      backfill: backfill,
    );
    if (saved is Failure<void>) {
      return Failure(saved.error);
    }
    return loadState(profileId: profileId);
  }

  Future<Result<HealthSyncPlatformState>> setDirection({
    required String profileId,
    required String platformKey,
    required HealthSyncDirection direction,
    required bool enabled,
  }) async {
    final saved = await preferences.setDirection(
      profileId: profileId,
      platform: adapter.platform,
      platformKey: platformKey,
      direction: direction,
      enabled: enabled,
    );
    if (saved is Failure<void>) {
      return Failure(saved.error);
    }

    final isRegistryKey = registry
        .platformKeysFor(adapter.platform)
        .contains(platformKey);
    if (enabled && isRegistryKey) {
      final availabilityResult = await adapter.checkAvailability();
      if (availabilityResult is Success<HealthPlatformAvailability> &&
          availabilityResult.value.isAvailable) {
        final requested = switch (direction) {
          HealthSyncDirection.import => HealthPermissionSet(
            read: {platformKey},
          ),
          HealthSyncDirection.export => HealthPermissionSet(
            write: {platformKey},
          ),
        };
        final permissionResult = await adapter.requestPermissions(requested);
        if (permissionResult is Failure<HealthPermissionSet>) {
          return Failure(permissionResult.error);
        }
        final granted =
            (permissionResult as Success<HealthPermissionSet>).value;
        final allowed = switch (direction) {
          HealthSyncDirection.import => granted.read.contains(platformKey),
          HealthSyncDirection.export => granted.write.contains(platformKey),
        };
        if (!allowed) {
          final reverted = await preferences.setDirection(
            profileId: profileId,
            platform: adapter.platform,
            platformKey: platformKey,
            direction: direction,
            enabled: false,
          );
          if (reverted is Failure<void>) {
            return Failure(reverted.error);
          }
        }
      }
    }

    return loadState(profileId: profileId);
  }

  Future<Result<HealthSyncPlatformState>> setAllDirection({
    required String profileId,
    required HealthSyncDirection direction,
    required bool enabled,
  }) async {
    final platform = adapter.platform;
    final allKeys = registry.platformKeysFor(platform);
    final targetKeys = switch (direction) {
      HealthSyncDirection.import => allKeys,
      HealthSyncDirection.export => [
        for (final key in allKeys)
          if (registry.keySupportsExport(platform, key)) key,
      ],
    };
    if (targetKeys.isEmpty) {
      return loadState(profileId: profileId);
    }

    if (!enabled) {
      final saved = await preferences.setDirectionForKeys(
        profileId: profileId,
        platform: platform,
        platformKeys: targetKeys,
        direction: direction,
        enabled: false,
      );
      if (saved is Failure<void>) {
        return Failure(saved.error);
      }
      return loadState(profileId: profileId);
    }

    final currentResult = await preferences.load(
      profileId: profileId,
      platform: platform,
    );
    if (currentResult is Failure<Map<String, HealthSyncToggle>>) {
      return Failure(currentResult.error);
    }
    final currentToggles =
        (currentResult as Success<Map<String, HealthSyncToggle>>).value;
    final newlyEnabledKeys = [
      for (final key in targetKeys)
        if (!(currentToggles[key]?.isEnabled(direction) ?? false)) key,
    ];

    final saved = await preferences.setDirectionForKeys(
      profileId: profileId,
      platform: platform,
      platformKeys: targetKeys,
      direction: direction,
      enabled: true,
    );
    if (saved is Failure<void>) {
      return Failure(saved.error);
    }

    final availabilityResult = await adapter.checkAvailability();
    if (availabilityResult is Success<HealthPlatformAvailability> &&
        availabilityResult.value.isAvailable) {
      final grantedCheck = await adapter.grantedPermissions(
        _permissionSetFor(direction, targetKeys.toSet()),
      );
      if (grantedCheck is Failure<HealthPermissionSet>) {
        return Failure(grantedCheck.error);
      }
      final alreadyGranted = _keysForDirection(
        (grantedCheck as Success<HealthPermissionSet>).value,
        direction,
      );
      final missingKeys = [
        for (final key in targetKeys)
          if (!alreadyGranted.contains(key)) key,
      ];
      if (missingKeys.isNotEmpty) {
        final permissionResult = await adapter.requestPermissions(
          _permissionSetFor(direction, missingKeys.toSet()),
        );
        if (permissionResult is Failure<HealthPermissionSet>) {
          return Failure(permissionResult.error);
        }
        final newlyGranted = _keysForDirection(
          (permissionResult as Success<HealthPermissionSet>).value,
          direction,
        );
        final effectiveGranted = {...alreadyGranted, ...newlyGranted};
        // Only revert keys newly enabled by this action so previously opted-in
        // types with revoked permissions stay enabled for retry.
        final refused = [
          for (final key in newlyEnabledKeys)
            if (!effectiveGranted.contains(key)) key,
        ];
        if (refused.isNotEmpty) {
          final reverted = await preferences.setDirectionForKeys(
            profileId: profileId,
            platform: platform,
            platformKeys: refused,
            direction: direction,
            enabled: false,
          );
          if (reverted is Failure<void>) {
            return Failure(reverted.error);
          }
        }
      }
    }

    return loadState(profileId: profileId);
  }

  static HealthPermissionSet _permissionSetFor(
    HealthSyncDirection direction,
    Set<String> keys,
  ) => switch (direction) {
    HealthSyncDirection.import => HealthPermissionSet(read: keys),
    HealthSyncDirection.export => HealthPermissionSet(write: keys),
  };

  static Set<String> _keysForDirection(
    HealthPermissionSet set,
    HealthSyncDirection direction,
  ) => switch (direction) {
    HealthSyncDirection.import => set.read,
    HealthSyncDirection.export => set.write,
  };

  Future<Result<HealthSyncPlatformState>> requestMissingPermissions({
    required String profileId,
  }) async {
    final currentResult = await loadState(profileId: profileId);
    if (currentResult is Failure<HealthSyncPlatformState>) {
      return currentResult;
    }
    final current = (currentResult as Success<HealthSyncPlatformState>).value;
    final missing = current.missingPermissions;
    if (current.availability.isAvailable &&
        (missing.read.isNotEmpty || missing.write.isNotEmpty)) {
      final requestResult = await adapter.requestPermissions(missing);
      if (requestResult is Failure<HealthPermissionSet>) {
        return Failure(requestResult.error);
      }
    }
    return loadState(profileId: profileId, lastReport: current.lastReport);
  }

  Future<Result<HealthSyncPlatformState>> syncNow({
    required String profileId,
  }) async {
    final syncResult = await orchestrator.sync(
      adapter: adapter,
      profileId: profileId,
    );
    if (syncResult is Failure<HealthSyncReport>) {
      return Failure(syncResult.error);
    }
    final report = (syncResult as Success<HealthSyncReport>).value;
    return loadState(profileId: profileId, lastReport: report);
  }

  static String _clinicalHookLabel(String hookId) =>
      formatClinicalHookLabel(hookId);
}

String formatClinicalHookLabel(String hookId, {String? fallback}) {
  return switch (hookId) {
    'health_connect.medical_records' => 'Clinical Medical Records',
    'healthkit.clinical_records' => 'Apple Health Clinical Records',
    _ => fallback ?? hookId,
  };
}
