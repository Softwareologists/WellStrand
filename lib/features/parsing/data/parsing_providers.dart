import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/feature_flags.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
import 'package:phr/core/security/security_providers.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/asset_ml_bundle_loader.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/data/file_local_model_manager.dart';
import 'package:phr/features/parsing/data/flutter_onnx_runtime_adapter.dart';
import 'package:phr/features/parsing/data/http_byok_llm_client.dart';
import 'package:phr/features/parsing/data/method_channel_device_capability_service.dart';
import 'package:phr/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:phr/features/parsing/data/method_channel_model_download_scheduler.dart';
import 'package:phr/features/parsing/data/model_download_reconcile.dart';
import 'package:phr/features/parsing/data/ocr_engine_factory.dart';
import 'package:phr/features/parsing/data/secure_byok_settings_repository.dart';
import 'package:phr/features/parsing/domain/byok_config_service.dart';
import 'package:phr/features/parsing/domain/byok_llm_extractor.dart';
import 'package:phr/features/parsing/domain/byok_models.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_download.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final deviceCapabilityServiceProvider = Provider<DeviceCapabilityService>(
  (ref) => MethodChannelDeviceCapabilityService(),
);

final deviceCapabilityProvider = FutureProvider<Result<DeviceCapability>>(
  (ref) => ref.watch(deviceCapabilityServiceProvider).getCapabilities(),
);

final modelCompatibilityEvaluatorProvider =
    Provider<ModelCompatibilityEvaluator>(
      (ref) => const ModelCompatibilityEvaluator(),
    );

final localModelManagerProvider = FutureProvider<LocalModelManager>((
  ref,
) async {
  final dir = await getApplicationSupportDirectory();
  final manager = FileLocalModelManager(
    modelsDir: Directory(p.join(dir.path, 'models')),
    db: ref.watch(appDatabaseProvider),
    capabilityService: ref.watch(deviceCapabilityServiceProvider),
    compatibilityEvaluator: ref.watch(modelCompatibilityEvaluatorProvider),
  );
  return manager;
});

final modelDownloadSchedulerProvider = Provider<ModelDownloadScheduler>(
  (ref) => MethodChannelModelDownloadScheduler(
    capabilityService: ref.watch(deviceCapabilityServiceProvider),
  ),
);

final modelDownloadReconcilerServiceProvider =
    FutureProvider<ModelDownloadReconciler>((ref) async {
      return ModelDownloadReconciler(
        await ref.watch(localModelManagerProvider.future),
        ref.watch(modelDownloadSchedulerProvider),
        ref.watch(localLlmRuntimeProvider),
      );
    });

/// Verifies finished background downloads at startup and on every completed
/// update. Read once from the app shell to start it.
final modelDownloadReconcilerProvider = Provider<void>((ref) {
  var disposed = false;
  StreamSubscription<ModelDownloadStatus>? subscription;
  ref.onDispose(() {
    disposed = true;
    subscription?.cancel();
  });
  Future(() async {
    try {
      final reconciler = await ref.read(
        modelDownloadReconcilerServiceProvider.future,
      );
      if (disposed) return;
      subscription = watchModelDownloads(
        reconciler,
        ref.read(modelDownloadSchedulerProvider),
      );
    } catch (error) {
      logLocalLlm('download_reconcile_failed', {
        'error': error.runtimeType.toString(),
      });
    }
  });
});

final modelCompatibilityProvider =
    FutureProvider<Result<List<ModelCompatibilityAssessment>>>((ref) async {
      final profileResult = await ref.watch(
        deviceProfileRecommendationProvider.future,
      );
      return profileResult.when(
        success: (rec) => Success(rec.assessments),
        failure: Failure.new,
      );
    });

final deviceProfileRecommendationProvider =
    FutureProvider<Result<DeviceProfileRecommendation>>((ref) async {
      final capabilityResult = await ref.watch(deviceCapabilityProvider.future);
      return capabilityResult.when(
        success: (capability) async {
          final manager = await ref.watch(localModelManagerProvider.future);
          final installedIds = <String>{};
          for (final spec in manager.catalog) {
            final pathResult = await manager.getInstalledModelPath(spec.id);
            if (pathResult is Success<String?> && pathResult.value != null) {
              installedIds.add(spec.id);
            }
          }
          final evaluator = ref.watch(modelCompatibilityEvaluatorProvider);
          return Success(
            evaluator.evaluateProfile(
              capability: capability,
              catalog: manager.catalog,
              installedModelIds: installedIds,
            ),
          );
        },
        failure: Failure.new,
      );
    });

final ocrEngineProvider = Provider<OcrEngine>((ref) => createOcrEngine());

final llmExtractionJsonParserProvider = Provider<LlmExtractionJsonParser>(
  (ref) => LlmExtractionJsonParser(ref.watch(metricNormalizerProvider)),
);

final localLlmRuntimeProvider = Provider<MethodChannelLocalLlmRuntime>((ref) {
  final runtime = MethodChannelLocalLlmRuntime();
  ref.onDispose(runtime.dispose);
  runtime.ready = _restoreActiveModel(ref, runtime);
  return runtime;
});

Future<void> _restoreActiveModel(
  Ref ref,
  MethodChannelLocalLlmRuntime runtime,
) async {
  try {
    final capability = await ref.read(deviceCapabilityProvider.future);
    if (capability is Success<DeviceCapability>) {
      runtime.threads = capability.value.platform == 'android'
          ? 0
          : min(4, capability.value.cpuCores);
    }
    final manager = await ref.read(localModelManagerProvider.future);
    final activeResult = await manager.getActiveModelId();
    final activeId = activeResult is Success<String?>
        ? activeResult.value
        : null;
    if (activeId == null) return;
    final spec = manager.catalog.where((s) => s.id == activeId).firstOrNull;
    final pathResult = await manager.getInstalledModelPath(activeId);
    final path = pathResult is Success<String?> ? pathResult.value : null;
    if (spec == null || path == null) {
      await manager.setActiveModelId(null);
      logLocalLlm('active_model_missing', {'model': activeId});
      return;
    }
    await runtime.setActiveModel(spec, path);
  } catch (error) {
    logLocalLlm('active_model_restore_failed', {
      'error': error.runtimeType.toString(),
    });
  }
}

final heuristicReportExtractorProvider = Provider<HeuristicReportExtractor>(
  (ref) => HeuristicReportExtractor(ref.watch(metricNormalizerProvider)),
);

final extractionHybridAuditorProvider = Provider<ExtractionHybridAuditor>(
  (ref) => ExtractionHybridAuditor(
    normalizer: ref.watch(metricNormalizerProvider),
    heuristicExtractor: ref.watch(heuristicReportExtractorProvider),
  ),
);

final localLlmExtractorProvider = Provider<LocalLlmExtractor>(
  (ref) => LocalLlmExtractor(
    runtime: ref.watch(localLlmRuntimeProvider),
    jsonParser: ref.watch(llmExtractionJsonParserProvider),
    hybridAuditor: ref.watch(extractionHybridAuditorProvider),
  ),
);

final byokLlmClientProvider = Provider<HttpByokLlmClient>((ref) {
  final client = HttpByokLlmClient();
  ref.onDispose(client.dispose);
  return client;
});

final byokSettingsRepositoryProvider = Provider<ByokSettingsRepository>(
  (ref) => SecureByokSettingsRepository(
    db: ref.watch(appDatabaseProvider),
    secureKeyStore: ref.watch(secureKeyStoreProvider),
  ),
);

final byokConfigServiceProvider = Provider<ByokConfigService>(
  (ref) => ByokConfigService(
    settingsRepository: ref.watch(byokSettingsRepositoryProvider),
    client: ref.watch(byokLlmClientProvider),
  ),
);

final byokLlmExtractorProvider = Provider<ByokLlmExtractor>(
  (ref) => ByokLlmExtractor(
    client: ref.watch(byokLlmClientProvider),
    settingsRepository: ref.watch(byokSettingsRepositoryProvider),
    jsonParser: ref.watch(llmExtractionJsonParserProvider),
    hybridAuditor: ref.watch(extractionHybridAuditorProvider),
  ),
);

final layoutTemplateRepositoryProvider = Provider<LayoutTemplateRepository>(
  (ref) => DriftLayoutTemplateRepository(
    db: ref.watch(appDatabaseProvider),
    payloadCodec: ref.watch(compressedPayloadCodecProvider),
  ),
);

final layoutFingerprinterProvider = Provider<LayoutFingerprinter>(
  (ref) => const LayoutFingerprinter(),
);

final layoutTemplateLearnerProvider = Provider<LayoutTemplateLearner>(
  (ref) => LayoutTemplateLearner(
    fingerprinter: ref.watch(layoutFingerprinterProvider),
    repository: ref.watch(layoutTemplateRepositoryProvider),
  ),
);

final learnedTemplateExtractorProvider = Provider<LearnedTemplateExtractor>(
  (ref) => LearnedTemplateExtractor(
    fingerprinter: ref.watch(layoutFingerprinterProvider),
    repository: ref.watch(layoutTemplateRepositoryProvider),
    normalizer: ref.watch(metricNormalizerProvider),
  ),
);

final parsingPipelineProvider = Provider<ParsingPipeline>(
  (ref) => ParsingPipeline(
    extractors: [
      ref.watch(learnedTemplateExtractorProvider),
      ref.watch(localLlmExtractorProvider),
      if (kCloudAiEnabled) ref.watch(byokLlmExtractorProvider),
      ref.watch(heuristicReportExtractorProvider),
    ],
  ),
);

final draftToFhirMapperProvider = Provider<DraftToFhirMapper>(
  (ref) => DraftToFhirMapper(ref.watch(metricNormalizerProvider)),
);

final onnxRuntimeProvider = Provider<OnnxRuntimePort>(
  (ref) => FlutterOnnxRuntimeAdapter(),
);

final mlBundleProvider = FutureProvider<LoadedMlBundle?>((ref) async {
  final loader = AssetMlBundleLoader(
    runtime: ref.watch(onnxRuntimeProvider),
    normalizer: ref.watch(metricNormalizerProvider),
  );
  final loaded = await loader.tryLoad();
  if (loaded != null) {
    ref.onDispose(() {
      unawaited(loaded.dispose());
    });
  }
  return loaded;
});
