import 'package:flutter/services.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';

export 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';

/// Loads the build-time bundled ML artifacts from `assets/ml/`.
/// Returns `null` when binaries are absent (e.g. local dev checkout without
/// running `tool/fetch_ml_bundle.sh`), so callers fall back cleanly to the
/// pure-Dart Stage 0/1/3a extractor.
class AssetMlBundleLoader {
  const AssetMlBundleLoader({
    required this.runtime,
    required this.normalizer,
    this.assetPrefix = 'assets/ml',
  });

  final OnnxRuntimePort runtime;
  final MetricNormalizer normalizer;
  final String assetPrefix;

  Future<LoadedMlBundle?> tryLoad({AssetBundle? bundle}) async {
    final sw = Stopwatch()..start();
    final assets = bundle ?? rootBundle;
    final String tokenizerJson;
    final String rankerText;
    final String gateText;
    final String gateCalJson;
    final ByteData vecData;
    final ByteData scaleData;
    final ByteData metaData;
    try {
      tokenizerJson = await assets.loadString(
        '$assetPrefix/loinc_tokenizer.json',
      );
      rankerText = await assets.loadString('$assetPrefix/loinc_ranker.txt');
      gateText = await assets.loadString('$assetPrefix/accept_gate.txt');
      gateCalJson = await assets.loadString(
        '$assetPrefix/accept_gate_cal.json',
      );
      vecData = await assets.load('$assetPrefix/loinc_index_int8.bin');
      scaleData = await assets.load('$assetPrefix/loinc_index_scales_f16.bin');
      metaData = await assets.load('$assetPrefix/loinc_index_meta.json.gz');
    } on Object {
      sw.stop();
      logMl('bundle_unavailable', {
        'ms': sw.elapsedMilliseconds,
        'reason': 'assets_missing',
      });
      return null;
    }

    final OnnxSessionPort encoderSession;
    try {
      encoderSession = await runtime.createSessionFromAsset(
        '$assetPrefix/loinc_encoder_int8.onnx',
      );
    } on Object {
      sw.stop();
      logMl('bundle_unavailable', {
        'ms': sw.elapsedMilliseconds,
        'reason': 'onnx_init_failed',
      });
      return null;
    }
    OnnxSessionPort? tier1Session;
    String? tier1CalJson;
    try {
      tier1Session = await runtime.createSessionFromAsset(
        '$assetPrefix/tier1_tagger_int8.onnx',
      );
      tier1CalJson = await assets.loadString(
        '$assetPrefix/tier1_calibration.json',
      );
    } on Object {
      tier1Session = null;
      tier1CalJson = null;
    }

    final index = LoincInt8Index.fromBytes(
      vectorsBytes: vecData.buffer.asUint8List(
        vecData.offsetInBytes,
        vecData.lengthInBytes,
      ),
      scalesF16Bytes: scaleData.buffer.asUint8List(
        scaleData.offsetInBytes,
        scaleData.lengthInBytes,
      ),
      metaGzipBytes: metaData.buffer.asUint8List(
        metaData.offsetInBytes,
        metaData.lengthInBytes,
      ),
    );
    final tokenizer = WordPieceTokenizer.fromJsonString(tokenizerJson);
    final ranker = LgbmTreeEvaluator.parse(rankerText);
    final acceptGate = LgbmTreeEvaluator.parse(
      gateText,
      calibrationJson: gateCalJson,
    );

    sw.stop();
    logMl('bundle_loaded', {
      'ms': sw.elapsedMilliseconds,
      'loinc_records': index.records.length,
      'has_tier1': tier1Session != null,
      'gate_trees': acceptGate.trees.length,
      'gate_threshold': acceptGate.acceptThreshold,
    });

    return LoadedMlBundle(
      loincService: HybridLoincService(
        normalizer: normalizer,
        encoderSession: encoderSession,
        tokenizer: tokenizer,
        index: index,
        ranker: ranker,
      ),
      acceptGate: acceptGate,
      tier1Session: tier1Session,
      tier1CalibrationJson: tier1CalJson,
    );
  }
}
