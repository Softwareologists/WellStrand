import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/text_input_dialog.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/qr_transfer/domain/qr_scanner_port.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_codec.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_models.dart';
import 'package:phr/features/qr_transfer/presentation/qr_transfer_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class QrReceiveScreen extends ConsumerStatefulWidget {
  const QrReceiveScreen({super.key, this.activeProfileId, this.onDataImported});

  final String? activeProfileId;
  final Future<void> Function()? onDataImported;

  @override
  ConsumerState<QrReceiveScreen> createState() => _QrReceiveScreenState();
}

class _QrReceiveScreenState extends ConsumerState<QrReceiveScreen> {
  late QrTransferReassembler _reassembler;
  QrScannerPort? _scanner;
  StreamSubscription<String>? _scanSubscription;

  bool _cameraAvailable = false;
  QrReassemblyProgress? _progress;
  String? _warningMessage;
  FhirBundle? _decodedBundle;
  bool _decoding = false;
  bool _importing = false;
  String? _importResultMessage;

  @override
  void initState() {
    super.initState();
    _reassembler = ref.read(qrTransferCodecPortProvider).createReassembler();
    _scanner = ref.read(qrScannerPortProvider);
    unawaited(_initScanner());
  }

  @override
  void dispose() {
    unawaited(_scanSubscription?.cancel());
    if (_scanner != null) {
      unawaited(_scanner!.stopScanning());
    }
    super.dispose();
  }

  Future<void> _initScanner() async {
    final scanner = _scanner;
    if (scanner == null) return;

    final availResult = await scanner.isCameraAvailable();
    if (!mounted) return;
    final available = availResult is Success<bool> && availResult.value;
    setState(() => _cameraAvailable = available);

    if (available) {
      _scanSubscription = scanner.scanFrames().listen(
        _handleScannedFrame,
        onError: (Object error) {
          if (!mounted) return;
          setState(
            () =>
                _warningMessage = context.l10n.qrReceiveScannerError('$error'),
          );
        },
      );
    }
  }

  void _handleScannedFrame(String raw) {
    if (_decodedBundle != null || _decoding) return;
    final progress = _reassembler.ingestFrame(raw);
    if (!mounted) return;

    setState(() {
      _progress = progress;
      _warningMessage = switch (progress.status) {
        QrFrameIngestStatus.rejectedInvalidFormat ||
        QrFrameIngestStatus.rejectedChecksumMismatch ||
        QrFrameIngestStatus.rejectedSessionMismatch => progress.errorMessage,
        QrFrameIngestStatus.accepted || QrFrameIngestStatus.duplicate => null,
      };
    });

    if (progress.isComplete) {
      unawaited(_decodeAssembledBundle());
    }
  }

  Future<void> _decodeAssembledBundle() async {
    final epoch = _sessionEpoch;
    setState(() => _decoding = true);
    final result = await _reassembler.assembleAndDecode();
    if (!mounted || epoch != _sessionEpoch) return;
    result.when(
      success: (bundle) {
        setState(() {
          _decoding = false;
          _decodedBundle = bundle;
          _warningMessage = null;
        });
      },
      failure: (error) {
        setState(() {
          _decoding = false;
          _warningMessage = error.localizedMessage(context.l10n);
        });
      },
    );
  }

  Future<void> _importReceivedBundle() async {
    final bundle = _decodedBundle;
    if (bundle == null) return;

    setState(() {
      _importing = true;
      _warningMessage = null;
    });

    final bundleService = ref.read(qrFhirBundleServicePortProvider);
    final result = await bundleService.importBundle(
      bundle,
      mode: BackupRestoreMode.mergeKeepExisting,
      targetProfileId: widget.activeProfileId,
    );
    if (!mounted) return;

    await result.when(
      success: (summary) async {
        await widget.onDataImported?.call();
        if (!mounted) return;
        final l10n = context.l10n;
        setState(() {
          _importing = false;
          _importResultMessage = l10n.qrReceiveImportedSummary(
            l10n.settingsProfileCount(summary.profilesImported),
            l10n.profilesReportCount(summary.reportsImported),
            l10n.profilesMetricCount(summary.observationsImported),
          );
        });
      },
      failure: (error) async {
        setState(() {
          _importing = false;
          _warningMessage = error.localizedMessage(context.l10n);
        });
      },
    );
  }

  int _sessionEpoch = 0;

  void _resetSession() {
    _sessionEpoch++;
    _reassembler.reset();
    setState(() {
      _progress = null;
      _warningMessage = null;
      _decodedBundle = null;
      _decoding = false;
      _importResultMessage = null;
    });
  }

  Future<void> _promptManualFramePaste() async {
    final l10n = context.l10n;
    final raw = await TextInputDialog.show(
      context,
      title: l10n.qrReceivePasteTitle,
      confirmLabel: l10n.qrReceivePasteConfirm,
      hintText: l10n.qrReceivePasteHint,
      maxLines: 4,
      fieldKey: const ValueKey('qr_receive_paste_field'),
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;

    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) {
        _handleScannedFrame(trimmed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final progress = _progress;
    final received = progress?.receivedCount ?? 0;
    final total = progress?.totalFrames ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.qrReceiveTitle),
        actions: [
          TextButton(onPressed: _resetSession, child: Text(l10n.commonReset)),
        ],
      ),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            12,
            layout.pageHorizontalPadding,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Card(
              child: Padding(
                padding: EdgeInsets.all(layout.cardPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _cameraAvailable
                              ? Icons.qr_code_scanner_rounded
                              : Icons.devices_other_rounded,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _cameraAvailable
                                ? l10n.qrReceiveCameraActive
                                : l10n.qrReceiveWaiting,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      total > 0
                          ? l10n.qrReceiveProgress(received, total)
                          : l10n.qrReceiveNoFrames,
                      key: const ValueKey('qr_receive_progress_label'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: total > 0 ? received / total : 0,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    if (total > 0) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var i = 1; i <= total; i++)
                            Builder(
                              builder: (context) {
                                final receivedFrame =
                                    progress?.receivedIndices.contains(i) ??
                                    false;
                                return Semantics(
                                  label: receivedFrame
                                      ? l10n.qrReceiveFrameReceivedSemantics(i)
                                      : l10n.qrReceiveFramePendingSemantics(i),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: receivedFrame
                                          ? clinical.normalBg
                                          : clinical.tonalCard,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: receivedFrame
                                            ? clinical.normalFg
                                            : colors.outlineVariant,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (receivedFrame) ...[
                                          Icon(
                                            Icons.check_rounded,
                                            size: 12,
                                            color: clinical.normalFg,
                                          ),
                                          const SizedBox(width: 2),
                                        ],
                                        Text(
                                          '$i',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: receivedFrame
                                                    ? clinical.normalFg
                                                    : colors.onSurfaceVariant,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const ValueKey('qr_receive_paste_button'),
                      onPressed: _promptManualFramePaste,
                      icon: const Icon(Icons.paste_rounded, size: 18),
                      label: Text(l10n.qrReceivePasteButton),
                    ),
                  ],
                ),
              ),
            ),
            if (_warningMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('qr_receive_warning_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(layout.cardRadius),
                ),
                child: Text(
                  _warningMessage!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
            if (_decoding) ...[
              const SizedBox(height: 24),
              const Center(child: LoadingIndicator()),
            ],
            if (_decodedBundle != null) ...[
              const SizedBox(height: 16),
              _ReceivedBundleSummaryCard(
                bundle: _decodedBundle!,
                importing: _importing,
                importResultMessage: _importResultMessage,
                onImport: _importReceivedBundle,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReceivedBundleSummaryCard extends StatelessWidget {
  const _ReceivedBundleSummaryCard({
    required this.bundle,
    required this.importing,
    required this.importResultMessage,
    required this.onImport,
  });

  final FhirBundle bundle;
  final bool importing;
  final String? importResultMessage;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final patients = bundle.entries.whereType<FhirPatient>().toList();
    final reports = bundle.entries.whereType<FhirDiagnosticReport>().toList();
    final observations = bundle.entries.whereType<FhirObservation>().toList();

    final patientNames = patients.isEmpty
        ? l10n.qrReceiveActiveProfile
        : patients.map((p) => p.displayName).join(', ');

    return Card(
      key: const ValueKey('qr_receive_review_card'),
      child: Padding(
        padding: EdgeInsets.all(layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.qrReceiveReadyToImport,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              l10n.qrReceiveProfileLine(patientNames),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              l10n.qrReceiveBundleCounts(
                l10n.profilesReportCount(reports.length),
                l10n.qrReceiveLabMetricCount(observations.length),
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (importResultMessage != null)
              Container(
                key: const ValueKey('qr_receive_import_success'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: clinical.normalBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  importResultMessage!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: clinical.normalFg,
                  ),
                ),
              )
            else
              FilledButton.icon(
                key: const ValueKey('qr_receive_import_button'),
                onPressed: importing ? null : onImport,
                icon: const Icon(Icons.download_done_rounded),
                label: Text(l10n.qrReceiveImportRecords),
              ),
          ],
        ),
      ),
    );
  }
}
