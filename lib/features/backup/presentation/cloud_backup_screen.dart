import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/core/widgets/status_banner.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

/// Title of an earlier backup row: "Backup from 18 Dec 2026", or
/// "Earlier backup" when the backup has no date.
String earlierBackupTitle(DateTime? createdAt) {
  if (createdAt == null) return 'Earlier backup';
  return 'Backup from ${formatShortDate(createdAt)}';
}

/// Lets the user set the backup passphrase, restore or delete earlier
/// backups and delete the current backup.
class CloudBackupScreen extends ConsumerStatefulWidget {
  const CloudBackupScreen({super.key, this.onDataImported});

  final VoidCallback? onDataImported;

  @override
  ConsumerState<CloudBackupScreen> createState() => _CloudBackupScreenState();
}

class _CloudBackupScreenState extends ConsumerState<CloudBackupScreen> {
  final _passphrase = TextEditingController();
  final _confirm = TextEditingController();
  String? _fieldError;
  String? _message;
  bool _messageIsError = false;
  bool _busy = false;

  @override
  void dispose() {
    _passphrase.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _show(String message, {bool isError = false}) {
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<void> _save() async {
    final passphrase = _passphrase.text;
    if (passphrase.length < AutoBackupService.minPassphraseLength) {
      setState(
        () => _fieldError = 'The passphrase needs at least 8 characters.',
      );
      return;
    }
    if (passphrase != _confirm.text) {
      setState(() => _fieldError = 'The passphrases do not match.');
      return;
    }
    setState(() {
      _fieldError = null;
      _busy = true;
    });
    final Result<void> result;
    try {
      result = await ref
          .read(autoBackupControllerProvider.notifier)
          .setPassphrase(passphrase);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    switch (result) {
      case Success():
        _passphrase.clear();
        _confirm.clear();
        _show('Backup passphrase saved.');
      case Failure(:final error):
        _show(error.message, isError: true);
    }
  }

  Future<void> _guarded(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete backup?'),
        content: const Text(
          'This deletes the backup file on this phone. Your phone removes its '
          'cloud copy at its next backup, and a new file appears at the next '
          'change.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('auto_backup_delete_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete backup'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _guarded(() async {
      try {
        await ref.read(autoBackupControllerProvider.notifier).deleteCurrent();
      } catch (error) {
        if (!mounted) return;
        _show(
          error is AppFailure ? error.message : 'Unable to delete backup.',
          isError: true,
        );
      }
    });
  }

  Future<void> _deleteEarlier(AutoBackupEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this backup?'),
        content: const Text("This can't be undone."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('auto_backup_earlier_delete_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _guarded(() async {
      try {
        await ref
            .read(autoBackupControllerProvider.notifier)
            .deleteEarlier(entry);
      } catch (error) {
        if (!mounted) return;
        _show(
          error is AppFailure ? error.message : 'Unable to delete backup.',
          isError: true,
        );
      }
    });
  }

  Future<void> _restoreEarlier(AutoBackupEntry entry) async {
    final choice = await showDialog<_RestoreChoice>(
      context: context,
      builder: (context) => const _RestoreDialog(),
    );
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    final Result<BackupRestoreSummary> result;
    try {
      result = await ref
          .read(autoBackupControllerProvider.notifier)
          .restoreEarlier(entry, choice.passphrase, choice.mode);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    switch (result) {
      case Success():
        widget.onDataImported?.call();
        _show('Restored ${earlierBackupTitle(entry.createdAt)}.');
      case Failure(:final error):
        _show(
          error is AuthFailure
              ? "That passphrase doesn't open this backup"
              : error.message,
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = ref.watch(autoBackupControllerProvider).value;
    final passphraseSet = status?.passphraseSet ?? false;
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;

    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Backup')),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Text(
              'Your records are backed up automatically in an encrypted file. '
              'Only your backup passphrase opens it. The file leaves out '
              'original PDFs and settings, and your phone uploads it with its '
              'own backup.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(
              passphraseSet ? 'Change passphrase' : 'Set a backup passphrase',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('auto_backup_passphrase'),
              controller: _passphrase,
              obscureText: true,
              onChanged: (_) => setState(() => _fieldError = null),
              decoration: const InputDecoration(
                labelText: 'Backup passphrase',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('auto_backup_confirm'),
              controller: _confirm,
              obscureText: true,
              onChanged: (_) => setState(() => _fieldError = null),
              decoration: InputDecoration(
                labelText: 'Confirm passphrase',
                errorText: _fieldError,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                key: const ValueKey('auto_backup_save'),
                onPressed: _busy ? null : _save,
                child: Text(passphraseSet ? 'Update' : 'Save'),
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              StatusBanner(message: _message!, isError: _messageIsError),
            ],
            const SizedBox(height: 20),
            Text(
              'Your phone\'s own backup must be on for the file to reach the '
              'cloud.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (isAndroid)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('auto_backup_open_settings'),
                  onPressed: () => ref
                      .read(autoBackupControllerProvider.notifier)
                      .openBackupSettings(),
                  child: const Text('Open backup settings'),
                ),
              )
            else
              Text(
                'Settings › your name › iCloud › iCloud Backup',
                style: theme.textTheme.bodyMedium,
              ),
            if (status?.overAndroidLimit ?? false) ...[
              const SizedBox(height: 16),
              const StatusBanner(
                key: ValueKey('auto_backup_size_warning'),
                message:
                    "Backup is larger than Android's 25 MB limit, so Android "
                    "won't upload it.",
                isError: true,
              ),
            ],
            if (status != null && status.earlier.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Earlier backups', style: theme.textTheme.titleMedium),
              for (var i = 0; i < status.earlier.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(earlierBackupTitle(status.earlier[i].createdAt)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        key: ValueKey('auto_backup_earlier_${i}_restore'),
                        onPressed: _busy
                            ? null
                            : () => _restoreEarlier(status.earlier[i]),
                        child: const Text('Restore'),
                      ),
                      TextButton(
                        key: ValueKey('auto_backup_earlier_${i}_delete'),
                        onPressed: _busy
                            ? null
                            : () => _deleteEarlier(status.earlier[i]),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                ),
            ],
            if (status?.current != null) ...[
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('auto_backup_delete'),
                  onPressed: _busy ? null : _delete,
                  child: const Text('Delete backup'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RestoreChoice {
  const _RestoreChoice(this.passphrase, this.mode);

  final String passphrase;
  final BackupRestoreMode mode;
}

class _RestoreDialog extends StatefulWidget {
  const _RestoreDialog();

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _passphrase = TextEditingController();
  BackupRestoreMode _mode = BackupRestoreMode.mergeKeepExisting;

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restore your records from an earlier backup?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('auto_backup_restore_passphrase'),
              controller: _passphrase,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "This backup's passphrase",
              ),
            ),
            const SizedBox(height: 12),
            ConnectedButtonGroup<BackupRestoreMode>(
              options: const [
                ConnectedButtonOption(
                  value: BackupRestoreMode.mergeKeepExisting,
                  label: 'Merge',
                ),
                ConnectedButtonOption(
                  value: BackupRestoreMode.mergeOverwrite,
                  label: 'Overwrite',
                ),
                ConnectedButtonOption(
                  value: BackupRestoreMode.replaceAll,
                  label: 'Replace All',
                ),
              ],
              selected: _mode,
              onSelected: (mode) => setState(() => _mode = mode),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('auto_backup_restore_confirm'),
          onPressed: () =>
              Navigator.pop(context, _RestoreChoice(_passphrase.text, _mode)),
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
