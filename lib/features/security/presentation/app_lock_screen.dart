import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:phr/core/theme/system_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/security/presentation/pin_entry_view.dart';

class AppLockScreen extends ConsumerStatefulWidget {
  const AppLockScreen({super.key});

  @override
  ConsumerState<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends ConsumerState<AppLockScreen> {
  String _enteredPin = '';
  bool _isSubmitting = false;
  bool _biometricTriggeredForCurrentLock = false;
  Timer? _lockoutTimer;

  @override
  void dispose() {
    _lockoutTimer?.cancel();
    super.dispose();
  }

  void _syncLockoutTimer(AppLockState lockState, DateTime now) {
    final isLockedOut = lockState.isLockedOutAt(now);
    if (isLockedOut && _lockoutTimer == null) {
      _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final current = ref.read(appLockControllerProvider).value;
        final currentNow = ref.read(appLockClockProvider)();
        if (current == null || !current.isLockedOutAt(currentNow)) {
          _lockoutTimer?.cancel();
          _lockoutTimer = null;
        }
        setState(() {});
      });
    } else if (!isLockedOut && _lockoutTimer != null) {
      _lockoutTimer?.cancel();
      _lockoutTimer = null;
    }
  }

  void _maybeTriggerBiometrics(AppLockState lockState, bool isLockedOut) {
    if (!lockState.isLocked) {
      _biometricTriggeredForCurrentLock = false;
      return;
    }
    if (lockState.biometricsEnabled &&
        lockState.biometricsAvailable &&
        !isLockedOut &&
        !_biometricTriggeredForCurrentLock) {
      _biometricTriggeredForCurrentLock = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          ref
              .read(appLockControllerProvider.notifier)
              .authenticateWithBiometrics(),
        );
      });
    }
  }

  Future<void> _handleDigitPressed(String digit) async {
    if (_isSubmitting || _enteredPin.length >= appLockPinLength) return;
    ref.read(appLockControllerProvider.notifier).clearError();
    final nextPin = '$_enteredPin$digit';
    setState(() {
      _enteredPin = nextPin;
    });
    if (nextPin.length == appLockPinLength) {
      await _submitPin(nextPin);
    }
  }

  void _handleBackspacePressed() {
    if (_isSubmitting || _enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
    });
  }

  Future<void> _submitPin(String pin) async {
    setState(() {
      _isSubmitting = true;
    });
    await ref.read(appLockControllerProvider.notifier).submitPin(pin);
    if (!mounted) return;
    setState(() {
      _enteredPin = '';
      _isSubmitting = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final overlayStyle = edgeToEdgeOverlayStyle(Theme.of(context).brightness);
    final lockAsync = ref.watch(appLockControllerProvider);
    final lockState = lockAsync.value;
    if (lockState == null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: const PopScope(
          canPop: false,
          child: Scaffold(
            body: DisplayFeatureSubScreen(
              child: Center(child: LoadingIndicator()),
            ),
          ),
        ),
      );
    }

    final l10n = context.l10n;
    final now = ref.read(appLockClockProvider)();
    final isLockedOut = lockState.isLockedOutAt(now);
    _syncLockoutTimer(lockState, now);
    _maybeTriggerBiometrics(lockState, isLockedOut);

    String? displayError =
        lockState.error?.localizedMessage(l10n) ?? lockState.errorMessage;
    if (isLockedOut) {
      final remaining = lockState.remainingLockoutAt(now);
      final remainingSeconds = (remaining.inMilliseconds + 999) ~/ 1000;
      displayError = l10n.securityTooManyAttempts(remainingSeconds);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: PopScope(
        canPop: false,
        child: Scaffold(
          body: DisplayFeatureSubScreen(
            child: SafeArea(
              child: PinEntryView(
                header: PhrIllustration(
                  kind: PhrIllustrationKind.vaultLock,
                  height: 108,
                  semanticsLabel: l10n.securityVaultLockedSemantics(Brand.name),
                ),
                title: l10n.securityAppLockedTitle(Brand.name),
                subtitle: isLockedOut
                    ? l10n.securityUnlockPaused
                    : l10n.securityEnterPinPrompt,
                enteredLength: _enteredPin.length,
                errorMessage: displayError,
                isBusy: _isSubmitting,
                isDisabled: isLockedOut,
                showBiometricButton:
                    lockState.biometricsEnabled &&
                    lockState.biometricsAvailable,
                onDigitPressed: (digit) =>
                    unawaited(_handleDigitPressed(digit)),
                onBackspacePressed: _handleBackspacePressed,
                onBiometricPressed: () => unawaited(
                  ref
                      .read(appLockControllerProvider.notifier)
                      .authenticateWithBiometrics(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
