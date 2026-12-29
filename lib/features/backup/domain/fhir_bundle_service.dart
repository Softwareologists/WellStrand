import 'dart:convert';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

class FhirBundleService {
  FhirBundleService({
    required this._fhirRepository,
    required this._profileRepository,
    required this._attachmentStore,
    DateTime Function()? nowProvider,
  }) : _nowProvider = nowProvider ?? DateTime.now;

  final FhirRecordRepository _fhirRepository;
  final ProfileRepository _profileRepository;
  final AttachmentStore _attachmentStore;
  final DateTime Function() _nowProvider;

  /// Menstrual readings are omitted unless [includeNonTrend] is set, which only
  /// the encrypted backup does, so exports and QR transfers never carry them.
  Future<Result<FhirBundle>> exportProfileBundle({
    required String profileId,
    ExportScope scope = ExportScope.allRecords,
    bool includeDocumentReferences = true,
    bool includeNonTrend = false,
  }) async {
    final patientResult = await _fhirRepository.getPatient(profileId);
    if (patientResult is Failure<FhirPatient?>) {
      return Failure(patientResult.error);
    }
    final patient = (patientResult as Success<FhirPatient?>).value;
    if (patient == null) {
      return Failure(StorageFailure('Profile not found: $profileId'));
    }

    final reportsResult = await _fhirRepository.listReportsForProfile(
      profileId,
    );
    if (reportsResult is Failure<List<FhirDiagnosticReport>>) {
      return Failure(reportsResult.error);
    }
    final allReports =
        (reportsResult as Success<List<FhirDiagnosticReport>>).value;

    final observationsResult = await _fhirRepository.listObservationsForProfile(
      profileId,
    );
    if (observationsResult is Failure<List<IndexedObservation>>) {
      return Failure(observationsResult.error);
    }
    final allObservations = [
      for (final item
          in (observationsResult as Success<List<IndexedObservation>>).value)
        if (includeNonTrend ||
            !nonTrendMetricCodes.contains(item.canonicalCode))
          item,
    ];

    final selected = _filterByScope(
      allReports: allReports,
      allObservations: allObservations,
      scope: scope,
    );

    final docRefs = <FhirDocumentReference>[];
    if (includeDocumentReferences) {
      final seenShas = <String>{};
      for (final report in selected.reports) {
        final sha = report.attachmentSha256;
        if (sha == null || sha.isEmpty || !seenShas.add(sha)) continue;
        final metaResult = await _attachmentStore.getMetadata(sha);
        if (metaResult is Failure<StoredAttachmentMeta?>) {
          return Failure(metaResult.error);
        }
        final meta = (metaResult as Success<StoredAttachmentMeta?>).value;
        if (meta == null) continue;
        docRefs.add(
          FhirDocumentReference(
            id: 'doc-$sha',
            patientId: profileId,
            title: report.title,
            contentType: meta.mimeType,
            sha256: sha,
            sizeBytes: meta.originalSizeBytes,
            date: report.effectiveDateTime,
            provenance: report.provenance,
          ),
        );
      }
    }

    final entries = <FhirResource>[
      patient,
      ...selected.reports,
      ...selected.observations,
      ...docRefs,
    ];

    final now = _nowProvider().toUtc();
    return Success(
      FhirBundle(
        id: 'bundle-$profileId-${now.millisecondsSinceEpoch}',
        timestamp: now,
        entries: entries,
      ),
    );
  }

  Future<Result<FhirBundle>> exportAllProfilesBundle({
    bool includeDocumentReferences = true,
    bool includeNonTrend = false,
    List<String>? profileIds,
  }) async {
    final profilesResult = await _profileRepository.listProfiles();
    if (profilesResult is Failure<List<ProfileSummary>>) {
      return Failure(profilesResult.error);
    }
    var profiles = (profilesResult as Success<List<ProfileSummary>>).value;
    if (profileIds != null) {
      final allowed = profileIds.toSet();
      profiles = profiles.where((p) => allowed.contains(p.id)).toList();
    }

    final entries = <FhirResource>[];
    final seenDocShas = <String>{};
    for (final profile in profiles) {
      final bundleResult = await exportProfileBundle(
        profileId: profile.id,
        scope: ExportScope.allRecords,
        includeDocumentReferences: includeDocumentReferences,
        includeNonTrend: includeNonTrend,
      );
      if (bundleResult is Failure<FhirBundle>) {
        return Failure(bundleResult.error);
      }
      final bundle = (bundleResult as Success<FhirBundle>).value;
      for (final resource in bundle.entries) {
        if (resource is FhirDocumentReference) {
          if (!seenDocShas.add('${resource.patientId}:${resource.sha256}')) {
            continue;
          }
        }
        entries.add(resource);
      }
    }

    final now = _nowProvider().toUtc();
    return Success(
      FhirBundle(
        id: 'bundle-all-${now.millisecondsSinceEpoch}',
        timestamp: now,
        entries: entries,
      ),
    );
  }

  String encodeBundleJson(FhirBundle bundle, {bool pretty = true}) {
    final map = bundle.toJson();
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(map);
    }
    return jsonEncode(map);
  }

  Result<FhirBundle> decodeBundleJson(String jsonString) {
    final Object? decoded;
    try {
      decoded = jsonDecode(jsonString);
    } on FormatException catch (error) {
      return Failure(
        ValidationFailure(
          'Invalid JSON format: ${error.message}',
          cause: error,
        ),
      );
    }
    if (decoded is! Map<String, Object?>) {
      return const Failure(
        ValidationFailure(
          'Expected a JSON object for FHIR Bundle.',
          code: AppFailureCode.fhirExpectedJsonObject,
        ),
      );
    }

    final hydrated = _hydrateExternalProvenance(decoded);
    return FhirBundle.fromJson(hydrated);
  }

  Future<Result<BackupRestoreSummary>> importBundle(
    FhirBundle bundle, {
    BackupRestoreMode mode = BackupRestoreMode.mergeKeepExisting,
    String? targetProfileId,
  }) async {
    final rawPatients = <FhirPatient>[];
    final rawReports = <FhirDiagnosticReport>[];
    final rawObservations = <FhirObservation>[];

    for (final entry in bundle.entries) {
      switch (entry) {
        case FhirPatient():
          rawPatients.add(entry);
        case FhirDiagnosticReport():
          rawReports.add(entry);
        case FhirObservation():
          rawObservations.add(entry);
        case FhirDocumentReference():
          break;
      }
    }

    final patients = <FhirPatient>[...rawPatients];
    var reports = rawReports;
    var observations = rawObservations;

    if (targetProfileId != null && patients.isEmpty) {
      final targetResult = await _fhirRepository.getPatient(targetProfileId);
      if (targetResult is Failure<FhirPatient?>) {
        return Failure(targetResult.error);
      }
      if ((targetResult as Success<FhirPatient?>).value == null) {
        return Failure(
          ValidationFailure(
            'Target profile not found: $targetProfileId',
            code: AppFailureCode.profileNotFound,
          ),
        );
      }
      reports = reports
          .map((r) => _remapReportPatient(r, targetProfileId))
          .toList();
      observations = observations
          .map((o) => _remapObservationPatient(o, targetProfileId))
          .toList();
    }

    final bundlePatientIds = {for (final p in patients) p.id};
    final referencedPatientIds = <String>{
      for (final r in reports) r.patientId,
      for (final o in observations) o.patientId,
    };

    for (final patientId in referencedPatientIds) {
      if (bundlePatientIds.contains(patientId)) continue;
      final existing = await _fhirRepository.getPatient(patientId);
      if (existing is Failure<FhirPatient?>) {
        return Failure(existing.error);
      }
      if ((existing as Success<FhirPatient?>).value == null) {
        return Failure(
          ValidationFailure(
            'Bundle references missing patient profile "$patientId".',
          ),
        );
      }
    }

    var profilesImported = 0;
    var profilesSkipped = 0;
    for (final patient in patients) {
      if (mode == BackupRestoreMode.mergeKeepExisting) {
        final existingResult = await _fhirRepository.getPatient(patient.id);
        if (existingResult is Failure<FhirPatient?>) {
          return Failure(existingResult.error);
        }
        if ((existingResult as Success<FhirPatient?>).value != null) {
          profilesSkipped += 1;
          continue;
        }
      }
      final saveResult = await _fhirRepository.savePatient(patient);
      if (saveResult is Failure<void>) return Failure(saveResult.error);
      profilesImported += 1;
    }

    final obsByReport = <String, List<FhirObservation>>{};
    final standaloneObservations = <FhirObservation>[];

    final obsIdToReportId = <String, String>{};
    for (final report in reports) {
      for (final obsId in report.observationIds) {
        obsIdToReportId[obsId] = report.id;
      }
    }

    final knownReportIds = {for (final r in reports) r.id};
    for (final obs in observations) {
      final assignedReportId = obs.reportId ?? obsIdToReportId[obs.id];
      if (assignedReportId != null &&
          knownReportIds.contains(assignedReportId)) {
        obsByReport.putIfAbsent(assignedReportId, () => []).add(obs);
      } else {
        standaloneObservations.add(obs);
      }
    }

    var reportsImported = 0;
    var reportsSkipped = 0;
    var observationsImported = 0;
    var observationsSkipped = 0;

    for (final report in reports) {
      final childObs = obsByReport[report.id] ?? const <FhirObservation>[];
      final safeReport = await _stripMissingAttachment(report);
      if (safeReport is Failure<FhirDiagnosticReport>) {
        return Failure(safeReport.error);
      }
      final reportToSave = (safeReport as Success<FhirDiagnosticReport>).value;

      if (mode == BackupRestoreMode.mergeKeepExisting) {
        final existingReportResult = await _fhirRepository
            .getReportWithObservations(
              reportToSave.id,
              profileId: reportToSave.patientId,
            );
        if (existingReportResult is Failure<ReportWithObservations?>) {
          return Failure(existingReportResult.error);
        }
        final existing =
            (existingReportResult as Success<ReportWithObservations?>).value;
        if (existing != null) {
          reportsSkipped += 1;
          final existingObsIds = {
            for (final o in existing.observations) o.observation.id,
          };
          for (final obs in childObs) {
            if (existingObsIds.contains(obs.id)) {
              observationsSkipped += 1;
              continue;
            }
            final scoped = _scopeObservationToReport(obs, reportToSave.id);
            final obsResult = await _fhirRepository.saveStandaloneObservation(
              scoped,
            );
            if (obsResult is Failure<void>) return Failure(obsResult.error);
            observationsImported += 1;
          }
          continue;
        }
      }

      final saveResult = await _fhirRepository.saveDiagnosticReport(
        report: reportToSave,
        observations: childObs,
      );
      if (saveResult is Failure<void>) return Failure(saveResult.error);
      reportsImported += 1;
      observationsImported += childObs.length;
    }

    final existingStandaloneIdsByProfile = <String, Set<String>>{};
    if (mode == BackupRestoreMode.mergeKeepExisting &&
        standaloneObservations.isNotEmpty) {
      final profileIds = {for (final o in standaloneObservations) o.patientId};
      for (final pid in profileIds) {
        final existingObsResult = await _fhirRepository
            .listObservationsForProfile(pid);
        if (existingObsResult is Failure<List<IndexedObservation>>) {
          return Failure(existingObsResult.error);
        }
        existingStandaloneIdsByProfile[pid] = {
          for (final item
              in (existingObsResult as Success<List<IndexedObservation>>).value)
            item.observation.id,
        };
      }
    }

    for (final obs in standaloneObservations) {
      if (mode == BackupRestoreMode.mergeKeepExisting) {
        final existingIds = existingStandaloneIdsByProfile[obs.patientId];
        if (existingIds != null && existingIds.contains(obs.id)) {
          observationsSkipped += 1;
          continue;
        }
      }
      final saveResult = await _fhirRepository.saveStandaloneObservation(obs);
      if (saveResult is Failure<void>) return Failure(saveResult.error);
      observationsImported += 1;
    }

    return Success(
      BackupRestoreSummary(
        profilesImported: profilesImported,
        profilesSkipped: profilesSkipped,
        reportsImported: reportsImported,
        reportsSkipped: reportsSkipped,
        observationsImported: observationsImported,
        observationsSkipped: observationsSkipped,
        attachmentsRestored: 0,
        attachmentsSkipped: 0,
      ),
    );
  }

  _ScopedSelection _filterByScope({
    required List<FhirDiagnosticReport> allReports,
    required List<IndexedObservation> allObservations,
    required ExportScope scope,
  }) {
    if (scope == ExportScope.allRecords) {
      return _ScopedSelection(
        reports: allReports,
        observations: allObservations.map((o) => o.observation).toList(),
      );
    }

    if (scope == ExportScope.last12Months) {
      final cutoff = _nowProvider().toUtc().subtract(const Duration(days: 365));
      final reports = allReports
          .where((r) => !r.effectiveDateTime.toUtc().isBefore(cutoff))
          .toList();
      final reportIds = {for (final r in reports) r.id};
      final observations = allObservations
          .map((o) => o.observation)
          .where(
            (o) =>
                !o.effectiveDateTime.toUtc().isBefore(cutoff) ||
                (o.reportId != null && reportIds.contains(o.reportId)),
          )
          .toList();
      return _ScopedSelection(reports: reports, observations: observations);
    }

    final sortedReports = [...allReports]
      ..sort((a, b) => b.effectiveDateTime.compareTo(a.effectiveDateTime));
    final latestReport = sortedReports.isEmpty ? null : sortedReports.first;
    final selectedReports = latestReport == null
        ? const <FhirDiagnosticReport>[]
        : <FhirDiagnosticReport>[latestReport];

    final includedObsIds = <String>{};
    final selectedObservations = <FhirObservation>[];

    if (latestReport != null) {
      final latestObsIds = latestReport.observationIds.toSet();
      for (final item in allObservations) {
        final obs = item.observation;
        if (obs.reportId == latestReport.id || latestObsIds.contains(obs.id)) {
          if (includedObsIds.add(obs.id)) {
            selectedObservations.add(obs);
          }
        }
      }
    }

    final latestByCode = <String, IndexedObservation>{};
    for (final item in allObservations) {
      final existing = latestByCode[item.canonicalCode];
      if (existing == null ||
          item.observation.effectiveDateTime.isAfter(
            existing.observation.effectiveDateTime,
          )) {
        latestByCode[item.canonicalCode] = item;
      }
    }
    for (final item in latestByCode.values) {
      if (item.observation.reportId == null &&
          includedObsIds.add(item.observation.id)) {
        selectedObservations.add(item.observation);
      }
    }

    return _ScopedSelection(
      reports: selectedReports,
      observations: selectedObservations,
    );
  }

  Future<Result<FhirDiagnosticReport>> _stripMissingAttachment(
    FhirDiagnosticReport report,
  ) async {
    final sha = report.attachmentSha256;
    if (sha == null || sha.isEmpty) {
      return Success(report);
    }
    final metaResult = await _attachmentStore.getMetadata(sha);
    if (metaResult is Failure<StoredAttachmentMeta?>) {
      return Failure(metaResult.error);
    }
    if ((metaResult as Success<StoredAttachmentMeta?>).value != null) {
      return Success(report);
    }
    // Reports table has a foreign key to attachments(sha256); clear absent PDFs.
    return Success(report.copyWith(clearAttachment: true));
  }

  Map<String, Object?> _hydrateExternalProvenance(Map<String, Object?> json) {
    final rawEntries = json['entry'];
    if (rawEntries is! List) return json;

    final updatedEntries = <Object?>[];
    for (final rawEntry in rawEntries) {
      if (rawEntry is! Map<String, Object?>) {
        updatedEntries.add(rawEntry);
        continue;
      }
      final rawResource = rawEntry['resource'];
      if (rawResource is! Map<String, Object?>) {
        updatedEntries.add(rawEntry);
        continue;
      }
      final rawMeta = rawResource['meta'];
      final existingProvenance = rawMeta is Map<String, Object?>
          ? SourceProvenance.fromFhirMeta(rawMeta)
          : null;
      if (existingProvenance != null) {
        updatedEntries.add(rawEntry);
        continue;
      }

      const fallbackProvenance = SourceProvenance(
        sourceType: RecordSourceType.fhirImport,
        sourceName: 'FHIR R4 Import',
      );
      final updatedResource = <String, Object?>{
        ...rawResource,
        'meta': fallbackProvenance.toFhirMeta(),
      };
      updatedEntries.add({...rawEntry, 'resource': updatedResource});
    }

    return {...json, 'entry': updatedEntries};
  }

  static FhirDiagnosticReport _remapReportPatient(
    FhirDiagnosticReport report,
    String targetProfileId,
  ) {
    if (report.patientId == targetProfileId) return report;
    return FhirDiagnosticReport(
      id: report.id,
      patientId: targetProfileId,
      title: report.title,
      effectiveDateTime: report.effectiveDateTime,
      observationIds: report.observationIds,
      attachmentSha256: report.attachmentSha256,
      status: report.status,
      provenance: report.provenance,
    );
  }

  static FhirObservation _remapObservationPatient(
    FhirObservation obs,
    String targetProfileId,
  ) {
    if (obs.patientId == targetProfileId) return obs;
    return FhirObservation(
      id: obs.id,
      patientId: targetProfileId,
      reportId: obs.reportId,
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
  }

  static FhirObservation _scopeObservationToReport(
    FhirObservation obs,
    String reportId,
  ) {
    if (obs.reportId == reportId) return obs;
    return FhirObservation(
      id: obs.id,
      patientId: obs.patientId,
      reportId: reportId,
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
  }
}

class _ScopedSelection {
  const _ScopedSelection({required this.reports, required this.observations});

  final List<FhirDiagnosticReport> reports;
  final List<FhirObservation> observations;
}
