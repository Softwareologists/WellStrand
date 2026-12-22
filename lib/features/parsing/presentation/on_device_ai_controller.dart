import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:phr/features/parsing/domain/model_download.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/model_download_choice_sheet.dart';

/// Loads the device recommendation fresh, so installs and deletes show up.
final onDeviceAiRecommendationPortProvider =
    Provider<Future<Result<DeviceProfileRecommendation>> Function()>(
      (ref) => throw UnimplementedError(
        'onDeviceAiRecommendationPortProvider must be overridden.',
      ),
    );

final onDeviceAiModelManagerPortProvider = FutureProvider<LocalModelManager>(
  (ref) => throw UnimplementedError(
    'onDeviceAiModelManagerPortProvider must be overridden.',
  ),
);

final onDeviceAiSchedulerPortProvider = Provider<ModelDownloadScheduler>(
  (ref) => throw UnimplementedError(
    'onDeviceAiSchedulerPortProvider must be overridden.',
  ),
);

/// Verifies finished downloads and returns the statuses worth showing.
final onDeviceAiReconcilePortProvider =
    Provider<Future<List<ModelDownloadStatus>> Function()>(
      (ref) => throw UnimplementedError(
        'onDeviceAiReconcilePortProvider must be overridden.',
      ),
    );

final onDeviceAiRuntimePortProvider = Provider<OnDeviceAiRuntime>(
  (ref) => throw UnimplementedError(
    'onDeviceAiRuntimePortProvider must be overridden.',
  ),
);

abstract class OnDeviceAiRuntime {
  Future<void> setActiveModel(LocalModelSpec? spec, String? path);

  Future<void> unload(LlmUnloadReason reason);
}

class OnDeviceAiState {
  const OnDeviceAiState({
    required this.assessments,
    required this.recommended,
    required this.installedIds,
    required this.activeId,
    required this.statuses,
    this.supported = true,
  });

  final List<ModelCompatibilityAssessment> assessments;
  final LocalModelSpec? recommended;
  final Set<String> installedIds;
  final String? activeId;
  final Map<String, ModelDownloadStatus> statuses;
  final bool supported;

  OnDeviceAiState withStatuses(Map<String, ModelDownloadStatus> next) =>
      OnDeviceAiState(
        assessments: assessments,
        recommended: recommended,
        installedIds: installedIds,
        activeId: activeId,
        statuses: next,
        supported: supported,
      );
}

final onDeviceAiControllerProvider =
    AsyncNotifierProvider.autoDispose<OnDeviceAiController, OnDeviceAiState>(
      OnDeviceAiController.new,
    );

class OnDeviceAiController extends AsyncNotifier<OnDeviceAiState> {
  @override
  Future<OnDeviceAiState> build() async {
    final subscription = ref
        .read(onDeviceAiSchedulerPortProvider)
        .updates
        .listen(_onUpdate);
    ref.onDispose(subscription.cancel);
    return _load();
  }

  Future<OnDeviceAiState> _load() async {
    final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
    final recommendation = await ref.read(
      onDeviceAiRecommendationPortProvider,
    )();
    final rec = switch (recommendation) {
      Success(:final value) => value,
      Failure(:final error) => throw error,
    };
    final reconciled = await ref.read(onDeviceAiReconcilePortProvider)();
    final installed = <String>{};
    for (final spec in manager.catalog) {
      final path = await manager.getInstalledModelPath(spec.id);
      if (path is Success<String?> && path.value != null) {
        installed.add(spec.id);
      }
    }
    final active = await manager.getActiveModelId();
    return OnDeviceAiState(
      assessments: rec.assessments,
      recommended: rec.recommendedModel,
      installedIds: installed,
      activeId: active is Success<String?> ? active.value : null,
      supported: await ref.read(aiModelPromptSupportedPortProvider)(),
      statuses: {
        for (final s in reconciled)
          if (s.state != ModelDownloadState.completed) s.modelId: s,
      },
    );
  }

  /// Keeps the previous data when the reload fails, so a transient error does
  /// not replace the model list with the error page.
  Future<Result<void>> _reload() async {
    try {
      final next = await _load();
      if (ref.mounted) state = AsyncData(next);
      return const Success(null);
    } catch (error) {
      return Failure(
        error is AppFailure
            ? error
            : StorageFailure('Could not refresh the model list: $error'),
      );
    }
  }

  void _onUpdate(ModelDownloadStatus status) {
    final current = state.value;
    if (current == null) return;
    if (status.state == ModelDownloadState.completed) {
      unawaited(_reload());
      return;
    }
    final next = Map<String, ModelDownloadStatus>.of(current.statuses);
    if (status.state == ModelDownloadState.none) {
      next.remove(status.modelId);
    } else {
      next[status.modelId] = status;
    }
    state = AsyncData(current.withStatuses(next));
  }

  Future<Result<void>> download(
    LocalModelSpec spec,
    ModelDownloadChoice choice,
  ) async {
    unawaited(
      ref
          .read(backgroundProcessingServiceProvider)
          .requestNotificationPermission(),
    );
    final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
    final before = state.value?.statuses[spec.id];
    final result = await ref
        .read(onDeviceAiSchedulerPortProvider)
        .enqueue(
          spec,
          partPath: manager.partPathFor(spec),
          unmeteredOnly: choice == ModelDownloadChoice.wifi,
        );
    if (result is Failure<void>) return result;
    final current = state.value;
    if (ref.mounted && current != null && current.statuses[spec.id] == before) {
      final next = Map<String, ModelDownloadStatus>.of(current.statuses)
        ..[spec.id] = ModelDownloadStatus(
          modelId: spec.id,
          state: choice == ModelDownloadChoice.wifi
              ? ModelDownloadState.queued
              : ModelDownloadState.running,
          totalBytes: spec.expectedSizeBytes,
        );
      state = AsyncData(current.withStatuses(next));
    }
    return result;
  }

  Future<Result<void>> cancel(LocalModelSpec spec) async {
    final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
    final result = await ref
        .read(onDeviceAiSchedulerPortProvider)
        .cancel(spec.id);
    if (result is Failure<void>) return result;
    await manager.discardPartial(spec.id);
    final declined = await manager.recordDeclined(spec.id);
    final current = state.value;
    if (ref.mounted && current != null) {
      final next = Map<String, ModelDownloadStatus>.of(current.statuses)
        ..remove(spec.id);
      state = AsyncData(current.withStatuses(next));
    }
    return declined;
  }

  Future<Result<void>> activate(LocalModelSpec spec) async {
    final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
    final pathResult = await manager.getInstalledModelPath(spec.id);
    final path = pathResult is Success<String?> ? pathResult.value : null;
    if (path == null) {
      return const Failure(ValidationFailure('This model is not installed.'));
    }
    final set = await manager.setActiveModelId(spec.id);
    if (set is Failure<void>) return set;
    await ref.read(onDeviceAiRuntimePortProvider).setActiveModel(spec, path);
    return _reload();
  }

  Future<Result<void>> delete(LocalModelSpec spec) async {
    final manager = await ref.read(onDeviceAiModelManagerPortProvider.future);
    final runtime = ref.read(onDeviceAiRuntimePortProvider);
    final wasActive = state.value?.activeId == spec.id;
    await runtime.unload(LlmUnloadReason.deleted);
    final result = await manager.deleteModel(spec.id);
    if (result is Failure<bool>) return Failure(result.error);
    if (wasActive) {
      await manager.setActiveModelId(null);
      await runtime.setActiveModel(null, null);
    }
    final declined = await manager.recordDeclined(spec.id);
    final reloaded = await _reload();
    return declined is Failure<void> ? declined : reloaded;
  }
}
