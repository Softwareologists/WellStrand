import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/loinc_int8_index.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/parsing/domain/accept_gate_scorer.dart';
import 'package:phr/features/parsing/domain/hybrid_loinc_service.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/wordpiece_tokenizer.dart';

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
}
