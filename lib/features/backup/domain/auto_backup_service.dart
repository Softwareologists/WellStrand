import 'dart:async';

import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/core/logging/phr_log.dart';

/// What the Cloud Backup screen needs to know about the backup folder.
/// [overAndroidLimit] is true when Android enforces its upload limit and the
/// current backup alone is larger than that limit.
class AutoBackupStatus {
  const AutoBackupStatus({
    required this.passphraseSet,
    required this.overAndroidLimit,
    required this.current,
    required this.earlier,
  });

  final bool passphraseSet;
  final bool overAndroidLimit;
  final AutoBackupEntry? current;
  final List<AutoBackupEntry> earlier;
}

/// Keeps one encrypted backup of the database in the auto-backup folder.
///
/// It writes the backup shortly after the database changes, one write at a
/// time, and runs restores, passphrase changes and the Android size budget.
class AutoBackupService {
  AutoBackupService({
    required this._backups,
    required this._files,
    required this._keyStore,
    required this._hasProfiles,
    required this._changes,
    required this._enforceAndroidBudget,
    this._debounce = const Duration(seconds: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const passphraseKey = 'phr_cloud_backup_passphrase';
  static const int minPassphraseLength = 8;
  static const int _pruneThresholdBytes = 24 * 1024 * 1024;
  static const int _androidLimitBytes = 25 * 1024 * 1024;

  final EncryptedBackupService _backups;
  final AutoBackupFileStore _files;
  final SecureKeyStore _keyStore;
  final Future<bool> Function() _hasProfiles;
  final Stream<void> _changes;
  final bool _enforceAndroidBudget;
  final Duration _debounce;
  final DateTime Function() _now;

  StreamSubscription<void>? _subscription;
  Timer? _timer;
  Future<Result<void>>? _inflight;
  bool _writeAgain = false;
  bool _restoring = false;
  bool _writePendingAfterRestore = false;
  bool _disposed = false;

  /// Subscribes to database changes and writes once for changes missed while
  /// the app was closed.
  void start() {
    _subscription ??= _changes.listen((_) => _onChange());
    unawaited(writeNow());
  }

  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    await _subscription?.cancel();
    _subscription = null;
    final inflight = _inflight;
    if (inflight != null) await inflight;
  }

  void _onChange() {
    if (_disposed) return;
    if (_restoring) {
      _writePendingAfterRestore = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(_debounce, () => unawaited(writeNow()));
  }

  Future<AutoBackupStatus> status() async {
    final passphrase = await _readPassphrase();
    final current = await _files.current();
    return AutoBackupStatus(
      passphraseSet: passphrase != null,
      overAndroidLimit:
          _enforceAndroidBudget &&
          current != null &&
          current.sizeBytes > _androidLimitBytes,
      current: current,
      earlier: await _files.earlier(),
    );
  }

  /// Stores [passphrase] and rewrites the current backup with it.
  Future<Result<void>> setPassphrase(String passphrase) async {
    if (passphrase.length < minPassphraseLength) {
      return const Failure(
        ValidationFailure(
          'The passphrase needs at least 8 characters.',
          code: AppFailureCode.autoBackupPassphraseTooShort,
        ),
      );
    }
    final stored = await _keyStore.write(passphraseKey, passphrase);
    if (stored is Failure<void>) return stored;
    await writeNow();
    return const Success(null);
  }

  /// Writes the current backup now, without waiting for the debounce. A call
  /// made while a write runs makes one more write after it.
  Future<Result<void>> writeNow() {
    final running = _inflight;
    if (running != null) {
      _writeAgain = true;
      return running;
    }
    final run = _drainWrites();
    _inflight = run;
    return run;
  }

  Future<Result<void>> _drainWrites() async {
    try {
      late Result<void> result;
      do {
        _writeAgain = false;
        result = await _writeOnce();
      } while (_writeAgain);
      return result;
    } finally {
      _inflight = null;
    }
  }

  Future<Result<void>> _writeOnce() async {
    try {
      if (_restoring) {
        _writePendingAfterRestore = true;
        return const Success(null);
      }
      final passphrase = await _readPassphrase();
      if (passphrase == null) return const Success(null);
      if (!await _hasProfiles()) return const Success(null);

      final created = await _backups.createEncryptedBackup(
        passphrase: passphrase,
        includeAttachments: false,
      );
      switch (created) {
        case Failure(:final error):
          return _failWrite(error);
        case Success(:final value):
          if (value.profileCount == 0) return const Success(null);
          await _files.writeCurrent(value.bytes, _now());
          if (_enforceAndroidBudget) {
            await _files.pruneEarlierTo(_pruneThresholdBytes);
          }
          return const Success(null);
      }
    } on Object catch (error) {
      return _failWrite(
        StorageFailure(
          'Backup write failed.',
          cause: error,
          code: AppFailureCode.autoBackupWriteFailed,
        ),
      );
    }
  }

  Failure<void> _failWrite(AppFailure error) {
    writePhrLog('phr.auto_backup', 'write_failed', {
      'type': error.runtimeType,
      'message': error.message,
      if (error.cause != null) 'cause': error.cause.runtimeType,
    });
    return Failure(error);
  }

  Future<String?> _readPassphrase() async {
    final read = await _keyStore.read(passphraseKey);
    final value = read is Success<String?> ? read.value : null;
    return value == null || value.isEmpty ? null : value;
  }

  /// Replaces the database with the current backup and keeps [passphrase] for
  /// later writes when it opens the backup. A wrong passphrase comes back as
  /// the [AuthFailure] from [EncryptedBackupService.restoreEncryptedBackup].
  Future<Result<BackupRestoreSummary>> restoreCurrent(String passphrase) {
    return guardRestore(() async {
      final entry = await _files.current();
      if (entry == null) {
        return const Failure(
          ValidationFailure(
            'There is no backup to open.',
            code: AppFailureCode.autoBackupNoneToOpen,
          ),
        );
      }
      final result = await _backups.restoreEncryptedBackup(
        archiveBytes: await _files.read(entry),
        passphrase: passphrase,
        mode: BackupRestoreMode.replaceAll,
      );
      if (result is Success<BackupRestoreSummary>) {
        await _keyStore.write(passphraseKey, passphrase);
      }
      return result;
    });
  }

  /// Restores [entry] in [mode]. After a successful restore it deletes [entry]
  /// only when a passphrase is stored, so the next write replaces it. Without
  /// a stored passphrase no write follows and [entry] stays the only backup.
  Future<Result<BackupRestoreSummary>> restoreEarlier(
    AutoBackupEntry entry,
    String passphrase,
    BackupRestoreMode mode,
  ) {
    return guardRestore(() async {
      final result = await _backups.restoreEncryptedBackup(
        archiveBytes: await _files.read(entry),
        passphrase: passphrase,
        mode: mode,
      );
      if (result is Success<BackupRestoreSummary> &&
          await _readPassphrase() != null) {
        await _files.delete(entry);
      }
      return result;
    });
  }

  /// Runs one restore at a time and rejects a second one while it runs.
  /// Changes made during the restore schedule one write afterwards only when
  /// the restore succeeded, so a failed restore never replaces the backup with
  /// partial data.
  Future<Result<T>> guardRestore<T>(Future<Result<T>> Function() run) async {
    if (_restoring) {
      return const Failure(
        ValidationFailure(
          'Another restore is already running.',
          code: AppFailureCode.autoBackupRestoreInProgress,
        ),
      );
    }
    _restoring = true;
    if (_timer?.isActive ?? false) _writePendingAfterRestore = true;
    _timer?.cancel();
    Result<T>? result;
    try {
      final inflight = _inflight;
      if (inflight != null) await inflight;
      result = await run();
      return result;
    } on Object catch (error) {
      return Failure(
        StorageFailure(
          'Restore failed.',
          cause: error,
          code: AppFailureCode.autoBackupRestoreFailed,
        ),
      );
    } finally {
      _restoring = false;
      final pending = _writePendingAfterRestore;
      _writePendingAfterRestore = false;
      if (pending && result is Success<T>) _onChange();
    }
  }

  /// The current backup to offer for restore on a launch without profiles:
  /// the current entry when the database has no profiles and the file passes
  /// the backup header check, otherwise null. Any error also gives null.
  Future<AutoBackupEntry?> pendingRestore() async {
    try {
      if (await _hasProfiles()) return null;
      final entry = await _files.current();
      if (entry == null) return null;
      final header = _backups.inspectHeader(await _files.read(entry));
      return header is Success ? entry : null;
    } on Object {
      return null;
    }
  }

  Future<void> startFresh() => _files.setCurrentAside();

  Future<void> deleteCurrent() async {
    final current = await _files.current();
    if (current != null) await _files.delete(current);
  }

  Future<void> deleteEarlier(AutoBackupEntry entry) => _files.delete(entry);
}
