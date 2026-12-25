import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/utils/result.dart';

class _LogEntry {
  _LogEntry(this.sequence, this.key, {this.record, this.deletedId});

  final int sequence;
  final String key;
  final HealthRecord? record;
  final String? deletedId;
}

class FakeHealthPlatformAdapter implements HealthPlatformAdapter {
  FakeHealthPlatformAdapter({this.platform = HealthPlatform.healthConnect});

  @override
  final HealthPlatform platform;

  @override
  List<HealthClinicalHook> clinicalHooks = [];

  HealthPlatformAvailability availability =
      HealthPlatformAvailability.available;
  HealthPermissionSet granted = HealthPermissionSet.none;
  bool denyPermissionRequests = false;
  final Set<String> deniedReadKeys = {};
  final Set<String> deniedWriteKeys = {};
  final List<HealthPermissionSet> permissionRequests = [];
  bool expireNextCheckpoint = false;
  int pageSize = 1000;
  final Set<String> failingReadKeys = {};
  bool failWrites = false;
  bool failDeletes = false;

  final List<HealthReadRequest> readRequests = [];
  final List<HealthWriteRequest> writeRequests = [];
  final List<HealthDeleteRequest> deleteRequests = [];
  final List<_LogEntry> _log = [];
  int _sequence = 0;

  void grantAll(Iterable<String> keys) {
    granted = HealthPermissionSet(read: keys.toSet(), write: keys.toSet());
  }

  void addRecord(String key, HealthRecord record) {
    _log.add(_LogEntry(++_sequence, key, record: record));
  }

  void deleteRecord(String key, String platformRecordId) {
    _log.add(_LogEntry(++_sequence, key, deletedId: platformRecordId));
  }

  @override
  Future<Result<HealthPlatformAvailability>> checkAvailability() async =>
      Success(availability);

  @override
  Future<Result<HealthPermissionSet>> grantedPermissions(
    HealthPermissionSet requested,
  ) async {
    return Success(
      HealthPermissionSet(
        read: requested.read.intersection(granted.read),
        write: requested.write.intersection(granted.write),
      ),
    );
  }

  @override
  Future<Result<HealthPermissionSet>> requestPermissions(
    HealthPermissionSet requested,
  ) async {
    permissionRequests.add(requested);
    if (!denyPermissionRequests) {
      granted = HealthPermissionSet(
        read: {...granted.read, ...requested.read.difference(deniedReadKeys)},
        write: {
          ...granted.write,
          ...requested.write.difference(deniedWriteKeys),
        },
      );
    }
    return grantedPermissions(requested);
  }

  @override
  Future<Result<HealthReadBatch>> read(HealthReadRequest request) async {
    readRequests.add(request);
    if (failingReadKeys.contains(request.platformKey)) {
      return const Failure(PlatformFailure('Platform read failed.'));
    }
    final checkpoint = request.checkpoint;
    if (checkpoint != null && expireNextCheckpoint) {
      expireNextCheckpoint = false;
      return const Success(HealthReadBatch(checkpointExpired: true));
    }

    final after = checkpoint == null ? 0 : int.parse(checkpoint);
    final pending = _log
        .where((e) => e.key == request.platformKey && e.sequence > after)
        .where(
          (e) =>
              checkpoint != null ||
              e.record == null ||
              !e.record!.time.isBefore(request.since),
        )
        .toList();
    final page = pending.take(pageSize).toList();
    final next = page.isEmpty
        ? (checkpoint ?? _sequence.toString())
        : page.last.sequence.toString();
    return Success(
      HealthReadBatch(
        records: [
          for (final e in page)
            if (e.record != null) e.record!,
        ],
        deletedPlatformRecordIds: [
          for (final e in page)
            if (e.deletedId != null) e.deletedId!,
        ],
        nextCheckpoint: page.isEmpty && checkpoint == null
            ? _sequence.toString()
            : next,
        hasMore: pending.length > page.length,
      ),
    );
  }

  List<HealthRecord> get writtenRecords => [
    for (final request in writeRequests) ...request.records,
  ];

  @override
  Future<Result<HealthWriteResult>> write(HealthWriteRequest request) async {
    writeRequests.add(request);
    if (failWrites) {
      return const Failure(PlatformFailure('Platform write failed.'));
    }
    final written = <String>[];
    for (final record in request.records) {
      final clientId = record.clientRecordId;
      if (clientId == null) continue;
      addRecord(
        request.platformKey,
        HealthRecord(
          typeId: record.typeId,
          platformRecordId: 'platform-$clientId',
          clientRecordId: clientId,
          time: record.time,
          value: record.value,
          unit: record.unit,
          sourceApp: record.sourceApp,
        ),
      );
      written.add(clientId);
    }
    return Success(HealthWriteResult(writtenClientRecordIds: written));
  }

  @override
  Future<Result<HealthDeleteResult>> delete(HealthDeleteRequest request) async {
    deleteRequests.add(request);
    if (failDeletes) {
      return const Failure(PlatformFailure('Platform delete failed.'));
    }
    final deleted = <String>[];
    for (final record in request.records) {
      final clientId = record.clientRecordId;
      if (clientId == null) continue;
      deleteRecord(request.platformKey, 'platform-$clientId');
      deleted.add(clientId);
    }
    return Success(HealthDeleteResult(deletedClientRecordIds: deleted));
  }
}
