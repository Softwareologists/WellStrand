import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

export 'package:phr/features/backup/domain/backup_models.dart' show ExportScope;

Future<void> showExportShareSheet(
  BuildContext context, {
  required ProfileSummary profile,
  ValueChanged<ExportScope>? onShareViaDynamicQr,
  ValueChanged<ExportScope>? onOpenPdfReport,
  VoidCallback? onScanQrToReceive,
  VoidCallback? onOpenLocalBackup,
  BackupFilePort? filePort,
  required Future<Result<FhirBundle>> Function(ExportScope scope)
  onExportScopedBundle,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ExportShareSheet(
      profile: profile,
      onShareViaDynamicQr: onShareViaDynamicQr,
      onOpenPdfReport: onOpenPdfReport,
      onScanQrToReceive: onScanQrToReceive,
      onOpenLocalBackup: onOpenLocalBackup,
      filePort: filePort,
      onExportScopedBundle: onExportScopedBundle,
    ),
  );
}

class _ExportShareSheet extends ConsumerStatefulWidget {
  const _ExportShareSheet({
    required this.profile,
    this.onShareViaDynamicQr,
    this.onOpenPdfReport,
    this.onScanQrToReceive,
    this.onOpenLocalBackup,
    this.filePort,
    required this.onExportScopedBundle,
  });

  final ProfileSummary profile;
  final ValueChanged<ExportScope>? onShareViaDynamicQr;
  final ValueChanged<ExportScope>? onOpenPdfReport;
  final VoidCallback? onScanQrToReceive;
  final VoidCallback? onOpenLocalBackup;
  final BackupFilePort? filePort;
  final Future<Result<FhirBundle>> Function(ExportScope scope)
  onExportScopedBundle;

  @override
  ConsumerState<_ExportShareSheet> createState() => _ExportShareSheetState();
}

class _ExportShareSheetState extends ConsumerState<_ExportShareSheet> {
  ExportScope _scope = ExportScope.latestSummary;
  bool _exportingFile = false;
  String? _statusMessage;

  Future<void> _exportHealthRecordFile() async {
    setState(() {
      _exportingFile = true;
      _statusMessage = null;
    });

    final result = await widget.onExportScopedBundle(_scope);
    if (!mounted) return;

    await result.when(
      success: (bundle) async {
        final formatted = const JsonEncoder.withIndent('  ')
            .convert(bundle.toJson());
        final reportCount = bundle.entries
            .whereType<FhirDiagnosticReport>()
            .length;
        final obsCount = bundle.entries.whereType<FhirObservation>().length;

        final filePort = widget.filePort;
        if (filePort != null) {
          final fileSlug = sanitizeFileName(
            widget.profile.displayName,
            fallback: 'profile',
          );
          final saveResult = await filePort.saveFile(
            suggestedFileName: '$fileSlug-records.json',
            mimeType: 'application/json',
            bytes: Uint8List.fromList(utf8.encode(formatted)),
          );
          if (!mounted) return;
          final l10n = context.l10n;
          final saved = await saveResult.when(
            success: (path) async {
              if (path != null) {
                setState(() {
                  _exportingFile = false;
                  _statusMessage = l10n.exportSavedFileStatus(
                    widget.profile.displayName,
                    l10n.profilesReportCount(reportCount),
                    l10n.profilesMetricCount(obsCount),
                    path,
                  );
                });
              } else {
                setState(() {
                  _exportingFile = false;
                  _statusMessage = l10n.exportCancelled;
                });
              }
              return true;
            },
            failure: (_) async => false,
          );
          if (saved) return;
        }

        await Clipboard.setData(ClipboardData(text: formatted));
        if (!mounted) return;
        final l10n = context.l10n;
        setState(() {
          _exportingFile = false;
          _statusMessage = l10n.exportCopiedFileStatus(
            widget.profile.displayName,
            l10n.profilesReportCount(reportCount),
            l10n.profilesMetricCount(obsCount),
          );
        });
      },
      failure: (error) async {
        setState(() {
          _exportingFile = false;
          _statusMessage = error.localizedMessage(context.l10n);
        });
      },
    );
  }

  String _scopeLabel(AppLocalizations l10n, ExportScope scope) =>
      switch (scope) {
        ExportScope.latestSummary => l10n.exportScopeLatestSummary,
        ExportScope.last12Months => l10n.exportScopeLast12Months,
        ExportScope.allRecords => l10n.exportScopeAllRecords,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    final reportLabel = l10n.profilesReportCount(widget.profile.reportCount);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          layout.pageHorizontalPadding,
          0,
          layout.pageHorizontalPadding,
          24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.settingsExportShareTitle,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.profile.displayName} · $reportLabel',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.commonDone),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              l10n.exportWhatToInclude,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final scope in ExportScope.values)
                  ChoiceChip(
                    label: Text(_scopeLabel(l10n, scope)),
                    selected: _scope == scope,
                    onSelected: (_) => setState(() => _scope = scope),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _ExportOptionCard(
              icon: Icons.qr_code_2_rounded,
              title: l10n.exportShareViaQrTitle,
              subtitle: l10n.exportShareViaQrSubtitle,
              highlighted: true,
              onTap: widget.onShareViaDynamicQr == null
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onShareViaDynamicQr!(_scope);
                    },
            ),
            const SizedBox(height: 10),
            _ExportOptionCard(
              icon: Icons.picture_as_pdf_outlined,
              title: l10n.exportDoctorPdfTitle,
              subtitle: l10n.exportDoctorPdfSubtitle,
              onTap: widget.onOpenPdfReport == null
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onOpenPdfReport!(_scope);
                    },
            ),
            const SizedBox(height: 10),
            _ExportOptionCard(
              icon: Icons.file_download_outlined,
              title: l10n.exportHealthFileTitle,
              subtitle: l10n.exportHealthFileSubtitle(
                widget.profile.displayName,
              ),
              isLoading: _exportingFile,
              onTap: _exportingFile ? null : _exportHealthRecordFile,
            ),
            if (widget.onOpenLocalBackup != null) ...[
              const SizedBox(height: 10),
              _ExportOptionCard(
                icon: Icons.lock_reset_outlined,
                title: l10n.exportLocalBackupTitle,
                subtitle: l10n.exportLocalBackupSubtitle,
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenLocalBackup!();
                },
              ),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.surfaceContainerHigh,
              ),
              onPressed: widget.onScanQrToReceive == null
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onScanQrToReceive!();
                    },
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: Text(l10n.exportScanQrButton),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(_statusMessage!, style: theme.textTheme.bodyMedium),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExportOptionCard extends StatelessWidget {
  const _ExportOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.highlighted = false,
    this.isLoading = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool highlighted;
  final bool isLoading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final layout = context.layoutTokens;

    return Material(
      color: highlighted ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(layout.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(layout.cardRadius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(layout.cardPadding),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: highlighted
                      ? colors.surfaceContainerLow
                      : colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: highlighted
                      ? colors.onPrimaryContainer
                      : colors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isLoading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
