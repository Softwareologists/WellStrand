import 'dart:typed_data';

import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/loinc_alias_fast_path.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';

class HybridLoincMatchResult {
  const HybridLoincMatchResult({
    required this.top3Codes,
    required this.tier,
    required this.margin,
  });

  final List<String> top3Codes;
  final String tier;
  final double margin;
}

/// Hybrid Stage 3a (unit/specimen-aware alias fast path) + Stage 3b (ONNX
/// bi-encoder + int8 index + LightGBM LambdaRanker with hard constraints).
class HybridLoincService {
  const HybridLoincService({
    required this.normalizer,
    required this.encoderSession,
    required this.tokenizer,
    required this.index,
    this.ranker,
    this.aliasMap = const {},
    this.enableAliasFastPath = false,
    this.topK = 30,
    this.maxLength = 64,
  });

  final MetricNormalizer normalizer;
  final OnnxSessionPort encoderSession;
  final WordPieceTokenizer tokenizer;
  final LoincInt8Index index;
  final LgbmTreeEvaluator? ranker;
  final Map<String, List<String>> aliasMap;
  final bool enableAliasFastPath;
  final int topK;
  final int maxLength;

  Future<List<HybridLoincMatchResult>> matchBatch(
    List<ExtractedObservationDraft> observations,
  ) async {
    if (observations.isEmpty) return const [];

    final results = List<HybridLoincMatchResult?>.filled(
      observations.length,
      null,
    );
    final mlIndices = <int>[];

    for (var i = 0; i < observations.length; i++) {
      final obs = observations[i];
      final fast = normalizer.resolveMetricWithContext(
        obs.rawLabel,
        unit: obs.unit,
        specimen: obs.specimen,
      );
      if (fast != null) {
        results[i] = HybridLoincMatchResult(
          top3Codes: [fast.loincCode],
          tier: 'alias',
          margin: 1.0,
        );
        continue;
      }
      if (enableAliasFastPath) {
        final fastCode = LoincAliasFastPath.resolve(
          label: obs.rawLabel,
          unit: obs.unit,
          specimen: obs.specimen,
        );
        if (fastCode != null &&
            (index.codeToIndex.containsKey(fastCode) ||
                normalizer.definitionForCode(fastCode) != null)) {
          results[i] = HybridLoincMatchResult(
            top3Codes: [fastCode],
            tier: 'alias',
            margin: 1.0,
          );
          continue;
        }
      }
      if (aliasMap.isNotEmpty) {
        final consistent = [
          for (final idx in _aliasMatches(obs.rawLabel))
            if (_aliasConsistent(idx, obs.specimen, obs.unit)) idx,
        ];
        if (consistent.isNotEmpty) {
          results[i] = HybridLoincMatchResult(
            top3Codes: [
              for (final idx in consistent.take(3)) index.records[idx].code,
            ],
            tier: 'alias',
            margin: 1.0,
          );
          continue;
        }
      }
      mlIndices.add(i);
    }

    if (mlIndices.isNotEmpty) {
      final qTexts = [
        for (final idx in mlIndices)
          LoincInt8Index.formatQueryText(
            observations[idx].rawLabel,
            sectionHint: observations[idx].sectionHeading,
          ),
      ];
      final batch = tokenizer.encodeBatch(qTexts, maxLength: maxLength);
      final outputs = await encoderSession.run({
        'input_ids': OnnxTensor.int64(batch.inputIds, [
          batch.batchSize,
          batch.seqLen,
        ]),
        'attention_mask': OnnxTensor.int64(batch.attentionMask, [
          batch.batchSize,
          batch.seqLen,
        ]),
      });
      final embTensor = outputs.values.first;
      final embData = embTensor.float32Data;
      if (embData != null) {
        final dim = index.dim;
        final frameWatch = Stopwatch()..start();
        for (var localI = 0; localI < mlIndices.length; localI++) {
          final globalI = mlIndices[localI];
          final obs = observations[globalI];
          final offset = localI * dim;
          if (offset + dim > embData.length) {
            results[globalI] = const HybridLoincMatchResult(
              top3Codes: [],
              tier: 'ml',
              margin: 0.0,
            );
            continue;
          }
          final qVec = Float32List.sublistView(embData, offset, offset + dim);
          results[globalI] = _rankCandidates(obs, qVec);
          if (localI + 1 < mlIndices.length &&
              frameWatch.elapsedMilliseconds >= 8) {
            await Future<void>.delayed(Duration.zero);
            frameWatch.reset();
          }
        }
      }
    }

    return [
      for (final r in results)
        r ??
            const HybridLoincMatchResult(
              top3Codes: [],
              tier: 'none',
              margin: 0,
            ),
    ];
  }

  HybridLoincMatchResult _rankCandidates(
    ExtractedObservationDraft obs,
    Float32List qVec,
  ) {
    final candSims = <int, double>{};
    final candList = <int>[];
    for (final hit in index.searchTopK(qVec, topK: topK)) {
      if (candSims.containsKey(hit.index)) continue;
      candSims[hit.index] = hit.sim;
      candList.add(hit.index);
    }
    for (final lexIdx in index.lexicalCandidates(obs.rawLabel)) {
      if (candSims.containsKey(lexIdx)) continue;
      candSims[lexIdx] = index.dotProduct(qVec, lexIdx);
      candList.add(lexIdx);
    }
    final aliasIdxs = _aliasMatches(obs.rawLabel);
    for (final aliasIdx in aliasIdxs) {
      if (candSims.containsKey(aliasIdx)) continue;
      candSims[aliasIdx] = index.dotProduct(qVec, aliasIdx);
      candList.add(aliasIdx);
    }
    if (candList.isEmpty) {
      return const HybridLoincMatchResult(
        top3Codes: [],
        tier: 'ml',
        margin: 0.0,
      );
    }

    final obsPct = LoincAliasFastPath.isPercentUnit(obs.unit);
    final obsCnt = LoincAliasFastPath.isCountUnit(obs.unit);
    final spWire = obs.specimen.wireValue;

    final List<double> scores;
    if (ranker != null) {
      final isStatus =
          obs.numericValue == null &&
          obs.textValue != null &&
          obs.textValue!.trim().isNotEmpty;
      final mat = index.buildCandidateFeatureMatrix(
        query: obs.rawLabel,
        unit: obs.unit,
        sectionHint: obs.sectionHeading,
        specimen: obs.specimen,
        isStatus: isStatus,
        candIndices: candList,
        candSims: candSims,
      );
      scores = [for (final row in mat) ranker!.predictMargin(row)];
    } else {
      scores = [for (final idx in candList) candSims[idx] ?? 0.0];
    }

    for (var k = 0; k < candList.length; k++) {
      final rec = index.records[candList[k]];
      final candUnits = [
        for (final u in rec.exampleUnits)
          if (u.isNotEmpty) LoincInt8Index.normalizeUnitToken(u),
      ];
      final candText = '${rec.shortName} ${rec.longCommonName}'.toLowerCase();
      final candPct =
          candUnits.contains('%') ||
          candText.contains('[fraction]') ||
          candText.contains('[number fraction]');
      if (obsPct && !candPct && candUnits.isNotEmpty) scores[k] -= 3.0;
      if (obsCnt && candPct) scores[k] -= 3.0;
      if (spWire != 'unknown' &&
          rec.specimen != 'unknown' &&
          rec.specimen != 'other' &&
          rec.specimen != spWire) {
        scores[k] -= 1.0;
      }
    }

    final order = List<int>.generate(candList.length, (k) => k)
      ..sort((a, b) => scores[b].compareTo(scores[a]));
    final rankedIdxs = [for (final k in order) candList[k]];
    final promoted = [
      for (final idx in aliasIdxs)
        if (_aliasConsistent(idx, obs.specimen, obs.unit)) idx,
    ];
    final merged = <int>[];
    for (final idx in [...promoted, ...rankedIdxs]) {
      if (!merged.contains(idx)) merged.add(idx);
      if (merged.length >= 3) break;
    }
    final top3 = [for (final idx in merged) index.records[idx].code];
    final margin = order.length >= 2
        ? scores[order[0]] - scores[order[1]]
        : 1.0;
    return HybridLoincMatchResult(
      top3Codes: top3,
      tier: 'ml',
      margin: double.parse(margin.toStringAsFixed(4)),
    );
  }

  List<int> _aliasMatches(String query) {
    if (aliasMap.isEmpty) return const [];
    final hits = <int>[];
    for (final rawKey in [
      query.trim().toLowerCase(),
      LoincInt8Index.normalizeClinicalQuery(query),
    ]) {
      final key = rawKey
          .replaceAll(',', ' ')
          .replaceAll(';', ' ')
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .join(' ');
      for (final code in aliasMap[key] ?? const <String>[]) {
        final idx = index.codeToIndex[code];
        if (idx != null && !hits.contains(idx)) hits.add(idx);
      }
    }
    return hits;
  }

  bool _aliasConsistent(int idx, Specimen specimen, String? obsUnit) {
    final rec = index.records[idx];
    final spWire = specimen.wireValue;
    if (spWire != 'unknown' &&
        rec.specimen != 'unknown' &&
        rec.specimen != spWire) {
      return false;
    }
    final obsU = obsUnit != null
        ? LoincInt8Index.normalizeUnitToken(obsUnit)
        : '';
    if (obsU.isNotEmpty) {
      final candUnits = [
        for (final u in rec.exampleUnits)
          if (u.isNotEmpty) LoincInt8Index.normalizeUnitToken(u),
      ];
      final candText = '${rec.shortName} ${rec.longCommonName}'.toLowerCase();
      final candIsPct =
          candUnits.contains('%') ||
          candText.contains('[fraction]') ||
          candText.contains('[number fraction]') ||
          ' $candText '.contains(' % ');
      final obsIsPct = obsU == '%';
      if ((candUnits.isNotEmpty || candIsPct) && obsIsPct != candIsPct) {
        return false;
      }
    }
    return true;
  }
}
