import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:phr/core/theme/system_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

/// First-launch prompt that offers to restore the auto-backup found on a new
/// phone. [onRestored] runs after a successful restore, before the prompt is
/// cleared, so the caller can reload what the restore replaced.
class RestoreBackupScreen extends ConsumerStatefulWidget {
  const RestoreBackupScreen({super.key, this.onRestored});

  final Future<void> Function()? onRestored;

  @override
  ConsumerState<RestoreBackupScreen> createState() =>
      _RestoreBackupScreenState();
}

class _RestoreBackupScreenState extends ConsumerState<RestoreBackupScreen> {
  final _passphrase = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    if (_busy) return;
    final pending = ref.read(pendingRestoreProvider.notifier);
    setState(() {
      _busy = true;
      _error = null;
    });
    final Result<Object?> result;
    try {
      result = await ref
          .read(autoBackupControllerProvider.notifier)
          .restoreCurrent(_passphrase.text);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.l10n.restoreError;
        });
      }
      return;
    }
    if (!mounted) return;
    switch (result) {
      case Success():
        try {
          await widget.onRestored?.call();
        } on Object {
          if (mounted) setState(() => _busy = false);
        } finally {
          pending.clear();
        }
      case Failure(:final error):
        setState(() {
          _busy = false;
          _error = error is AuthFailure
              ? context.l10n.cloudBackupWrongPassphrase
              : context.l10n.restoreError;
        });
    }
  }

  Future<void> _startFresh() async {
    if (_busy) return;
    final pending = ref.read(pendingRestoreProvider.notifier);
    setState(() => _busy = true);
    try {
      await ref.read(autoBackupControllerProvider.notifier).startFresh();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.l10n.restoreStartFreshError;
        });
      }
      return;
    }
    if (mounted) setState(() => _busy = false);
    pending.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
    final createdAt = ref.watch(pendingRestoreProvider)?.createdAt;
    final prompt = createdAt == null
        ? l10n.cloudBackupRestoreEarlierDialogTitle
        : l10n.restoreFromDatePrompt(
            formatShortDate(createdAt, locale: l10n.localeName),
          );

    final overlayStyle = edgeToEdgeOverlayStyle(theme.brightness);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        body: DisplayFeatureSubScreen(
          child: ReadableWidthContainer(
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(layout.pageHorizontalPadding),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(prompt, style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('restore_backup_passphrase'),
                          controller: _passphrase,
                          obscureText: true,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: l10n.backupPassphraseLabel,
                            errorText: _error,
                          ),
                          onSubmitted: (_) => _restore(),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          key: const ValueKey('restore_backup_restore'),
                          onPressed: _busy ? null : _restore,
                          child: _busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(l10n.cloudBackupRestoreButton),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const ValueKey('restore_backup_start_fresh'),
                          onPressed: _busy ? null : _startFresh,
                          child: Text(l10n.restoreStartFreshButton),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
