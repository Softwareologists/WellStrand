import 'dart:convert';
import 'dart:isolate';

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

typedef _ParsedMlArtifacts = ({
  LoincInt8Index index,
  WordPieceTokenizer tokenizer,
  LgbmTreeEvaluator ranker,
  LgbmTreeEvaluator acceptGate,
  Map<String, List<String>> aliasMap,
});

_ParsedMlArtifacts _parseMlArtifacts({
  required Uint8List vectorsBytes,
  required Uint8List scalesF16Bytes,
  required Uint8List metaGzipBytes,
  required String tokenizerJson,
  required String rankerText,
  required String gateText,
  required String gateCalJson,
  String? aliasesJson,
}) {
  final index = LoincInt8Index.fromBytes(
    vectorsBytes: vectorsBytes,
    scalesF16Bytes: scalesF16Bytes,
    metaGzipBytes: metaGzipBytes,
  );
  final tokenizer = WordPieceTokenizer.fromJsonString(tokenizerJson);
  final ranker = LgbmTreeEvaluator.parse(rankerText);
  final acceptGate = LgbmTreeEvaluator.parse(
    gateText,
    calibrationJson: gateCalJson,
  );
  final aliasMap = _parseAliasMap(aliasesJson);
  return (
    index: index,
    tokenizer: tokenizer,
    ranker: ranker,
    acceptGate: acceptGate,
    aliasMap: aliasMap,
  );
}

Map<String, List<String>> _parseAliasMap(String? rawJson) {
  if (rawJson == null || rawJson.trim().isEmpty) return const {};
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map<String, dynamic>) return const {};
  return {
    for (final entry in decoded.entries)
      if (entry.value is List)
        entry.key: [for (final code in entry.value as List) code.toString()],
  };
}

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

  Future<({OnnxSessionPort? session, String? calibrationJson})> _tryLoadTier1(
    AssetBundle assets,
  ) async {
    try {
      final session = await runtime.createSessionFromAsset(
        '$assetPrefix/tier1_tagger_int8.onnx',
      );
      final calJson = await assets.loadString(
        '$assetPrefix/tier1_calibration.json',
      );
      return (session: session, calibrationJson: calJson);
    } on Object {
      return (session: null, calibrationJson: null);
    }
  }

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
      (
        tokenizerJson,
        rankerText,
        gateText,
        gateCalJson,
        vecData,
        scaleData,
        metaData,
      ) = await (
        assets.loadString('$assetPrefix/loinc_tokenizer.json'),
        assets.loadString('$assetPrefix/loinc_ranker.txt'),
        assets.loadString('$assetPrefix/accept_gate.txt'),
        assets.loadString('$assetPrefix/accept_gate_cal.json'),
        assets.load('$assetPrefix/loinc_index_int8.bin'),
        assets.load('$assetPrefix/loinc_index_scales_f16.bin'),
        assets.load('$assetPrefix/loinc_index_meta.json.gz'),
      ).wait;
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

    final vectorsBytes = vecData.buffer.asUint8List(
      vecData.offsetInBytes,
      vecData.lengthInBytes,
    );
    final scalesF16Bytes = scaleData.buffer.asUint8List(
      scaleData.offsetInBytes,
      scaleData.lengthInBytes,
    );
    final metaGzipBytes = metaData.buffer.asUint8List(
      metaData.offsetInBytes,
      metaData.lengthInBytes,
    );

    String? aliasesJson;
    try {
      aliasesJson = await assets.loadString('$assetPrefix/loinc_aliases.json');
    } on Object {
      aliasesJson = null;
    }

    final (parsed, tier1) = await (
      Isolate.run(
        () => _parseMlArtifacts(
          vectorsBytes: vectorsBytes,
          scalesF16Bytes: scalesF16Bytes,
          metaGzipBytes: metaGzipBytes,
          tokenizerJson: tokenizerJson,
          rankerText: rankerText,
          gateText: gateText,
          gateCalJson: gateCalJson,
          aliasesJson: aliasesJson,
        ),
      ),
      _tryLoadTier1(assets),
    ).wait;

    sw.stop();
    logMl('bundle_loaded', {
      'ms': sw.elapsedMilliseconds,
      'loinc_records': parsed.index.records.length,
      'has_tier1': tier1.session != null,
      'gate_trees': parsed.acceptGate.trees.length,
      'gate_threshold': parsed.acceptGate.acceptThreshold,
    });

    return LoadedMlBundle(
      loincService: HybridLoincService(
        normalizer: normalizer,
        encoderSession: encoderSession,
        tokenizer: parsed.tokenizer,
        index: parsed.index,
        ranker: parsed.ranker,
        aliasMap: parsed.aliasMap,
        enableAliasFastPath: true,
      ),
      acceptGate: parsed.acceptGate,
      tier1Session: tier1.session,
      tier1CalibrationJson: tier1.calibrationJson,
    );
  }
}
