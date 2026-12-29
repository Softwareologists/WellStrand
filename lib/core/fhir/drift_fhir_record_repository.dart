import 'package:drift/drift.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';

class DriftFhirRecordRepository implements FhirRecordRepository {
  DriftFhirRecordRepository({
    required this._db,
    required this._payloadCodec,
    required this._normalizer,
  });

  final AppDatabase _db;
  final CompressedPayloadCodec _payloadCodec;
  final MetricNormalizer _normalizer;
  Future<void>? _backfillFuture;
  bool _rulesLoaded = false;

  static const String _backfillPendingKey =
      'observations_index_backfill_v2_pending';

  Future<void> _ensureBackfillCompleted() {
    return _backfillFuture ??= _runPendingBackfill();
  }

  /// Loads the saved test name match rules into the normalizer once, before
  /// the first observation is normalized or read.
  Future<void> _ensureRulesLoaded() async {
    if (_rulesLoaded) return;
    final loaded = await MatchRuleRepository(_db).listRules();
    if (loaded is Success<List<MatchRule>> && !_rulesLoaded) {
      _normalizer.matchRules.replaceAll(loaded.value);
      _rulesLoaded = true;
    }
  }

  Future<void> _runPendingBackfill() async {
    await _ensureRulesLoaded();
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_backfillPendingKey))).getSingleOrNull();
      if (row == null || row.value != 'true') return;
      final result = await reindexObservationsFromFhirBlobs();
      if (result is Failure<int>) {
        _backfillFuture = null;
      }
    } catch (_) {
      _backfillFuture = null;
    }
  }

  /// Re-normalizes stored observations and rewrites their index rows. With
  /// [normalizedLabel], only rows whose printed test name normalizes to it
  /// are rewritten, as after a test name match rule changes.
  Future<Result<int>> reindexObservationsFromFhirBlobs({
    String? normalizedLabel,
  }) async {
    await _ensureRulesLoaded();
    try {
      final rows = await _db.select(_db.observationsIndex).get();
      final updates = <(String, ObservationsIndexCompanion)>[];

      for (final row in rows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        final observation = FhirObservation.fromJson(
          (decoded as Success<Map<String, Object?>>).value,
        );
        if (normalizedLabel != null &&
            normalizeMetricLabel(observation.code.text ?? '') !=
                normalizedLabel) {
          continue;
        }
        final normalized = _normalizer.normalizeObservation(observation);
        final reEncoded = await _payloadCodec.encodeJson(
          normalized.observation.toJson(),
        );
        if (reEncoded is Failure<Uint8List>) {
          return Failure(reEncoded.error);
        }
        final blob = (reEncoded as Success<Uint8List>).value;
        final companion = ObservationsIndexCompanion(
          canonicalCode: Value(normalized.canonicalCode),
          displayName: Value(normalized.canonicalDisplayName),
          valueNumeric: Value(normalized.normalizedValue),
          valueText: Value(normalized.observation.valueString),
          unit: Value(normalized.normalizedUnit),
          originalValue: Value(normalized.originalValue),
          originalUnit: Value(normalized.originalUnit),
          normalizationStatus: Value(normalized.normalizationStatus.wireValue),
          refLow: Value(normalized.normalizedRefLow),
          refHigh: Value(normalized.normalizedRefHigh),
          interpretation: Value(normalized.interpretation?.code),
          specimen: Value(normalized.specimen?.wireValue),
          panelName: Value(normalized.sectionPanel),
          fhirPayload: Value(blob),
        );
        updates.add((row.id, companion));
      }

      await _db.transaction(() async {
        for (final (id, companion) in updates) {
          await (_db.update(
            _db.observationsIndex,
          )..where((o) => o.id.equals(id))).write(companion);
        }
        if (normalizedLabel == null) {
          await (_db.delete(
            _db.syncState,
          )..where((s) => s.key.equals(_backfillPendingKey))).go();
        }
      });

      return Success(updates.length);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to backfill observations index: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> savePatient(FhirPatient patient) async {
    final encoded = await _payloadCodec.encodeJson(patient.toJson());
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final payload = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      await _db
          .into(_db.profiles)
          .insertOnConflictUpdate(
            ProfilesCompanion.insert(
              id: patient.id,
              displayName: patient.displayName,
              birthDate: Value(patient.birthDate),
              fhirPayload: payload,
              createdAt: now,
              updatedAt: now,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save patient: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<FhirPatient?>> getPatient(String patientId) async {
    try {
      final row = await (_db.select(
        _db.profiles,
      )..where((p) => p.id.equals(patientId))).getSingleOrNull();
      if (row == null) return const Success(null);

      final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
      if (decoded is Failure<Map<String, Object?>>) {
        return Failure(decoded.error);
      }
      final json = (decoded as Success<Map<String, Object?>>).value;
      return Success(FhirPatient.fromJson(json));
    } catch (error) {
      return Failure(
        StorageFailure('Failed to load patient: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> saveDiagnosticReport({
    required FhirDiagnosticReport report,
    required List<FhirObservation> observations,
  }) async {
    await _ensureRulesLoaded();
    for (final obs in observations) {
      if (obs.patientId != report.patientId) {
        return Failure(
          ValidationFailure(
            'Observation ${obs.id} patientId (${obs.patientId}) '
            'does not match report patientId (${report.patientId}).',
          ),
        );
      }
    }

    final encodedReport = await _payloadCodec.encodeJson(report.toJson());
    if (encodedReport is Failure<Uint8List>) {
      return Failure(encodedReport.error);
    }
    final reportBlob = (encodedReport as Success<Uint8List>).value;

    final preparedObservations = <(_NormalizedRow, Uint8List)>[];
    for (final obs in observations) {
      final scoped = obs.reportId == report.id
          ? obs
          : FhirObservation(
              id: obs.id,
              patientId: obs.patientId,
              reportId: report.id,
              code: obs.code,
              effectiveDateTime: obs.effectiveDateTime,
              valueQuantity: obs.valueQuantity,
              valueString: obs.valueString,
              referenceRange: obs.referenceRange,
              interpretation: obs.interpretation,
              status: obs.status,
              category: obs.category,
              specimen: obs.specimen,
              sectionHeading: obs.sectionHeading,
              provenance: obs.provenance,
            );
      final normalized = _normalizer.normalizeObservation(scoped);
      final encodedObs = await _payloadCodec.encodeJson(
        normalized.observation.toJson(),
      );
      if (encodedObs is Failure<Uint8List>) {
        return Failure(encodedObs.error);
      }
      preparedObservations.add((
        _NormalizedRow(normalized),
        (encodedObs as Success<Uint8List>).value,
      ));
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await _db.transaction(() async {
        await _db
            .into(_db.reports)
            .insertOnConflictUpdate(
              ReportsCompanion.insert(
                id: report.id,
                profileId: report.patientId,
                title: report.title,
                reportDate: report.effectiveDateTime.millisecondsSinceEpoch,
                sourceType: report.provenance.sourceType.wireValue,
                sourceName: report.provenance.sourceName,
                attachmentSha256: Value(report.attachmentSha256),
                fhirPayload: reportBlob,
                createdAt: now,
                updatedAt: now,
              ),
            );

        final keptIds = {for (final obs in observations) obs.id};
        await (_db.delete(_db.observationsIndex)..where((o) {
              var predicate = o.reportId.equals(report.id);
              if (keptIds.isNotEmpty) {
                predicate &= o.id.isNotIn(keptIds);
              }
              return predicate;
            }))
            .go();

        for (final (item, blob) in preparedObservations) {
          await _db
              .into(_db.observationsIndex)
              .insertOnConflictUpdate(item.toCompanion(blob, now));
        }
      });
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save diagnostic report: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> saveStandaloneObservation(
    FhirObservation observation,
  ) async {
    await _ensureRulesLoaded();
    final normalized = _normalizer.normalizeObservation(observation);
    final encoded = await _payloadCodec.encodeJson(
      normalized.observation.toJson(),
    );
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final blob = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      await _db
          .into(_db.observationsIndex)
          .insertOnConflictUpdate(
            _NormalizedRow(normalized).toCompanion(blob, now),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save observation: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> saveStandaloneObservations(
    List<FhirObservation> observations,
  ) async {
    await _ensureRulesLoaded();
    final prepared = <(_NormalizedRow, Uint8List)>[];
    for (final observation in observations) {
      final normalized = _normalizer.normalizeObservation(observation);
      final encoded = await _payloadCodec.encodeJson(
        normalized.observation.toJson(),
      );
      if (encoded is Failure<Uint8List>) return Failure(encoded.error);
      prepared.add((
        _NormalizedRow(normalized),
        (encoded as Success<Uint8List>).value,
      ));
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await _db.transaction(() async {
        for (final (row, blob) in prepared) {
          await _db
              .into(_db.observationsIndex)
              .insertOnConflictUpdate(row.toCompanion(blob, now));
        }
      });
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save observations: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<ObservationSummary>>> listObservationSummaries({
    required String profileId,
    String? canonicalCode,
    RecordSourceType? sourceType,
    DateTime? from,
    DateTime? to,
  }) async {
    try {
      final rows =
          await (_db.select(_db.observationsIndex)
                ..where((o) {
                  var predicate = o.profileId.equals(profileId);
                  if (canonicalCode != null) {
                    predicate &= o.canonicalCode.equals(canonicalCode);
                  }
                  if (sourceType != null) {
                    predicate &= o.sourceType.equals(sourceType.wireValue);
                  }
                  if (from != null) {
                    predicate &= o.effectiveDate.isBiggerOrEqualValue(
                      from.millisecondsSinceEpoch,
                    );
                  }
                  if (to != null) {
                    predicate &= o.effectiveDate.isSmallerOrEqualValue(
                      to.millisecondsSinceEpoch,
                    );
                  }
                  return predicate;
                })
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();
      return Success([for (final row in rows) _summaryOf(row)]);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to list observation summaries: $error',
          cause: error,
        ),
      );
    }
  }

  ObservationSummary _summaryOf(ObservationsIndexData row) =>
      ObservationSummary(
        id: row.id,
        profileId: row.profileId,
        reportId: row.reportId,
        canonicalCode: row.canonicalCode,
        effectiveDate: DateTime.fromMillisecondsSinceEpoch(
          row.effectiveDate,
          isUtc: true,
        ),
        normalizedValue: row.valueNumeric,
        normalizedUnit: row.unit,
        sourceType: RecordSourceType.fromWire(row.sourceType),
        sourceName: row.sourceName,
      );

  @override
  Future<Result<DeletedReport>> deleteReport({
    required String profileId,
    required String reportId,
  }) async {
    try {
      final deleted = await _db.transaction(() async {
        final report =
            await (_db.select(_db.reports)..where(
                  (r) => r.id.equals(reportId) & r.profileId.equals(profileId),
                ))
                .getSingleOrNull();
        if (report == null) return null;
        final observations =
            await (_db.select(_db.observationsIndex)
                  ..where((o) => o.reportId.equals(reportId))
                  ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
                .get();
        await (_db.delete(
          _db.reports,
        )..where((r) => r.id.equals(reportId))).go();
        return DeletedReport(
          reportId: reportId,
          profileId: profileId,
          observations: [for (final row in observations) _summaryOf(row)],
          attachmentSha256: report.attachmentSha256,
        );
      });
      if (deleted == null) {
        return const Failure(
          StorageFailure(
            'Report not found.',
            code: AppFailureCode.reportNotFound,
          ),
        );
      }
      return Success(deleted);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete report: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<int>> deleteStandaloneObservations({
    required String profileId,
    required Iterable<String> observationIds,
  }) async {
    final ids = observationIds.toSet();
    if (ids.isEmpty) return const Success(0);
    try {
      var deleted = 0;
      final all = ids.toList();
      for (var start = 0; start < all.length; start += 500) {
        final chunk = all.skip(start).take(500).toList();
        deleted +=
            await (_db.delete(_db.observationsIndex)..where(
                  (o) =>
                      o.profileId.equals(profileId) &
                      o.id.isIn(chunk) &
                      o.reportId.isNull(),
                ))
                .go();
      }
      return Success(deleted);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete observations: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<FhirDiagnosticReport>>> listReportsForProfile(
    String profileId,
  ) async {
    try {
      final rows =
          await (_db.select(_db.reports)
                ..where((r) => r.profileId.equals(profileId))
                ..orderBy([(r) => OrderingTerm.desc(r.reportDate)]))
              .get();

      final reports = <FhirDiagnosticReport>[];
      for (final row in rows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        reports.add(
          FhirDiagnosticReport.fromJson(
            (decoded as Success<Map<String, Object?>>).value,
          ),
        );
      }
      return Success(reports);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to list reports: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<IndexedObservation>>> listObservationsForProfile(
    String profileId,
  ) async {
    try {
      await _ensureBackfillCompleted();
      final rows =
          await (_db.select(_db.observationsIndex)
                ..where((o) => o.profileId.equals(profileId))
                ..orderBy([(o) => OrderingTerm.desc(o.effectiveDate)]))
              .get();

      final items = <IndexedObservation>[];
      for (final row in rows) {
        final mapped = await _decodeIndexedObservation(row);
        if (mapped is Failure<IndexedObservation>) return Failure(mapped.error);
        items.add((mapped as Success<IndexedObservation>).value);
      }
      return Success(items);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to list observations: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<ProfileMetricOverview>>> listMetricSeriesOverviews(
    String profileId,
  ) async {
    try {
      await _ensureBackfillCompleted();
      final rows =
          await (_db.select(_db.observationsIndex)
                ..where((o) => o.profileId.equals(profileId))
                ..orderBy([
                  (o) => OrderingTerm.desc(o.effectiveDate),
                  (o) => OrderingTerm.desc(o.createdAt),
                ]))
              .get();

      final grouped = <String, _MetricSeriesAccumulator>{};
      for (final row in rows) {
        if (nonTrendMetricCodes.contains(row.canonicalCode)) continue;
        final plottable =
            ValueNormalizationStatus.fromWire(row.normalizationStatus) !=
            ValueNormalizationStatus.unconvertible;
        final existing = grouped[row.canonicalCode];
        if (existing == null) {
          grouped[row.canonicalCode] = _MetricSeriesAccumulator(
            latestRow: row,
            count: 1,
            latestIsPlottable: plottable,
          );
        } else {
          existing.count += 1;
          if (!existing.latestIsPlottable && plottable) {
            existing
              ..latestRow = row
              ..latestIsPlottable = true;
          }
        }
      }

      final overviews = grouped.values.map((entry) {
        final latest = entry.latestRow;
        return ProfileMetricOverview(
          canonicalCode: latest.canonicalCode,
          displayName: latest.displayName,
          latestValue: latest.valueNumeric,
          latestValueText: latest.valueText,
          unit: latest.unit,
          latestOriginalValue: latest.originalValue,
          latestOriginalUnit: latest.originalUnit,
          latestNormalizationStatus: ValueNormalizationStatus.fromWire(
            latest.normalizationStatus,
          ),
          interpretation: latest.interpretation != null
              ? ObservationInterpretation.fromCode(latest.interpretation!)
              : null,
          observationCount: entry.count,
          specimen: Specimen.fromWire(latest.specimen),
          sectionPanel: latest.panelName,
          latestDate: DateTime.fromMillisecondsSinceEpoch(
            latest.effectiveDate,
            isUtc: true,
          ),
        );
      }).toList()..sort((a, b) => b.latestDate.compareTo(a.latestDate));

      return Success(overviews);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to summarize metric series: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<ReportWithObservations?>> getReportWithObservations(
    String reportId, {
    String? profileId,
  }) async {
    try {
      await _ensureBackfillCompleted();
      final query = _db.select(_db.reports)
        ..where((r) {
          final matchesReport = r.id.equals(reportId);
          return profileId == null
              ? matchesReport
              : matchesReport & r.profileId.equals(profileId);
        });
      final reportRow = await query.getSingleOrNull();
      if (reportRow == null) return const Success(null);

      final decodedReport = await _payloadCodec.decodeJson(
        reportRow.fhirPayload,
      );
      if (decodedReport is Failure<Map<String, Object?>>) {
        return Failure(decodedReport.error);
      }
      final report = FhirDiagnosticReport.fromJson(
        (decodedReport as Success<Map<String, Object?>>).value,
      );

      final obsRows =
          await (_db.select(_db.observationsIndex)
                ..where(
                  (o) =>
                      o.reportId.equals(reportId) &
                      o.profileId.equals(reportRow.profileId),
                )
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();

      final observations = <IndexedObservation>[];
      for (final row in obsRows) {
        final mapped = await _decodeIndexedObservation(row);
        if (mapped is Failure<IndexedObservation>) return Failure(mapped.error);
        observations.add((mapped as Success<IndexedObservation>).value);
      }

      return Success(
        ReportWithObservations(report: report, observations: observations),
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to load report: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<List<IndexedObservation>>> getObservationsByCanonicalCode({
    required String profileId,
    required String canonicalCode,
  }) async {
    try {
      await _ensureBackfillCompleted();
      final rows =
          await (_db.select(_db.observationsIndex)
                ..where(
                  (o) =>
                      o.profileId.equals(profileId) &
                      o.canonicalCode.equals(canonicalCode),
                )
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();

      final items = <IndexedObservation>[];
      for (final row in rows) {
        final mapped = await _decodeIndexedObservation(row);
        if (mapped is Failure<IndexedObservation>) return Failure(mapped.error);
        items.add((mapped as Success<IndexedObservation>).value);
      }
      return Success(items);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to query observations: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<FhirBundle>> exportProfileBundle(String profileId) async {
    try {
      final patientResult = await getPatient(profileId);
      if (patientResult is Failure<FhirPatient?>) {
        return Failure(patientResult.error);
      }
      final patient = (patientResult as Success<FhirPatient?>).value;
      if (patient == null) {
        return Failure(
          StorageFailure(
            'Profile not found: $profileId',
            code: AppFailureCode.profileNotFound,
          ),
        );
      }

      final entries = <FhirResource>[patient];

      final reportRows =
          await (_db.select(_db.reports)
                ..where((r) => r.profileId.equals(profileId))
                ..orderBy([(r) => OrderingTerm.asc(r.reportDate)]))
              .get();
      for (final row in reportRows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        entries.add(
          FhirDiagnosticReport.fromJson(
            (decoded as Success<Map<String, Object?>>).value,
          ),
        );
      }

      final obsRows =
          await (_db.select(_db.observationsIndex)
                ..where((o) => o.profileId.equals(profileId))
                ..orderBy([(o) => OrderingTerm.asc(o.effectiveDate)]))
              .get();
      for (final row in obsRows) {
        final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
        if (decoded is Failure<Map<String, Object?>>) {
          return Failure(decoded.error);
        }
        entries.add(
          FhirObservation.fromJson(
            (decoded as Success<Map<String, Object?>>).value,
          ),
        );
      }

      return Success(
        FhirBundle(
          id: 'bundle-$profileId-${DateTime.now().millisecondsSinceEpoch}',
          timestamp: DateTime.now().toUtc(),
          entries: entries,
        ),
      );
    } catch (error) {
      return Failure(
        StorageFailure('Failed to export FHIR bundle: $error', cause: error),
      );
    }
  }

  Future<Result<IndexedObservation>> _decodeIndexedObservation(
    ObservationsIndexData row,
  ) async {
    final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
    if (decoded is Failure<Map<String, Object?>>) {
      return Failure(decoded.error);
    }
    final observation = FhirObservation.fromJson(
      (decoded as Success<Map<String, Object?>>).value,
    );
    return Success(
      IndexedObservation(
        observation: observation,
        canonicalCode: row.canonicalCode,
        canonicalDisplayName: row.displayName,
        normalizedValue: row.valueNumeric,
        normalizedUnit: row.unit,
        originalValue: row.originalValue,
        originalUnit: row.originalUnit,
        normalizationStatus: ValueNormalizationStatus.fromWire(
          row.normalizationStatus,
        ),
        normalizedRefLow: row.refLow,
        normalizedRefHigh: row.refHigh,
        interpretation: row.interpretation != null
            ? ObservationInterpretation.fromCode(row.interpretation!)
            : null,
        specimen: Specimen.fromWire(row.specimen),
        sectionPanel: row.panelName,
      ),
    );
  }
}

/// Counts a metric's readings and holds the one its overview shows: the
/// newest reading that can be plotted, or the newest reading when none can.
class _MetricSeriesAccumulator {
  _MetricSeriesAccumulator({
    required this.latestRow,
    required this.count,
    required this.latestIsPlottable,
  });

  ObservationsIndexData latestRow;
  int count;
  bool latestIsPlottable;
}

class _NormalizedRow {
  const _NormalizedRow(this.normalized);

  final NormalizedObservation normalized;

  ObservationsIndexCompanion toCompanion(Uint8List blob, int createdAt) {
    final obs = normalized.observation;
    return ObservationsIndexCompanion.insert(
      id: obs.id,
      profileId: obs.patientId,
      reportId: Value(obs.reportId),
      canonicalCode: normalized.canonicalCode,
      displayName: normalized.canonicalDisplayName,
      valueNumeric: Value(normalized.normalizedValue),
      valueText: Value(obs.valueString),
      unit: Value(normalized.normalizedUnit),
      originalValue: Value(normalized.originalValue),
      originalUnit: Value(normalized.originalUnit),
      normalizationStatus: Value(normalized.normalizationStatus.wireValue),
      refLow: Value(normalized.normalizedRefLow),
      refHigh: Value(normalized.normalizedRefHigh),
      interpretation: Value(normalized.interpretation?.code),
      specimen: Value(normalized.specimen?.wireValue),
      panelName: Value(normalized.sectionPanel),
      effectiveDate: obs.effectiveDateTime.millisecondsSinceEpoch,
      sourceType: obs.provenance.sourceType.wireValue,
      sourceName: obs.provenance.sourceName,
      fhirPayload: blob,
      createdAt: createdAt,
    );
  }
}
