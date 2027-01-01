import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/page_label_features.dart';
import 'package:phr/features/parsing/domain/page_labeler.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';

export 'package:phr/features/parsing/domain/loaded_ml_bundle.dart';

typedef _ParsedMlArtifacts = ({
  LoincInt8Index index,
  WordPieceTokenizer tokenizer,
  LgbmTreeEvaluator ranker,
  LgbmTreeEvaluator acceptGate,
  Map<String, List<String>> aliasMap,
  Set<String> knownUnits,
});

_ParsedMlArtifacts _parseMlArtifacts({
  required Uint8List vectorsBytes,
  required Uint8List scalesF16Bytes,
  Uint8List? metaGzipBytes,
  Uint8List? loincTsvGzipBytes,
  required String tokenizerJson,
  required String rankerText,
  required String gateText,
  required String gateCalJson,
  String? aliasesJson,
}) {
  final index = metaGzipBytes != null
      ? LoincInt8Index.fromBytes(
          vectorsBytes: vectorsBytes,
          scalesF16Bytes: scalesF16Bytes,
          metaGzipBytes: metaGzipBytes,
        )
      : LoincInt8Index.fromLoincTsvGzipBytes(
          vectorsBytes: vectorsBytes,
          scalesF16Bytes: scalesF16Bytes,
          loincTsvGzipBytes: loincTsvGzipBytes!,
        );
  final tokenizer = WordPieceTokenizer.fromJsonString(tokenizerJson);
  final ranker = LgbmTreeEvaluator.parse(rankerText);
  final acceptGate = LgbmTreeEvaluator.parse(
    gateText,
    calibrationJson: gateCalJson,
  );
  final aliasMap = _parseAliasMap(aliasesJson);
  final knownUnits = {
    for (final record in index.records)
      for (final unit in record.exampleUnits)
        PageLabelFeatures.normalizedUnit(unit),
  };
  return (
    index: index,
    tokenizer: tokenizer,
    ranker: ranker,
    acceptGate: acceptGate,
    aliasMap: aliasMap,
    knownUnits: knownUnits,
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
    this.loincTsvAssetPath = LoincKnowledgeBase.assetPath,
  });

  final OnnxRuntimePort runtime;
  final MetricNormalizer normalizer;
  final String assetPrefix;
  final String loincTsvAssetPath;

  Future<OnnxSessionPort> _createSessionWithOrtFallback(String basePath) async {
    try {
      return await runtime.createSessionFromAsset('$basePath.ort');
    } on Object {
      return runtime.createSessionFromAsset('$basePath.onnx');
    }
  }

  Future<({OnnxSessionPort session, double roleTemperature})?> _tryLoadTier1(
    AssetBundle assets,
  ) async {
    try {
      final calibration = jsonDecode(
        await assets.loadString('$assetPrefix/tier1_calibration.json'),
      ) as Map<String, dynamic>;
      final temperature = (calibration['role_temperature'] as num).toDouble();
      final session = await _createSessionWithOrtFallback(
        '$assetPrefix/tier1_tagger_int8',
      );
      return (session: session, roleTemperature: temperature);
    } on Object {
      return null;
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
    try {
      (
        tokenizerJson,
        rankerText,
        gateText,
        gateCalJson,
        vecData,
        scaleData,
      ) = await (
        assets.loadString('$assetPrefix/loinc_tokenizer.json'),
        assets.loadString('$assetPrefix/loinc_ranker.txt'),
        assets.loadString('$assetPrefix/accept_gate.txt'),
        assets.loadString('$assetPrefix/accept_gate_cal.json'),
        assets.load('$assetPrefix/loinc_index_int8.bin'),
        assets.load('$assetPrefix/loinc_index_scales_f16.bin'),
      ).wait;
    } on Object {
      sw.stop();
      logMl('bundle_unavailable', {
        'ms': sw.elapsedMilliseconds,
        'reason': 'assets_missing',
      });
      return null;
    }

    ByteData? metaData;
    try {
      metaData = await assets.load('$assetPrefix/loinc_index_meta.json.gz');
    } on Object {
      metaData = null;
    }

    ByteData? loincTsvData;
    if (metaData == null) {
      try {
        loincTsvData = await assets.load(loincTsvAssetPath);
      } on Object {
        loincTsvData = null;
      }
    }

    if (metaData == null && loincTsvData == null) {
      sw.stop();
      logMl('bundle_unavailable', {
        'ms': sw.elapsedMilliseconds,
        'reason': 'assets_missing',
      });
      return null;
    }

    final OnnxSessionPort encoderSession;
    try {
      encoderSession = await _createSessionWithOrtFallback(
        '$assetPrefix/loinc_encoder_int8',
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
    final metaGzipBytes = metaData?.buffer.asUint8List(
      metaData.offsetInBytes,
      metaData.lengthInBytes,
    );
    final loincTsvGzipBytes = loincTsvData?.buffer.asUint8List(
      loincTsvData.offsetInBytes,
      loincTsvData.lengthInBytes,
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
          loincTsvGzipBytes: loincTsvGzipBytes,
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
      'has_tier1': tier1 != null,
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
      pageLabeler: tier1 == null
          ? null
          : PageLabeler(
              session: tier1.session,
              roleTemperature: tier1.roleTemperature,
              knownUnits: parsed.knownUnits,
            ),
    );
  }
}
