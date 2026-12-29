import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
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
String earlierBackupTitle(DateTime? createdAt, {AppLocalizations? l10n}) {
  if (l10n != null) {
    if (createdAt == null) return l10n.cloudBackupEarlierTitle;
    return l10n.cloudBackupFromDateTitle(
      formatShortDate(createdAt, locale: l10n.localeName),
    );
  }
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
    final l10n = context.l10n;
    final passphrase = _passphrase.text;
    if (passphrase.length < AutoBackupService.minPassphraseLength) {
      setState(() => _fieldError = l10n.cloudBackupPassphraseTooShort);
      return;
    }
    if (passphrase != _confirm.text) {
      setState(() => _fieldError = l10n.cloudBackupPassphrasesMismatch);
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
        _show(context.l10n.cloudBackupPassphraseSaved);
      case Failure(:final error):
        _show(error.localizedMessage(context.l10n), isError: true);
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
      builder: (context) {
        final l10n = context.l10n;
        return AlertDialog(
          title: Text(l10n.cloudBackupDeleteTitle),
          content: Text(l10n.cloudBackupDeleteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('auto_backup_delete_confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.cloudBackupDeleteButton),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _guarded(() async {
      try {
        await ref.read(autoBackupControllerProvider.notifier).deleteCurrent();
      } catch (error) {
        if (!mounted) return;
        _show(
          error is AppFailure
              ? error.localizedMessage(context.l10n)
              : context.l10n.cloudBackupDeleteError,
          isError: true,
        );
      }
    });
  }

  Future<void> _deleteEarlier(AutoBackupEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final l10n = context.l10n;
        return AlertDialog(
          title: Text(l10n.cloudBackupDeleteEarlierTitle),
          content: Text(l10n.cloudBackupDeleteEarlierBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('auto_backup_earlier_delete_confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.commonDelete),
            ),
          ],
        );
      },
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
          error is AppFailure
              ? error.localizedMessage(context.l10n)
              : context.l10n.cloudBackupDeleteError,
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
    final l10n = context.l10n;
    switch (result) {
      case Success():
        widget.onDataImported?.call();
        _show(
          l10n.cloudBackupRestoredEarlier(
            earlierBackupTitle(entry.createdAt, l10n: l10n),
          ),
        );
      case Failure(:final error):
        _show(
          error is AuthFailure
              ? l10n.cloudBackupWrongPassphrase
              : error.localizedMessage(l10n),
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final status = ref.watch(autoBackupControllerProvider).value;
    final passphraseSet = status?.passphraseSet ?? false;
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsCloudBackupTitle)),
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
              l10n.cloudBackupOverviewBody,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(
              passphraseSet
                  ? l10n.cloudBackupChangePassphrase
                  : l10n.cloudBackupSetPassphraseTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('auto_backup_passphrase'),
              controller: _passphrase,
              obscureText: true,
              onChanged: (_) => setState(() => _fieldError = null),
              decoration: InputDecoration(
                labelText: l10n.backupPassphraseLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('auto_backup_confirm'),
              controller: _confirm,
              obscureText: true,
              onChanged: (_) => setState(() => _fieldError = null),
              decoration: InputDecoration(
                labelText: l10n.backupConfirmPassphraseLabel,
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
                child: Text(
                  passphraseSet
                      ? l10n.cloudBackupUpdateButton
                      : l10n.cloudBackupSaveButton,
                ),
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              StatusBanner(message: _message!, isError: _messageIsError),
            ],
            const SizedBox(height: 20),
            Text(
              l10n.cloudBackupPhoneBackupNote,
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
                  child: Text(l10n.cloudBackupOpenSettingsButton),
                ),
              )
            else
              Text(
                l10n.cloudBackupIcloudInstructions,
                style: theme.textTheme.bodyMedium,
              ),
            if (status?.overAndroidLimit ?? false) ...[
              const SizedBox(height: 16),
              StatusBanner(
                key: const ValueKey('auto_backup_size_warning'),
                message: l10n.cloudBackupAndroidLimitWarning,
                isError: true,
              ),
            ],
            if (status != null && status.earlier.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text(
                l10n.cloudBackupEarlierSectionTitle,
                style: theme.textTheme.titleMedium,
              ),
              for (var i = 0; i < status.earlier.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    earlierBackupTitle(status.earlier[i].createdAt, l10n: l10n),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        key: ValueKey('auto_backup_earlier_${i}_restore'),
                        onPressed: _busy
                            ? null
                            : () => _restoreEarlier(status.earlier[i]),
                        child: Text(l10n.cloudBackupRestoreButton),
                      ),
                      TextButton(
                        key: ValueKey('auto_backup_earlier_${i}_delete'),
                        onPressed: _busy
                            ? null
                            : () => _deleteEarlier(status.earlier[i]),
                        child: Text(l10n.commonDelete),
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
                  child: Text(l10n.cloudBackupDeleteButton),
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
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.cloudBackupRestoreEarlierDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('auto_backup_restore_passphrase'),
              controller: _passphrase,
              obscureText: true,
              decoration: InputDecoration(
                labelText: l10n.cloudBackupThisPassphraseLabel,
              ),
            ),
            const SizedBox(height: 12),
            ConnectedButtonGroup<BackupRestoreMode>(
              options: [
                ConnectedButtonOption(
                  value: BackupRestoreMode.mergeKeepExisting,
                  label: l10n.backupModeMerge,
                ),
                ConnectedButtonOption(
                  value: BackupRestoreMode.mergeOverwrite,
                  label: l10n.backupModeOverwrite,
                ),
                ConnectedButtonOption(
                  value: BackupRestoreMode.replaceAll,
                  label: l10n.backupReplaceAll,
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
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          key: const ValueKey('auto_backup_restore_confirm'),
          onPressed: () =>
              Navigator.pop(context, _RestoreChoice(_passphrase.text, _mode)),
          child: Text(l10n.cloudBackupRestoreButton),
        ),
      ],
    );
  }
}
