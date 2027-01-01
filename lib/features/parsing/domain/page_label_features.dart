import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

/// The layout model's view of one page: a row of numbers for every word.
///
/// The model was trained on `tool/ml/features/box_features.py`, so both files
/// must give the same numbers. `test/fixtures/page_label_features.json` holds
/// the Python side for one page.
class PageLabelFeatures {
  PageLabelFeatures._({
    required this.order,
    required this.ngramIds,
    required this.boxFeatures,
    required this.coordinates,
  });

  static const int ngramsPerWord = 32;
  static const int featuresPerWord = 50;
  static const int _hashBuckets = 4096;

  /// The index on the page of each word below, which are in reading order.
  final List<int> order;
  final Int64List ngramIds;
  final Float32List boxFeatures;
  final Float32List coordinates;

  static PageLabelFeatures of(
    IngestedPdfPage page, {
    required RepeatedWords repeatedWords,
    required Set<String> knownUnits,
  }) {
    final blocks = SpatialPageTextFormatter.topDownBlocks(page);
    final order = _readingOrder(blocks);
    final words = [for (final i in order) blocks[i]];
    final count = words.length;
    final width = max(page.width, 1.0);
    final height = max(page.height, 1.0);
    Float32List column(double Function(NormalizedPdfBlock) valueOf) =>
        Float32List.fromList([for (final word in words) valueOf(word)]);

    final left = column((word) => word.left / width);
    final top = column((word) => word.top / height);
    final right = column((word) => word.right / width);
    final bottom = column((word) => word.bottom / height);
    Float32List combined(double Function(int) valueOf) =>
        Float32List.fromList([for (var i = 0; i < count; i++) valueOf(i)]);

    final wordWidth = combined((i) => max(right[i] - left[i], 1e-4));
    final wordHeight = combined((i) => max(bottom[i] - top[i], 1e-4));
    final centerX = combined((i) => 0.5 * (left[i] + right[i]));
    final centerY = combined((i) => 0.5 * (top[i] + bottom[i]));
    final medianHeight = max(_median(wordHeight), 1e-4);
    final lineTolerance = max(0.6 * medianHeight, 0.004);
    final lines = _linesOf(centerY, lineTolerance);
    final positions = _positionsInLine(lines, left);

    final ngramIds = Int64List(count * ngramsPerWord);
    final features = Float32List(count * featuresPerWord);
    final coordinates = Float32List(count * 4);
    final others = max(count - 1, 1).toDouble();
    for (var i = 0; i < count; i++) {
      final text = words[i].text.trim();
      ngramIds.setAll(i * ngramsPerWord, _hashedNgrams(text));
      coordinates.setAll(i * 4, [
        centerX[i],
        centerY[i],
        wordWidth[i],
        wordHeight[i],
      ]);

      var sameLeft = -1;
      var sameRight = -1;
      var sameCenter = -1;
      var distanceAbove = 1.0;
      var distanceBelow = 1.0;
      for (var j = 0; j < count; j++) {
        if ((left[i] - left[j]).abs() < 0.02) sameLeft++;
        if ((right[i] - right[j]).abs() < 0.02) sameRight++;
        if ((centerX[i] - centerX[j]).abs() < 0.02) sameCenter++;
        if (min(right[i], right[j]) <= max(left[i], left[j])) continue;
        final offset = centerY[j] - centerY[i];
        if (offset < -lineTolerance * 0.5) {
          distanceAbove = min(distanceAbove, -offset);
        } else if (offset > lineTolerance * 0.5) {
          distanceBelow = min(distanceBelow, offset);
        }
      }

      double step(Float32List values, int from, int to) =>
          from < 0 || to >= count
          ? 0
          : (values[to] - values[from]).clamp(-1.0, 1.0);
      bool sharesLine(int other) =>
          other >= 0 && other < count && lines[i] == lines[other];

      final repeats = repeatedWords.pagesWith(text, top[i]);
      features.setAll(i * featuresPerWord, [
        left[i],
        top[i],
        right[i],
        bottom[i],
        centerX[i],
        centerY[i],
        wordWidth[i],
        wordHeight[i],
        (wordHeight[i] / medianHeight).clamp(0.0, 5.0) / 5,
        log((wordWidth[i] + 1e-4) / (wordHeight[i] + 1e-4)).clamp(-4.0, 4.0) /
            4,
        count > 1 ? i / others : 0,
        _flag(centerY[i] < 0.12),
        _flag(centerY[i] >= 0.12 && centerY[i] <= 0.88),
        _flag(centerY[i] > 0.88),
        step(centerX, i - 1, i),
        step(centerY, i - 1, i),
        step(centerX, i, i + 1),
        step(centerY, i, i + 1),
        _flag(sharesLine(i - 1)),
        _flag(sharesLine(i + 1)),
        sameLeft / others,
        sameRight / others,
        sameCenter / others,
        positions[i].rank,
        min(positions[i].lineLength / 12, 1),
        distanceAbove.clamp(0.0, 1.0),
        distanceBelow.clamp(0.0, 1.0),
        _flag(repeats >= 2),
        min(repeats / repeatedWords.pageCount, 1),
        ..._textFeatures(text, knownUnits),
      ]);
    }
    return PageLabelFeatures._(
      order: order,
      ngramIds: ngramIds,
      boxFeatures: features,
      coordinates: coordinates,
    );
  }

  static double _flag(bool value) => value ? 1 : 0;

  static double _median(List<double> values) {
    if (values.isEmpty) return 0.01;
    final sorted = [...values]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : (sorted[middle - 1] + sorted[middle]) / 2;
  }

  /// The indices of [blocks] line by line from the top, each line from the left.
  static List<int> _readingOrder(List<NormalizedPdfBlock> blocks) {
    final tolerance = max(
      0.6 *
          _median([
            for (final block in blocks) max(block.bottom - block.top, 1e-4),
          ]),
      2.0,
    );
    final byHeight = [for (var i = 0; i < blocks.length; i++) i]
      ..sort(
        (a, b) => _inOrder([
          blocks[a].midY.compareTo(blocks[b].midY),
          blocks[a].left.compareTo(blocks[b].left),
          a.compareTo(b),
        ]),
      );
    final lines = <List<int>>[];
    var sum = 0.0;
    for (final index in byHeight) {
      final y = blocks[index].midY;
      if (lines.isNotEmpty &&
          (y - sum / lines.last.length).abs() <= tolerance) {
        lines.last.add(index);
        sum += y;
      } else {
        lines.add([index]);
        sum = y;
      }
    }
    return [
      for (final line in lines)
        ...line..sort(
          (a, b) => _inOrder([
            blocks[a].left.compareTo(blocks[b].left),
            blocks[a].midY.compareTo(blocks[b].midY),
            a.compareTo(b),
          ]),
        ),
    ];
  }

  static int _inOrder(List<int> comparisons) =>
      comparisons.firstWhere((result) => result != 0, orElse: () => 0);

  /// The number of the line each word is on.
  static List<int> _linesOf(Float32List centerY, double tolerance) {
    final order = [for (var i = 0; i < centerY.length; i++) i]
      ..sort(
        (a, b) => _inOrder([centerY[a].compareTo(centerY[b]), a.compareTo(b)]),
      );
    final lines = List.filled(centerY.length, 0);
    var line = 0;
    double? lineY;
    for (final i in order) {
      if (lineY != null && (centerY[i] - lineY).abs() > tolerance) {
        line++;
        lineY = null;
      }
      lineY ??= centerY[i];
      lines[i] = line;
    }
    return lines;
  }

  static List<({double rank, int lineLength})> _positionsInLine(
    List<int> lines,
    Float32List left,
  ) {
    final members = <int, List<int>>{};
    for (final (i, line) in lines.indexed) {
      (members[line] ??= []).add(i);
    }
    final positions = List.filled(lines.length, (rank: 0.0, lineLength: 1));
    for (final line in members.values) {
      line.sort((a, b) => _inOrder([left[a].compareTo(left[b]), a - b]));
      for (final (position, i) in line.indexed) {
        positions[i] = (
          rank: line.length > 1 ? position / (line.length - 1) : 0,
          lineLength: line.length,
        );
      }
    }
    return positions;
  }

  static final RegExp _spacesRegex = RegExp(r'\s+');
  static final RegExp _digitRegex = RegExp(r'\d');

  /// The word, its shape and its letter groups, each hashed to a bucket. Bucket
  /// 0 means "no more groups".
  static List<int> _hashedNgrams(String text) {
    final word = text.toLowerCase().replaceAll(_spacesRegex, ' ');
    final ids = List.filled(ngramsPerWord, 0);
    if (word.isEmpty) return ids;
    final letters = '<$word>'.runes.toList();
    final groups = [
      'w:$word',
      's:${word.replaceAll(_digitRegex, '0')}',
      for (final size in const [3, 4, 5])
        for (var i = 0; i + size <= letters.length; i++)
          'c$size:${String.fromCharCodes(letters, i, i + size)}',
    ];
    for (final (i, group) in groups.take(ngramsPerWord).indexed) {
      ids[i] = 1 + _fnv1a(utf8.encode(group)) % (_hashBuckets - 1);
    }
    return ids;
  }

  static int _fnv1a(List<int> bytes) {
    var hash = 0x811C9DC5;
    for (final byte in bytes) {
      hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  static final RegExp _numberRegex = RegExp(
    r'^[+-]?\d{1,3}(?:[,\s]\d{3})*(?:\.\d+)?$|^[+-]?\d+(?:[.,]\d+)?$',
  );
  static final RegExp _comparatorNumberRegex = RegExp(
    r'^(?:[<>]=?|[≤≥])\s*[+-]?\d+(?:[.,]\d+)?%?$',
  );
  static final RegExp _rangeRegex = RegExp(
    r'^\(?\s*[+-]?\d+(?:[.,]\d+)?\s*(?:-|–|—|~|to)\s*[+-]?\d+(?:[.,]\d+)?\s*\)?$'
    r'|^(?:-|–|—|to|below|above|upto)$',
    caseSensitive: false,
  );
  static final RegExp _flagRegex = RegExp(
    r'^(?:[HL*↑↓!]+|high|low|normal|abnormal|critical|borderline|elevated|decreased)$',
    caseSensitive: false,
  );
  static final RegExp _dateRegex = RegExp(
    r'\b\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}\b|\b\d{4}[/\-.]\d{1,2}[/\-.]\d{1,2}\b|'
    r'\b\d{1,2}[/\-\s](?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[/\-\s,]*\d{2,4}\b',
    caseSensitive: false,
  );
  static final RegExp _timeRegex = RegExp(
    r'\b\d{1,2}:\d{2}(?::\d{2})?\s*(?:am|pm)?\b',
    caseSensitive: false,
  );
  static final RegExp _statusRegex = RegExp(
    r'^(?:negative|positive|reactive|non-?reactive|absent|present|nil|none|trace|detected|not|normal|clear|pale|yellow|amber|straw|cloudy|turbid|acidic|alkaline|yellowish|dark|light|equivocal|indeterminate|borderline|seen|unseen|adequate|inadequate|[1-4]\+)$',
    caseSensitive: false,
  );
  static final RegExp _noLettersRegex = RegExp(r'^[^A-Za-z0-9]+$');
  static final RegExp _pageNumberRegex = RegExp(
    r'^(?:page|pg\.?|p\.?)$|^\d+\s*/\s*\d+$',
    caseSensitive: false,
  );
  static final RegExp _letterRegex = RegExp(r'\p{L}', unicode: true);
  static final RegExp _capitalRegex = RegExp(r'^\p{Lu}', unicode: true);
  static final RegExp _smallRegex = RegExp(r'^\p{Ll}', unicode: true);
  static final RegExp _notKeywordRegex = RegExp(r'[^a-z0-9\-]');

  static List<double> _textFeatures(String text, Set<String> knownUnits) {
    final letters = [
      for (final match in _letterRegex.allMatches(text)) match.group(0)!,
    ];
    final keyword = text.toLowerCase().replaceAll(_notKeywordRegex, '');
    final unit = normalizedUnit(text);
    return [
      for (final holds in [
        _numberRegex.hasMatch(text),
        _digitRegex.hasMatch(text),
        _comparatorNumberRegex.hasMatch(text),
        _rangeRegex.hasMatch(text),
        _commonUnits.contains(unit) || knownUnits.contains(unit),
        _flagRegex.hasMatch(text),
        _dateRegex.hasMatch(text),
        _timeRegex.hasMatch(text),
        _statusRegex.hasMatch(text),
        letters.length >= 2 && letters.every(_capitalRegex.hasMatch),
        letters.length >= 2 &&
            _capitalRegex.hasMatch(text) &&
            letters.skip(1).any(_smallRegex.hasMatch),
        _noLettersRegex.hasMatch(text),
        text.contains(':'),
        text.contains('%'),
        text.contains('/'),
        text.contains('(') || text.contains(')'),
        _pageNumberRegex.hasMatch(text),
        _methodWords.contains(keyword),
        _headerWords.contains(keyword),
        _conditionWords.contains(keyword),
      ])
        _flag(holds),
      min(text.runes.length / 24, 1),
    ];
  }

  static const Map<String, String> _plainCharacters = {
    'µ': 'u',
    'μ': 'u',
    '³': '3',
    '²': '2',
    '⁹': '9',
    '⁶': '6',
    '·': '',
  };
  static final RegExp _unitEdgeRegex = RegExp(
    r'^[()\[\]{}:;,.]+|[()\[\]{}:;,.]+$',
  );

  /// A printed unit in the spelling of the model's unit list.
  static String normalizedUnit(String text) {
    var unit = text.trim().toLowerCase();
    for (final MapEntry(key: printed, value: plain)
        in _plainCharacters.entries) {
      unit = unit.replaceAll(printed, plain);
    }
    return unit.replaceAll(_spacesRegex, '').replaceAll(_unitEdgeRegex, '');
  }

  static const Set<String> _commonUnits = {
    '%',
    '/cu.mm',
    '/cumm',
    '/hpf',
    '/lpf',
    '/ul',
    '10*12/l',
    '10*3/ul',
    '10*6/ul',
    '10*9/l',
    '10^12/l',
    '10^3/ul',
    '10^6/ul',
    '10^9/l',
    'au/ml',
    'cell/cumm',
    'cells/cu.mm',
    'cells/cumm',
    'cells/ul',
    'copies/ml',
    'eu/dl',
    'fl',
    'g/24h',
    'g/dl',
    'g/l',
    'gm/dl',
    'index',
    'iu/l',
    'iu/ml',
    'k/ul',
    'm/ul',
    'meq/l',
    'mg/100ml',
    'mg/24h',
    'mg/dl',
    'mg/g',
    'mg/l',
    'mill/cumm',
    'million/cu.mm',
    'million/cumm',
    'min',
    'miu/l',
    'miu/ml',
    'ml/min',
    'ml/min/1.73',
    'ml/min/1.73m2',
    'ml/min/1.73m^2',
    'mm/h',
    'mm/hr',
    'mmol/l',
    'mosm/kg',
    'mu/l',
    'ng/dl',
    'ng/l',
    'ng/ml',
    'nmol/l',
    'pg',
    'pg/dl',
    'pg/ml',
    'ph',
    'pmol/l',
    'ratio',
    'ru/ml',
    's',
    'sec',
    'secs',
    'thou/cumm',
    'thou/ul',
    'u/l',
    'u/ml',
    'ug/dl',
    'ug/g',
    'ug/l',
    'ug/ml',
    'uiu/ml',
    'umol/l',
    'x10^12/l',
    'x10^3/ul',
    'x10^6/ul',
    'x10^9/l',
    'x10e3/ul',
    'x10e6/ul',
  };

  static const Set<String> _methodWords = {
    'assay',
    'automated',
    'bcg',
    'biuret',
    'calculated',
    'cg',
    'chemiluminescence',
    'ckd-epi',
    'clia',
    'cmia',
    'colorimetric',
    'cytometry',
    'derived',
    'eclia',
    'electronic',
    'elisa',
    'enzymatic',
    'flow',
    'fluoro',
    'friedewald',
    'god-pod',
    'hexokinase',
    'hplc',
    'immunoassay',
    'immunoturbidimetry',
    'impedance',
    'impedence',
    'ise',
    'jaffe',
    'kinetic',
    'method',
    'microscopy',
    'photometric',
    'photometry',
    'pulse',
    'reagent',
    'scattering',
    'spectrophotometer',
    'spectrophotometry',
    'turbidimetric',
    'westergren',
  };

  static const Set<String> _headerWords = {
    'accession',
    'accredited',
    'age',
    'analyte',
    'bio',
    'bio.',
    'biological',
    'cap',
    'collected',
    'consultant',
    'department',
    'description',
    'diagnostics',
    'dob',
    'doctor',
    'end',
    'flag',
    'gender',
    'interval',
    'investigation',
    'iso',
    'laboratory',
    'method',
    'mrn',
    'nabl',
    'normal',
    'observed',
    'page',
    'parameter',
    'patient',
    'physician',
    'previous',
    'prior',
    'range',
    'received',
    'ref',
    'ref.',
    'reference',
    'referred',
    'registered',
    'report',
    'reported',
    'result',
    'results',
    'sample',
    'sex',
    'specimen',
    'status',
    'test',
    'uhid',
    'unit',
    'units',
    'value',
  };

  static const Set<String> _conditionWords = {
    'acceptable',
    'adult',
    'adults',
    'borderline',
    'child',
    'children',
    'days',
    'desirable',
    'diabetes',
    'diabetic',
    'fasting',
    'female',
    'females',
    'follicular',
    'infant',
    'luteal',
    'male',
    'males',
    'menopausal',
    'months',
    'neonate',
    'newborn',
    'non-diabetic',
    'optimal',
    'ovulatory',
    'pediatric',
    'postmenopausal',
    'prediabetes',
    'pregnancy',
    'pregnant',
    'random',
    'trimester',
    'years',
    'yr',
    'yrs',
  };
}

/// Where each word of a document is printed, to tell page headers and footers.
class RepeatedWords {
  RepeatedWords(IngestedPdfDocument document)
    : pageCount = document.pages.length {
    for (final page in document.pages) {
      final height = max(page.height, 1.0);
      for (final block in SpatialPageTextFormatter.topDownBlocks(page)) {
        final key = _keyOf(block.text);
        if (key.length < 2) continue;
        (_places[key] ??= []).add((
          page: page.pageNumber,
          top: block.top / height,
        ));
      }
    }
  }

  final int pageCount;
  final Map<String, List<({int page, double top})>> _places = {};

  static String _keyOf(String text) =>
      text.trim().toLowerCase().replaceAll(PageLabelFeatures._spacesRegex, ' ');

  /// The number of pages that print [text] at the height [top].
  int pagesWith(String text, double top) => pageCount < 2
      ? 0
      : {
          for (final place
              in _places[_keyOf(text)] ?? const <({int page, double top})>[])
            if ((place.top - top).abs() < 0.03) place.page,
        }.length;
}
