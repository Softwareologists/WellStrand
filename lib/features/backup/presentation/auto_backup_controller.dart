import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/backup_scope_port.dart';

/// The auto-backup service. It stays null until the app bootstrap overrides
/// it, so screens and tests without the service see no backup.
final autoBackupServiceProvider = Provider<AutoBackupService?>((ref) => null);

/// The operating system backup hooks, null until the app bootstrap overrides
/// it.
final autoBackupScopePortProvider = Provider<BackupScopePort?>((ref) => null);

/// The current backup found at launch when the database has no profiles and
/// the file looks like a backup from this app, otherwise null.
final initialPendingRestoreProvider = Provider<AutoBackupEntry?>((ref) => null);

/// The backup offered for restore, seeded from
/// [initialPendingRestoreProvider]. It is cleared once the user restores or
/// starts fresh.
final pendingRestoreProvider =
    NotifierProvider<PendingRestoreNotifier, AutoBackupEntry?>(
      PendingRestoreNotifier.new,
    );

class PendingRestoreNotifier extends Notifier<AutoBackupEntry?> {
  @override
  AutoBackupEntry? build() => ref.read(initialPendingRestoreProvider);

  void clear() => state = null;
}

final autoBackupControllerProvider =
    AsyncNotifierProvider<AutoBackupController, AutoBackupStatus?>(
      AutoBackupController.new,
    );

/// Exposes the auto-backup folder state and its actions. Every action reloads
/// the state afterwards. Without a service the state is null and actions do
/// nothing.
class AutoBackupController extends AsyncNotifier<AutoBackupStatus?> {
  static const _unavailable = Failure<BackupRestoreSummary>(
    ValidationFailure(
      'Automatic backup is not available.',
      code: AppFailureCode.autoBackupUnavailable,
    ),
  );

  AutoBackupService? get _service => ref.read(autoBackupServiceProvider);

  @override
  Future<AutoBackupStatus?> build() async => _service?.status();

  Future<void> refresh() async {
    final service = _service;
    if (service == null) return;
    state = await AsyncValue.guard(service.status);
  }

  Future<Result<void>> setPassphrase(String passphrase) async {
    final service = _service;
    if (service == null) return _unavailable;
    final result = await service.setPassphrase(passphrase);
    await refresh();
    return result;
  }

  Future<Result<BackupRestoreSummary>> restoreCurrent(String passphrase) async {
    final service = _service;
    if (service == null) return _unavailable;
    final result = await service.restoreCurrent(passphrase);
    await refresh();
    return result;
  }

  Future<Result<BackupRestoreSummary>> restoreEarlier(
    AutoBackupEntry entry,
    String passphrase,
    BackupRestoreMode mode,
  ) async {
    final service = _service;
    if (service == null) return _unavailable;
    final result = await service.restoreEarlier(entry, passphrase, mode);
    await refresh();
    return result;
  }

  Future<void> startFresh() async {
    await _service?.startFresh();
    await refresh();
  }

  Future<void> deleteCurrent() async {
    await _service?.deleteCurrent();
    await refresh();
  }

  Future<void> deleteEarlier(AutoBackupEntry entry) async {
    await _service?.deleteEarlier(entry);
    await refresh();
  }

  Future<bool> openBackupSettings() async =>
      await ref.read(autoBackupScopePortProvider)?.openBackupSettings() ??
      false;
}
