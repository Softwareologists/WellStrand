import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/parsing/data/asset_ml_bundle_loader.dart';
import 'package:phr/features/parsing/domain/accept_gate_scorer.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/loinc_alias_fast_path.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';

class _FakeOnnxRuntime implements OnnxRuntimePort {
  _FakeOnnxRuntime({
    this.failEncoder = false,
    this.failTier1 = false,
    this.failOrt = false,
    Float32List? output,
  }) : _output = output ?? Float32List.fromList([0.5, 0.5]);

  final bool failEncoder;
  final bool failTier1;
  final bool failOrt;
  final Float32List _output;
  final List<String> requestedAssets = [];

  @override
  Future<OnnxSessionPort> createSessionFromAsset(String assetKey) async {
    requestedAssets.add(assetKey);
    if (failOrt && assetKey.endsWith('.ort')) {
      throw StateError('ort missing: $assetKey');
    }
    if (assetKey.contains('loinc_encoder') && failEncoder) {
      throw StateError('encoder init failed');
    }
    if (assetKey.contains('tier1_tagger') && failTier1) {
      throw StateError('tier1 init failed');
    }
    return _FakeOnnxSession(_output);
  }

  @override
  Future<OnnxSessionPort> createSessionFromFile(String path) =>
      createSessionFromAsset(path);
}

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this._assets);

  final Map<String, ByteData> _assets;

  @override
  Future<ByteData> load(String key) async {
    final data = _assets[key];
    if (data == null) {
      throw FlutterError('Missing asset: $key');
    }
    return data;
  }
}

ByteData _stringAsset(String value) {
  final bytes = Uint8List.fromList(utf8.encode(value));
  return ByteData.sublistView(bytes);
}

class _FakeOnnxSession implements OnnxSessionPort {
  _FakeOnnxSession(this._output);

  final Float32List _output;
  int calls = 0;

  @override
  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> inputs) async {
    calls++;
    return {
      'embedding': OnnxTensor.float32(_output, [1, _output.length]),
    };
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  test('WordPieceTokenizer splits subwords, adds CLS/SEP, and pads batch', () {
    final tokJson = jsonEncode({
      'normalizer': {'lowercase': true},
      'model': {
        'unk_token': '[UNK]',
        'continuing_subword_prefix': '##',
        'vocab': {
          '[PAD]': 0,
          '[UNK]': 1,
          '[CLS]': 2,
          '[SEP]': 3,
          'hemo': 4,
          '##globin': 5,
          'serum': 6,
        },
      },
    });
    final tok = WordPieceTokenizer.fromJsonString(tokJson);
    expect(tok.encodeSingle('Hemoglobin'), [2, 4, 5, 3]);

    final batch = tok.encodeBatch(['Hemoglobin', 'Serum']);
    expect(batch.batchSize, 2);
    expect(batch.seqLen, 4);
    expect(batch.inputIds.sublist(0, 4), [2, 4, 5, 3]);
    expect(batch.inputIds.sublist(4, 8), [2, 6, 3, 0]);
    expect(batch.attentionMask.sublist(4, 8), [1, 1, 1, 0]);

    final truncated = tok.encodeSingle(
      'Hemoglobin Serum Hemoglobin',
      maxLength: 4,
    );
    expect(truncated, [2, 4, 5, 3]);
  });

  test(
    'LoincInt8Index decodes f16 scales, searches top-K, and finds lexical hits',
    () {
      // IEEE 754 float16 for 1/127 ~= 0.0078735 (0x2008) and 1.0 (0x3C00).
      expect(LoincInt8Index.decodeFloat16(0x3C00), closeTo(1.0, 1e-6));
      expect(LoincInt8Index.decodeFloat16(0x3800), closeTo(0.5, 1e-6));

      final meta = {
        'dim': 2,
        'records': [
          {
            'c': '100-1',
            'cp': 'Alpha test',
            'sn': 'Alpha',
            'ln': 'Alpha [Mass/volume] in Blood',
            'sy': 'Bld',
            'sp': 'blood',
            'sc': 'Qn',
            'cl': 'CHEM',
            'u': ['mg/dL'],
            'r': 10,
            'rn': ['Alpha'],
          },
          {
            'c': '200-2',
            'cp': 'Beta test',
            'sn': 'Beta',
            'ln': 'Beta [Mass/volume] in Urine',
            'sy': 'Urine',
            'sp': 'urine',
            'sc': 'Qn',
            'cl': 'UA',
            'u': ['%'],
            'r': 20,
            'rn': ['Beta'],
          },
        ],
      };
      final metaGz = Uint8List.fromList(
        gzip.encode(utf8.encode(jsonEncode(meta))),
      );
      final vecs = Uint8List.fromList(
        Int8List.fromList([100, 0, 0, 100]).buffer.asUint8List(),
      );
      final scales = Uint8List(4);
      ByteData.sublistView(scales)
        ..setUint16(0, 0x2000, Endian.little)
        ..setUint16(2, 0x2000, Endian.little);

      final index = LoincInt8Index.fromBytes(
        vectorsBytes: vecs,
        scalesF16Bytes: scales,
        metaGzipBytes: metaGz,
      );
      final top = index.searchTopK(Float32List.fromList([0.1, 0.9]), topK: 2);
      expect(top.first.index, 1);
      expect(index.lexicalCandidates('alpha'), [0]);
      expect(index.recordForCode('100-1')?.component, 'Alpha test');
      expect(index.recordForCode('999-9'), isNull);
    },
  );

  test('HybridLoincService skips ONNX on alias hits and demotes %/specimen mismatches', () async {
    final fakeSession = _FakeOnnxSession(Float32List.fromList([0.7, 0.7]));
    final tok = WordPieceTokenizer(
      vocab: {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3, 'mystery': 4},
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 100, 100, 100]),
      scalesFloat32: Float32List.fromList([0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '900-1',
          component: 'Mystery pct',
          shortName: 'Mystery %',
          longCommonName: 'Mystery [Fraction] in Urine',
          system: 'Urine',
          specimen: 'urine',
          scaleType: 'Qn',
          loincClass: 'UA',
          exampleUnits: ['%'],
          commonTestRank: 50,
          relatedNames: [],
        ),
        LoincIndexRecord(
          code: '900-2',
          component: 'Mystery mass',
          shortName: 'Mystery',
          longCommonName: 'Mystery [Mass/volume] in Blood',
          system: 'Ser/Plas',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'CHEM',
          exampleUnits: ['mg/dL'],
          commonTestRank: 60,
          relatedNames: [],
        ),
      ],
    );
    final service = HybridLoincService(
      normalizer: MetricNormalizer(),
      encoderSession: fakeSession,
      tokenizer: tok,
      index: index,
    );

    // Alias hit must skip ONNX encoder entirely.
    final aliasOut = await service.matchBatch(const [
      ExtractedObservationDraft(
        id: '1',
        rawLabel: 'HEMOGLOBIN',
        numericValue: 14.0,
        unit: 'g/dL',
        confidence: 0.9,
        sourcePage: 1,
        specimen: Specimen.blood,
      ),
    ]);
    expect(aliasOut.first.tier, 'alias');
    expect(aliasOut.first.top3Codes, ['718-7']);
    expect(fakeSession.calls, 0);

    // Non-alias hit runs ONNX and prefers blood mg/dL over urine %.
    final mlOut = await service.matchBatch(const [
      ExtractedObservationDraft(
        id: '2',
        rawLabel: 'MYSTERY MARKER',
        numericValue: 5.5,
        unit: 'mg/dL',
        confidence: 0.8,
        sourcePage: 1,
        specimen: Specimen.blood,
      ),
    ]);
    expect(mlOut.first.tier, 'ml');
    expect(mlOut.first.top3Codes.first, '900-2');
    expect(fakeSession.calls, 1);
  });

  test('HybridLoincService disambiguates % vs count from index metadata without hardcoded maps', () async {
    final fakeSession = _FakeOnnxSession(Float32List.fromList([0.7, 0.7]));
    final tok = WordPieceTokenizer(
      vocab: {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3, 'neutrophils': 4},
    );
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([100, 100, 100, 100]),
      scalesFloat32: Float32List.fromList([0.01, 0.01]),
      records: const [
        LoincIndexRecord(
          code: '770-8',
          component: 'Neutrophils/100 leukocytes',
          shortName: 'Neutrophils %',
          longCommonName: 'Neutrophils/100 leukocytes in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['%'],
          commonTestRank: 10,
          relatedNames: ['neutrophils'],
        ),
        LoincIndexRecord(
          code: '751-8',
          component: 'Neutrophils',
          shortName: 'Neutrophils #',
          longCommonName: 'Neutrophils [#/volume] in Blood',
          system: 'Bld',
          specimen: 'blood',
          scaleType: 'Qn',
          loincClass: 'HEM/BC',
          exampleUnits: ['10*3/uL'],
          commonTestRank: 12,
          relatedNames: ['neutrophils'],
        ),
      ],
    );
    final service = HybridLoincService(
      normalizer: MetricNormalizer(),
      encoderSession: fakeSession,
      tokenizer: tok,
      index: index,
    );

    final pctOut = await service.matchBatch(const [
      ExtractedObservationDraft(
        id: '1',
        rawLabel: 'NEUTROPHILS',
        numericValue: 62.0,
        unit: '%',
        confidence: 0.9,
        sourcePage: 1,
        specimen: Specimen.blood,
      ),
    ]);
    final countOut = await service.matchBatch(const [
      ExtractedObservationDraft(
        id: '2',
        rawLabel: 'NEUTROPHILS',
        numericValue: 4.2,
        unit: '10*3/uL',
        confidence: 0.9,
        sourcePage: 1,
        specimen: Specimen.blood,
      ),
    ]);
    expect(pctOut.first.tier, 'ml');
    expect(pctOut.first.top3Codes.first, '770-8');
    expect(countOut.first.tier, 'ml');
    expect(countOut.first.top3Codes.first, '751-8');
  });

  test('AcceptGateScorer builds exact 14-feature vector and preserves hard audit flags', () {
    const obs = ExtractedObservationDraft(
      id: 'row-1',
      rawLabel: 'Hemoglobin',
      canonicalCode: '718-7',
      numericValue: 13.8,
      unit: 'g/dL',
      refLow: 12.0,
      refHigh: 15.5,
      rawReferenceText: '12.0 - 15.5',
      confidence: 0.91,
      sourcePage: 1,
      colAligned: true,
      refIsMultiline: true,
      refAmbiguous: false,
    );
    final features = AcceptGateScorer.buildFeatures(
      obs,
      isDeterministic: true,
      loincMeta: (isAlias: false, margin: 0.42),
      pageMlFallback: false,
      pageRowCount: 5,
    );
    expect(features, [
      1.0, // is_deterministic
      1.0, // col_aligned
      1.0, // has_numeric_value
      0.0, // has_text_value
      1.0, // has_unit
      1.0, // unit_in_lexicon
      1.0, // has_ref
      1.0, // ref_is_multiline
      0.0, // ref_ambiguous
      0.0, // loinc_is_alias
      0.42, // loinc_margin
      0.0, // page_ml_fallback
      5.0, // page_row_count
      0.91, // raw_conf
    ]);

    // Split on feature 10 (loinc_margin <= 0.5): low margin -> logit -2.0, high margin -> +3.0.
    const gate = LgbmTreeEvaluator(
      trees: [
        LgbmTree(
          splitFeature: [10],
          threshold: [0.5],
          leftChild: [-1],
          rightChild: [-2],
          leafValue: [-2.0, 3.0],
          defaultLeft: [true],
        ),
      ],
      plattA: 1.0,
      plattB: 0.0,
      acceptThreshold: 0.89,
    );

    final draft = ParsedReportDraft(
      reportTitle: 'CBC',
      vendorName: 'Lab',
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.9,
      observations: [
        obs,
        obs.copyWith(needsReview: true),
        const ExtractedObservationDraft(
          id: 'row-3',
          rawLabel: 'Ferritin',
          canonicalCode: '2276-4',
          numericValue: 45.0,
          unit: 'ng/mL',
          confidence: 0.95,
          sourcePage: 1,
          colAligned: true,
        ),
      ],
    );
    final gated = AcceptGateScorer.apply(
      draft: draft,
      acceptGate: gate,
      loincMetaById: const {
        'row-1': (isAlias: false, margin: 0.2),
        'row-3': (isAlias: true, margin: 1.0),
      },
    );

    expect(gated.draft.observations[0].needsReview, isTrue);
    expect(gated.draft.observations[0].confidence, lessThan(0.89));
    // Hard audit flag on row-2 must remain true even when loinc_margin is high.
    final row2 = gated.draft.observations[1];
    expect(row2.needsReview, isTrue);
    expect(gated.draft.observations[2].needsReview, isFalse);
    expect(gated.draft.observations[2].confidence, greaterThan(0.89));
    expect(gated.autoAccepted, 1);
    expect(gated.needsReview, 2);
  });

  test(
    'LoincInt8Index.searchTopK handles topK bounds and negative similarities',
    () {
      final index = LoincInt8Index(
        dim: 2,
        // Record 0: dot=-1.0, Record 1: dot=-0.2, Record 2: dot=-0.5, Record 3: dot=-2.0
        vectorsInt8: Int8List.fromList([-100, 0, -20, 0, -50, 0, -100, -100]),
        scalesFloat32: Float32List.fromList([0.01, 0.01, 0.01, 0.01]),
        records: [
          for (var i = 0; i < 4; i++)
            LoincIndexRecord(
              code: '100-$i',
              component: 'Test $i',
              shortName: 'T$i',
              longCommonName: 'Test $i in Blood',
              system: 'Bld',
              specimen: 'blood',
              scaleType: 'Qn',
              loincClass: 'CHEM',
              exampleUnits: const ['mg/dL'],
              commonTestRank: i + 1,
              relatedNames: const [],
            ),
        ],
      );
      final query = Float32List.fromList([1.0, 1.0]);

      expect(index.searchTopK(query, topK: 0), isEmpty);

      final top2 = index.searchTopK(query, topK: 2);
      expect(top2.map((e) => e.index), [1, 2]);
      expect(top2[0].sim, closeTo(-0.2, 1e-6));
      expect(top2[1].sim, closeTo(-0.5, 1e-6));

      final topAll = index.searchTopK(query, topK: 10);
      expect(topAll.map((e) => e.index), [1, 2, 0, 3]);
      expect(topAll[3].sim, closeTo(-2.0, 1e-6));

      final emptyIndex = LoincInt8Index(
        dim: 2,
        vectorsInt8: Int8List(0),
        scalesFloat32: Float32List(0),
        records: const [],
      );
      expect(emptyIndex.searchTopK(query, topK: 5), isEmpty);
    },
  );

  test('AssetMlBundleLoader parses artifacts off the UI isolate and handles failures', () async {
    const prefix = 'assets/ml';
    final meta = {
      'dim': 2,
      'records': [
        {
          'c': '100-1',
          'cp': 'Mystery test',
          'sn': 'Mystery',
          'ln': 'Mystery [Mass/volume] in Blood',
          'sy': 'Bld',
          'sp': 'blood',
          'sc': 'Qn',
          'cl': 'CHEM',
          'u': ['mg/dL'],
          'r': 10,
          'rn': ['Mystery'],
        },
      ],
    };
    final metaGz = Uint8List.fromList(
      gzip.encode(utf8.encode(jsonEncode(meta))),
    );
    final vecs = Uint8List.fromList(
      Int8List.fromList([100, 100]).buffer.asUint8List(),
    );
    final scales = Uint8List(2);
    ByteData.sublistView(scales).setUint16(0, 0x2000, Endian.little);
    final tokJson = jsonEncode({
      'normalizer': {'lowercase': true},
      'model': {
        'unk_token': '[UNK]',
        'continuing_subword_prefix': '##',
        'vocab': {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3, 'mystery': 4},
      },
    });
    const lgbmModel = '''
tree
Tree=0
split_feature=0
threshold=0.5
decision_type=2
left_child=-1
right_child=-2
leaf_value=-1.0 2.0
''';
    final gateCal = jsonEncode({
      'platt_a': 1.0,
      'platt_b': 0.0,
      'threshold': 0.8,
    });

    final fullBundle = _FakeAssetBundle({
      '$prefix/loinc_tokenizer.json': _stringAsset(tokJson),
      '$prefix/loinc_ranker.txt': _stringAsset(lgbmModel),
      '$prefix/accept_gate.txt': _stringAsset(lgbmModel),
      '$prefix/accept_gate_cal.json': _stringAsset(gateCal),
      '$prefix/loinc_index_int8.bin': ByteData.sublistView(vecs),
      '$prefix/loinc_index_scales_f16.bin': ByteData.sublistView(scales),
      '$prefix/loinc_index_meta.json.gz': ByteData.sublistView(metaGz),
      '$prefix/tier1_calibration.json': _stringAsset('{}'),
    });

    final loader = AssetMlBundleLoader(
      runtime: _FakeOnnxRuntime(),
      normalizer: MetricNormalizer(),
      assetPrefix: prefix,
    );
    final loaded = await loader.tryLoad(bundle: fullBundle);
    expect(loaded, isNotNull);
    expect(loaded!.loincService.index.records, hasLength(1));
    expect(loaded.acceptGate.trees, hasLength(1));
    expect(loaded.acceptGate.acceptThreshold, closeTo(0.8, 1e-6));
    expect(loaded.tier1Session, isNotNull);
    expect(loaded.tier1CalibrationJson, '{}');
    await loaded.dispose();

    final matches = await loaded.loincService.matchBatch(const [
      ExtractedObservationDraft(
        id: '1',
        rawLabel: 'Mystery test',
        numericValue: 4.2,
        unit: 'mg/dL',
        confidence: 0.9,
        sourcePage: 1,
        specimen: Specimen.blood,
      ),
    ]);
    expect(matches.first.top3Codes, ['100-1']);

    // Missing assets returns null.
    final missing = await loader.tryLoad(bundle: _FakeAssetBundle({}));
    expect(missing, isNull);

    // Encoder init failure returns null.
    final encoderFailLoader = AssetMlBundleLoader(
      runtime: _FakeOnnxRuntime(failEncoder: true),
      normalizer: MetricNormalizer(),
      assetPrefix: prefix,
    );
    expect(await encoderFailLoader.tryLoad(bundle: fullBundle), isNull);

    // Optional tier1 failure still returns a valid bundle.
    final tier1FailLoader = AssetMlBundleLoader(
      runtime: _FakeOnnxRuntime(failTier1: true),
      normalizer: MetricNormalizer(),
      assetPrefix: prefix,
    );
    final withoutTier1 = await tier1FailLoader.tryLoad(bundle: fullBundle);
    expect(withoutTier1, isNotNull);
    expect(withoutTier1!.tier1Session, isNull);
    expect(withoutTier1.tier1CalibrationJson, isNull);
    await withoutTier1.dispose();
  });

  test('LoincInt8Index.normalizeClinicalQuery expands abbreviations and reorders inverted commas', () {
    expect(
      LoincInt8Index.normalizeClinicalQuery('Total RBC'),
      'total red blood cell count rbc',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('TSH - ULTRASENSITIVE'),
      'thyrotropin tsh - ultrasensitive',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('E.S.R'),
      'erythrocyte sedimentation rate esr',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('Mean Corp.Hemo. Conc (MCHC)'),
      'mean corp.hemo. conc corpuscular hemoglobin concentration mchc',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('Hematocrit (PCV)'),
      'hematocrit pcv',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('BILIRUBIN, TOTAL'),
      'total bilirubin',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('GLUCOSE, FASTING'),
      'fasting glucose',
    );
  });

  test('HybridLoincService resolves Apollo, Agilus, and PharmEasy rows via alias fast path and loinc_aliases.json', () async {
    final fakeSession = _FakeOnnxSession(Float32List.fromList([0.7, 0.7]));
    final tok = WordPieceTokenizer(
      vocab: {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3},
    );
    LoincIndexRecord rec(
      String code,
      String name, {
      String specimen = 'blood',
      List<String> units = const [],
    }) => LoincIndexRecord(
      code: code,
      component: name,
      shortName: name,
      longCommonName: name,
      system: specimen == 'urine' ? 'Urine' : 'Bld',
      specimen: specimen,
      scaleType: 'Qn',
      loincClass: specimen == 'urine' ? 'UA' : 'HEM/BC',
      exampleUnits: units,
      commonTestRank: 10,
      relatedNames: const [],
    );
    final records = [
      rec('718-7', 'Hemoglobin', units: const ['g/dL']),
      rec('4544-3', 'Hematocrit', units: const ['%']),
      rec('789-8', 'Erythrocytes', units: const ['10*6/uL']),
      rec('787-2', 'MCV', units: const ['fL']),
      rec('785-6', 'MCH', units: const ['pg']),
      rec('786-4', 'MCHC', units: const ['g/dL']),
      rec('21000-5', 'RDW-SD', units: const ['fL']),
      rec('788-0', 'RDW-CV', units: const ['%']),
      rec('6690-2', 'WBC', units: const ['10*3/uL']),
      rec('770-8', 'Neutrophils %', units: const ['%']),
      rec('751-8', 'Neutrophils #', units: const ['10*3/uL']),
      rec('3016-3', 'TSH', units: const ['m[IU]/L']),
      rec('4537-7', 'ESR', units: const ['mm/h']),
      rec('2345-7', 'Glucose Blood', units: const ['mg/dL']),
      rec('25428-4', 'Glucose Urine', specimen: 'urine'),
      rec('2888-6', 'Protein Urine', specimen: 'urine'),
      rec('5808-1', 'RBC Urine', specimen: 'urine', units: const ['/HPF']),
      rec('5821-4', 'WBC Urine', specimen: 'urine', units: const ['/HPF']),
      rec('99999-1', 'Custom Alias Marker', units: const ['mg/dL']),
    ];
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([
        for (var i = 0; i < records.length; i++) ...[100, 100],
      ]),
      scalesFloat32: Float32List.fromList([
        for (var i = 0; i < records.length; i++) 0.01,
      ]),
      records: records,
    );
    final service = HybridLoincService(
      normalizer: MetricNormalizer(),
      encoderSession: fakeSession,
      tokenizer: tok,
      index: index,
      enableAliasFastPath: true,
      aliasMap: const {
        'custom alias marker': ['99999-1'],
      },
    );

    final cases = <(String, String?, Specimen, String)>[
      // PharmEasy CBC & Thyroid
      ('HEMOGLOBIN', 'g/dL', Specimen.blood, '718-7'),
      ('Hematocrit (PCV)', '%', Specimen.blood, '4544-3'),
      ('Total RBC', 'X 10^6/µL', Specimen.blood, '789-8'),
      ('Mean Corpuscular Volume (MCV)', 'fL', Specimen.blood, '787-2'),
      ('Mean Corpuscular Hemoglobin (MCH)', 'pg', Specimen.blood, '785-6'),
      ('Mean Corp.Hemo. Conc (MCHC)', 'g/dL', Specimen.blood, '786-4'),
      (
        'Red Cell Distribution Width - SD (RDW-SD)',
        'fL',
        Specimen.blood,
        '21000-5',
      ),
      ('Red Cell Distribution Width (RDW - CV)', '%', Specimen.blood, '788-0'),
      ('TOTAL LEUCOCYTE COUNT (WBC)', 'X 10³ / µL', Specimen.blood, '6690-2'),
      ('Neutrophils Percentage', '%', Specimen.blood, '770-8'),
      ('Neutrophils - Absolute Count', 'X 10³ / µL', Specimen.blood, '751-8'),
      ('TSH - ULTRASENSITIVE', 'µIU/mL', Specimen.blood, '3016-3'),
      // Apollo CBC & Urine
      ('HAEMOGLOBIN', 'g/dL', Specimen.blood, '718-7'),
      ('PCV', '%', Specimen.blood, '4544-3'),
      ('RBC COUNT', 'Million/cu.mm', Specimen.blood, '789-8'),
      ('R.D.W', '%', Specimen.blood, '788-0'),
      ('NEUTROPHILS', '%', Specimen.blood, '770-8'),
      ('NEUTROPHILS', 'Cells/cu.mm', Specimen.blood, '751-8'),
      ('GLUCOSE', null, Specimen.urine, '25428-4'),
      ('GLUCOSE', 'mg/dL', Specimen.blood, '2345-7'),
      ('RBC', '/hpf', Specimen.urine, '5808-1'),
      // Agilus CBC & Urine
      ('HEMOGLOBIN (HB)', 'g/dL', Specimen.blood, '718-7'),
      ('RED BLOOD CELL (RBC) COUNT', 'mil/µL', Specimen.blood, '789-8'),
      ('WHITE BLOOD CELL (WBC) COUNT', 'thou/µL', Specimen.blood, '6690-2'),
      ('E.S.R', 'mm at 1 hr', Specimen.blood, '4537-7'),
      ('PROTEIN', null, Specimen.urine, '2888-6'),
      ('PUS CELL (WBCS)', '/HPF', Specimen.urine, '5821-4'),
      // Bundled loinc_aliases.json path
      ('Custom Alias Marker', 'mg/dL', Specimen.blood, '99999-1'),
    ];

    final drafts = [
      for (var i = 0; i < cases.length; i++)
        ExtractedObservationDraft(
          id: 'r-$i',
          rawLabel: cases[i].$1,
          numericValue: 1.0,
          unit: cases[i].$2,
          confidence: 0.9,
          sourcePage: 1,
          specimen: cases[i].$3,
        ),
    ];
    final results = await service.matchBatch(drafts);
    for (var i = 0; i < cases.length; i++) {
      expect(
        results[i].tier,
        'alias',
        reason: '${cases[i].$1} (${cases[i].$2}, ${cases[i].$3})',
      );
      expect(
        results[i].top3Codes.first,
        cases[i].$4,
        reason: '${cases[i].$1} (${cases[i].$2}, ${cases[i].$3})',
      );
    }
    expect(fakeSession.calls, 0);
  });

  test('LoincInt8Index.normalizeClinicalQuery expands abbreviations and reorders inverted commas', () {
    expect(
      LoincInt8Index.normalizeClinicalQuery('Total RBC'),
      'total red blood cell count rbc',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('TSH - ULTRASENSITIVE'),
      'thyrotropin tsh - ultrasensitive',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('E.S.R'),
      'erythrocyte sedimentation rate esr',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('Mean Corp.Hemo. Conc (MCHC)'),
      'mean corp.hemo. conc corpuscular hemoglobin concentration mchc',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('Hematocrit (PCV)'),
      'hematocrit pcv',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('BILIRUBIN, TOTAL'),
      'total bilirubin',
    );
    expect(
      LoincInt8Index.normalizeClinicalQuery('GLUCOSE, FASTING'),
      'fasting glucose',
    );
  });

  test('HybridLoincService resolves Apollo, Agilus, and PharmEasy rows via alias fast path and loinc_aliases.json', () async {
    final fakeSession = _FakeOnnxSession(Float32List.fromList([0.7, 0.7]));
    final tok = WordPieceTokenizer(
      vocab: {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3},
    );
    LoincIndexRecord rec(
      String code,
      String name, {
      String specimen = 'blood',
      List<String> units = const [],
    }) => LoincIndexRecord(
      code: code,
      component: name,
      shortName: name,
      longCommonName: name,
      system: specimen == 'urine' ? 'Urine' : 'Bld',
      specimen: specimen,
      scaleType: 'Qn',
      loincClass: specimen == 'urine' ? 'UA' : 'HEM/BC',
      exampleUnits: units,
      commonTestRank: 10,
      relatedNames: const [],
    );
    final records = [
      rec('718-7', 'Hemoglobin', units: const ['g/dL']),
      rec('4544-3', 'Hematocrit', units: const ['%']),
      rec('789-8', 'Erythrocytes', units: const ['10*6/uL']),
      rec('787-2', 'MCV', units: const ['fL']),
      rec('785-6', 'MCH', units: const ['pg']),
      rec('786-4', 'MCHC', units: const ['g/dL']),
      rec('21000-5', 'RDW-SD', units: const ['fL']),
      rec('788-0', 'RDW-CV', units: const ['%']),
      rec('6690-2', 'WBC', units: const ['10*3/uL']),
      rec('770-8', 'Neutrophils %', units: const ['%']),
      rec('751-8', 'Neutrophils #', units: const ['10*3/uL']),
      rec('3016-3', 'TSH', units: const ['m[IU]/L']),
      rec('4537-7', 'ESR', units: const ['mm/h']),
      rec('2345-7', 'Glucose Blood', units: const ['mg/dL']),
      rec('25428-4', 'Glucose Urine', specimen: 'urine'),
      rec('2888-6', 'Protein Urine', specimen: 'urine'),
      rec('5808-1', 'RBC Urine', specimen: 'urine', units: const ['/HPF']),
      rec('5821-4', 'WBC Urine', specimen: 'urine', units: const ['/HPF']),
      rec('99999-1', 'Custom Alias Marker', units: const ['mg/dL']),
    ];
    final index = LoincInt8Index(
      dim: 2,
      vectorsInt8: Int8List.fromList([
        for (var i = 0; i < records.length; i++) ...[100, 100],
      ]),
      scalesFloat32: Float32List.fromList([
        for (var i = 0; i < records.length; i++) 0.01,
      ]),
      records: records,
    );
    final service = HybridLoincService(
      normalizer: MetricNormalizer(),
      encoderSession: fakeSession,
      tokenizer: tok,
      index: index,
      enableAliasFastPath: true,
      aliasMap: const {
        'custom alias marker': ['99999-1'],
      },
    );

    final cases = <(String, String?, Specimen, String)>[
      // PharmEasy CBC & Thyroid
      ('HEMOGLOBIN', 'g/dL', Specimen.blood, '718-7'),
      ('Hematocrit (PCV)', '%', Specimen.blood, '4544-3'),
      ('Total RBC', 'X 10^6/µL', Specimen.blood, '789-8'),
      ('Mean Corpuscular Volume (MCV)', 'fL', Specimen.blood, '787-2'),
      ('Mean Corpuscular Hemoglobin (MCH)', 'pg', Specimen.blood, '785-6'),
      ('Mean Corp.Hemo. Conc (MCHC)', 'g/dL', Specimen.blood, '786-4'),
      (
        'Red Cell Distribution Width - SD (RDW-SD)',
        'fL',
        Specimen.blood,
        '21000-5',
      ),
      ('Red Cell Distribution Width (RDW - CV)', '%', Specimen.blood, '788-0'),
      ('TOTAL LEUCOCYTE COUNT (WBC)', 'X 10³ / µL', Specimen.blood, '6690-2'),
      ('Neutrophils Percentage', '%', Specimen.blood, '770-8'),
      ('Neutrophils - Absolute Count', 'X 10³ / µL', Specimen.blood, '751-8'),
      ('TSH - ULTRASENSITIVE', 'µIU/mL', Specimen.blood, '3016-3'),
      // Apollo CBC & Urine
      ('HAEMOGLOBIN', 'g/dL', Specimen.blood, '718-7'),
      ('PCV', '%', Specimen.blood, '4544-3'),
      ('RBC COUNT', 'Million/cu.mm', Specimen.blood, '789-8'),
      ('R.D.W', '%', Specimen.blood, '788-0'),
      ('NEUTROPHILS', '%', Specimen.blood, '770-8'),
      ('NEUTROPHILS', 'Cells/cu.mm', Specimen.blood, '751-8'),
      ('GLUCOSE', null, Specimen.urine, '25428-4'),
      ('GLUCOSE', 'mg/dL', Specimen.blood, '2345-7'),
      ('RBC', '/hpf', Specimen.urine, '5808-1'),
      // Agilus CBC & Urine
      ('HEMOGLOBIN (HB)', 'g/dL', Specimen.blood, '718-7'),
      ('RED BLOOD CELL (RBC) COUNT', 'mil/µL', Specimen.blood, '789-8'),
      ('WHITE BLOOD CELL (WBC) COUNT', 'thou/µL', Specimen.blood, '6690-2'),
      ('E.S.R', 'mm at 1 hr', Specimen.blood, '4537-7'),
      ('PROTEIN', null, Specimen.urine, '2888-6'),
      ('PUS CELL (WBCS)', '/HPF', Specimen.urine, '5821-4'),
      // Bundled loinc_aliases.json path
      ('Custom Alias Marker', 'mg/dL', Specimen.blood, '99999-1'),
    ];

    final drafts = [
      for (var i = 0; i < cases.length; i++)
        ExtractedObservationDraft(
          id: 'r-$i',
          rawLabel: cases[i].$1,
          numericValue: 1.0,
          unit: cases[i].$2,
          confidence: 0.9,
          sourcePage: 1,
          specimen: cases[i].$3,
        ),
    ];
    final results = await service.matchBatch(drafts);
    for (var i = 0; i < cases.length; i++) {
      expect(
        results[i].tier,
        'alias',
        reason: '${cases[i].$1} (${cases[i].$2}, ${cases[i].$3})',
      );
      expect(
        results[i].top3Codes.first,
        cases[i].$4,
        reason: '${cases[i].$1} (${cases[i].$2}, ${cases[i].$3})',
      );
    }
    expect(fakeSession.calls, 0);
  });

  test(
    'LoincInt8Index.fromLoincTsvGzipBytes derives records and validates sizes',
    () {
      final tsv = [
        '#LOINC\t2.83',
        'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\tLONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK',
        '100-1\tAlpha test\tBld\tQn\tCHEM\tAlpha\tAlpha [Mass/volume] in Blood\tr1;r2;r3;r4;r5;r6;r7;r8;r9;r10\tmg/dL\t10',
        '200-2\tBeta test\tUrine\tQn\tUA\tBeta\tBeta [Mass/volume] in Urine\tBeta\t%\t0',
      ].join('\n');
      final tsvGz = Uint8List.fromList(gzip.encode(utf8.encode(tsv)));
      final vecs = Uint8List.fromList(
        Int8List.fromList([100, 0, 0, 100]).buffer.asUint8List(),
      );
      final scales = Uint8List(4);
      ByteData.sublistView(scales)
        ..setUint16(0, 0x2000, Endian.little)
        ..setUint16(2, 0x2000, Endian.little);

      final index = LoincInt8Index.fromLoincTsvGzipBytes(
        vectorsBytes: vecs,
        scalesF16Bytes: scales,
        loincTsvGzipBytes: tsvGz,
      );
      expect(index.dim, 2);
      expect(index.records, hasLength(2));
      expect(index.records[0].specimen, 'blood');
      expect(index.records[0].relatedNames, [
        'r1',
        'r2',
        'r3',
        'r4',
        'r5',
        'r6',
        'r7',
        'r8',
      ]);
      expect(index.records[1].specimen, 'urine');
      expect(index.records[1].commonTestRank, 99999);
      expect(
        index.searchTopK(Float32List.fromList([0.1, 0.9]), topK: 1).first.index,
        1,
      );

      expect(
        () => LoincInt8Index.fromLoincTsvGzipBytes(
          vectorsBytes: vecs,
          scalesF16Bytes: Uint8List(2),
          loincTsvGzipBytes: tsvGz,
        ),
        throwsFormatException,
      );
      expect(
        () => LoincInt8Index.fromLoincTsvGzipBytes(
          vectorsBytes: Uint8List(3),
          scalesF16Bytes: scales,
          loincTsvGzipBytes: tsvGz,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'AssetMlBundleLoader falls back to LOINC TSV and prefers .ort over .onnx',
    () async {
      const prefix = 'assets/ml';
      const tsvPath = 'assets/loinc/loinc_lab_subset.tsv.gz';
      final tsv = [
        '#LOINC\t2.83',
        'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\tLONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK',
        '100-1\tMystery test\tBld\tQn\tCHEM\tMystery\tMystery [Mass/volume] in Blood\tMystery\tmg/dL\t10',
      ].join('\n');
      final tsvGz = Uint8List.fromList(gzip.encode(utf8.encode(tsv)));
      final vecs = Uint8List.fromList(
        Int8List.fromList([100, 100]).buffer.asUint8List(),
      );
      final scales = Uint8List(2);
      ByteData.sublistView(scales).setUint16(0, 0x2000, Endian.little);
      final tokJson = jsonEncode({
        'normalizer': {'lowercase': true},
        'model': {
          'unk_token': '[UNK]',
          'continuing_subword_prefix': '##',
          'vocab': {
            '[PAD]': 0,
            '[UNK]': 1,
            '[CLS]': 2,
            '[SEP]': 3,
            'mystery': 4,
          },
        },
      });
      const lgbmModel = '''
tree
Tree=0
split_feature=0
threshold=0.5
decision_type=2
left_child=-1
right_child=-2
leaf_value=-1.0 2.0
''';
      final gateCal = jsonEncode({
        'platt_a': 1.0,
        'platt_b': 0.0,
        'threshold': 0.8,
      });

      final tsvOnlyBundle = _FakeAssetBundle({
        '$prefix/loinc_tokenizer.json': _stringAsset(tokJson),
        '$prefix/loinc_ranker.txt': _stringAsset(lgbmModel),
        '$prefix/accept_gate.txt': _stringAsset(lgbmModel),
        '$prefix/accept_gate_cal.json': _stringAsset(gateCal),
        '$prefix/loinc_index_int8.bin': ByteData.sublistView(vecs),
        '$prefix/loinc_index_scales_f16.bin': ByteData.sublistView(scales),
        tsvPath: ByteData.sublistView(tsvGz),
        '$prefix/tier1_calibration.json': _stringAsset('{}'),
      });

      final ortRuntime = _FakeOnnxRuntime();
      final loadedOrt = await AssetMlBundleLoader(
        runtime: ortRuntime,
        normalizer: MetricNormalizer(),
        assetPrefix: prefix,
        loincTsvAssetPath: tsvPath,
      ).tryLoad(bundle: tsvOnlyBundle);
      expect(loadedOrt, isNotNull);
      expect(loadedOrt!.loincService.index.records.single.code, '100-1');
      expect(
        ortRuntime.requestedAssets,
        containsAll([
          '$prefix/loinc_encoder_int8.ort',
          '$prefix/tier1_tagger_int8.ort',
        ]),
      );
      expect(
        ortRuntime.requestedAssets.any((a) => a.endsWith('.onnx')),
        isFalse,
      );
      await loadedOrt.dispose();

      final onnxFallbackRuntime = _FakeOnnxRuntime(failOrt: true);
      final loadedOnnx = await AssetMlBundleLoader(
        runtime: onnxFallbackRuntime,
        normalizer: MetricNormalizer(),
        assetPrefix: prefix,
        loincTsvAssetPath: tsvPath,
      ).tryLoad(bundle: tsvOnlyBundle);
      expect(loadedOnnx, isNotNull);
      expect(
        onnxFallbackRuntime.requestedAssets,
        containsAll([
          '$prefix/loinc_encoder_int8.ort',
          '$prefix/loinc_encoder_int8.onnx',
          '$prefix/tier1_tagger_int8.ort',
          '$prefix/tier1_tagger_int8.onnx',
        ]),
      );
      await loadedOnnx!.dispose();
    },
  );

  test('LoincInt8Index.fromLoincTsvGzipBytes derives records and validates sizes', () {
    final tsv = [
      '#LOINC\t2.83',
      'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\tLONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK',
      '100-1\tAlpha test\tBld\tQn\tCHEM\tAlpha\tAlpha [Mass/volume] in Blood\tr1;r2;r3;r4;r5;r6;r7;r8;r9;r10\tmg/dL\t10',
      '200-2\tBeta test\tUrine\tQn\tUA\tBeta\tBeta [Mass/volume] in Urine\tBeta\t%\t0',
    ].join('\n');
    final tsvGz = Uint8List.fromList(gzip.encode(utf8.encode(tsv)));
    final vecs = Uint8List.fromList(
      Int8List.fromList([100, 0, 0, 100]).buffer.asUint8List(),
    );
    final scales = Uint8List(4);
    ByteData.sublistView(scales)
      ..setUint16(0, 0x2000, Endian.little)
      ..setUint16(2, 0x2000, Endian.little);

    final index = LoincInt8Index.fromLoincTsvGzipBytes(
      vectorsBytes: vecs,
      scalesF16Bytes: scales,
      loincTsvGzipBytes: tsvGz,
    );
    expect(index.dim, 2);
    expect(index.records, hasLength(2));
    expect(index.records[0].specimen, 'blood');
    expect(index.records[0].relatedNames, [
      'r1',
      'r2',
      'r3',
      'r4',
      'r5',
      'r6',
      'r7',
      'r8',
    ]);
    expect(index.records[1].specimen, 'urine');
    expect(index.records[1].commonTestRank, 99999);
    expect(index.searchTopK(Float32List.fromList([0.1, 0.9]), topK: 1).first.index, 1);

    expect(
      () => LoincInt8Index.fromLoincTsvGzipBytes(
        vectorsBytes: vecs,
        scalesF16Bytes: Uint8List(2),
        loincTsvGzipBytes: tsvGz,
      ),
      throwsFormatException,
    );
    expect(
      () => LoincInt8Index.fromLoincTsvGzipBytes(
        vectorsBytes: Uint8List(3),
        scalesF16Bytes: scales,
        loincTsvGzipBytes: tsvGz,
      ),
      throwsFormatException,
    );
  });

  test('AssetMlBundleLoader falls back to LOINC TSV and prefers .ort over .onnx', () async {
    const prefix = 'assets/ml';
    const tsvPath = 'assets/loinc/loinc_lab_subset.tsv.gz';
    final tsv = [
      '#LOINC\t2.83',
      'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\tLONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK',
      '100-1\tMystery test\tBld\tQn\tCHEM\tMystery\tMystery [Mass/volume] in Blood\tMystery\tmg/dL\t10',
    ].join('\n');
    final tsvGz = Uint8List.fromList(gzip.encode(utf8.encode(tsv)));
    final vecs = Uint8List.fromList(
      Int8List.fromList([100, 100]).buffer.asUint8List(),
    );
    final scales = Uint8List(2);
    ByteData.sublistView(scales).setUint16(0, 0x2000, Endian.little);
    final tokJson = jsonEncode({
      'normalizer': {'lowercase': true},
      'model': {
        'unk_token': '[UNK]',
        'continuing_subword_prefix': '##',
        'vocab': {'[PAD]': 0, '[UNK]': 1, '[CLS]': 2, '[SEP]': 3, 'mystery': 4},
      },
    });
    const lgbmModel = '''
tree
Tree=0
split_feature=0
threshold=0.5
decision_type=2
left_child=-1
right_child=-2
leaf_value=-1.0 2.0
''';
    final gateCal = jsonEncode({
      'platt_a': 1.0,
      'platt_b': 0.0,
      'threshold': 0.8,
    });

    final tsvOnlyBundle = _FakeAssetBundle({
      '$prefix/loinc_tokenizer.json': _stringAsset(tokJson),
      '$prefix/loinc_ranker.txt': _stringAsset(lgbmModel),
      '$prefix/accept_gate.txt': _stringAsset(lgbmModel),
      '$prefix/accept_gate_cal.json': _stringAsset(gateCal),
      '$prefix/loinc_index_int8.bin': ByteData.sublistView(vecs),
      '$prefix/loinc_index_scales_f16.bin': ByteData.sublistView(scales),
      tsvPath: ByteData.sublistView(tsvGz),
      '$prefix/tier1_calibration.json': _stringAsset('{}'),
    });

    final ortRuntime = _FakeOnnxRuntime();
    final loadedOrt = await AssetMlBundleLoader(
      runtime: ortRuntime,
      normalizer: MetricNormalizer(),
      assetPrefix: prefix,
      loincTsvAssetPath: tsvPath,
    ).tryLoad(bundle: tsvOnlyBundle);
    expect(loadedOrt, isNotNull);
    expect(loadedOrt!.loincService.index.records.single.code, '100-1');
    expect(
      ortRuntime.requestedAssets,
      containsAll([
        '$prefix/loinc_encoder_int8.ort',
        '$prefix/tier1_tagger_int8.ort',
      ]),
    );
    expect(
      ortRuntime.requestedAssets.any((a) => a.endsWith('.onnx')),
      isFalse,
    );
    await loadedOrt.dispose();

    final onnxFallbackRuntime = _FakeOnnxRuntime(failOrt: true);
    final loadedOnnx = await AssetMlBundleLoader(
      runtime: onnxFallbackRuntime,
      normalizer: MetricNormalizer(),
      assetPrefix: prefix,
      loincTsvAssetPath: tsvPath,
    ).tryLoad(bundle: tsvOnlyBundle);
    expect(loadedOnnx, isNotNull);
    expect(
      onnxFallbackRuntime.requestedAssets,
      containsAll([
        '$prefix/loinc_encoder_int8.ort',
        '$prefix/loinc_encoder_int8.onnx',
        '$prefix/tier1_tagger_int8.ort',
        '$prefix/tier1_tagger_int8.onnx',
      ]),
    );
    await loadedOnnx!.dispose();
  });

  test('LoincAliasFastPath.isCountUnit distinguishes counts from scaled physical units', () {
    expect(LoincAliasFastPath.isCountUnit('X 10³ / µL'), isTrue);
    expect(LoincAliasFastPath.isCountUnit('lakhs/cumm'), isTrue);
    expect(LoincAliasFastPath.isCountUnit('X 10^6/µL'), isTrue);
    expect(LoincAliasFastPath.isCountUnit('Cells/cu.mm'), isTrue);
    expect(LoincAliasFastPath.isCountUnit('(X 10^3 mg/dL)'), isFalse);
    expect(LoincAliasFastPath.isCountUnit('10*3.mg/dL'), isFalse);
    expect(LoincInt8Index.normalizeUnitToken('X 10³ / µL'), '10*3/ul');
    expect(LoincInt8Index.normalizeUnitToken('(X 10^3 mg/dL)'), '10*3.mg/dl');
    expect(LoincInt8Index.normalizeUnitToken('lakhs/cumm'), '10*5/ul');
    expect(LoincInt8Index.normalizeUnitToken('gm/dL'), 'g/dl');
  });
}
