import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/health_sync/health_data_type.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_record_deduplicator.dart';
import 'package:phr/core/health_sync/health_record_mapper.dart';
import 'package:phr/core/health_sync/health_sync_models.dart';
import 'package:phr/core/health_sync/health_sync_preferences.dart';
import 'package:phr/core/health_sync/health_sync_state_store.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';

class HealthSyncOrchestrator {
  HealthSyncOrchestrator({
    required this._registry,
    required this._repository,
    required this._store,
    required this._preferences,
    required this._normalizer,
    this._mapper = const HealthRecordMapper(),
    this._deduplicator = const HealthRecordDeduplicator(),
    DateTime Function()? clock,
    this.initialBackfill = const Duration(days: 365),
    this.maxPagesPerStep = 200,
  }) : _clock = clock ?? DateTime.now;

  final HealthDataTypeRegistry _registry;
  final FhirRecordRepository _repository;
  final HealthSyncStateStore _store;
  final HealthSyncPreferencesRepository _preferences;
  final MetricNormalizer _normalizer;
  final HealthRecordMapper _mapper;
  final HealthRecordDeduplicator _deduplicator;
  final DateTime Function() _clock;
  final Duration initialBackfill;
  final int maxPagesPerStep;
  Future<void>? _running;

  Future<Result<HealthSyncSummary?>> lastSummary({
    required String profileId,
    required HealthPlatform platform,
  }) async {
    final raw = await _store.read(
      HealthSyncKeys.lastReport(profileId, platform),
    );
    switch (raw) {
      case Failure<String?>(:final error):
        return Failure(error);
      case Success<String?>(:final value):
        if (value == null) return const Success(null);
        try {
          return Success(
            HealthSyncSummary.fromJson(
              jsonDecode(value) as Map<String, Object?>,
            ),
          );
        } catch (_) {
          return const Success(null);
        }
    }
  }

  Future<Result<DateTime?>> earliestReportDate(String profileId) async {
    final reports = await _repository.listReportsForProfile(profileId);
    switch (reports) {
      case Failure<List<FhirDiagnosticReport>>(:final error):
        return Failure(error);
      case Success<List<FhirDiagnosticReport>>(:final value):
        if (value.isEmpty) return const Success(null);
        var earliest = value.first.effectiveDateTime.toUtc();
        for (final report in value.skip(1)) {
          final date = report.effectiveDateTime.toUtc();
          if (date.isBefore(earliest)) earliest = date;
        }
        return Success(earliest);
    }
  }

  Future<Result<DateTime>> resolveBackfillSince({
    required String profileId,
    required HealthPlatform platform,
    HealthSyncBackfill? backfill,
  }) async {
    HealthSyncBackfill effectiveBackfill;
    if (backfill != null) {
      effectiveBackfill = backfill;
    } else {
      final loaded = await _preferences.loadBackfill(
        profileId: profileId,
        platform: platform,
      );
      if (loaded is Failure<HealthSyncBackfill>) return Failure(loaded.error);
      effectiveBackfill = (loaded as Success<HealthSyncBackfill>).value;
    }

    final now = _clock().toUtc();
    return switch (effectiveBackfill.mode) {
      HealthSyncBackfillMode.earliestReport => () async {
        final earliest = await earliestReportDate(profileId);
        if (earliest is Failure<DateTime?>) {
          return Failure<DateTime>(earliest.error);
        }
        final date = (earliest as Success<DateTime?>).value;
        if (date != null && date.isBefore(now)) {
          return Success(date);
        }
        return Success(now.subtract(initialBackfill));
      }(),
      HealthSyncBackfillMode.days90 => Success(
        now.subtract(const Duration(days: 90)),
      ),
      HealthSyncBackfillMode.oneYear => Success(
        now.subtract(const Duration(days: 365)),
      ),
      HealthSyncBackfillMode.twoYears => Success(
        now.subtract(const Duration(days: 730)),
      ),
      HealthSyncBackfillMode.allAvailable => Success(
        DateTime.utc(2000, 1, 1).isBefore(now)
            ? DateTime.utc(2000, 1, 1)
            : now.subtract(initialBackfill),
      ),
      HealthSyncBackfillMode.customDate => Success(
        effectiveBackfill.customSince != null &&
                effectiveBackfill.customSince!.toUtc().isBefore(now)
            ? effectiveBackfill.customSince!.toUtc()
            : now.subtract(const Duration(days: 1)),
      ),
    };
  }

  /// Syncs every enabled type of [adapter]'s platform for [profileId]. Runs
  /// after any sync or copy deletion already in progress.
  Future<Result<HealthSyncReport>> sync({
    required HealthPlatformAdapter adapter,
    required String profileId,
  }) => _serialized(() => _sync(adapter: adapter, profileId: profileId));

  Future<Result<HealthSyncReport>> _sync({
    required HealthPlatformAdapter adapter,
    required String profileId,
  }) async {
    final startedAt = _clock();
    final platform = adapter.platform;

    final availability = await adapter.checkAvailability();
    if (availability is Failure<HealthPlatformAvailability>) {
      return Failure(availability.error);
    }
    final availabilityValue =
        (availability as Success<HealthPlatformAvailability>).value;
    if (!availabilityValue.isAvailable) {
      return Success(
        HealthSyncReport(
          profileId: profileId,
          platform: platform,
          availability: availabilityValue,
          startedAt: startedAt,
          finishedAt: _clock(),
        ),
      );
    }

    final prefsResult = await _preferences.load(
      profileId: profileId,
      platform: platform,
    );
    if (prefsResult is Failure<Map<String, HealthSyncToggle>>) {
      return Failure(prefsResult.error);
    }
    final toggles =
        (prefsResult as Success<Map<String, HealthSyncToggle>>).value;

    for (final key in _registry.platformKeysFor(platform)) {
      final retried = await _retryPendingDeletes(adapter, profileId, key);
      if (retried is Failure<void>) return Failure(retried.error);
    }

    final importKeys = <String>[];
    final exportKeys = <String>[];
    for (final key in _registry.platformKeysFor(platform)) {
      final toggle = toggles[key];
      if (toggle == null) continue;
      if (toggle.importEnabled) importKeys.add(key);
      if (toggle.exportEnabled && _registry.keySupportsExport(platform, key)) {
        exportKeys.add(key);
      }
    }
    final hooks = [
      for (final hook in adapter.clinicalHooks)
        if (toggles[hook.id]?.importEnabled ?? false) hook,
    ];

    final steps = <HealthSyncStepReport>[];
    if (importKeys.isNotEmpty || exportKeys.isNotEmpty) {
      final granted = await adapter.grantedPermissions(
        HealthPermissionSet(
          read: importKeys.toSet(),
          write: exportKeys.toSet(),
        ),
      );
      if (granted is Failure<HealthPermissionSet>) {
        return Failure(granted.error);
      }
      final grants = (granted as Success<HealthPermissionSet>).value;

      if (importKeys.isNotEmpty) {
        final sinceResult = await resolveBackfillSince(
          profileId: profileId,
          platform: platform,
        );
        if (sinceResult is Failure<DateTime>) {
          return Failure(sinceResult.error);
        }
        final since = (sinceResult as Success<DateTime>).value;
        for (final key in importKeys) {
          steps.add(
            grants.read.contains(key)
                ? await _importKey(adapter, profileId, key, since: since)
                : _permissionRequired(key, HealthSyncDirection.import),
          );
        }
      }
      for (final key in exportKeys) {
        steps.add(
          grants.write.contains(key)
              ? await _exportKey(adapter, profileId, key)
              : _permissionRequired(key, HealthSyncDirection.export),
        );
      }
    }
    for (final hook in hooks) {
      steps.add(await _importClinical(adapter, hook, profileId));
    }

    final report = HealthSyncReport(
      profileId: profileId,
      platform: platform,
      availability: availabilityValue,
      startedAt: startedAt,
      finishedAt: _clock(),
      steps: steps,
    );
    final persisted = await _store.write(
      HealthSyncKeys.lastReport(profileId, platform),
      jsonEncode(HealthSyncSummary.fromReport(report).toJson()),
    );
    if (persisted is Failure<void>) return Failure(persisted.error);
    return Success(report);
  }

  HealthSyncStepReport _permissionRequired(
    String key,
    HealthSyncDirection direction,
  ) {
    return HealthSyncStepReport(
      platformKey: key,
      direction: direction,
      status: HealthSyncStepStatus.permissionRequired,
      failure: const AuthFailure(
        'Permission has not been granted.',
        code: AppFailureCode.healthPermissionNotGranted,
      ),
    );
  }

  HealthSyncStepReport _failed(
    String key,
    HealthSyncDirection direction,
    AppFailure failure, {
    _IngestCounts counts = const _IngestCounts(),
  }) {
    return HealthSyncStepReport(
      platformKey: key,
      direction: direction,
      status: failure is AuthFailure
          ? HealthSyncStepStatus.permissionRequired
          : HealthSyncStepStatus.failed,
      imported: counts.imported,
      updated: counts.updated,
      duplicatesSkipped: counts.duplicates,
      echoesSkipped: counts.echoes,
      deleted: counts.deleted,
      failure: failure,
    );
  }

  Future<HealthSyncStepReport> _importKey(
    HealthPlatformAdapter adapter,
    String profileId,
    String key, {
    required DateTime since,
  }) async {
    final platform = adapter.platform;
    final types = _registry.typesForKey(platform, key);
    final typesById = {for (final type in types) type.id: type};
    final checkpointKey = HealthSyncKeys.checkpoint(profileId, platform, key);
    final backfillSinceKey = HealthSyncKeys.backfillSince(
      profileId,
      platform,
      key,
    );

    final stored = await _store.read(checkpointKey);
    if (stored is Failure<String?>) {
      return _failed(key, HealthSyncDirection.import, stored.error);
    }
    var checkpoint = (stored as Success<String?>).value;
    final storedSinceResult = await _store.read(backfillSinceKey);
    if (storedSinceResult is Failure<String?>) {
      return _failed(key, HealthSyncDirection.import, storedSinceResult.error);
    }
    final rawStoredSince = (storedSinceResult as Success<String?>).value;
    final storedSince = rawStoredSince != null
        ? DateTime.tryParse(rawStoredSince)?.toUtc()
        : null;
    if (checkpoint != null &&
        (storedSince == null || since.toUtc().isBefore(storedSince))) {
      checkpoint = null;
      final clearedCheckpoint = await _store.delete(checkpointKey);
      if (clearedCheckpoint is Failure<void>) {
        return _failed(
          key,
          HealthSyncDirection.import,
          clearedCheckpoint.error,
        );
      }
      final clearedSince = await _store.delete(backfillSinceKey);
      if (clearedSince is Failure<void>) {
        return _failed(key, HealthSyncDirection.import, clearedSince.error);
      }
    }
    var restarted = false;
    var counts = const _IngestCounts();

    final pendingLoaded = await _readPending(
      HealthSyncKeys.pendingDeletes(profileId, platform, key),
    );
    if (pendingLoaded is Failure<List<HealthRecord>>) {
      return _failed(key, HealthSyncDirection.import, pendingLoaded.error);
    }
    final pendingDeleteIds = {
      for (final record in (pendingLoaded as Success<List<HealthRecord>>).value)
        record.clientRecordId,
    };

    for (var page = 0; page < maxPagesPerStep; page++) {
      final read = await adapter.read(
        HealthReadRequest(
          platformKey: key,
          checkpoint: checkpoint,
          since: since.toUtc(),
        ),
      );
      if (read is Failure<HealthReadBatch>) {
        return _failed(
          key,
          HealthSyncDirection.import,
          read.error,
          counts: counts,
        );
      }
      final batch = (read as Success<HealthReadBatch>).value;

      if (batch.checkpointExpired) {
        if (restarted) {
          return _failed(
            key,
            HealthSyncDirection.import,
            const PlatformFailure(
              'Sync checkpoint kept expiring.',
              code: AppFailureCode.healthCheckpointExpired,
            ),
            counts: counts,
          );
        }
        restarted = true;
        checkpoint = null;
        final cleared = await _store.delete(checkpointKey);
        if (cleared is Failure<void>) {
          return _failed(key, HealthSyncDirection.import, cleared.error);
        }
        final clearedSince = await _store.delete(backfillSinceKey);
        if (clearedSince is Failure<void>) {
          return _failed(key, HealthSyncDirection.import, clearedSince.error);
        }
        continue;
      }

      final incoming = <_Incoming>[];
      for (final record in batch.records) {
        final type = typesById[record.typeId];
        if (type == null) continue;
        if (record.clientRecordId != null &&
            pendingDeleteIds.contains(record.clientRecordId)) {
          counts = counts.plus(const _IngestCounts(echoes: 1));
          continue;
        }
        incoming.add(
          _Incoming(
            observation: _mapper.toObservation(
              profileId: profileId,
              platform: platform,
              type: type,
              record: record,
            ),
            policy: type.dedup,
            clientRecordId: record.clientRecordId,
          ),
        );
      }

      final ingested = await _ingest(profileId, incoming);
      if (ingested is Failure<_IngestCounts>) {
        return _failed(
          key,
          HealthSyncDirection.import,
          ingested.error,
          counts: counts,
        );
      }
      counts = counts.plus((ingested as Success<_IngestCounts>).value);

      if (batch.deletedPlatformRecordIds.isNotEmpty) {
        final ids = [
          for (final rawId in batch.deletedPlatformRecordIds)
            for (final type in types)
              HealthRecordMapper.observationId(
                profileId: profileId,
                platform: platform,
                typeId: type.id,
                platformRecordId: rawId,
              ),
        ];
        final removed = await _repository.deleteStandaloneObservations(
          profileId: profileId,
          observationIds: ids,
        );
        if (removed is Failure<int>) {
          return _failed(
            key,
            HealthSyncDirection.import,
            removed.error,
            counts: counts,
          );
        }
        counts = counts.plus(
          _IngestCounts(deleted: (removed as Success<int>).value),
        );
      }

      final next = batch.nextCheckpoint;
      if (next != null) {
        final startingFresh = checkpoint == null;
        final saved = await _store.write(checkpointKey, next);
        if (saved is Failure<void>) {
          return _failed(
            key,
            HealthSyncDirection.import,
            saved.error,
            counts: counts,
          );
        }
        if (startingFresh) {
          final savedSince = await _store.write(
            backfillSinceKey,
            since.toUtc().toIso8601String(),
          );
          if (savedSince is Failure<void>) {
            return _failed(
              key,
              HealthSyncDirection.import,
              savedSince.error,
              counts: counts,
            );
          }
        }
        checkpoint = next;
      }
      if (!batch.hasMore) break;
    }

    return HealthSyncStepReport(
      platformKey: key,
      direction: HealthSyncDirection.import,
      status: HealthSyncStepStatus.synced,
      imported: counts.imported,
      updated: counts.updated,
      duplicatesSkipped: counts.duplicates,
      echoesSkipped: counts.echoes,
      deleted: counts.deleted,
    );
  }

  Future<HealthSyncStepReport> _importClinical(
    HealthPlatformAdapter adapter,
    HealthClinicalHook hook,
    String profileId,
  ) async {
    final checkpointKey = HealthSyncKeys.clinicalCheckpoint(
      profileId,
      adapter.platform,
      hook.id,
    );
    final stored = await _store.read(checkpointKey);
    if (stored is Failure<String?>) {
      return _failed(hook.id, HealthSyncDirection.import, stored.error);
    }
    final fetched = await hook.fetch(
      profileId: profileId,
      checkpoint: (stored as Success<String?>).value,
    );
    if (fetched is Failure<HealthClinicalBatch>) {
      return _failed(hook.id, HealthSyncDirection.import, fetched.error);
    }
    final batch = (fetched as Success<HealthClinicalBatch>).value;
    final ingested = await _ingest(profileId, [
      for (final observation in batch.observations)
        _Incoming(observation: observation, policy: const HealthDedupPolicy()),
    ]);
    if (ingested is Failure<_IngestCounts>) {
      return _failed(hook.id, HealthSyncDirection.import, ingested.error);
    }
    final counts = (ingested as Success<_IngestCounts>).value;
    final next = batch.nextCheckpoint;
    if (next != null) {
      final saved = await _store.write(checkpointKey, next);
      if (saved is Failure<void>) {
        return _failed(hook.id, HealthSyncDirection.import, saved.error);
      }
    }
    return HealthSyncStepReport(
      platformKey: hook.id,
      direction: HealthSyncDirection.import,
      status: HealthSyncStepStatus.synced,
      imported: counts.imported,
      updated: counts.updated,
      duplicatesSkipped: counts.duplicates,
      echoesSkipped: counts.echoes,
    );
  }

  Future<Result<_IngestCounts>> _ingest(
    String profileId,
    List<_Incoming> incoming,
  ) async {
    if (incoming.isEmpty) return const Success(_IngestCounts());

    final normalized = <_Incoming, NormalizedObservation>{
      for (final item in incoming)
        item: _normalizer.normalizeObservation(item.observation),
    };

    final windows = <String, ({DateTime from, DateTime to})>{};
    for (final item in incoming) {
      final code = normalized[item]!.canonicalCode;
      final time = item.observation.effectiveDateTime;
      final tolerance = item.policy.timeTolerance;
      final current = windows[code];
      final from = time.subtract(tolerance);
      final to = time.add(tolerance);
      windows[code] = current == null
          ? (from: from, to: to)
          : (
              from: from.isBefore(current.from) ? from : current.from,
              to: to.isAfter(current.to) ? to : current.to,
            );
    }

    final candidates = <String, List<ObservationSummary>>{};
    for (final entry in windows.entries) {
      final listed = await _repository.listObservationSummaries(
        profileId: profileId,
        canonicalCode: entry.key,
        from: entry.value.from,
        to: entry.value.to,
      );
      if (listed is Failure<List<ObservationSummary>>) {
        return Failure(listed.error);
      }
      candidates[entry.key] = [
        ...(listed as Success<List<ObservationSummary>>).value,
      ];
    }

    final ordered = [...incoming]
      ..sort(
        (a, b) => a.observation.effectiveDateTime.compareTo(
          b.observation.effectiveDateTime,
        ),
      );

    final toSave = <String, FhirObservation>{};
    var counts = const _IngestCounts();

    for (final item in ordered) {
      final observation = item.observation;
      final norm = normalized[item]!;
      final pool = candidates[norm.canonicalCode]!;
      final time = observation.effectiveDateTime;

      final sameId = pool.where((c) => c.id == observation.id).firstOrNull;
      if (sameId != null) {
        if (_isUnchanged(sameId, observation, norm)) continue;
        pool.remove(sameId);
        pool.add(_summaryFor(observation, norm));
        toSave[observation.id] = observation;
        counts = counts.plus(const _IngestCounts(updated: 1));
        continue;
      }

      if (item.clientRecordId != null &&
          pool.any((c) => c.id == item.clientRecordId)) {
        counts = counts.plus(const _IngestCounts(echoes: 1));
        continue;
      }

      final duplicate = pool.any(
        (existing) => _deduplicator.isDuplicate(
          policy: item.policy,
          time: time,
          normalizedValue: norm.normalizedValue,
          existing: existing,
        ),
      );
      if (duplicate) {
        counts = counts.plus(const _IngestCounts(duplicates: 1));
        continue;
      }

      pool.add(_summaryFor(observation, norm));
      toSave[observation.id] = observation;
      counts = counts.plus(const _IngestCounts(imported: 1));
    }

    if (toSave.isNotEmpty) {
      final saved = await _repository.saveStandaloneObservations(
        toSave.values.toList(),
      );
      if (saved is Failure<void>) return Failure(saved.error);
    }
    return Success(counts);
  }

  bool _isUnchanged(
    ObservationSummary existing,
    FhirObservation observation,
    NormalizedObservation normalized,
  ) {
    final existingValue = existing.normalizedValue;
    final value = normalized.normalizedValue;
    final sameValue = existingValue == null || value == null
        ? existingValue == value
        : (existingValue - value).abs() < 1e-9;
    return sameValue &&
        existing.effectiveDate.millisecondsSinceEpoch ==
            observation.effectiveDateTime.millisecondsSinceEpoch &&
        existing.sourceName == observation.provenance.sourceName;
  }

  ObservationSummary _summaryFor(
    FhirObservation observation,
    NormalizedObservation normalized,
  ) {
    return ObservationSummary(
      id: observation.id,
      profileId: observation.patientId,
      reportId: observation.reportId,
      canonicalCode: normalized.canonicalCode,
      effectiveDate: observation.effectiveDateTime,
      normalizedValue: normalized.normalizedValue,
      normalizedUnit: normalized.normalizedUnit,
      sourceType: observation.provenance.sourceType,
      sourceName: observation.provenance.sourceName,
    );
  }

  /// Counts how many of [observationIds] the app has written to [platform]
  /// for [profileId].
  Future<Result<int>> exportedCopyCount({
    required HealthPlatform platform,
    required String profileId,
    required Iterable<String> observationIds,
  }) async {
    final ids = observationIds.toSet();
    var count = 0;
    for (final key in _registry.platformKeysFor(platform)) {
      final ledger = await _readLedger(
        HealthSyncKeys.exportLedger(profileId, platform, key),
      );
      if (ledger is Failure<Set<String>>) return Failure(ledger.error);
      count += (ledger as Success<Set<String>>).value.intersection(ids).length;
    }
    return Success(count);
  }

  /// Deletes the platform copies the app wrote for [observations], which the
  /// caller has already removed locally. Copies the platform does not confirm
  /// as deleted go to the key's pending list, which [sync] retries before it
  /// imports.
  Future<Result<HealthCopyDeletion>> deleteExportedCopies({
    required HealthPlatformAdapter adapter,
    required String profileId,
    required List<ObservationSummary> observations,
  }) => _serialized(
    () => _deleteExportedCopies(
      adapter: adapter,
      profileId: profileId,
      observations: observations,
    ),
  );

  Future<Result<HealthCopyDeletion>> _deleteExportedCopies({
    required HealthPlatformAdapter adapter,
    required String profileId,
    required List<ObservationSummary> observations,
  }) async {
    final platform = adapter.platform;
    var deleted = 0;
    var queued = 0;
    for (final key in _registry.platformKeysFor(platform)) {
      final ledgerKey = HealthSyncKeys.exportLedger(profileId, platform, key);
      final loaded = await _readLedger(ledgerKey);
      if (loaded is Failure<Set<String>>) return Failure(loaded.error);
      final ledger = {...(loaded as Success<Set<String>>).value};
      final records = <HealthRecord>[
        for (final type in _registry.typesForKey(platform, key))
          for (final observation in observations)
            if (observation.canonicalCode == type.loincCode &&
                ledger.contains(observation.id))
              ?_mapper.toExportRecord(type: type, summary: observation),
      ];
      if (records.isEmpty) continue;

      final removed = await _deleteOnPlatform(adapter, key, records);
      final left = [
        for (final record in records)
          if (!removed.contains(record.clientRecordId)) record,
      ];
      if (left.isNotEmpty) {
        final pendingKey = HealthSyncKeys.pendingDeletes(
          profileId,
          platform,
          key,
        );
        final pending = await _readPending(pendingKey);
        if (pending is Failure<List<HealthRecord>>) {
          return Failure(pending.error);
        }
        final saved = await _writePending(pendingKey, [
          ...(pending as Success<List<HealthRecord>>).value,
          ...left,
        ]);
        if (saved is Failure<void>) return Failure(saved.error);
      }
      ledger.removeAll(records.map((record) => record.clientRecordId));
      final savedLedger = await _store.write(
        ledgerKey,
        jsonEncode([...ledger]),
      );
      if (savedLedger is Failure<void>) return Failure(savedLedger.error);
      deleted += records.length - left.length;
      queued += left.length;
    }
    return Success(HealthCopyDeletion(deleted: deleted, queued: queued));
  }

  /// Runs [body] after every earlier sync or copy deletion has finished, so a
  /// sync never exports or imports a result that is being deleted.
  Future<T> _serialized<T>(Future<T> Function() body) async {
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      return await body();
    } finally {
      _running = null;
      done.complete();
    }
  }

  Future<Result<void>> _retryPendingDeletes(
    HealthPlatformAdapter adapter,
    String profileId,
    String key,
  ) async {
    final pendingKey = HealthSyncKeys.pendingDeletes(
      profileId,
      adapter.platform,
      key,
    );
    final pending = await _readPending(pendingKey);
    if (pending is Failure<List<HealthRecord>>) return Failure(pending.error);
    final records = (pending as Success<List<HealthRecord>>).value;
    if (records.isEmpty) return const Success(null);
    final removed = await _deleteOnPlatform(adapter, key, records);
    if (removed.isEmpty) return const Success(null);
    return _writePending(pendingKey, [
      for (final record in records)
        if (!removed.contains(record.clientRecordId)) record,
    ]);
  }

  Future<Set<String>> _deleteOnPlatform(
    HealthPlatformAdapter adapter,
    String key,
    List<HealthRecord> records,
  ) async {
    final result = await adapter.delete(
      HealthDeleteRequest(platformKey: key, records: records),
    );
    return switch (result) {
      Success(:final value) => value.deletedClientRecordIds.toSet(),
      Failure() => const <String>{},
    };
  }

  Future<Result<Set<String>>> _readLedger(String ledgerKey) async {
    final stored = await _store.read(ledgerKey);
    if (stored is Failure<String?>) return Failure(stored.error);
    final raw = (stored as Success<String?>).value;
    if (raw == null) return const Success(<String>{});
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const Failure(
          StorageFailure('Stored export ledger has invalid format.'),
        );
      }
      return Success(decoded.whereType<String>().toSet());
    } catch (error) {
      return Failure(
        StorageFailure('Stored export ledger is corrupted JSON.', cause: error),
      );
    }
  }

  Future<Result<List<HealthRecord>>> _readPending(String pendingKey) async {
    final stored = await _store.read(pendingKey);
    if (stored is Failure<String?>) return Failure(stored.error);
    final raw = (stored as Success<String?>).value;
    if (raw == null) return const Success([]);
    try {
      final decoded = jsonDecode(raw) as List<Object?>;
      return Success([
        for (final item in decoded)
          HealthRecord.fromJson(Map<String, Object?>.from(item! as Map)),
      ]);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Stored pending health deletions are corrupted.',
          cause: error,
        ),
      );
    }
  }

  Future<Result<void>> _writePending(
    String pendingKey,
    List<HealthRecord> records,
  ) => records.isEmpty
      ? _store.delete(pendingKey)
      : _store.write(
          pendingKey,
          jsonEncode([for (final record in records) record.toJson()]),
        );

  Future<HealthSyncStepReport> _exportKey(
    HealthPlatformAdapter adapter,
    String profileId,
    String key,
  ) async {
    final platform = adapter.platform;
    final ledgerKey = HealthSyncKeys.exportLedger(profileId, platform, key);
    final loaded = await _readLedger(ledgerKey);
    if (loaded is Failure<Set<String>>) {
      return _failed(key, HealthSyncDirection.export, loaded.error);
    }
    final ledger = {...(loaded as Success<Set<String>>).value};

    final now = _clock();
    final pending = <HealthRecord>[];
    for (final type in _registry.typesForKey(platform, key)) {
      if (!type.supportsExport) continue;
      final listed = await _repository.listObservationSummaries(
        profileId: profileId,
        canonicalCode: type.loincCode,
        to: now,
      );
      if (listed is Failure<List<ObservationSummary>>) {
        return _failed(key, HealthSyncDirection.export, listed.error);
      }
      for (final summary
          in (listed as Success<List<ObservationSummary>>).value) {
        if (_isPlatformSourced(summary.sourceType)) continue;
        if (ledger.contains(summary.id)) continue;
        final record = _mapper.toExportRecord(type: type, summary: summary);
        if (record != null) pending.add(record);
      }
    }
    if (pending.isEmpty) {
      return HealthSyncStepReport(
        platformKey: key,
        direction: HealthSyncDirection.export,
        status: HealthSyncStepStatus.synced,
      );
    }

    final written = await adapter.write(
      HealthWriteRequest(platformKey: key, records: pending),
    );
    if (written is Failure<HealthWriteResult>) {
      return _failed(key, HealthSyncDirection.export, written.error);
    }
    final newlyWritten =
        (written as Success<HealthWriteResult>).value.writtenClientRecordIds;
    ledger.addAll(newlyWritten);
    final saved = await _store.write(ledgerKey, jsonEncode(ledger.toList()));
    if (saved is Failure<void>) {
      return _failed(key, HealthSyncDirection.export, saved.error);
    }
    return HealthSyncStepReport(
      platformKey: key,
      direction: HealthSyncDirection.export,
      status: HealthSyncStepStatus.synced,
      exported: newlyWritten.length,
    );
  }

  bool _isPlatformSourced(RecordSourceType type) =>
      type == RecordSourceType.healthConnect ||
      type == RecordSourceType.healthKit;
}

/// How many platform copies a report deletion removed now and how many wait
/// for the next sync.
class HealthCopyDeletion extends Equatable {
  const HealthCopyDeletion({this.deleted = 0, this.queued = 0});

  final int deleted;
  final int queued;

  @override
  List<Object?> get props => [deleted, queued];
}

class _Incoming {
  const _Incoming({
    required this.observation,
    required this.policy,
    this.clientRecordId,
  });

  final FhirObservation observation;
  final HealthDedupPolicy policy;
  final String? clientRecordId;
}

class _IngestCounts {
  const _IngestCounts({
    this.imported = 0,
    this.updated = 0,
    this.duplicates = 0,
    this.echoes = 0,
    this.deleted = 0,
  });

  final int imported;
  final int updated;
  final int duplicates;
  final int echoes;
  final int deleted;

  _IngestCounts plus(_IngestCounts other) => _IngestCounts(
    imported: imported + other.imported,
    updated: updated + other.updated,
    duplicates: duplicates + other.duplicates,
    echoes: echoes + other.echoes,
    deleted: deleted + other.deleted,
  );
}
