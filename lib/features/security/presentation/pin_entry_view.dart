import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/theme/motion_tokens.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';

class PinEntryView extends StatelessWidget {
  const PinEntryView({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enteredLength,
    this.header,
    this.errorMessage,
    this.isBusy = false,
    this.isDisabled = false,
    this.showBiometricButton = false,
    required this.onDigitPressed,
    required this.onBackspacePressed,
    this.onBiometricPressed,
  });

  final String title;
  final String subtitle;
  final int enteredLength;
  final Widget? header;
  final String? errorMessage;
  final bool isBusy;
  final bool isDisabled;
  final bool showBiometricButton;
  final ValueChanged<String> onDigitPressed;
  final VoidCallback onBackspacePressed;
  final VoidCallback? onBiometricPressed;

  static String? _digitForKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      return '0';
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      return '1';
    }
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
      return '2';
    }
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
      return '3';
    }
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) {
      return '4';
    }
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) {
      return '5';
    }
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) {
      return '6';
    }
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) {
      return '7';
    }
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) {
      return '8';
    }
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) {
      return '9';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clinical = context.clinicalColors;
    final inputBlocked = isBusy || isDisabled;

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (inputBlocked || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.backspace ||
            event.logicalKey == LogicalKeyboardKey.delete) {
          onBackspacePressed();
          return KeyEventResult.handled;
        }
        final digit = _digitForKey(event.logicalKey);
        if (digit != null) {
          onDigitPressed(digit);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 40).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      header ??
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              Icons.lock_outline_rounded,
                              color: colors.onPrimaryContainer,
                              size: 28,
                            ),
                          ),
                      const SizedBox(height: 16),
                      Text(
                        title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      Semantics(
                        label: context.l10n.securityPinEntrySemantics(
                          enteredLength,
                          appLockPinLength,
                        ),
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(appLockPinLength, (index) {
                              final filled = index < enteredLength;
                              return AnimatedContainer(
                                key: ValueKey('pin_dot_$index'),
                                duration: MotionTokens.durationOrZero(
                                  context,
                                  const Duration(milliseconds: 120),
                                ),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: filled
                                      ? colors.primary
                                      : colors.surfaceContainerHighest,
                                  border: Border.all(
                                    color: filled
                                        ? colors.primary
                                        : colors.outline,
                                    width: 1.5,
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (errorMessage != null && errorMessage!.isNotEmpty)
                        Semantics(
                          liveRegion: true,
                          child: Container(
                            key: const ValueKey('lock_error_banner'),
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: clinical.alertBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              errorMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: clinical.alertFg,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 12),
                      _PinKeypad(
                        inputBlocked: inputBlocked,
                        showBiometricButton: showBiometricButton,
                        onDigitPressed: onDigitPressed,
                        onBackspacePressed: onBackspacePressed,
                        onBiometricPressed: onBiometricPressed,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.inputBlocked,
    required this.showBiometricButton,
    required this.onDigitPressed,
    required this.onBackspacePressed,
    this.onBiometricPressed,
  });

  final bool inputBlocked;
  final bool showBiometricButton;
  final ValueChanged<String> onDigitPressed;
  final VoidCallback onBackspacePressed;
  final VoidCallback? onBiometricPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildRow(['1', '2', '3']),
        const SizedBox(height: 12),
        _buildRow(['4', '5', '6']),
        const SizedBox(height: 12),
        _buildRow(['7', '8', '9']),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (showBiometricButton)
              _ActionPadButton(
                key: const ValueKey('pin_key_biometric'),
                tooltip: context.l10n.securityUnlockBiometricsTooltip,
                icon: Icons.fingerprint_rounded,
                onPressed: inputBlocked ? null : onBiometricPressed,
              )
            else
              const SizedBox(width: 72, height: 56),
            _DigitPadButton(
              digit: '0',
              onPressed: inputBlocked ? null : () => onDigitPressed('0'),
            ),
            _ActionPadButton(
              key: const ValueKey('pin_key_backspace'),
              tooltip: context.l10n.securityBackspaceTooltip,
              icon: Icons.backspace_outlined,
              onPressed: inputBlocked ? null : onBackspacePressed,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits
          .map(
            (digit) => _DigitPadButton(
              digit: digit,
              onPressed: inputBlocked ? null : () => onDigitPressed(digit),
            ),
          )
          .toList(),
    );
  }
}

class _DigitPadButton extends StatelessWidget {
  const _DigitPadButton({required this.digit, required this.onPressed});

  final String digit;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 72, minHeight: 56),
      child: FilledButton.tonal(
        key: ValueKey('pin_key_$digit'),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          backgroundColor: colors.surfaceContainerHighest,
          foregroundColor: colors.onSurface,
        ),
        onPressed: onPressed,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            digit,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionPadButton extends StatelessWidget {
  const _ActionPadButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 72, minHeight: 56),
      child: IconButton(
        tooltip: tooltip,
        iconSize: 26,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }
}
