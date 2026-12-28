import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/features/parsing/data/asset_ml_bundle_loader.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/data/flutter_onnx_runtime_adapter.dart';
import 'package:phr/features/parsing/data/ocr_engine_factory.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';

final ocrEngineProvider = Provider<OcrEngine>((ref) => createOcrEngine());

final heuristicReportExtractorProvider = Provider<HeuristicReportExtractor>(
  (ref) => HeuristicReportExtractor(ref.watch(metricNormalizerProvider)),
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
