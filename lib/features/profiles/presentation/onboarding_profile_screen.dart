import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:phr/core/theme/system_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profile_form.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class OnboardingProfileScreen extends ConsumerStatefulWidget {
  const OnboardingProfileScreen({super.key});

  @override
  ConsumerState<OnboardingProfileScreen> createState() =>
      _OnboardingProfileScreenState();
}

class _OnboardingProfileScreenState
    extends ConsumerState<OnboardingProfileScreen> {
  bool _submitting = false;
  String? _errorMessage;

  Future<void> _submit(ProfileInput input) async {
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final result = await ref
        .read(profilesControllerProvider.notifier)
        .createProfile(input, makeActive: true);
    if (!mounted) return;

    result.when(
      success: (_) {
        setState(() => _submitting = false);
      },
      failure: (error) {
        setState(() {
          _submitting = false;
          _errorMessage = error.localizedMessage(context.l10n);
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final layout = context.layoutTokens;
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
                        const SizedBox(height: 8),
                        Center(
                          child: PhrIllustration(
                            kind: PhrIllustrationKind.onboardingVault,
                            height: 132,
                            semanticsLabel: l10n.profilesOnboardingSemantics(
                              Brand.name,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          l10n.profilesOnboardingEyebrow(
                            Brand.name.toUpperCase(),
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.profilesOnboardingTitle,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.profilesOnboardingSubtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 20),
                        ProfileForm(
                          submitLabel: l10n.profilesCreateProfile,
                          isSubmitting: _submitting,
                          errorMessage: _errorMessage,
                          onSubmit: _submit,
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
