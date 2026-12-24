import 'dart:async';

import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_download.dart';

/// Verifies every download that native code reports as completed, activates
/// the model when none is active, and clears the native state so the next
/// launch does not hash the file again. Returns the statuses Dart decided:
/// `completed` for a verified install, `failed` for a hash mismatch, and the
/// native status for downloads still in flight.
Future<List<ModelDownloadStatus>> reconcileModelDownloads(
  LocalModelManager manager,
  ModelDownloadScheduler scheduler,
  MethodChannelLocalLlmRuntime runtime,
) async {
  await runtime.ready;
  final results = <ModelDownloadStatus>[];
  for (final spec in manager.catalog) {
    final statusResult = await scheduler.status(spec.id);
    if (statusResult is! Success<ModelDownloadStatus>) continue;
    final status = statusResult.value;
    if (status.state != ModelDownloadState.completed) {
      if (status.state != ModelDownloadState.none) results.add(status);
      continue;
    }
    final installedResult = await manager.getInstalledModelPath(spec.id);
    final alreadyInstalled =
        installedResult is Success<String?> && installedResult.value != null;
    if (alreadyInstalled) {
      await scheduler.cancel(spec.id);
      continue;
    }
    final install = await manager.verifyAndInstall(spec);
    await scheduler.cancel(spec.id);
    switch (install) {
      case Failure(:final error):
        results.add(
          ModelDownloadStatus(
            modelId: spec.id,
            state: ModelDownloadState.failed,
            totalBytes: status.totalBytes,
            error: error.message,
          ),
        );
      case Success(:final value):
        results.add(
          ModelDownloadStatus(
            modelId: spec.id,
            state: ModelDownloadState.completed,
            receivedBytes: value.verifiedBytes,
            totalBytes: value.verifiedBytes,
          ),
        );
        final active = await manager.getActiveModelId();
        if (active is Success<String?> && active.value == spec.id) {
          await runtime.setActiveModel(spec, value.filePath);
        }
    }
  }
  return results;
}

/// Runs [reconcileModelDownloads] one at a time. The app shell and the
/// On-device AI screen share one instance, so a finished download is never
/// verified twice at once.
class ModelDownloadReconciler {
  ModelDownloadReconciler(this._manager, this._scheduler, this._runtime);

  final LocalModelManager _manager;
  final ModelDownloadScheduler _scheduler;
  final MethodChannelLocalLlmRuntime _runtime;
  Future<void> _tail = Future<void>.value();

  Future<List<ModelDownloadStatus>> reconcile() {
    final run = _tail.then(
      (_) => reconcileModelDownloads(_manager, _scheduler, _runtime),
    );
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }
}

/// Reconciles once now and again on every `completed` update.
StreamSubscription<ModelDownloadStatus> watchModelDownloads(
  ModelDownloadReconciler reconciler,
  ModelDownloadScheduler scheduler,
) {
  Future<void> run() async {
    try {
      await reconciler.reconcile();
    } catch (error) {
      logLocalLlm('download_reconcile_failed', {
        'error': error.runtimeType.toString(),
      });
    }
  }

  unawaited(run());
  return scheduler.updates
      .where((s) => s.state == ModelDownloadState.completed)
      .listen((_) => unawaited(run()));
}
