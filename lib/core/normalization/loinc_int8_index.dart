import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_parser.dart';

class LoincIndexRecord {
  const LoincIndexRecord({
    required this.code,
    required this.component,
    required this.shortName,
    required this.longCommonName,
    required this.system,
    required this.specimen,
    required this.scaleType,
    required this.loincClass,
    required this.exampleUnits,
    required this.commonTestRank,
    required this.relatedNames,
  });

  factory LoincIndexRecord.fromJson(Map<String, dynamic> map) =>
      LoincIndexRecord(
        code: (map['c'] as String?) ?? '',
        component: (map['cp'] as String?) ?? '',
        shortName: (map['sn'] as String?) ?? '',
        longCommonName: (map['ln'] as String?) ?? '',
        system: (map['sy'] as String?) ?? '',
        specimen: (map['sp'] as String?) ?? 'unknown',
        scaleType: (map['sc'] as String?) ?? '',
        loincClass: (map['cl'] as String?) ?? '',
        exampleUnits: ((map['u'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        commonTestRank: (map['r'] as num?)?.toInt() ?? 99999,
        relatedNames: ((map['rn'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );

  factory LoincIndexRecord.fromLoincTerm(LoincTerm term) => LoincIndexRecord(
    code: term.code,
    component: term.component,
    shortName: term.shortName,
    longCommonName: term.longCommonName,
    system: term.system,
    specimen: term.specimen.wireValue,
    scaleType: term.scaleType,
    loincClass: term.loincClass,
    exampleUnits: term.exampleUcumUnits,
    commonTestRank: term.commonTestRank > 0 ? term.commonTestRank : 99999,
    relatedNames: term.relatedNames.take(8).toList(),
  );

  final String code;
  final String component;
  final String shortName;
  final String longCommonName;
  final String system;
  final String specimen;
  final String scaleType;
  final String loincClass;
  final List<String> exampleUnits;
  final int commonTestRank;
  final List<String> relatedNames;
}

/// Pure-Dart int8 per-vector quantized LOINC embedding index matching
/// `tool/ml/loinc_model/index.py` and `ranker.py`.
class LoincInt8Index {
  LoincInt8Index({
    required this.records,
    required this.vectorsInt8,
    required this.scalesFloat32,
    required this.dim,
  }) : codeToIndex = {
         for (var i = 0; i < records.length; i++) records[i].code: i,
       } {
    _buildTokenIndex();
  }

  factory LoincInt8Index.fromBytes({
    required Uint8List vectorsBytes,
    required Uint8List scalesF16Bytes,
    required Uint8List metaGzipBytes,
  }) {
    final metaText = utf8.decode(gzip.decode(metaGzipBytes));
    final meta = jsonDecode(metaText) as Map<String, dynamic>;
    final dim = (meta['dim'] as num).toInt();
    final rawRecords = (meta['records'] as List<dynamic>?) ?? const [];
    final records = [
      for (final r in rawRecords)
        LoincIndexRecord.fromJson(r as Map<String, dynamic>),
    ];
    final decoded = _decodeVectorsAndScales(vectorsBytes, scalesF16Bytes);
    return LoincInt8Index(
      records: records,
      vectorsInt8: decoded.vectorsInt8,
      scalesFloat32: decoded.scalesFloat32,
      dim: dim,
    );
  }

  factory LoincInt8Index.fromLoincTsvGzipBytes({
    required Uint8List vectorsBytes,
    required Uint8List scalesF16Bytes,
    required Uint8List loincTsvGzipBytes,
  }) {
    final kb = LoincKnowledgeBase.parseGzip(loincTsvGzipBytes);
    final records = [
      for (final term in kb.terms) LoincIndexRecord.fromLoincTerm(term),
    ];
    if (records.isEmpty) {
      throw const FormatException('LOINC subset contains no records.');
    }
    if (scalesF16Bytes.lengthInBytes != records.length * 2) {
      throw FormatException(
        'LOINC index scales length (${scalesF16Bytes.lengthInBytes}) does not '
        'match record count (${records.length} * 2).',
      );
    }
    if (vectorsBytes.lengthInBytes == 0 ||
        vectorsBytes.lengthInBytes % records.length != 0) {
      throw FormatException(
        'LOINC index vectors length (${vectorsBytes.lengthInBytes}) is not '
        'divisible by record count (${records.length}).',
      );
    }
    final dim = vectorsBytes.lengthInBytes ~/ records.length;
    final decoded = _decodeVectorsAndScales(vectorsBytes, scalesF16Bytes);
    return LoincInt8Index(
      records: records,
      vectorsInt8: decoded.vectorsInt8,
      scalesFloat32: decoded.scalesFloat32,
      dim: dim,
    );
  }

  static ({Int8List vectorsInt8, Float32List scalesFloat32})
  _decodeVectorsAndScales(Uint8List vectorsBytes, Uint8List scalesF16Bytes) {
    final vectorsInt8 = Int8List.view(
      vectorsBytes.buffer,
      vectorsBytes.offsetInBytes,
      vectorsBytes.lengthInBytes,
    );
    final f16Data = ByteData.sublistView(scalesF16Bytes);
    final scalesFloat32 = Float32List(scalesF16Bytes.lengthInBytes ~/ 2);
    for (var i = 0; i < scalesFloat32.length; i++) {
      scalesFloat32[i] = decodeFloat16(f16Data.getUint16(i * 2, Endian.little));
    }
    return (vectorsInt8: vectorsInt8, scalesFloat32: scalesFloat32);
  }

  final List<LoincIndexRecord> records;

  LoincIndexRecord? recordForCode(String code) {
    final idx = codeToIndex[code];
    return idx == null ? null : records[idx];
  }

  final Int8List vectorsInt8;
  final Float32List scalesFloat32;
  final int dim;
  final Map<String, int> codeToIndex;
  final Map<String, List<int>> _inverted = {};

  /// Decodes IEEE 754 binary16 bits into a double.
  static double decodeFloat16(int bits) {
    final sign = (bits & 0x8000) != 0 ? -1.0 : 1.0;
    final exp = (bits >> 10) & 0x1F;
    final mant = bits & 0x03FF;
    if (exp == 0) {
      return sign * (mant / 1024.0) * pow(2, -14);
    }
    if (exp == 31) {
      return mant == 0 ? sign * double.infinity : double.nan;
    }
    return sign * (1.0 + mant / 1024.0) * pow(2, exp - 15);
  }

  void _buildTokenIndex() {
    for (var i = 0; i < records.length; i++) {
      final rec = records[i];
      final toks = {..._toks(rec.component), ..._toks(rec.shortName)};
      for (final t in toks) {
        _inverted.putIfAbsent(t, () => []).add(i);
      }
    }
  }

  double dotProduct(Float32List queryVec, int recordIndex) {
    final offset = recordIndex * dim;
    var sum = 0.0;
    for (var d = 0; d < dim; d++) {
      sum += vectorsInt8[offset + d] * queryVec[d];
    }
    return sum * scalesFloat32[recordIndex];
  }

  List<({int index, double sim})> searchTopK(
    Float32List queryVec, {
    int topK = 30,
  }) {
    final count = records.length;
    if (count == 0 || topK <= 0) return const [];
    final k = min(topK, count);
    final topIndices = Int32List(k);
    final topSims = Float64List(k);
    var filled = 0;
    final vecs = vectorsInt8;
    final scales = scalesFloat32;
    final dCount = dim;

    for (var i = 0; i < count; i++) {
      final offset = i * dCount;
      var sum = 0.0;
      for (var d = 0; d < dCount; d++) {
        sum += vecs[offset + d] * queryVec[d];
      }
      final sim = sum * scales[i];
      if (filled < k) {
        var pos = filled;
        while (pos > 0 && sim > topSims[pos - 1]) {
          topSims[pos] = topSims[pos - 1];
          topIndices[pos] = topIndices[pos - 1];
          pos--;
        }
        topSims[pos] = sim;
        topIndices[pos] = i;
        filled++;
      } else if (sim > topSims[filled - 1]) {
        var pos = filled - 1;
        while (pos > 0 && sim > topSims[pos - 1]) {
          topSims[pos] = topSims[pos - 1];
          topIndices[pos] = topIndices[pos - 1];
          pos--;
        }
        topSims[pos] = sim;
        topIndices[pos] = i;
      }
    }

    return [
      for (var i = 0; i < filled; i++) (index: topIndices[i], sim: topSims[i]),
    ];
  }

  List<int> lexicalCandidates(String query, {int maxCandidates = 10}) {
    final qToks = _toks(normalizeClinicalQuery(query));
    if (qToks.isEmpty) return const [];
    final hits = <int, int>{};
    for (final t in qToks) {
      final postings = _inverted[t];
      if (postings == null) continue;
      for (final idx in postings) {
        hits[idx] = (hits[idx] ?? 0) + 1;
      }
    }
    final ranked = hits.entries.toList()
      ..sort((a, b) {
        if (b.value != a.value) return b.value.compareTo(a.value);
        return records[a.key].commonTestRank.compareTo(
          records[b.key].commonTestRank,
        );
      });
    return ranked.take(maxCandidates).map((e) => e.key).toList();
  }

  static const List<(String, String)> _britishToUs = [
    ('haemoglobin', 'hemoglobin'),
    ('haematocrit', 'hematocrit'),
    ('haematology', 'hematology'),
    ('leucocytes', 'leukocytes'),
    ('leucocyte', 'leukocyte'),
    ('leucocytic', 'leukocytic'),
    ('oestradiol', 'estradiol'),
    ('oestrogen', 'estrogen'),
    ('colour', 'color'),
    ('faecal', 'fecal'),
    ('oesophagus', 'esophagus'),
    ('anaemia', 'anemia'),
    ('paediatric', 'pediatric'),
    ('tumour', 'tumor'),
    ('litre', 'liter'),
    ('millimetre', 'millimeter'),
    ('analyse', 'analyze'),
  ];

  static const Map<String, String> _abbrevExpansions = {
    'hb': 'hemoglobin hb',
    'hgb': 'hemoglobin hgb',
    'pcv': 'hematocrit pcv',
    'hct': 'hematocrit hct',
    'tlc': 'white blood cell count wbc tlc',
    'wbc': 'white blood cell count wbc',
    'rbc': 'red blood cell count rbc',
    'plt': 'platelet count plt',
    'rdw': 'red cell distribution width rdw',
    'mcv': 'mean corpuscular volume mcv',
    'mch': 'mean corpuscular hemoglobin mch',
    'mchc': 'mean corpuscular hemoglobin concentration mchc',
    'esr': 'erythrocyte sedimentation rate esr',
    'sgpt': 'alanine aminotransferase alt sgpt',
    'alt': 'alanine aminotransferase alt',
    'sgot': 'aspartate aminotransferase ast sgot',
    'ast': 'aspartate aminotransferase ast',
    'alp': 'alkaline phosphatase alp',
    'ggt': 'gamma glutamyl transferase ggt',
    'ggtp': 'gamma glutamyl transferase ggtp',
    'bun': 'urea nitrogen bun',
    'fbs': 'fasting glucose fbs',
    'ppbs': 'postprandial glucose ppbs',
    'rbs': 'random glucose rbs',
    'hba1c': 'hemoglobin a1c hba1c',
    'a1c': 'hemoglobin a1c',
    'tsh': 'thyrotropin tsh',
    'ft3': 'free triiodothyronine ft3',
    'ft4': 'free thyroxine ft4',
    't3': 'triiodothyronine t3',
    't4': 'thyroxine t4',
    'crp': 'c reactive protein crp',
    'hscrp': 'high sensitivity c reactive protein hscrp',
    'hs-crp': 'high sensitivity c reactive protein hscrp',
    'egfr': 'estimated glomerular filtration rate egfr',
    'tibc': 'total iron binding capacity tibc',
    'uibc': 'unsaturated iron binding capacity uibc',
    'uacr': 'urine albumin creatinine ratio uacr',
    'vldl': 'very low density lipoprotein cholesterol vldl',
    'hdl': 'high density lipoprotein cholesterol hdl',
    'ldl': 'low density lipoprotein cholesterol ldl',
    'pt': 'prothrombin time pt',
    'inr': 'international normalized ratio inr',
    'aptt': 'activated partial thromboplastin time aptt',
  };

  static final RegExp _invertedCommaRegex = RegExp(
    r'^([a-z0-9\s\-]+),\s*(total|direct|indirect|free|fasting|random|serum|urine|plasma)$',
  );

  static String normalizeClinicalQuery(String text) {
    var s = text.trim().toLowerCase();
    if (s.isEmpty) return '';
    s = s.replaceAllMapped(
      RegExp(r'\b(?:[a-z]\.){2,}[a-z]?\b'),
      (m) => m.group(0)!.replaceAll('.', ''),
    );
    final invMatch = _invertedCommaRegex.firstMatch(s);
    if (invMatch != null) {
      s = '${invMatch.group(2)} ${invMatch.group(1)}';
    }
    for (final (uk, us) in _britishToUs) {
      if (s.contains(uk)) s = s.replaceAll(uk, us);
    }
    s = s
        .replaceAll(RegExp(r'[,;/()]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final toks = s.split(' ');
    if (toks.length <= 4) {
      final expanded = <String>[];
      final seen = <String>{};
      for (final t in toks) {
        final rep = _abbrevExpansions[t] ?? t;
        for (final rt in rep.split(' ')) {
          if (seen.add(rt)) {
            expanded.add(rt);
          }
        }
      }
      s = expanded.join(' ');
    } else if (_abbrevExpansions.containsKey(s)) {
      s = _abbrevExpansions[s]!;
    }
    return s;
  }

  static String formatQueryText(String query, {String? sectionHint}) {
    final nq = normalizeClinicalQuery(query);
    final parts = <String>[if (nq.isNotEmpty) nq else query.trim()];
    if (sectionHint != null && sectionHint.trim().isNotEmpty) {
      final sh = normalizeClinicalQuery(sectionHint);
      if (sh.isNotEmpty && sh != nq) parts.add(sh);
    }
    return parts.join(' | ');
  }

  static String normalizeUnitToken(String unit) {
    final canonical = UnitParser.canonicalize(unit);
    return canonical
        .trim()
        .toLowerCase()
        .replaceAll('\u00B5', 'u')
        .replaceAll('\u03BC', 'u')
        .replaceAll('\u00B3', '3')
        .replaceAll('\u00B2', '2')
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(RegExp(r'^[()\[\]{}:;,.]+|[()\[\]{}:;,.]+$'), '');
  }

  /// Builds the 26-element feature matrix matching `tool/ml/loinc_model/ranker.py`.
  List<List<double>> buildCandidateFeatureMatrix({
    required String query,
    required String? unit,
    required String? sectionHint,
    required Specimen specimen,
    required bool isStatus,
    required List<int> candIndices,
    required Map<int, double> candSims,
  }) {
    if (candIndices.isEmpty) return const [];
    final sims = [for (final i in candIndices) candSims[i] ?? 0.0];
    final top1Sim = sims.reduce(max);
    final meanSim = sims.reduce((a, b) => a + b) / sims.length;
    var varSum = 0.0;
    for (final s in sims) {
      final d = s - meanSim;
      varSum += d * d;
    }
    final stdSim = sqrt(varSum / sims.length);

    final order = List<int>.generate(candIndices.length, (k) => k)
      ..sort((a, b) => sims[b].compareTo(sims[a]));
    final rankOf = <int, int>{
      for (var r = 0; r < order.length; r++) candIndices[order[r]]: r,
    };

    final nqRaw = normalizeClinicalQuery(query);
    final nq = _norm(nqRaw);
    final qToks = _toks(nqRaw);
    final qC3 = _char3(nqRaw);
    final obsU = unit != null ? normalizeUnitToken(unit) : '';
    final obsFam =
        _unitFamilies[obsU] ??
        (unit != null ? UnitParser.unitFamily(unit) : null) ??
        '';
    final obsIsPct = obsU == '%' ? 1.0 : 0.0;
    final secLow = (sectionHint ?? '').toLowerCase();
    final spWire = specimen.wireValue;

    return candIndices.map((idx) {
      final cand = records[idx];
      final sim = candSims[idx] ?? 0.0;
      final embedRank = rankOf[idx] ?? 0;
      final ncp = _norm(cand.component);
      final nsn = _norm(cand.shortName);
      final nln = _norm(cand.longCommonName);

      var relatedHit = 0.0;
      if (nq.isNotEmpty) {
        for (final rn in cand.relatedNames) {
          final nrn = _norm(rn);
          if (nrn.isNotEmpty &&
              (nq == nrn ||
                  (nq.length >= 3 && (nq.contains(nrn) || nrn.contains(nq))))) {
            relatedHit = 1.0;
            break;
          }
        }
      }

      final candUnits = [
        for (final u in cand.exampleUnits)
          if (u.isNotEmpty) normalizeUnitToken(u),
      ];
      final obsHasU = obsU.isNotEmpty ? 1.0 : 0.0;
      final candHasU = candUnits.isNotEmpty ? 1.0 : 0.0;
      final unitExact = (obsU.isNotEmpty && candUnits.contains(obsU))
          ? 1.0
          : 0.0;
      final candFams = {
        for (final u in candUnits)
          if ((_unitFamilies[u] ?? UnitParser.unitFamily(u) ?? '').isNotEmpty)
            _unitFamilies[u] ?? UnitParser.unitFamily(u)!,
      };
      final unitFam = (obsFam.isNotEmpty && candFams.contains(obsFam))
          ? 1.0
          : 0.0;

      final candTextLow = '${cand.shortName} ${cand.longCommonName}'
          .toLowerCase();
      final candIsPct =
          (candUnits.contains('%') ||
              candTextLow.contains('[fraction]') ||
              candTextLow.contains('[number fraction]') ||
              ' $candTextLow '.contains(' % '))
          ? 1.0
          : 0.0;
      final pctMismatch =
          (obsHasU > 0 &&
              (candHasU > 0 || candIsPct > 0) &&
              obsIsPct != candIsPct)
          ? 1.0
          : 0.0;

      final specMatch = (spWire != 'unknown' && cand.specimen == spWire)
          ? 1.0
          : 0.0;
      final specMismatch =
          (spWire != 'unknown' &&
              cand.specimen != 'unknown' &&
              cand.specimen != spWire)
          ? 1.0
          : 0.0;

      final secHints = _sectionClassHints[cand.loincClass];
      final secHit =
          (secLow.isNotEmpty &&
              secHints != null &&
              secHints.any(secLow.contains))
          ? 1.0
          : 0.0;

      final sc = cand.scaleType.toLowerCase();
      final scaleMatch = isStatus
          ? (const {'ord', 'nom', 'nar', 'ordqn', 'semiqn'}.contains(sc)
                ? 1.0
                : 0.0)
          : (const {'qn', 'ordqn', 'semiqn'}.contains(sc) ? 1.0 : 0.0);

      final r = cand.commonTestRank;
      final hasRank = (r > 0 && r < 20000) ? 1.0 : 0.0;
      final logRank = log(1 + r.clamp(0, 20000));
      final top100 = (r > 0 && r <= 100) ? 1.0 : 0.0;
      final top500 = (r > 0 && r <= 500) ? 1.0 : 0.0;

      return <double>[
        sim,
        1.0 / (embedRank + 1),
        top1Sim - sim,
        (sim - meanSim) / (stdSim + 1e-6),
        (nq.isNotEmpty && nq == ncp) ? 1.0 : 0.0,
        (nq.isNotEmpty && nq == nsn) ? 1.0 : 0.0,
        _jaccard(qToks, _toks(cand.component)),
        _jaccard(qToks, _toks(cand.shortName)),
        _jaccard(qC3, _char3(cand.component)),
        relatedHit,
        (nq.length >= 3 && nln.contains(nq)) ? 1.0 : 0.0,
        unitExact,
        unitFam,
        obsHasU,
        candHasU,
        obsIsPct,
        candIsPct,
        pctMismatch,
        specMatch,
        specMismatch,
        secHit,
        scaleMatch,
        logRank,
        top100,
        top500,
        hasRank,
      ];
    }).toList();
  }

  static String _norm(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static Set<String> _toks(String text) =>
      _norm(text).split(' ').where((t) => t.length >= 2).toSet();

  static Set<String> _char3(String text) {
    final s = _norm(text).replaceAll(' ', '');
    if (s.length < 3) return s.isEmpty ? const {} : {s};
    return {for (var i = 0; i <= s.length - 3; i++) s.substring(i, i + 3)};
  }

  static double _jaccard(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    return a.intersection(b).length / a.union(b).length;
  }

  static const Map<String, String> _unitFamilies = {
    'g/dl': 'mass_vol',
    'gm/dl': 'mass_vol',
    'g/l': 'mass_vol',
    'mg/dl': 'mass_vol',
    'mg/l': 'mass_vol',
    'ug/dl': 'mass_vol',
    'ug/l': 'mass_vol',
    'ng/dl': 'mass_vol',
    'ng/ml': 'mass_vol',
    'ng/l': 'mass_vol',
    'pg/ml': 'mass_vol',
    'mmol/l': 'molar_vol',
    'umol/l': 'molar_vol',
    'nmol/l': 'molar_vol',
    'pmol/l': 'molar_vol',
    'meq/l': 'molar_vol',
    'u/l': 'activity',
    'iu/l': 'activity',
    'iu/ml': 'activity',
    'miu/l': 'activity',
    'miu/ml': 'activity',
    'uiu/ml': 'activity',
    'mu/l': 'activity',
    '%': 'percent',
    'fl': 'volume',
    'pg': 'mass',
    'mm/hr': 'rate',
    'mm/h': 'rate',
    'cells/cumm': 'count',
    'cells/cu.mm': 'count',
    'cells/ul': 'count',
    '/cumm': 'count',
    '/ul': 'count',
    '10*3/ul': 'count',
    '10^3/ul': 'count',
    'x10^9/l': 'count',
    '10*9/l': 'count',
    '10*6/ul': 'count',
    'million/cumm': 'count',
    'million/cu.mm': 'count',
    'x10^12/l': 'count',
    '10*12/l': 'count',
    'ml/min/1.73m2': 'egfr',
    'ml/min/1.73m^2': 'egfr',
    'sec': 'time',
    's': 'time',
  };

  static const Map<String, List<String>> _sectionClassHints = {
    'HEM/BC': [
      'cbc',
      'hematology',
      'haematology',
      'blood count',
      'coag',
      'esr',
    ],
    'CHEM': [
      'chem',
      'metabolic',
      'liver',
      'lft',
      'renal',
      'kft',
      'kidney',
      'lipid',
      'electrolyte',
      'sugar',
      'glucose',
      'diabetes',
      'thyroid',
      'iron',
      'vitamin',
      'cardiac',
    ],
    'UA': ['urine', 'urinalysis', 'uacr'],
    'SERO': [
      'sero',
      'immuno',
      'autoimmune',
      'viral',
      'infectious',
      'hepatitis',
    ],
    'MICRO': ['micro', 'culture', 'stool', 'faec'],
    'COAG': ['coag', 'pt', 'inr', 'aptt'],
  };
}
