import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/security/presentation/pin_entry_view.dart';

class AppLockSettingsScreen extends ConsumerWidget {
  const AppLockSettingsScreen({super.key});

  String _timeoutLabel(AppLocalizations l10n, AutoLockTimeout option) =>
      switch (option) {
        AutoLockTimeout.immediate => l10n.securityTimeoutImmediate,
        AutoLockTimeout.thirtySeconds => l10n.securityTimeout30s,
        AutoLockTimeout.oneMinute => l10n.securityTimeout1m,
        AutoLockTimeout.fiveMinutes => l10n.securityTimeout5m,
        AutoLockTimeout.fifteenMinutes => l10n.securityTimeout15m,
        AutoLockTimeout.never => l10n.securityTimeoutNever,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final lockAsync = ref.watch(appLockControllerProvider);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsAppLockTitle)),
      body: ReadableWidthContainer(
        child: lockAsync.when(
          loading: () => const Center(child: LoadingIndicator()),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.securityLoadSettingsError('$error'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(appLockControllerProvider),
                    child: Text(l10n.commonRetry),
                  ),
                ],
              ),
            ),
          ),
          data: (lockState) {
            if (!lockState.isLockEnabled) {
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  layout.pageHorizontalPadding,
                  16,
                  layout.pageHorizontalPadding,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  Card(
                    child: Padding(
                      padding: EdgeInsets.all(layout.cardPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.securityProtectRecordsTitle,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.securityProtectRecordsBody(Brand.name),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            key: const ValueKey('setup_pin_lock_button'),
                            onPressed: () =>
                                unawaited(_startEnablePinFlow(context, ref)),
                            icon: const Icon(Icons.lock_outline_rounded),
                            label: Text(l10n.securitySetupPinLock),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SegmentedListGroup(
                    children: [
                      SwitchListTile.adaptive(
                        key: const ValueKey('block_screenshots_switch'),
                        title: Text(l10n.securityBlockScreenshotsTitle),
                        subtitle: Text(l10n.securityBlockScreenshotsSubtitle),
                        value: lockState.blockScreenshots,
                        onChanged: (enabled) => unawaited(
                          _toggleBlockScreenshots(context, ref, enabled),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }

            return ListView(
              padding: EdgeInsets.fromLTRB(
                layout.pageHorizontalPadding,
                16,
                layout.pageHorizontalPadding,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                SegmentedListGroup(
                  children: [
                    SwitchListTile.adaptive(
                      key: const ValueKey('biometric_unlock_switch'),
                      title: Text(l10n.securityBiometricUnlockTitle),
                      subtitle: Text(
                        lockState.biometricsAvailable
                            ? l10n.securityBiometricAvailableSubtitle
                            : l10n.securityBiometricUnavailableSubtitle,
                      ),
                      value: lockState.biometricsEnabled,
                      onChanged: lockState.biometricsAvailable
                          ? (enabled) => unawaited(
                              _toggleBiometrics(context, ref, enabled),
                            )
                          : null,
                    ),
                    SwitchListTile.adaptive(
                      key: const ValueKey('block_screenshots_switch'),
                      title: Text(l10n.securityBlockScreenshotsTitle),
                      subtitle: Text(l10n.securityBlockScreenshotsSubtitle),
                      value: lockState.blockScreenshots,
                      onChanged: (enabled) => unawaited(
                        _toggleBlockScreenshots(context, ref, enabled),
                      ),
                    ),
                    ListTile(
                      key: const ValueKey('auto_lock_timeout_tile'),
                      leading: const Icon(Icons.timer_outlined),
                      title: Text(l10n.securityAutoLockTitle),
                      subtitle: Text(
                        _timeoutLabel(l10n, lockState.autoLockTimeout),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(
                        _pickAutoLockTimeout(
                          context,
                          ref,
                          lockState.autoLockTimeout,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SegmentedListGroup(
                  children: [
                    ListTile(
                      key: const ValueKey('change_pin_tile'),
                      leading: const Icon(Icons.pin_outlined),
                      title: Text(l10n.securityChangePinTitle),
                      subtitle: Text(l10n.securityChangePinSubtitle),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_startRotatePinFlow(context, ref)),
                    ),
                    ListTile(
                      key: const ValueKey('lock_now_tile'),
                      leading: const Icon(Icons.lock_clock_outlined),
                      title: Text(l10n.securityLockNowTitle),
                      subtitle: Text(l10n.securityLockNowSubtitle),
                      onTap: () => ref
                          .read(appLockControllerProvider.notifier)
                          .lockNow(),
                    ),
                    ListTile(
                      key: const ValueKey('turn_off_app_lock_tile'),
                      leading: Icon(
                        Icons.lock_open_rounded,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        l10n.securityTurnOffAppLock,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () =>
                          unawaited(_startDisablePinFlow(context, ref)),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _toggleBiometrics(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final result = await ref
        .read(appLockControllerProvider.notifier)
        .setBiometricsEnabled(enabled);
    if (!context.mounted) return;
    if (result is Failure<void>) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error.localizedMessage(context.l10n))),
      );
    }
  }

  Future<void> _toggleBlockScreenshots(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    final result = await ref
        .read(appLockControllerProvider.notifier)
        .setBlockScreenshots(enabled);
    if (!context.mounted) return;
    if (result is Failure<void>) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error.localizedMessage(context.l10n))),
      );
    }
  }

  Future<void> _pickAutoLockTimeout(
    BuildContext context,
    WidgetRef ref,
    AutoLockTimeout current,
  ) async {
    final selected = await showModalBottomSheet<AutoLockTimeout>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final l10n = sheetContext.l10n;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l10n.securityAutoLockTimeoutTitle,
                    style: Theme.of(sheetContext)
                        .textTheme
                        .titleMediumEmphasized,
                  ),
                ),
              ),
              for (final option in AutoLockTimeout.values)
                ListTile(
                  key: ValueKey('timeout_option_${option.storageValue}'),
                  title: Text(_timeoutLabel(l10n, option)),
                  trailing: option == current
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(option),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );

    if (selected == null || selected == current || !context.mounted) return;
    final result = await ref
        .read(appLockControllerProvider.notifier)
        .setAutoLockTimeout(selected);
    if (!context.mounted) return;
    if (result is Failure<void>) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error.localizedMessage(context.l10n))),
      );
    }
  }

  Future<void> _startEnablePinFlow(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: l10n.securitySetupPinLock,
          mode: _PinWorkflowMode.enable,
          onEnable: (pin) => ref
              .read(appLockControllerProvider.notifier)
              .enablePinLock(pin: pin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.securityAppLockEnabled)),
    );
  }

  Future<void> _startRotatePinFlow(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: l10n.securityChangePinTitle,
          mode: _PinWorkflowMode.rotate,
          onRotate: (currentPin, newPin) => ref
              .read(appLockControllerProvider.notifier)
              .rotatePin(currentPin: currentPin, newPin: newPin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.securityPinUpdated)));
  }

  Future<void> _startDisablePinFlow(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: l10n.securityTurnOffAppLock,
          mode: _PinWorkflowMode.disable,
          onDisable: (currentPin) => ref
              .read(appLockControllerProvider.notifier)
              .disablePinLock(currentPin: currentPin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.securityAppLockTurnedOff)),
    );
  }
}

enum _PinWorkflowMode { enable, rotate, disable }

class _PinWorkflowScreen extends StatefulWidget {
  const _PinWorkflowScreen({
    required this.appBarTitle,
    required this.mode,
    this.onEnable,
    this.onRotate,
    this.onDisable,
  });

  final String appBarTitle;
  final _PinWorkflowMode mode;
  final Future<Result<void>> Function(String pin)? onEnable;
  final Future<Result<void>> Function(String currentPin, String newPin)?
  onRotate;
  final Future<Result<void>> Function(String currentPin)? onDisable;

  @override
  State<_PinWorkflowScreen> createState() => _PinWorkflowScreenState();
}

class _PinWorkflowScreenState extends State<_PinWorkflowScreen> {
  int _step = 0;
  String _entered = '';
  String? _currentPin;
  String? _firstNewPin;
  String? _errorMessage;
  bool _isBusy = false;

  String _stepTitle(AppLocalizations l10n) {
    return switch (widget.mode) {
      _PinWorkflowMode.enable =>
        _step == 0 ? l10n.securityCreatePinTitle : l10n.securityConfirmPinTitle,
      _PinWorkflowMode.rotate => switch (_step) {
        0 => l10n.securityEnterCurrentPinTitle,
        1 => l10n.securityEnterNewPinTitle,
        _ => l10n.securityConfirmNewPinTitle,
      },
      _PinWorkflowMode.disable => l10n.securityEnterCurrentPinTitle,
    };
  }

  String _stepSubtitle(AppLocalizations l10n) {
    return switch (widget.mode) {
      _PinWorkflowMode.enable =>
        _step == 0
            ? l10n.securityCreatePinSubtitle
            : l10n.securityConfirmPinSubtitle,
      _PinWorkflowMode.rotate => switch (_step) {
        0 => l10n.securityEnterCurrentPinSubtitle,
        1 => l10n.securityEnterNewPinSubtitle,
        _ => l10n.securityConfirmNewPinSubtitle,
      },
      _PinWorkflowMode.disable => l10n.securityDisablePinSubtitle,
    };
  }

  Future<void> _onDigit(String digit) async {
    if (_isBusy || _entered.length >= appLockPinLength) return;
    final next = '$_entered$digit';
    setState(() {
      _entered = next;
      _errorMessage = null;
    });
    if (next.length == appLockPinLength) {
      await _advance(next);
    }
  }

  void _onBackspace() {
    if (_isBusy || _entered.isEmpty) return;
    setState(() {
      _entered = _entered.substring(0, _entered.length - 1);
    });
  }

  Future<void> _advance(String pin) async {
    switch (widget.mode) {
      case _PinWorkflowMode.enable:
        if (_step == 0) {
          setState(() {
            _firstNewPin = pin;
            _entered = '';
            _step = 1;
          });
          return;
        }
        if (pin != _firstNewPin) {
          setState(() {
            _firstNewPin = null;
            _entered = '';
            _step = 0;
            _errorMessage = context.l10n.securityPinsMismatchError;
          });
          return;
        }
        setState(() => _isBusy = true);
        final result = await widget.onEnable!(pin);
        if (!mounted) return;
        _handleFinalResult(result, resetToStep: 0);

      case _PinWorkflowMode.rotate:
        if (_step == 0) {
          setState(() {
            _currentPin = pin;
            _entered = '';
            _step = 1;
          });
          return;
        }
        if (_step == 1) {
          if (pin == _currentPin) {
            setState(() {
              _entered = '';
              _errorMessage = context.l10n.securityNewPinSameError;
            });
            return;
          }
          setState(() {
            _firstNewPin = pin;
            _entered = '';
            _step = 2;
          });
          return;
        }
        if (pin != _firstNewPin) {
          setState(() {
            _firstNewPin = null;
            _entered = '';
            _step = 1;
            _errorMessage = context.l10n.securityNewPinsMismatchError;
          });
          return;
        }
        setState(() => _isBusy = true);
        final result = await widget.onRotate!(_currentPin!, pin);
        if (!mounted) return;
        _handleFinalResult(result, resetToStep: 0);

      case _PinWorkflowMode.disable:
        setState(() => _isBusy = true);
        final result = await widget.onDisable!(pin);
        if (!mounted) return;
        _handleFinalResult(result, resetToStep: 0);
    }
  }

  void _handleFinalResult(Result<void> result, {required int resetToStep}) {
    switch (result) {
      case Success<void>():
        Navigator.of(context).pop(true);
      case Failure<void>(error: final error):
        setState(() {
          _isBusy = false;
          _entered = '';
          _currentPin = null;
          _firstNewPin = null;
          _step = resetToStep;
          _errorMessage = error.localizedMessage(context.l10n);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(widget.appBarTitle)),
      body: SafeArea(
        child: PinEntryView(
          title: _stepTitle(l10n),
          subtitle: _stepSubtitle(l10n),
          enteredLength: _entered.length,
          errorMessage: _errorMessage,
          isBusy: _isBusy,
          onDigitPressed: (digit) => unawaited(_onDigit(digit)),
          onBackspacePressed: _onBackspace,
        ),
      ),
    );
  }
}
