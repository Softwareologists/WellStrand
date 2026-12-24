import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/connected_button_group.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_models.dart';
import 'package:phr/features/qr_transfer/presentation/qr_matrix_view.dart';
import 'package:phr/features/qr_transfer/presentation/qr_transfer_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

enum QrPlaybackSpeed {
  slow('Slow', Duration(milliseconds: 650)),
  normal('Normal', Duration(milliseconds: 350)),
  fast('Fast', Duration(milliseconds: 200));

  const QrPlaybackSpeed(this.label, this.interval);
  final String label;
  final Duration interval;
}

class QrSendScreen extends ConsumerStatefulWidget {
  const QrSendScreen({
    super.key,
    required this.profile,
    this.initialScope = ExportScope.latestSummary,
  });

  final ProfileSummary profile;
  final ExportScope initialScope;

  @override
  ConsumerState<QrSendScreen> createState() => _QrSendScreenState();
}

class _QrSendScreenState extends ConsumerState<QrSendScreen> {
  late ExportScope _scope;
  QrTransferPacket? _packet;
  String? _errorMessage;
  bool _loading = true;

  int _currentIndex = 0;
  bool _isPlaying = true;
  QrPlaybackSpeed _speed = QrPlaybackSpeed.normal;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
    unawaited(_encodeForScope(_scope));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _encodeForScope(ExportScope scope) async {
    _timer?.cancel();
    setState(() {
      _scope = scope;
      _loading = true;
      _errorMessage = null;
      _currentIndex = 0;
    });

    final bundleService = ref.read(qrFhirBundleServicePortProvider);
    final bundleResult = await bundleService.exportProfileBundle(
      profileId: widget.profile.id,
      scope: scope,
      includeDocumentReferences: false,
    );
    if (!mounted || scope != _scope) return;

    if (bundleResult is Failure<FhirBundle>) {
      setState(() {
        _loading = false;
        _packet = null;
        _errorMessage = bundleResult.error.message;
      });
      return;
    }

    final bundle = (bundleResult as Success<FhirBundle>).value;
    final codec = ref.read(qrTransferCodecPortProvider);
    final packetResult = await codec.encodeBundle(
      bundle: bundle,
      scope: scope,
      profileName: widget.profile.displayName,
    );
    if (!mounted || scope != _scope) return;

    packetResult.when(
      success: (packet) {
        setState(() {
          _loading = false;
          _packet = packet;
          _currentIndex = 0;
        });
        _restartTimerIfPlaying();
      },
      failure: (error) {
        setState(() {
          _loading = false;
          _packet = null;
          _errorMessage = error.message;
        });
      },
    );
  }

  void _restartTimerIfPlaying() {
    _timer?.cancel();
    final packet = _packet;
    if (!_isPlaying || packet == null || packet.frames.length <= 1) {
      return;
    }
    _timer = Timer.periodic(_speed.interval, (_) {
      if (!mounted || _packet == null || _packet!.frames.isEmpty) return;
      setState(() {
        _currentIndex = (_currentIndex + 1) % _packet!.frames.length;
      });
    });
  }

  void _togglePlayPause() {
    setState(() => _isPlaying = !_isPlaying);
    _restartTimerIfPlaying();
  }

  void _setSpeed(QrPlaybackSpeed speed) {
    setState(() => _speed = speed);
    _restartTimerIfPlaying();
  }

  void _stepPrevious() {
    final packet = _packet;
    if (packet == null || packet.frames.isEmpty) return;
    _timer?.cancel();
    setState(() {
      _isPlaying = false;
      _currentIndex =
          (_currentIndex - 1 + packet.frames.length) % packet.frames.length;
    });
  }

  void _stepNext() {
    final packet = _packet;
    if (packet == null || packet.frames.isEmpty) return;
    _timer?.cancel();
    setState(() {
      _isPlaying = false;
      _currentIndex = (_currentIndex + 1) % packet.frames.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final layout = context.layoutTokens;

    final packet = _packet;
    final totalFrames = packet?.frames.length ?? 0;
    final currentFrame = (packet != null && totalFrames > 0)
        ? packet.frames[_currentIndex]
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Dynamic QR Transfer')),
      body: ReadableWidthContainer(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            layout.pageHorizontalPadding,
            12,
            layout.pageHorizontalPadding,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text(
              'Sharing ${widget.profile.displayName}\'s health records offline',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Point the receiving phone camera at this screen until all frames complete.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final scope in ExportScope.values)
                  ChoiceChip(
                    label: Text(scope.label),
                    selected: _scope == scope,
                    onSelected: _loading
                        ? null
                        : (_) {
                            if (_scope != scope) {
                              unawaited(_encodeForScope(scope));
                            }
                          },
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(child: LoadingIndicator()),
              )
            else if (_errorMessage != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(layout.cardRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _errorMessage!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: () => unawaited(_encodeForScope(_scope)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (currentFrame != null && packet != null) ...[
              Center(
                child: QrMatrixView(data: currentFrame.rawWireText, size: 260),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: EdgeInsets.all(layout.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            'Frame ${_currentIndex + 1} of $totalFrames',
                            key: const ValueKey('qr_send_frame_counter'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: clinical.normalBg,
                              borderRadius: BorderRadius.circular(
                                layout.chipRadius,
                              ),
                            ),
                            child: Text(
                              'Compressed · ${packet.compressedBytes} B',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: clinical.normalFg,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        value: totalFrames > 0
                            ? (_currentIndex + 1) / totalFrames
                            : 0,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton.outlined(
                            key: const ValueKey('qr_send_prev_button'),
                            tooltip: 'Previous frame',
                            onPressed: totalFrames > 1 ? _stepPrevious : null,
                            icon: const Icon(Icons.skip_previous_rounded),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            key: const ValueKey('qr_send_play_pause_button'),
                            onPressed: totalFrames > 1
                                ? _togglePlayPause
                                : null,
                            icon: Icon(
                              _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(_isPlaying ? 'Pause' : 'Play'),
                          ),
                          const SizedBox(width: 12),
                          IconButton.outlined(
                            key: const ValueKey('qr_send_next_button'),
                            tooltip: 'Next frame',
                            onPressed: totalFrames > 1 ? _stepNext : null,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ConnectedButtonGroup<QrPlaybackSpeed>(
                        key: const ValueKey('qr_send_speed_segmented'),
                        options: [
                          for (final speed in QrPlaybackSpeed.values)
                            ConnectedButtonOption(
                              value: speed,
                              label: speed.label,
                            ),
                        ],
                        selected: _speed,
                        onSelected: _setSpeed,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
