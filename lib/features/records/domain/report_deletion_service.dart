import 'package:equatable/equatable.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_sync_orchestrator.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/utils/result.dart';

/// The health platform that may hold copies of a report's results, and the
/// orchestrator that tracks which results the app wrote there.
typedef ReportPlatformCopies = ({
  HealthSyncOrchestrator orchestrator,
  HealthPlatformAdapter adapter,
});

/// What the confirm dialog tells the user before a report is deleted.
class ReportDeletionPreview extends Equatable {
  const ReportDeletionPreview({
    required this.title,
    required this.reportDate,
    required this.resultCount,
    this.platformCopies = 0,
    this.platformName = '',
  });

  final String title;
  final DateTime reportDate;
  final int resultCount;
  final int platformCopies;
  final String platformName;

  @override
  List<Object?> get props => [
    title,
    reportDate,
    resultCount,
    platformCopies,
    platformName,
  ];
}

/// The result of a completed report deletion.
class ReportDeletionOutcome extends Equatable {
  const ReportDeletionOutcome({
    required this.deletedResults,
    this.platformCopiesDeleted = 0,
    this.platformCopiesQueued = 0,
  });

  final int deletedResults;
  final int platformCopiesDeleted;
  final int platformCopiesQueued;

  @override
  List<Object?> get props => [
    deletedResults,
    platformCopiesDeleted,
    platformCopiesQueued,
  ];
}

/// Deletes an imported report with its results, removes its stored PDF when
/// no other report uses that PDF, and removes the copies of its results that
/// the app wrote to the health platform.
class ReportDeletionService {
  ReportDeletionService({
    required this._recordRepository,
    this._attachmentStore,
    this._platformCopies,
  });

  final FhirRecordRepository _recordRepository;
  final AttachmentStore? _attachmentStore;
  final ReportPlatformCopies? _platformCopies;

  /// Reads what the confirm dialog shows for [reportId]. An unreadable export
  /// ledger counts as no platform copies, so it never blocks the deletion.
  Future<Result<ReportDeletionPreview>> preview({
    required String profileId,
    required String reportId,
  }) async {
    final loaded = await _recordRepository.getReportWithObservations(
      reportId,
      profileId: profileId,
    );
    if (loaded is Failure<ReportWithObservations?>) {
      return Failure(loaded.error);
    }
    final report = (loaded as Success<ReportWithObservations?>).value;
    if (report == null) {
      return const Failure(
        StorageFailure(
          'Report not found.',
          code: AppFailureCode.reportNotFound,
        ),
      );
    }

    var platformCopies = 0;
    final copies = _platformCopies;
    if (copies != null) {
      final counted = await copies.orchestrator.exportedCopyCount(
        platform: copies.adapter.platform,
        profileId: profileId,
        observationIds: [
          for (final item in report.observations) item.observation.id,
        ],
      );
      if (counted is Success<int>) platformCopies = counted.value;
    }

    return Success(
      ReportDeletionPreview(
        title: report.report.title,
        reportDate: report.report.effectiveDateTime,
        resultCount: report.observations.length,
        platformCopies: platformCopies,
        platformName: copies?.adapter.platform.displayName ?? '',
      ),
    );
  }

  /// Deletes [reportId]. Once the report row is gone the deletion succeeds,
  /// even when pruning its PDF or deleting its platform copies fails.
  Future<Result<ReportDeletionOutcome>> delete({
    required String profileId,
    required String reportId,
  }) async {
    final deleted = await _recordRepository.deleteReport(
      profileId: profileId,
      reportId: reportId,
    );
    if (deleted is Failure<DeletedReport>) return Failure(deleted.error);
    final report = (deleted as Success<DeletedReport>).value;

    final sha = report.attachmentSha256;
    if (sha != null) await _attachmentStore?.deleteIfUnreferenced(sha);

    var copiesDeleted = 0;
    var copiesQueued = 0;
    final copies = _platformCopies;
    if (copies != null) {
      final removed = await copies.orchestrator.deleteExportedCopies(
        adapter: copies.adapter,
        profileId: profileId,
        observations: report.observations,
      );
      if (removed is Success<HealthCopyDeletion>) {
        copiesDeleted = removed.value.deleted;
        copiesQueued = removed.value.queued;
      }
    }

    return Success(
      ReportDeletionOutcome(
        deletedResults: report.observations.length,
        platformCopiesDeleted: copiesDeleted,
        platformCopiesQueued: copiesQueued,
      ),
    );
  }
}
