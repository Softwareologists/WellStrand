import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/core/widgets/status_banner.dart';
import 'package:phr/core/widgets/text_input_dialog.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/backup_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({
    super.key,
    this.activeProfileId,
    this.onDataImported,
  });

  final String? activeProfileId;
  final Future<void> Function()? onDataImported;

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  final _backupPassphraseController = TextEditingController();
  final _confirmPassphraseController = TextEditingController();
  final _restorePassphraseController = TextEditingController();

  bool _includeAttachments = true;
  bool _obscureBackupPassphrase = true;
  bool _obscureRestorePassphrase = true;
  BackupRestoreMode _restoreMode = BackupRestoreMode.mergeOverwrite;

  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _backupPassphraseController.dispose();
    _confirmPassphraseController.dispose();
    _restorePassphraseController.dispose();
    super.dispose();
  }

  void _setStatus(String message, {bool isError = false}) {
    setState(() {
      _busy = false;
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _createBackup() async {
    final l10n = context.l10n;
    final passphrase = _backupPassphraseController.text;
    final confirm = _confirmPassphraseController.text;
    if (passphrase.length < 8) {
      _setStatus(l10n.backupPassphraseTooShort, isError: true);
      return;
    }
    if (passphrase != confirm) {
      _setStatus(l10n.backupPassphrasesMismatch, isError: true);
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    final backupService = ref.read(encryptedBackupServicePortProvider);
    final result = await backupService.createEncryptedBackup(
      passphrase: passphrase,
      includeAttachments: _includeAttachments,
    );
    if (!mounted) return;

    await result.when(
      success: (created) async {
        final filePort = ref.read(backupFilePortProvider);
        final timestamp = formatIsoDate(DateTime.now());
        final suggestedName = '${Brand.fileSlug}-backup-$timestamp.phrbackup';

        if (filePort != null) {
          final saveResult = await filePort.saveFile(
            suggestedFileName: suggestedName,
            mimeType: 'application/octet-stream',
            bytes: created.bytes,
          );
          if (!mounted) return;
          final currentL10n = context.l10n;
          saveResult.when(
            success: (savedPath) {
              if (savedPath == null) {
                _setStatus(currentL10n.backupCreationCancelled, isError: false);
                return;
              }
              _backupPassphraseController.clear();
              _confirmPassphraseController.clear();
              _setStatus(
                currentL10n.backupSavedStatus(
                  savedPath,
                  currentL10n.settingsProfileCount(created.profileCount),
                  currentL10n.profilesReportCount(created.reportCount),
                  currentL10n.profilesMetricCount(created.observationCount),
                  currentL10n.backupPdfCount(created.attachmentCount),
                ),
              );
            },
            failure: (error) =>
                _setStatus(error.localizedMessage(context.l10n), isError: true),
          );
          return;
        }

        final currentL10n = context.l10n;
        _setStatus(
          currentL10n.backupCreatedStatus(
            formatByteSize(created.bytes.length),
            currentL10n.settingsProfileCount(created.profileCount),
            currentL10n.profilesReportCount(created.reportCount),
            currentL10n.profilesMetricCount(created.observationCount),
          ),
        );
      },
      failure: (error) async {
        _setStatus(error.localizedMessage(context.l10n), isError: true);
      },
    );
  }

  Future<void> _restoreBackup() async {
    final l10n = context.l10n;
    final passphrase = _restorePassphraseController.text;
    if (passphrase.isEmpty) {
      _setStatus(l10n.backupEnterPassphraseFirst, isError: true);
      return;
    }

    final filePort = ref.read(backupFilePortProvider);
    if (filePort == null) {
      _setStatus(l10n.backupPickerUnavailable, isError: true);
      return;
    }

    if (_restoreMode == BackupRestoreMode.replaceAll) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final dialogL10n = dialogContext.l10n;
          return AlertDialog(
            title: Text(dialogL10n.backupReplaceAllTitle),
            content: Text(dialogL10n.backupReplaceAllBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(dialogL10n.commonCancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(dialogL10n.backupReplaceAll),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    final pickedResult = await filePort.pickFile(
      allowedExtensions: const ['phrbackup'],
    );
    if (!mounted) return;

    final PickedBackupFile pickedFile;
    switch (pickedResult) {
      case Success(:final value):
        if (value == null) {
          _setStatus(context.l10n.backupRestoreCancelled);
          return;
        }
        pickedFile = value;
      case Failure(:final error):
        _setStatus(error.localizedMessage(context.l10n), isError: true);
        return;
    }

    final backupService = ref.read(encryptedBackupServicePortProvider);
    Future<Result<BackupRestoreSummary>> restore() =>
        backupService.restoreEncryptedBackup(
          archiveBytes: pickedFile.bytes,
          passphrase: passphrase,
          mode: _restoreMode,
        );
    final autoBackup = ref.read(autoBackupServiceProvider);
    final restoreResult = autoBackup == null
        ? await restore()
        : await autoBackup.guardRestore(restore);
    if (!mounted) return;

    await restoreResult.when(
      success: (summary) async {
        await widget.onDataImported?.call();
        if (!mounted) return;
        final currentL10n = context.l10n;
        _restorePassphraseController.clear();
        _setStatus(
          currentL10n.backupRestoredStatus(
            pickedFile.fileName,
            currentL10n.settingsProfileCount(summary.profilesImported),
            currentL10n.profilesReportCount(summary.reportsImported),
            currentL10n.profilesMetricCount(summary.observationsImported),
            currentL10n.backupPdfCount(summary.attachmentsRestored),
          ),
        );
      },
      failure: (error) async {
        _setStatus(error.localizedMessage(context.l10n), isError: true);
      },
    );
  }

  Future<void> _exportFhirBundle() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    final activeProfileId = widget.activeProfileId;
    final bundleService = ref.read(fhirBundleServicePortProvider);
    final bundleResult = activeProfileId != null
        ? await bundleService.exportProfileBundle(
            profileId: activeProfileId,
            scope: ExportScope.allRecords,
          )
        : await bundleService.exportAllProfilesBundle();
    if (!mounted) return;

    await bundleResult.when(
      success: (bundle) async {
        final jsonText = bundleService.encodeBundleJson(bundle);
        final filePort = ref.read(backupFilePortProvider);
        final reportCount = bundle.entries
            .whereType<FhirDiagnosticReport>()
            .length;
        final obsCount = bundle.entries.whereType<FhirObservation>().length;

        if (filePort != null) {
          final bytes = Uint8List.fromList(utf8.encode(jsonText));
          final saveResult = await filePort.saveFile(
            suggestedFileName: '${Brand.fileSlug}-fhir-bundle.json',
            mimeType: 'application/json',
            bytes: bytes,
          );
          if (!mounted) return;
          final currentL10n = context.l10n;
          final handled = await saveResult.when(
            success: (path) async {
              if (path != null) {
                _setStatus(
                  currentL10n.backupFhirExportedStatus(
                    path,
                    currentL10n.profilesReportCount(reportCount),
                    currentL10n.profilesMetricCount(obsCount),
                  ),
                );
              } else {
                _setStatus(currentL10n.backupFhirExportCancelled);
              }
              return true;
            },
            failure: (_) async => false,
          );
          if (handled) return;
        }
        if (!mounted) return;
        _setStatus(context.l10n.backupFhirExportUnavailable, isError: true);
      },
      failure: (error) async {
        _setStatus(error.localizedMessage(context.l10n), isError: true);
      },
    );
  }

  Future<void> _importFhirBundle() async {
    final filePort = ref.read(backupFilePortProvider);
    String? rawJson;

    if (filePort != null) {
      setState(() {
        _busy = true;
        _statusMessage = null;
        _statusIsError = false;
      });
      final picked = await filePort.pickFile(
        allowedExtensions: const ['json', 'fhir'],
      );
      if (!mounted) return;
      if (picked is Success<PickedBackupFile?>) {
        if (picked.value != null) {
          try {
            rawJson = utf8.decode(picked.value!.bytes, allowMalformed: false);
          } on FormatException {
            _setStatus(context.l10n.backupInvalidUtf8Json, isError: true);
            return;
          }
        } else {
          _setStatus(context.l10n.backupImportCancelled);
          return;
        }
      } else if (picked is Failure<PickedBackupFile?> &&
          picked.error is! PlatformFailure) {
        _setStatus(picked.error.localizedMessage(context.l10n), isError: true);
        return;
      }
      setState(() => _busy = false);
    }

    rawJson ??= await _promptPasteFhirJson();
    if (!mounted || rawJson == null || rawJson.trim().isEmpty) {
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    final bundleService = ref.read(fhirBundleServicePortProvider);
    final decoded = bundleService.decodeBundleJson(rawJson);
    if (decoded is Failure<FhirBundle>) {
      _setStatus(decoded.error.localizedMessage(context.l10n), isError: true);
      return;
    }
    final bundle = (decoded as Success<FhirBundle>).value;
    final importResult = await bundleService.importBundle(
      bundle,
      mode: BackupRestoreMode.mergeKeepExisting,
      targetProfileId: widget.activeProfileId,
    );
    if (!mounted) return;

    await importResult.when(
      success: (summary) async {
        await widget.onDataImported?.call();
        if (!mounted) return;
        final currentL10n = context.l10n;
        _setStatus(
          currentL10n.backupFhirImportedStatus(
            currentL10n.settingsProfileCount(summary.profilesImported),
            currentL10n.profilesReportCount(summary.reportsImported),
            currentL10n.profilesMetricCount(summary.observationsImported),
            summary.reportsSkipped + summary.observationsSkipped,
          ),
        );
      },
      failure: (error) async =>
          _setStatus(error.localizedMessage(context.l10n), isError: true),
    );
  }

  Future<String?> _promptPasteFhirJson() {
    final l10n = context.l10n;
    return TextInputDialog.show(
      context,
      title: l10n.backupPasteFhirTitle,
      confirmLabel: l10n.backupPasteFhirConfirm,
      hintText: l10n.backupPasteFhirHint,
      maxLines: 6,
      fieldKey: const ValueKey('fhir_paste_json_field'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsLocalBackupTitle)),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            12,
            layout.pageHorizontalPadding,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Center(
              child: PhrIllustration(
                kind: PhrIllustrationKind.offlineQrBackup,
                height: 112,
                semanticsLabel: l10n.backupIllustrationSemantics,
              ),
            ),
            const SizedBox(height: 12),
            if (_statusMessage != null) ...[
              StatusBanner(
                key: const ValueKey('backup_status_banner'),
                message: _statusMessage!,
                isError: _statusIsError,
              ),
              const SizedBox(height: 16),
            ],
            Card(
              child: Padding(
                padding: EdgeInsets.all(layout.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.backupCreateCardTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupCreateCardSubtitle,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.backupIncludePdfsTitle),
                      subtitle: Text(l10n.backupIncludePdfsSubtitle),
                      value: _includeAttachments,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _includeAttachments = v),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('backup_create_passphrase_field'),
                      controller: _backupPassphraseController,
                      obscureText: _obscureBackupPassphrase,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: l10n.backupPassphraseLabel,
                        helperText: l10n.backupPassphraseHelper,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscureBackupPassphrase
                              ? l10n.backupShowPassphraseTooltip
                              : l10n.backupHidePassphraseTooltip,
                          onPressed: () => setState(
                            () => _obscureBackupPassphrase =
                                !_obscureBackupPassphrase,
                          ),
                          icon: Icon(
                            _obscureBackupPassphrase
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('backup_confirm_passphrase_field'),
                      controller: _confirmPassphraseController,
                      obscureText: _obscureBackupPassphrase,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: l10n.backupConfirmPassphraseLabel,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const ValueKey('backup_create_button'),
                      onPressed: _busy ? null : _createBackup,
                      icon: const Icon(Icons.lock_outlined),
                      label: Text(l10n.backupCreateFileButton),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: EdgeInsets.all(layout.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.backupRestoreCardTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupRestoreCardSubtitle,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    ConnectedButtonGroup<BackupRestoreMode>(
                      key: const ValueKey('backup_restore_mode_segmented'),
                      enabled: !_busy,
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
                      selected: _restoreMode,
                      onSelected: (mode) => setState(() => _restoreMode = mode),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('backup_restore_passphrase_field'),
                      controller: _restorePassphraseController,
                      obscureText: _obscureRestorePassphrase,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: l10n.backupPassphraseLabel,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscureRestorePassphrase
                              ? l10n.backupShowPassphraseTooltip
                              : l10n.backupHidePassphraseTooltip,
                          onPressed: () => setState(
                            () => _obscureRestorePassphrase =
                                !_obscureRestorePassphrase,
                          ),
                          icon: Icon(
                            _obscureRestorePassphrase
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      key: const ValueKey('backup_restore_button'),
                      onPressed: _busy ? null : _restoreBackup,
                      icon: const Icon(Icons.restore_rounded),
                      label: Text(l10n.backupSelectFileButton),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: EdgeInsets.all(layout.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.backupFhirCardTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupFhirCardSubtitle,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('fhir_export_button'),
                            onPressed: _busy ? null : _exportFhirBundle,
                            icon: const Icon(Icons.file_upload_outlined),
                            label: Text(l10n.backupExportFhirButton),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('fhir_import_button'),
                            onPressed: _busy ? null : _importFhirBundle,
                            icon: const Icon(Icons.file_download_outlined),
                            label: Text(l10n.backupImportFhirButton),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
