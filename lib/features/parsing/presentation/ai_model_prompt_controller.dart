import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/ai_model_prompt_policy.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_controller.dart';

final aiModelDecisionStorePortProvider = Provider<AiModelDecisionStore>(
  (ref) => throw UnimplementedError(
    'aiModelDecisionStorePortProvider must be overridden.',
  ),
);

final aiModelPromptSupportedPortProvider = Provider<Future<bool> Function()>(
  (ref) => throw UnimplementedError(
    'aiModelPromptSupportedPortProvider must be overridden.',
  ),
);

class _DecidedFlag {
  bool value = false;
}

/// Set once the user chose in this session, even when saving the choice
/// failed, so the redirect never traps them on the prompt.
final aiModelPromptDecidedProvider = Provider<_DecidedFlag>(
  (ref) => _DecidedFlag(),
);

/// The model the one-time prompt offers, or null when no prompt is due.
/// Computed once per launch and refreshed only by [AiModelPromptController],
/// so deleting a model later never brings the prompt back.
final aiModelPromptSpecProvider = FutureProvider<LocalModelSpec?>((ref) async {
  if (ref.read(aiModelPromptDecidedProvider).value) return null;
  final supported = await ref.read(aiModelPromptSupportedPortProvider)();
  if (!supported) return null;
  final recommendation = await ref.read(onDeviceAiRecommendationPortProvider)();
  final recommended = switch (recommendation) {
    Success(:final value) => value.recommendedModel,
    Failure() => null,
  };
  if (recommended == null) return null;
  final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
  final decision = await ref.read(aiModelDecisionStorePortProvider).load();
  var anyInstalled = false;
  for (final spec in manager.catalog) {
    final path = await manager.getInstalledModelPath(spec.id);
    if (path is Success<String?> && path.value != null) anyInstalled = true;
  }
  final declined = await manager.isDeclined(recommended.id);
  if (anyInstalled || decision is! Success<AiModelOnboardingDecision?>) {
    return null;
  }
  if (decision.value != null) return null;
  if (declined is Success<bool> && declined.value) return null;
  return recommended;
});

final aiModelPromptNeededProvider = FutureProvider<bool>(
  (ref) async => await ref.watch(aiModelPromptSpecProvider.future) != null,
);

final aiModelPromptControllerProvider = Provider<AiModelPromptController>(
  AiModelPromptController.new,
);

class AiModelPromptController {
  AiModelPromptController(this._ref);

  final Ref _ref;

  /// Records the decision first, so a crash before queuing never re-prompts
  /// and re-queues, then queues the download when asked to. Returns the
  /// failure to show, if any.
  Future<AppFailure?> decide(
    AiModelOnboardingDecision decision,
    LocalModelSpec spec,
  ) async {
    AppFailure? failure;
    final saved = await _ref
        .read(aiModelDecisionStorePortProvider)
        .save(decision);
    _ref.read(aiModelPromptDecidedProvider).value = true;
    if (saved is Failure<void>) failure = saved.error;
    if (decision != AiModelOnboardingDecision.continueWithoutAi) {
      try {
        await _ref
            .read(backgroundProcessingServiceProvider)
            .requestNotificationPermission();
        final manager = await _ref.read(
          onDeviceAiModelManagerPortProvider.future,
        );
        final result = await _ref
            .read(onDeviceAiSchedulerPortProvider)
            .enqueue(
              spec,
              partPath: manager.partPathFor(spec),
              unmeteredOnly: decision == AiModelOnboardingDecision.waitForWifi,
            );
        if (result is Failure<void>) failure = result.error;
      } catch (error) {
        failure = StorageFailure('Could not start the download: $error');
      }
    }
    return failure;
  }

  void refresh() => _ref.invalidate(aiModelPromptSpecProvider);
}
