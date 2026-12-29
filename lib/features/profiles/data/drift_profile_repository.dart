import 'package:drift/drift.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class DriftProfileRepository implements ProfileRepository {
  const DriftProfileRepository({
    required this._db,
    required this._payloadCodec,
    required this._attachmentStore,
  });

  static const String _activeProfileKey = 'active_profile_id';

  final AppDatabase _db;
  final CompressedPayloadCodec _payloadCodec;
  final AttachmentStore _attachmentStore;

  @override
  Future<Result<List<ProfileSummary>>> listProfiles() async {
    try {
      final rows = await (_db.select(
        _db.profiles,
      )..orderBy([(p) => OrderingTerm.asc(p.createdAt)])).get();

      final summaries = <ProfileSummary>[];
      for (final row in rows) {
        final summary = await _buildSummary(row);
        if (summary is Failure<ProfileSummary>) {
          return Failure(summary.error);
        }
        summaries.add((summary as Success<ProfileSummary>).value);
      }
      return Success(summaries);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to list profiles: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<ProfileSummary?>> getProfileSummary(String profileId) async {
    try {
      final row = await (_db.select(
        _db.profiles,
      )..where((p) => p.id.equals(profileId))).getSingleOrNull();
      if (row == null) return const Success(null);

      final summary = await _buildSummary(row);
      return switch (summary) {
        Success(:final value) => Success(value),
        Failure(:final error) => Failure(error),
      };
    } catch (error) {
      return Failure(
        StorageFailure('Failed to load profile summary: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> createProfile(FhirPatient patient) async {
    final encoded = await _payloadCodec.encodeJson(patient.toJson());
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final payload = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      await _db
          .into(_db.profiles)
          .insert(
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
        StorageFailure('Failed to create profile: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> updateProfile(FhirPatient patient) async {
    final encoded = await _payloadCodec.encodeJson(patient.toJson());
    if (encoded is Failure<Uint8List>) return Failure(encoded.error);
    final payload = (encoded as Success<Uint8List>).value;
    final now = DateTime.now().millisecondsSinceEpoch;

    try {
      final updatedRows =
          await (_db.update(
            _db.profiles,
          )..where((p) => p.id.equals(patient.id))).write(
            ProfilesCompanion(
              displayName: Value(patient.displayName),
              birthDate: Value(patient.birthDate),
              fhirPayload: Value(payload),
              updatedAt: Value(now),
            ),
          );
      if (updatedRows == 0) {
        return Failure(
          StorageFailure(
            'Profile not found: ${patient.id}',
            code: AppFailureCode.profileNotFound,
          ),
        );
      }
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to update profile: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> deleteProfile(String profileId) async {
    try {
      final reportRows = await (_db.select(
        _db.reports,
      )..where((r) => r.profileId.equals(profileId))).get();
      final candidateShas = <String>{
        for (final row in reportRows)
          if (row.attachmentSha256 != null && row.attachmentSha256!.isNotEmpty)
            row.attachmentSha256!,
      };

      await _db.transaction(() async {
        await (_db.delete(
          _db.profiles,
        )..where((p) => p.id.equals(profileId))).go();

        final activeRow = await (_db.select(
          _db.syncState,
        )..where((s) => s.key.equals(_activeProfileKey))).getSingleOrNull();
        if (activeRow != null && activeRow.value == profileId) {
          await (_db.delete(
            _db.syncState,
          )..where((s) => s.key.equals(_activeProfileKey))).go();
        }
      });

      for (final sha in candidateShas) {
        final pruneResult = await _attachmentStore.deleteIfUnreferenced(sha);
        if (pruneResult is Failure<bool>) {
          return Failure(pruneResult.error);
        }
      }
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete profile: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<String?>> getActiveProfileId() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_activeProfileKey))).getSingleOrNull();
      return Success(row?.value);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to read active profile: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> setActiveProfileId(String? profileId) async {
    try {
      if (profileId == null || profileId.isEmpty) {
        await (_db.delete(
          _db.syncState,
        )..where((s) => s.key.equals(_activeProfileKey))).go();
        return const Success(null);
      }

      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _activeProfileKey,
              value: profileId,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to save active profile: $error', cause: error),
      );
    }
  }

  Future<Result<ProfileSummary>> _buildSummary(Profile row) async {
    final decoded = await _payloadCodec.decodeJson(row.fhirPayload);
    if (decoded is Failure<Map<String, Object?>>) {
      return Failure(decoded.error);
    }
    final patient = FhirPatient.fromJson(
      (decoded as Success<Map<String, Object?>>).value,
    );

    final reportRows =
        await (_db.select(_db.reports)
              ..where((r) => r.profileId.equals(row.id))
              ..orderBy([(r) => OrderingTerm.desc(r.reportDate)]))
            .get();

    final obsCountExp = _db.observationsIndex.id.count();
    final obsCountRow =
        await (_db.selectOnly(_db.observationsIndex)
              ..addColumns([obsCountExp])
              ..where(_db.observationsIndex.profileId.equals(row.id)))
            .getSingle();
    final observationCount = obsCountRow.read(obsCountExp) ?? 0;

    String? latestReportId;
    DateTime? latestDate;
    String? latestTitle;
    String? latestSource;
    int latestNormalCount = 0;
    int latestAbnormalCount = 0;

    if (reportRows.isNotEmpty) {
      final latest = reportRows.first;
      latestReportId = latest.id;
      latestDate = DateTime.fromMillisecondsSinceEpoch(
        latest.reportDate,
        isUtc: true,
      );
      latestTitle = latest.title;
      latestSource = latest.sourceName;

      final latestObs =
          await (_db.select(_db.observationsIndex)..where(
                (o) =>
                    o.profileId.equals(row.id) & o.reportId.equals(latest.id),
              ))
              .get();
      for (final obs in latestObs) {
        final code = obs.interpretation;
        if (code == ObservationInterpretation.normal.code) {
          latestNormalCount += 1;
        } else if (code != null &&
            code != ObservationInterpretation.unknown.code) {
          latestAbnormalCount += 1;
        }
      }
    }

    return Success(
      ProfileSummary(
        patient: patient,
        reportCount: reportRows.length,
        observationCount: observationCount,
        latestReportId: latestReportId,
        latestReportDate: latestDate,
        latestReportTitle: latestTitle,
        latestReportSource: latestSource,
        latestNormalCount: latestNormalCount,
        latestAbnormalCount: latestAbnormalCount,
      ),
    );
  }
}
