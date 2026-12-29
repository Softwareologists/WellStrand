import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';

/// How a LOINC term reports its result, from the `SCALE_TYP` axis.
enum LoincValueKind {
  numeric,
  graded,
  status,
  other;

  static LoincValueKind fromScaleType(String scaleType) {
    return switch (scaleType.trim()) {
      'Qn' => LoincValueKind.numeric,
      'Ord' => LoincValueKind.graded,
      'Nom' => LoincValueKind.status,
      _ => LoincValueKind.other,
    };
  }
}

/// One row of the bundled LOINC laboratory subset.
class LoincTerm {
  const LoincTerm({
    required this.code,
    required this.component,
    required this.system,
    required this.scaleType,
    required this.loincClass,
    required this.shortName,
    required this.longCommonName,
    required this.relatedNames,
    required this.exampleUcumUnits,
    required this.commonTestRank,
  });

  final String code;
  final String component;
  final String system;
  final String scaleType;
  final String loincClass;
  final String shortName;
  final String longCommonName;
  final List<String> relatedNames;
  final List<String> exampleUcumUnits;
  final int commonTestRank;

  Specimen get specimen => Specimen.fromLoincSystem(system);

  LoincValueKind get valueKind => LoincValueKind.fromScaleType(scaleType);

  Iterable<String> get names sync* {
    yield component;
    yield shortName;
    yield longCommonName;
    yield* relatedNames;
  }
}

const Set<String> loincIndexStopTokens = {
  'in',
  'of',
  'or',
  'and',
  'the',
  'by',
  'serum',
  'plasma',
  'blood',
  'urine',
  'level',
  'levels',
  'test',
  'value',
};

/// The bundled LOINC laboratory subset, indexed by code, normalized name,
/// and search token.
class LoincKnowledgeBase {
  const LoincKnowledgeBase.empty()
    : version = null,
      _byCode = const {},
      _byName = const {},
      _byToken = const {};

  LoincKnowledgeBase._(this.version, this._byCode, this._byName, this._byToken);

  static const assetPath = 'assets/loinc/loinc_lab_subset.tsv.gz';

  final String? version;
  final Map<String, LoincTerm> _byCode;
  final Map<String, List<LoincTerm>> _byName;
  final Map<String, List<LoincTerm>> _byToken;

  bool get isEmpty => _byCode.isEmpty;

  Iterable<LoincTerm> get terms => _byCode.values;

  LoincTerm? byCode(String code) => _byCode[code.trim()];

  /// Terms one of whose names contains [token], excluding
  /// [loincIndexStopTokens].
  List<LoincTerm> termsForToken(String token) => _byToken[token] ?? const [];

  /// Terms one of whose names normalizes to the same text as [label], most
  /// commonly ordered tests first.
  List<LoincTerm> exactMatches(String label) {
    final key = normalizeMetricLabel(label);
    if (key.isEmpty) return const [];
    return _byName[key] ?? const [];
  }

  static LoincKnowledgeBase parseGzip(Uint8List bytes) {
    return parseTsv(utf8.decode(gzip.decode(bytes)));
  }

  static LoincKnowledgeBase parseTsv(String text) {
    final lines = const LineSplitter().convert(text);
    if (lines.length < 2 || !lines.first.startsWith('#LOINC\t')) {
      throw const FormatException('Not a LOINC subset asset');
    }
    final version = lines.first.substring('#LOINC\t'.length).trim();
    final header = lines[1].split('\t');
    int column(String name) {
      final index = header.indexOf(name);
      if (index < 0) throw FormatException('LOINC subset has no $name column');
      return index;
    }

    final code = column('LOINC_NUM');
    final component = column('COMPONENT');
    final system = column('SYSTEM');
    final scale = column('SCALE_TYP');
    final loincClass = column('CLASS');
    final shortName = column('SHORTNAME');
    final longName = column('LONG_COMMON_NAME');
    final related = column('RELATEDNAMES2');
    final units = column('EXAMPLE_UCUM_UNITS');
    final rank = column('COMMON_TEST_RANK');

    List<String> splitList(String value) => [
      for (final part in value.split(';'))
        if (part.trim().isNotEmpty) part.trim(),
    ];

    final byCode = <String, LoincTerm>{};
    final byName = <String, List<LoincTerm>>{};
    final byToken = <String, List<LoincTerm>>{};
    for (final line in lines.skip(2)) {
      if (line.trim().isEmpty) continue;
      final fields = line.split('\t');
      if (fields.length < header.length) continue;
      final term = LoincTerm(
        code: fields[code].trim(),
        component: fields[component].trim(),
        system: fields[system].trim(),
        scaleType: fields[scale].trim(),
        loincClass: fields[loincClass].trim(),
        shortName: fields[shortName].trim(),
        longCommonName: fields[longName].trim(),
        relatedNames: splitList(fields[related]),
        exampleUcumUnits: splitList(fields[units]),
        commonTestRank: int.tryParse(fields[rank].trim()) ?? 0,
      );
      byCode[term.code] = term;
      final termTokens = <String>{};
      for (final name in term.names.map(normalizeMetricLabel).toSet()) {
        if (name.isEmpty) continue;
        (byName[name] ??= []).add(term);
        for (final word in name.split(' ')) {
          if (word.isNotEmpty && !loincIndexStopTokens.contains(word)) {
            termTokens.add(word);
          }
        }
      }
      for (final token in termTokens) {
        (byToken[token] ??= []).add(term);
      }
    }
    for (final terms in byName.values) {
      terms.sort((a, b) => a.commonTestRank.compareTo(b.commonTestRank));
    }
    return LoincKnowledgeBase._(version, byCode, byName, byToken);
  }
}
