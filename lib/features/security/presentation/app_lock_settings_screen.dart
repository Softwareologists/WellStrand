import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/security/presentation/pin_entry_view.dart';

class AppLockSettingsScreen extends ConsumerWidget {
  const AppLockSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lockAsync = ref.watch(appLockControllerProvider);
    final layout = context.layoutTokens;

    return Scaffold(
      appBar: AppBar(title: const Text('App Lock')),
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
                    'Unable to load security settings: $error',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => ref.invalidate(appLockControllerProvider),
                    child: const Text('Retry'),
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
                            'Protect Your Health Records',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Require a 6-digit PIN or device biometrics when opening ${Brand.name} or returning from the background.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            key: const ValueKey('setup_pin_lock_button'),
                            onPressed: () =>
                                unawaited(_startEnablePinFlow(context, ref)),
                            icon: const Icon(Icons.lock_outline_rounded),
                            label: const Text('Set Up PIN Lock'),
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
                        title: const Text(
                          'Block screenshots & app switcher preview',
                        ),
                        subtitle: const Text(
                          'Hides health records from screenshots, screen recordings, and Recents',
                        ),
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
                      title: const Text('Biometric Unlock'),
                      subtitle: Text(
                        lockState.biometricsAvailable
                            ? 'Unlock with Face ID or fingerprint'
                            : 'Unavailable on this device',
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
                      title: const Text(
                        'Block screenshots & app switcher preview',
                      ),
                      subtitle: const Text(
                        'Hides health records from screenshots, screen recordings, and Recents',
                      ),
                      value: lockState.blockScreenshots,
                      onChanged: (enabled) => unawaited(
                        _toggleBlockScreenshots(context, ref, enabled),
                      ),
                    ),
                    ListTile(
                      key: const ValueKey('auto_lock_timeout_tile'),
                      leading: const Icon(Icons.timer_outlined),
                      title: const Text('Auto-Lock'),
                      subtitle: Text(lockState.autoLockTimeout.label),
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
                      title: const Text('Change PIN'),
                      subtitle: const Text('Update your 6-digit unlock PIN'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(_startRotatePinFlow(context, ref)),
                    ),
                    ListTile(
                      key: const ValueKey('lock_now_tile'),
                      leading: const Icon(Icons.lock_clock_outlined),
                      title: const Text('Lock Now'),
                      subtitle: const Text('Immediately require unlock'),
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
                        'Turn Off App Lock',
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error.message)));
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error.message)));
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
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Auto-Lock Timeout',
                    style: Theme.of(sheetContext)
                        .textTheme
                        .titleMediumEmphasized,
                  ),
                ),
              ),
              for (final option in AutoLockTimeout.values)
                ListTile(
                  key: ValueKey('timeout_option_${option.storageValue}'),
                  title: Text(option.label),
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.error.message)));
    }
  }

  Future<void> _startEnablePinFlow(BuildContext context, WidgetRef ref) async {
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: 'Set Up PIN Lock',
          mode: _PinWorkflowMode.enable,
          onEnable: (pin) => ref
              .read(appLockControllerProvider.notifier)
              .enablePinLock(pin: pin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('App lock enabled')));
  }

  Future<void> _startRotatePinFlow(BuildContext context, WidgetRef ref) async {
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: 'Change PIN',
          mode: _PinWorkflowMode.rotate,
          onRotate: (currentPin, newPin) => ref
              .read(appLockControllerProvider.notifier)
              .rotatePin(currentPin: currentPin, newPin: newPin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('PIN updated')));
  }

  Future<void> _startDisablePinFlow(BuildContext context, WidgetRef ref) async {
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PinWorkflowScreen(
          appBarTitle: 'Turn Off App Lock',
          mode: _PinWorkflowMode.disable,
          onDisable: (currentPin) => ref
              .read(appLockControllerProvider.notifier)
              .disablePinLock(currentPin: currentPin),
        ),
      ),
    );
    if (!context.mounted || completed != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('App lock turned off')));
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

  String get _stepTitle {
    return switch (widget.mode) {
      _PinWorkflowMode.enable =>
        _step == 0 ? 'Create a 6-digit PIN' : 'Confirm your PIN',
      _PinWorkflowMode.rotate => switch (_step) {
        0 => 'Enter Current PIN',
        1 => 'Enter New PIN',
        _ => 'Confirm New PIN',
      },
      _PinWorkflowMode.disable => 'Enter Current PIN',
    };
  }

  String get _stepSubtitle {
    return switch (widget.mode) {
      _PinWorkflowMode.enable =>
        _step == 0
            ? 'Choose a 6-digit PIN to lock your health records'
            : 'Re-enter your 6-digit PIN to confirm',
      _PinWorkflowMode.rotate => switch (_step) {
        0 => 'Verify your current 6-digit PIN',
        1 => 'Choose a new 6-digit PIN',
        _ => 'Re-enter your new 6-digit PIN to confirm',
      },
      _PinWorkflowMode.disable =>
        'Confirm your current PIN to turn off app lock',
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
            _errorMessage = 'PINs did not match. Try again.';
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
              _errorMessage = 'New PIN must be different from current PIN.';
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
            _errorMessage = 'New PINs did not match. Try again.';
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
          _errorMessage = error.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.appBarTitle)),
      body: SafeArea(
        child: PinEntryView(
          title: _stepTitle,
          subtitle: _stepSubtitle,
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
