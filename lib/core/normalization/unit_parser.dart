import 'package:phr/core/normalization/ucum_converter.dart';

class ParsedUnitExpression {
  const ParsedUnitExpression({
    this.exponent10,
    required this.baseCanonical,
    required this.canonicalUcum,
    required this.isRecognized,
  });

  final int? exponent10;
  final String baseCanonical;
  final String canonicalUcum;
  final bool isRecognized;
}

enum BoundKind { exact, lt, lte, gt, gte }

typedef NumericBound = ({double? value, BoundKind boundKind});

enum RangeKind { none, pair, upper, lower }

enum RangeUnitStatus { none, known, unknown }

typedef RangeUnitResult = ({RangeUnitStatus status, String unit});

typedef RawParsedRange = ({
  RangeKind kind,
  double? low,
  double? high,
  bool inclusive,
  RangeUnitResult unitResult,
});

abstract final class UnitParser {
  static const Map<String, String> _superscriptDigits = {
    '\u2070': '0',
    '\u00B9': '1',
    '\u00B2': '2',
    '\u00B3': '3',
    '\u2074': '4',
    '\u2075': '5',
    '\u2076': '6',
    '\u2077': '7',
    '\u2078': '8',
    '\u2079': '9',
    '\u207A': '+',
    '\u207B': '-',
  };

  static final RegExp _superscriptRunRegex = RegExp(
    r'[\u2070\u00B9\u00B2\u00B3\u2074-\u2079\u207A\u207B]+',
  );
  static final RegExp _tenSuperscriptRegex = RegExp(
    r'10\s*([\u2070\u00B9\u00B2\u00B3\u2074-\u2079\u207A\u207B]+)',
  );
  static final RegExp _mmSuperscript3Regex = RegExp(r'\bmm\s*\u00B3');
  static final RegExp _mSuperscript2Regex = RegExp(r'm\s*\u00B2');

  static final RegExp _abnormalFlagRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _rejectedCharsRegex = RegExp(r'[<>\u2264\u2265=]');
  static final RegExp _rejectedWordsRegex = RegExp(
    r'(?:^|\s)(?:to|or|and|higher|lower|above|below|ref|reference|normal|male|female|adults?)(?:\s|$)',
    caseSensitive: false,
  );
  static final RegExp _pureNumberRegex = RegExp(
    r'^[+-]?\d+(?:[.,]\d+)?(?:\s*[-–—]\s*[+-]?\d+(?:[.,]\d+)?)?$',
  );

  // Power-of-10 with explicit operator: e.g. X 10^3/uL, *10*6 mg/dL, 10e9/L.
  static final RegExp _powerOf10Regex = RegExp(
    r'^(?:[xX*]\s*)?10\s*[*^eE]\s*([+-]?\d+)(?:\s*[*.\s]\s*|\s*(?=[/A-Za-z]))(.+)$',
  );
  // Scientific E-notation without base 10: e.g. x1e3/uL, E3/uL.
  static final RegExp _eNotationRegex = RegExp(
    r'^(?:[xX*]\s*)?1?[eE]([+-]?\d+)(?:\s*[*.\s]\s*|\s*(?=[/A-Za-z]))(.+)$',
  );
  // OCR-flattened superscripts with explicit multiply sign or known count denominator.
  static final RegExp _ocrPowerOf10Regex = RegExp(
    r'^(?:[xX*]\s*)?10(?:[xX]\s*)?(3|6|9|12)(?:\s*[*.\s]\s*|\s*(?=[/A-Za-z]))(.+)$',
  );
  static final RegExp _wordMultiplierRegex = RegExp(
    r'^(k|thou|thousand|thousands|lakh|lakhs|lac|lacs|m|mil|mill|million|millions|bill|billion|billions)(?:\s+cells?)?\s*(/.*)$',
    caseSensitive: false,
  );

  static const Map<String, int> _wordExponents = {
    'k': 3,
    'thou': 3,
    'thousand': 3,
    'thousands': 3,
    'lakh': 5,
    'lakhs': 5,
    'lac': 5,
    'lacs': 5,
    'm': 6,
    'mil': 6,
    'mill': 6,
    'million': 6,
    'millions': 6,
    'bill': 9,
    'billion': 9,
    'billions': 9,
  };

  static const Map<String, String> _specialUnits = {
    '%': '%',
    'percent': '%',
    'ratio': 'Ratio',
    'inr': 'Ratio',
    'mmhg': 'mm[Hg]',
    'mm[hg]': 'mm[Hg]',
    '/min': '/min',
    'bpm': '/min',
    'beats/min': '/min',
    '/hpf': '/hpf',
    '/lpf': '/lpf',
    'ml/min/1.73m2': 'mL/min/1.73m2',
    'ml/min/1.73m^2': 'mL/min/1.73m2',
    'ml/min/1.73m*2': 'mL/min/1.73m2',
    'ml/min/{1.73_m2}': 'mL/min/1.73m2',
    'mm/h': 'mm/h',
    'mm/hr': 'mm/h',
    'mm/1sthr': 'mm/h',
    'mmol/mol': 'mmol/mol',
    'kg': 'kg',
    'kilograms': 'kg',
    'lb': 'lb',
    'lbs': 'lb',
    'pounds': 'lb',
    'steps': 'steps',
    'count': 'steps',
    'sec': 's',
    's': 's',
    'fl': 'fL',
    'pg': 'pg',
    'cumm': '/uL',
    'cu.mm': '/uL',
    'um3': 'fL',
    'um^3': 'fL',
    'cu.um': 'fL',
  };

  static const Map<String, String> _specialFamilies = {
    '%': 'percent',
    'mm/h': 'rate',
    'mL/min/1.73m2': 'egfr',
    '/hpf': 'count',
    '/lpf': 'count',
    's': 'time',
    'fL': 'volume',
    'pg': 'mass',
    'kg': 'mass',
    'lb': 'mass',
  };

  static const Set<String> _volumeDenoms = {'uL', 'mL', 'dL', 'L'};

  static final RegExp _massAtomRegex = RegExp(r'^([fpnumcd]?)(?:g|gm|gms)$');
  static final RegExp _molAtomRegex = RegExp(r'^([fpnumcd]?)mol$');
  static final RegExp _iuAtomRegex = RegExp(r'^([fpnum]?)iu$');
  static final RegExp _uAtomRegex = RegExp(r'^([fpnum]?)u$');

  static ParsedUnitExpression? parse(String raw) {
    final unwrapped = _stripOuterParens(raw.trim());
    if (unwrapped.isEmpty) return null;
    if (_abnormalFlagRegex.hasMatch(unwrapped)) return null;
    if (_rejectedCharsRegex.hasMatch(unwrapped)) return null;
    if (_rejectedWordsRegex.hasMatch(unwrapped)) return null;
    if (_pureNumberRegex.hasMatch(unwrapped)) return null;

    final normalized = _normalizeUnicode(unwrapped);
    // Case-sensitive hematology count units must be matched before lowercasing
    // so lowercase g/L (mass/volume for Hemoglobin) stays distinct from G/L.
    final compactExact = normalized.replaceAll(RegExp(r'\s+'), '');
    if (compactExact == 'G/L' || compactExact == 'G/l') {
      return _compose(9, '/L');
    }
    if (compactExact == 'T/L' || compactExact == 'T/l') {
      return _compose(12, '/L');
    }

    final compactLower = _compactLower(normalized);
    final special = _specialUnits[compactLower];
    if (special != null) {
      return ParsedUnitExpression(
        baseCanonical: special,
        canonicalUcum: special,
        isRecognized: true,
      );
    }

    int? exponent;
    var remainder = normalized;

    final powMatch = _powerOf10Regex.firstMatch(normalized);
    if (powMatch != null) {
      final exp = int.tryParse(powMatch.group(1)!);
      final rest = powMatch.group(2)!.trim();
      final canonicalRest = _canonicalizeBase(rest);
      if (exp != null && canonicalRest != null) {
        exponent = exp;
        remainder = canonicalRest;
        return _compose(exponent, remainder);
      }
    }

    final eMatch = _eNotationRegex.firstMatch(normalized);
    if (eMatch != null) {
      final exp = int.tryParse(eMatch.group(1)!);
      final rest = eMatch.group(2)!.trim();
      final canonicalRest = _canonicalizeBase(rest);
      if (exp != null && canonicalRest != null) {
        exponent = exp;
        remainder = canonicalRest;
        return _compose(exponent, remainder);
      }
    }

    final ocrMatch = _ocrPowerOf10Regex.firstMatch(normalized);
    if (ocrMatch != null) {
      final exp = int.tryParse(ocrMatch.group(1)!);
      final rest = ocrMatch.group(2)!.trim();
      final canonicalRest = _canonicalizeBase(rest);
      if (exp != null &&
          canonicalRest != null &&
          canonicalRest.startsWith('/') &&
          _volumeDenoms.contains(canonicalRest.substring(1))) {
        exponent = exp;
        remainder = canonicalRest;
        return _compose(exponent, remainder);
      }
    }

    final wordMatch = _wordMultiplierRegex.firstMatch(normalized);
    if (wordMatch != null) {
      final key = wordMatch.group(1)!.toLowerCase();
      final rest = wordMatch.group(2)!.trim();
      final canonicalRest = _canonicalizeBase(rest);
      if (canonicalRest != null && canonicalRest.startsWith('/')) {
        final denom = canonicalRest.substring(1);
        final isVolume = _volumeDenoms.contains(denom);
        if (key != 'm' || isVolume) {
          if (isVolume || denom == 'hpf' || denom == 'lpf') {
            return _compose(_wordExponents[key], canonicalRest);
          }
        }
      }
    }

    final base = _canonicalizeBase(normalized);
    if (base != null) {
      return ParsedUnitExpression(
        baseCanonical: base,
        canonicalUcum: base,
        isRecognized: true,
      );
    }
    return null;
  }

  static String canonicalize(String raw, {bool allowDimensionlessOne = false}) {
    final trimmed = raw.trim();
    if (allowDimensionlessOne && trimmed == '1') return 'Ratio';
    final parsed = parse(trimmed);
    return parsed?.canonicalUcum ?? trimmed;
  }

  static const String _numTokenPart =
      r'[-+]?(?:\d{1,3}(?:,\d{2,3})*,\d{3}(?:\.\d+)?|\d+(?:\.\d+)?|\.\d+)';
  static final RegExp _numBoundRegex = RegExp(
    '^\\s*(<=|>=|[<>\\u2264\\u2265])?\\s*($_numTokenPart)(?:\\s*(.+?))?\\s*\$',
  );
  static final RegExp _rangePairRegex = RegExp(
    '^\\s*($_numTokenPart)\\s*(?:[-–—]|\\bto\\b)\\s*($_numTokenPart)(?:\\s*(.*))?\$',
    caseSensitive: false,
  );
  static final RegExp _rangeUpperRegex = RegExp(
    '^\\s*(<=|\\u2264|<)\\s*($_numTokenPart)(?:\\s*(.*))?\$',
  );
  static final RegExp _rangeLowerRegex = RegExp(
    '^\\s*(>=|\\u2265|>)\\s*($_numTokenPart)(?:\\s*(.*))?\$',
  );

  static NumericBound parseNumericBound(Object? raw) {
    if (raw == null) return (value: null, boundKind: BoundKind.exact);
    if (raw is num) {
      return (value: raw.toDouble(), boundKind: BoundKind.exact);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return (value: null, boundKind: BoundKind.exact);
    final match = _numBoundRegex.firstMatch(text);
    if (match == null) return (value: null, boundKind: BoundKind.exact);
    final tail = match.group(3)?.trim() ?? '';
    if (tail.isNotEmpty) {
      final parsedUnit = parse(tail);
      if (parsedUnit == null) {
        return (value: null, boundKind: BoundKind.exact);
      }
    }
    final val = double.tryParse(match.group(2)!.replaceAll(',', ''));
    if (val == null) return (value: null, boundKind: BoundKind.exact);
    final op = match.group(1) ?? '';
    return switch (op) {
      '<' => (value: val, boundKind: BoundKind.lt),
      '<=' || '\u2264' => (value: val, boundKind: BoundKind.lte),
      '>' => (value: val, boundKind: BoundKind.gt),
      '>=' || '\u2265' => (value: val, boundKind: BoundKind.gte),
      _ => (value: val, boundKind: BoundKind.exact),
    };
  }

  /// Extracts a leading numeric bound and an optional validated inline unit from
  /// a censored or numeric string such as `<15 mL/min/1.73m2` or `>500 mg/dL`.
  static ({double value, BoundKind boundKind, String? unit})?
  parseValueWithOptionalUnit(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final match = _numBoundRegex.firstMatch(text);
    if (match == null) return null;
    final val = double.tryParse(match.group(2)!.replaceAll(',', ''));
    if (val == null) return null;
    final tail = match.group(3)?.trim() ?? '';
    String? unit;
    if (tail.isNotEmpty) {
      final parsedUnit = parse(tail);
      if (parsedUnit == null) return null;
      unit = parsedUnit.canonicalUcum;
    }
    final op = match.group(1) ?? '';
    final boundKind = switch (op) {
      '<' => BoundKind.lt,
      '<=' || '\u2264' => BoundKind.lte,
      '>' => BoundKind.gt,
      '>=' || '\u2265' => BoundKind.gte,
      _ => BoundKind.exact,
    };
    return (value: val, boundKind: boundKind, unit: unit);
  }

  /// The bound and number of a censored value, as in `<15` from
  /// `<15 mL/min/1.73m2`. Other text comes back unchanged.
  static String withoutInlineUnit(String raw) {
    if (parseValueWithOptionalUnit(raw)?.unit == null) return raw;
    final match = _numBoundRegex.firstMatch(raw.trim())!;
    return '${match.group(1) ?? ''}${match.group(2)}';
  }

  /// Names [unit] as the unit of a printed range that has none, ahead of any
  /// remark: `<100 (desirable)` becomes `<100 mg/dL (desirable)`. A range that
  /// names a unit, or is not one, comes back unchanged.
  static String withRangeUnit(String rangeText, String unit) {
    final range = rangeText.trim();
    final parsed = parseReferenceRangeRaw(range);
    if (unit.trim().isEmpty ||
        parsed.kind == RangeKind.none ||
        parsed.unitResult.status != RangeUnitStatus.none) {
      return rangeText;
    }
    final match =
        _rangePairRegex.firstMatch(range) ??
        _rangeUpperRegex.firstMatch(range) ??
        _rangeLowerRegex.firstMatch(range)!;
    final remark = match.group(3) ?? '';
    final limits = range.substring(0, range.length - remark.length).trim();
    return '$limits ${unit.trim()} ${remark.replaceFirst(RegExp(r'^[.,;]+'), '')}'
        .trim();
  }

  static RangeUnitResult extractRangeUnit(String rangeText) {
    final rng = rangeText.trim();
    if (rng.isEmpty) return (status: RangeUnitStatus.none, unit: '');
    String? tail;
    final pairMatch = _rangePairRegex.firstMatch(rng);
    if (pairMatch != null) {
      tail = pairMatch.group(3)?.trim();
    } else {
      final upperMatch = _rangeUpperRegex.firstMatch(rng);
      if (upperMatch != null) {
        tail = upperMatch.group(3)?.trim();
      } else {
        final lowerMatch = _rangeLowerRegex.firstMatch(rng);
        if (lowerMatch != null) {
          tail = lowerMatch.group(3)?.trim();
        }
      }
    }
    if (tail == null || tail.isEmpty) {
      return (status: RangeUnitStatus.none, unit: '');
    }
    final beforeParen = tail.split('(').first.trim();
    if (beforeParen.isEmpty) {
      return (status: RangeUnitStatus.none, unit: '');
    }
    if (beforeParen.startsWith('%')) {
      return (status: RangeUnitStatus.known, unit: '%');
    }
    final parts = beforeParen
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return (status: RangeUnitStatus.none, unit: '');

    final firstTok = _stripTrailingPunct(parts.first);
    if (firstTok.isEmpty) return (status: RangeUnitStatus.none, unit: '');
    final parsedFirst = parse(firstTok);
    if (parsedFirst != null) {
      return (status: RangeUnitStatus.known, unit: parsedFirst.canonicalUcum);
    }
    if (parts.length >= 2) {
      final joined = _stripTrailingPunct('${parts[0]} ${parts[1]}');
      final parsedJoined = parse(joined);
      if (parsedJoined != null) {
        return (
          status: RangeUnitStatus.known,
          unit: parsedJoined.canonicalUcum,
        );
      }
    }
    if (firstTok.contains('/')) {
      return (status: RangeUnitStatus.unknown, unit: firstTok);
    }
    if (_looksLikeDescriptiveRangeTail(firstTok)) {
      return (status: RangeUnitStatus.none, unit: '');
    }
    return (status: RangeUnitStatus.unknown, unit: firstTok);
  }

  static RawParsedRange parseReferenceRangeRaw(String rangeText) {
    final rng = rangeText.trim();
    if (rng.isEmpty) {
      return (
        kind: RangeKind.none,
        low: null,
        high: null,
        inclusive: true,
        unitResult: (status: RangeUnitStatus.none, unit: ''),
      );
    }
    final unitResult = extractRangeUnit(rng);
    final m = _rangePairRegex.firstMatch(rng);
    if (m != null) {
      final low = double.tryParse(m.group(1)!.replaceAll(',', ''));
      final high = double.tryParse(m.group(2)!.replaceAll(',', ''));
      if (low != null && high != null && low <= high) {
        return (
          kind: RangeKind.pair,
          low: low,
          high: high,
          inclusive: true,
          unitResult: unitResult,
        );
      }
    }
    final mUp = _rangeUpperRegex.firstMatch(rng);
    if (mUp != null) {
      final op = mUp.group(1)!;
      final high = double.tryParse(mUp.group(2)!.replaceAll(',', ''));
      if (high != null) {
        return (
          kind: RangeKind.upper,
          low: null,
          high: high,
          inclusive: op == '<=' || op == '\u2264',
          unitResult: unitResult,
        );
      }
    }
    final mLo = _rangeLowerRegex.firstMatch(rng);
    if (mLo != null) {
      final op = mLo.group(1)!;
      final low = double.tryParse(mLo.group(2)!.replaceAll(',', ''));
      if (low != null) {
        return (
          kind: RangeKind.lower,
          low: low,
          high: null,
          inclusive: op == '>=' || op == '\u2265',
          unitResult: unitResult,
        );
      }
    }
    return (
      kind: RangeKind.none,
      low: null,
      high: null,
      inclusive: true,
      unitResult: (status: RangeUnitStatus.none, unit: ''),
    );
  }

  static String _stripTrailingPunct(String s) =>
      s.replaceFirst(RegExp(r'[,;.]+$'), '');

  static final Set<String> _descriptiveRangeWords = {
    'normal',
    'optimal',
    'desirable',
    'borderline',
    'high',
    'low',
    'elevated',
    'adult',
    'adults',
    'male',
    'female',
    'fasting',
    'random',
    'risk',
    'near',
    'very',
    'deficiency',
    'deficient',
    'insufficient',
    'sufficient',
    'excess',
    'negative',
    'positive',
    'healthy',
    'prediabetes',
    'diabetes',
    'stage',
    'mild',
    'moderate',
    'severe',
    'target',
    'goal',
    'ref',
    'reference',
  };

  static bool _looksLikeDescriptiveRangeTail(String token) {
    final clean = token.toLowerCase().replaceAll(RegExp(r'[:;,.]+$'), '');
    return _descriptiveRangeWords.contains(clean);
  }

  static bool looksLikeUnit(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 35) return false;
    if (_abnormalFlagRegex.hasMatch(trimmed)) return false;
    return parse(trimmed)?.isRecognized ?? false;
  }

  static String? unitFamily(String raw) {
    final canonical = canonicalize(raw);
    if (canonical.isEmpty) return null;
    final special = _specialFamilies[canonical];
    if (special != null) return special;
    final parsed = UcumConverter.parseUnit(canonical);
    if (parsed.hasUnknownAtom || parsed.dims.isEmpty) return null;
    final dims = parsed.dims;
    if (dims.length == 2 && dims['mass'] == 1 && dims['volume'] == -1) {
      return 'mass_vol';
    }
    if (dims.length == 2 &&
        (dims['substance'] == 1 || dims['equivalent'] == 1) &&
        dims['volume'] == -1) {
      return 'molar_vol';
    }
    if (dims.length == 2 && dims['enzyme'] == 1 && dims['volume'] == -1) {
      return 'activity';
    }
    if (dims.length == 1 && dims['volume'] == -1) {
      return 'count';
    }
    if (dims.length == 1 && dims['volume'] == 1) {
      return 'volume';
    }
    if (dims.length == 1 && dims['mass'] == 1) {
      return 'mass';
    }
    if (dims.length == 1 && dims['time'] == 1) {
      return 'time';
    }
    return null;
  }

  static bool isCountUnit(String raw) {
    final canonical = canonicalize(raw);
    if (canonical.isEmpty) return false;
    if (canonical == '/hpf' || canonical == '/lpf') return true;
    final parsed = UcumConverter.parseUnit(canonical);
    return !parsed.hasUnknownAtom &&
        parsed.dims.length == 1 &&
        parsed.dims['volume'] == -1;
  }

  static ParsedUnitExpression _compose(int? exponent, String baseCanonical) {
    final canonical = exponent == null
        ? baseCanonical
        : baseCanonical.startsWith('/')
        ? '10*$exponent$baseCanonical'
        : '10*$exponent.$baseCanonical';
    return ParsedUnitExpression(
      exponent10: exponent,
      baseCanonical: baseCanonical,
      canonicalUcum: canonical,
      isRecognized: true,
    );
  }

  static String? _canonicalizeBase(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'\s*/\s*'), '/');
    if (cleaned.isEmpty) return null;

    final compactLower = _compactLower(cleaned);
    final special = _specialUnits[compactLower];
    if (special != null) return special;

    final parts = cleaned.split('/');
    if (parts.length > 3) return null;

    final canonicalParts = <String>[];
    for (var i = 0; i < parts.length; i++) {
      final rawPart = parts[i].trim();
      if (i == 0 && rawPart.isEmpty) {
        canonicalParts.add('');
        continue;
      }
      if (i == 0 &&
          (rawPart.toLowerCase() == 'cells' ||
              rawPart.toLowerCase() == 'cell') &&
          parts.length >= 2) {
        canonicalParts.add('');
        continue;
      }
      final atom = i == 0
          ? _canonicalizeAtom(rawPart, isDenominator: false)
          : _canonicalizeAtom(rawPart, isDenominator: true);
      if (atom == null) return null;
      canonicalParts.add(atom);
    }

    if (parts.length == 1 && canonicalParts.first.isEmpty) return null;
    if (parts.length == 2 &&
        canonicalParts[0] == 'IU' &&
        canonicalParts[1] == 'L') {
      return 'U/L';
    }
    if (parts.length == 2 &&
        canonicalParts[0] == 'uU' &&
        canonicalParts[1] == 'mL') {
      return 'uIU/mL';
    }
    if (parts.length == 2 &&
        canonicalParts[0] == 'mU' &&
        canonicalParts[1] == 'L') {
      return 'mIU/L';
    }
    return canonicalParts.join('/');
  }

  static String? _canonicalizeAtom(
    String rawAtom, {
    required bool isDenominator,
  }) {
    final compact = rawAtom.replaceAll(RegExp(r'\s+'), '');
    final lower = compact.toLowerCase();
    if (lower.isEmpty) return null;

    switch (lower) {
      case 'cumm':
      case 'cu.mm':
      case 'mm3':
      case 'mm^3':
      case 'mcl':
        return 'uL';
      case 'ul':
        return 'uL';
      case 'ml':
        return 'mL';
      case 'dl':
        return 'dL';
      case 'fl':
        return 'fL';
      case 'l':
        return 'L';
      case 'gm':
      case 'gms':
        return 'g';
      case 'mcg':
        return 'ug';
      case 'meq':
        return 'mEq';
      case 'eq':
        return 'Eq';
      case 'h':
      case 'hr':
      case 'hrs':
      case '1sthr':
        return 'h';
      case 'min':
        return 'min';
      case 's':
      case 'sec':
        return 's';
      case 'mm':
        return isDenominator ? null : 'mm';
      case 'hpf':
      case 'lpf':
        return isDenominator ? lower : null;
      case '1.73m2':
      case '1.73m^2':
      case '1.73m*2':
        return isDenominator ? '1.73m2' : null;
    }

    final mass = _massAtomRegex.firstMatch(lower);
    if (mass != null) return '${mass.group(1)}g';

    final mol = _molAtomRegex.firstMatch(lower);
    if (mol != null) return '${mol.group(1)}mol';

    final iu = _iuAtomRegex.firstMatch(lower);
    if (iu != null) return '${iu.group(1)}IU';

    final u = _uAtomRegex.firstMatch(lower);
    if (u != null) return '${u.group(1)}U';

    return null;
  }

  static String _stripOuterParens(String input) {
    var s = input.trim();
    while (s.length >= 2 && s.startsWith('(') && s.endsWith(')')) {
      var depth = 0;
      var balanced = true;
      for (var i = 0; i < s.length; i++) {
        if (s[i] == '(') {
          depth++;
        } else if (s[i] == ')') {
          depth--;
          if (depth == 0 && i < s.length - 1) {
            balanced = false;
            break;
          }
        }
      }
      if (!balanced || depth != 0) break;
      s = s.substring(1, s.length - 1).trim();
    }
    return s;
  }

  static String _normalizeUnicode(String input) {
    var s = input
        .replaceAll('\u00B5', 'u')
        .replaceAll('\u03BC', 'u')
        .replaceAll('\u00D7', '*')
        .replaceAll('\u00B7', '*')
        .replaceAll('\u2022', '*');
    s = s.replaceAllMapped(
      _tenSuperscriptRegex,
      (m) => '10^${_decodeSuperscripts(m.group(1)!)}',
    );
    s = s.replaceAll(_mmSuperscript3Regex, 'mm3');
    s = s.replaceAll(_mSuperscript2Regex, 'm2');
    s = s.replaceAllMapped(
      _superscriptRunRegex,
      (m) => '^${_decodeSuperscripts(m.group(0)!)}',
    );
    return s;
  }

  static String _decodeSuperscripts(String run) {
    final buf = StringBuffer();
    for (var i = 0; i < run.length; i++) {
      final ch = run[i];
      buf.write(_superscriptDigits[ch] ?? ch);
    }
    return buf.toString();
  }

  static String _compactLower(String input) =>
      input.toLowerCase().replaceAll(RegExp(r'\s+'), '');
}
