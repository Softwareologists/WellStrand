import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/features/parsing/domain/ai_model_prompt_policy.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/model_download_choice_sheet.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';

class AiModelPromptScreen extends ConsumerStatefulWidget {
  const AiModelPromptScreen({super.key});

  @override
  ConsumerState<AiModelPromptScreen> createState() =>
      _AiModelPromptScreenState();
}

class _AiModelPromptScreenState extends ConsumerState<AiModelPromptScreen> {
  LocalModelSpec? _spec;
  bool _busy = false;

  Future<void> _choose(AiModelOnboardingDecision decision) async {
    final spec = _spec;
    if (spec == null || _busy) return;
    setState(() => _busy = true);
    final controller = ref.read(aiModelPromptControllerProvider);
    final failure = await controller.decide(decision, spec);
    if (!mounted) return;
    if (failure != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
    controller.refresh();
    context.go('/overview');
  }

  @override
  Widget build(BuildContext context) {
    _spec = ref.watch(aiModelPromptSpecProvider).value ?? _spec;
    final spec = _spec;
    final theme = Theme.of(context);
    final overlayStyle =
        (theme.brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        body: ReadableWidthContainer(
          child: SafeArea(
            child: spec == null
                ? const Center(child: LoadingIndicator())
                : Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Read your lab reports on this phone',
                              style: theme.textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              '${Brand.name} can download an AI model that reads lab '
                              'reports without sending them anywhere. Recommended '
                              'for this phone:',
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${userFacingModelName(spec)} · '
                              '${formatModelSize(spec.expectedSizeBytes)}',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Downloaded once from Hugging Face. Used only to '
                              'help extract lab report text — not for medical '
                              'advice or diagnosis.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton(
                                    key: const ValueKey(
                                      'ai_prompt_download_now',
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => _choose(
                                            AiModelOnboardingDecision
                                                .downloadNow,
                                          ),
                                    child: const Text('Download now'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton(
                                    key: const ValueKey('ai_prompt_wifi'),
                                    onPressed: _busy
                                        ? null
                                        : () => _choose(
                                            AiModelOnboardingDecision
                                                .waitForWifi,
                                          ),
                                    child: const Text('Wait for Wi-Fi'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: TextButton(
                                key: const ValueKey('ai_prompt_skip'),
                                onPressed: _busy
                                    ? null
                                    : () => _choose(
                                        AiModelOnboardingDecision
                                            .continueWithoutAi,
                                      ),
                                child: const Text('Continue without AI'),
                              ),
                            ),
                          ],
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
