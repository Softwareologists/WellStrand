import 'dart:math';

import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';
import 'package:phr/features/parsing/domain/tiered_range_parser.dart';

class RefClause {
  const RefClause({
    required this.text,
    this.xLeft = 0,
    this.xRight = 0,
    this.context = '',
  });

  final String text;
  final double xLeft;
  final double xRight;
  final String context;

  RefClause withContext(String nextContext) =>
      RefClause(text: text, xLeft: xLeft, xRight: xRight, context: nextContext);
}

class _AgeBracket {
  const _AgeBracket({
    this.minDays,
    this.minInclusive = true,
    this.maxDays,
    this.maxInclusive = true,
    this.isExplicit = false,
  });

  final double? minDays;
  final bool minInclusive;
  final double? maxDays;
  final bool maxInclusive;
  final bool isExplicit;

  bool contains(double ageDays) {
    if (minDays != null) {
      if (minInclusive ? ageDays < minDays! : ageDays <= minDays!) {
        return false;
      }
    }
    if (maxDays != null) {
      if (maxInclusive ? ageDays > maxDays! : ageDays >= maxDays!) {
        return false;
      }
    }
    return true;
  }

  bool sameBounds(_AgeBracket other) =>
      minDays == other.minDays &&
      minInclusive == other.minInclusive &&
      maxDays == other.maxDays &&
      maxInclusive == other.maxInclusive;
}

class _ClauseMeta {
  const _ClauseMeta({
    this.sex,
    this.ageBracket,
    this.isPregnant = false,
    this.isNonPregnant = false,
    this.isCyclePhase = false,
    this.isAdultFallback = false,
  });

  final PatientSex? sex;
  final _AgeBracket? ageBracket;
  final bool isPregnant;
  final bool isNonPregnant;
  final bool isCyclePhase;
  final bool isAdultFallback;
}

class MultiLineRangeParser {
  const MultiLineRangeParser._();

  static const String confirmRangeReason =
      'Confirm reference range for this profile';

  /// How far outside the reference column a block may be centred.
  static const double refColumnPadding = 22.0;

  static const double _daysPerYear = 365.25;
  static const double _daysPerMonth = 30.4375;

  static final RegExp _refCueRegex = RegExp(
    r'^(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*\s*$',
    caseSensitive: false,
  );
  static final RegExp _refTableHeadingRegex = RegExp(
    r'^[\*\s]*(?:bio(?:logical)?\.?\s*)?ref(?:erence|\.)?\s*(?:ranges?|intervals?)\b',
    caseSensitive: false,
  );
  static final RegExp _stopCueRegex = RegExp(
    r'^(?:method|methodology|technology|clinical\s+significance|interpretation|note|notes|comment|comments|please\s+correlate|disclaimer|references?|kit\s+validation|assay\s+note|remark|remarks|end\s+of\s+report)\b',
    caseSensitive: false,
  );
  static final RegExp _refTableStopRegex = RegExp(
    r'^(?:alert|note|notes|disclaimer|please\s+correlate|method|methodology)\b',
    caseSensitive: false,
  );
  static final RegExp _tableHeaderLineRegex = RegExp(
    r'\b(?:test\s*name|analyte|parameter|investigation)\b.*\b(?:result|value|observed|unit|units|ref)\b',
    caseSensitive: false,
  );

  static const String _ageUnitPattern =
      r'(?:years?|yrs?|months?|mos?|weeks?|wks?|days?|[yYdD](?=\s*[:\-\)\],;]|$))';

  static final RegExp _boundedAgeRegex = RegExp(
    r'\(?\s*(?<![A-Za-z/.\d])(\d+(?:\.\d+)?)\s*(?:-|–|—|~|\bto\b)\s*(\d+(?:\.\d+)?)\s*('
    '$_ageUnitPattern'
    r')\s*\)?\s*[:\-]?',
    caseSensitive: false,
  );
  static final RegExp _upperAgeRegex = RegExp(
    r'\(?\s*(?:<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<=|<\s*=|≤|<|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b)\s*(\d+(?:\.\d+)?)\s*('
    '$_ageUnitPattern'
    r')\s*\)?\s*[:\-]?',
    caseSensitive: false,
  );
  static final RegExp _lowerAgeRegex = RegExp(
    r'\(?\s*(?:>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>=|>\s*=|≥|>|\babove\b|\bgreater\s+than\b|\bmore\s+than\b)\s*(\d+(?:\.\d+)?)\s*('
    '$_ageUnitPattern'
    r')\s*\)?\s*[:\-]?',
    caseSensitive: false,
  );
  static final RegExp _plusAgeRegex = RegExp(
    r'\(?\s*(?<![A-Za-z/.\d])(\d+(?:\.\d+)?)\s*\+\s*('
    '$_ageUnitPattern'
    r')\s*\)?\s*[:\-]?',
    caseSensitive: false,
  );

  static final RegExp _maleWordRegex = RegExp(
    r'\b(?:males?|men|boys?)\b',
    caseSensitive: false,
  );
  static final RegExp _femaleWordRegex = RegExp(
    r'\b(?:females?|women|girls?)\b',
    caseSensitive: false,
  );
  static final RegExp _shortMaleRegex = RegExp(
    r'(?:^|[\s(/,;])M(?=\s*[:\-\(])',
  );
  static final RegExp _shortFemaleRegex = RegExp(
    r'(?:^|[\s(/,;])F(?=\s*[:\-\(])',
  );
  static final RegExp _inlineWordSexSplitRegex = RegExp(
    r'(?=\b(?:males?|females?|men|women|boys?|girls?)\s*[:\-])',
    caseSensitive: false,
  );
  static final RegExp _inlineShortSexSplitRegex = RegExp(
    r'(?=(?:^|[\s/,;])[MF]\s*[:\-])',
  );
  static final RegExp _inlineAgeSplitRegex = RegExp(
    r'(?<=\S)\s*[/,]\s*(?=\(?\s*(?:[<>]=?|≤|≥|\bup\s*to\b|\bupto\b|\bbelow\b|\babove\b)?\s*\d+(?:\.\d+)?(?:\s*(?:-|–|—|\bto\b)\s*\d+(?:\.\d+)?|\s*\+)?\s*'
    '$_ageUnitPattern'
    r')',
    caseSensitive: false,
  );

  static final RegExp _nonPregnantRegex = RegExp(
    r'\bnon[\s\-]?pregnant\b',
    caseSensitive: false,
  );
  static final RegExp _pregnantRegex = RegExp(
    r'\b(?:pregnant|pregnancy|1st\s+trimester|2nd\s+trimester|3rd\s+trimester|first\s+trimester|second\s+trimester|third\s+trimester|trimester)\b',
    caseSensitive: false,
  );
  static final RegExp _cyclePhaseRegex = RegExp(
    r'\b(?:follicular|ovulatory|mid[\s\-]?cycle|luteal|post[\s\-]?menopausal|pre[\s\-]?menopausal|menopausal)\b',
    caseSensitive: false,
  );

  static final RegExp _newbornRegex = RegExp(
    r'\b(?:newborn|newborns|neonate|neonates|neonatal)\b',
    caseSensitive: false,
  );
  static final RegExp _infantRegex = RegExp(
    r'\binfants?\b',
    caseSensitive: false,
  );
  static final RegExp _childRegex = RegExp(
    r'\b(?:child|children|pediatric|paediatric)\b',
    caseSensitive: false,
  );
  static final RegExp _adolescentRegex = RegExp(
    r'\b(?:adolescents?|teens?|teenagers?)\b',
    caseSensitive: false,
  );
  static final RegExp _elderlyRegex = RegExp(
    r'\b(?:elderly|geriatric|seniors?)\b',
    caseSensitive: false,
  );
  static final RegExp _adultRegex = RegExp(
    r'\badults?\b',
    caseSensitive: false,
  );

  static final RegExp _cappedSpanRegex = RegExp(
    r'(?:<\s*/?\s*=?|≤)\s*\d+(?:\.\d+)?\s*-\s*(\d+(?:\.\d+)?)',
  );
  static final RegExp _betweenLtRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*(?:%|(?:[a-zA-Zµμ]+/[a-zA-Z0-9µμ.]+))?\s*(?:-|–|—|~|\bto\b)\s*(?:<\s*=|≤|<)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _betweenRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*(?:%|(?:[a-zA-Zµμ]+/[a-zA-Z0-9µμ.]+))?\s*(?:-|–|—|~|\bto\b)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _trailingLowerRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*(?:%|(?:[a-zA-Zµμ]+/[a-zA-Z0-9µμ.]+))?\s*(?:or\s+higher|or\s+more|and\s+above)\b',
    caseSensitive: false,
  );
  static final RegExp _trailingUpperRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*(?:%|(?:[a-zA-Zµμ]+/[a-zA-Z0-9µμ.]+))?\s*(?:or\s+lower|or\s+less|and\s+below)\b',
    caseSensitive: false,
  );
  static final RegExp _upperRegex = RegExp(
    r'(?:<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<\s*/\s*=|<\s*=|≤|<=|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b|<)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _lowerRegex = RegExp(
    r'(?:>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>\s*/\s*=|>\s*=|≥|>=|\babove\b|\bgreater\s+than\b|\bmore\s+than\b|>)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _qualRefRegex = RegExp(
    r'^(?:negative|absent|non-?reactive|nil|clear|normal|not\s+detected|pale\s+yellow|yellow|amber|straw)$',
    caseSensitive: false,
  );
  static final RegExp _subheaderOnlyRegex = RegExp(
    r'^(?:as\s+per|ada\s+guideline|guidance\s+for|guidelines?\s+for|for\s+known|(?:non-?pregnant|pregnant|adults?|males?|females?|men|women|children|infants?|newborns?|pediatric|paediatric)\s*:?\s*$)',
    caseSensitive: false,
  );

  static const List<({String kw, double weight})> _posKeywords = [
    (kw: 'non-diabetic', weight: 4.0),
    (kw: 'non diabetic', weight: 4.0),
    (kw: 'sufficiency', weight: 4.0),
    (kw: 'sufficient', weight: 3.5),
    (kw: 'good control', weight: 3.5),
    (kw: 'low risk', weight: 3.5),
    (kw: 'desirable', weight: 3.0),
    (kw: 'optimal', weight: 3.0),
    (kw: 'normal', weight: 3.0),
    (kw: 'acceptable', weight: 2.5),
  ];

  static const List<({String kw, double weight})> _negKeywords = [
    (kw: 'known diabetic', weight: -5.0),
    (kw: 'known diabetics', weight: -5.0),
    (kw: 'prediabetic', weight: -4.0),
    (kw: 'pre-diabetic', weight: -4.0),
    (kw: 'prediabetes', weight: -4.0),
    (kw: 'pre-diabetes', weight: -4.0),
    (kw: 'deficiency', weight: -4.5),
    (kw: 'insufficiency', weight: -4.0),
    (kw: 'toxicity', weight: -4.5),
    (kw: 'high risk', weight: -4.0),
    (kw: 'average risk', weight: -3.0),
    (kw: 'moderate risk', weight: -3.0),
    (kw: 'unsatisfactory control', weight: -4.5),
    (kw: 'unsatisfactory', weight: -3.5),
    (kw: 'poor control', weight: -4.5),
    (kw: 'fair control', weight: -3.0),
    (kw: 'borderline', weight: -3.0),
    (kw: 'near optimal', weight: -2.0),
    (kw: 'above optimal', weight: -2.0),
    (kw: 'very high', weight: -3.5),
    (kw: 'hypoglycemia', weight: -4.0),
    (kw: 'hyperglycemia', weight: -4.0),
    (kw: 'critical', weight: -4.5),
    (kw: 'mild decrease', weight: -3.5),
    (kw: 'moderate decrease', weight: -3.5),
    (kw: 'severe decrease', weight: -4.0),
    (kw: 'kidney failure', weight: -4.5),
    (kw: 'diabetic', weight: -3.5),
    (kw: 'diabetes', weight: -3.0),
    (kw: 'elevated', weight: -2.5),
    (kw: 'low:', weight: -2.0),
    (kw: 'high:', weight: -2.0),
  ];

  static bool isRefCueLine(String text) => _refCueRegex.hasMatch(text.trim());

  static bool isRefTableHeadingLine(String text) {
    final s = text.trim();
    return _refTableHeadingRegex.hasMatch(s) &&
        !_tableHeaderLineRegex.hasMatch(s);
  }

  static bool isStopCueLine(String text) {
    final s = text.trim();
    return _stopCueRegex.hasMatch(s) || _tableHeaderLineRegex.hasMatch(s);
  }

  static double? parseFlexibleNumber(String raw) {
    var s = raw.trim().replaceAll(' ', '');
    if (s.isEmpty) return null;
    if (s.contains(',') && s.contains('.')) {
      s = s.replaceAll(',', '');
    } else if (s.contains(',')) {
      final parts = s.split(',');
      if (parts.length == 2 &&
          parts[1].length == 3 &&
          RegExp(r'^[+-]?\d+$').hasMatch(parts[0])) {
        s = parts.join();
      } else if (parts.length == 2 && parts[1].length <= 2) {
        s = s.replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    }
    final parsed = double.tryParse(s);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
    return parsed;
  }

  static double _unitMultiplierDays(String unit) {
    final u = unit.trim().toLowerCase();
    if (u.startsWith('y')) return _daysPerYear;
    if (u.startsWith('mo')) return _daysPerMonth;
    if (u.startsWith('w')) return 7.0;
    return 1.0;
  }

  static String _stripAgeExpressions(String text) {
    return text
        .replaceAll(_boundedAgeRegex, ' ')
        .replaceAll(_plusAgeRegex, ' ')
        .replaceAll(_upperAgeRegex, ' ')
        .replaceAll(_lowerAgeRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static _AgeBracket? _extractAgeBracket(String text) {
    final clean = text
        .replaceAll('\u2013', '-')
        .replaceAll('\u2014', '-')
        .trim();

    final bounded = _boundedAgeRegex.firstMatch(clean);
    if (bounded != null) {
      final lo = double.tryParse(bounded.group(1)!);
      final hi = double.tryParse(bounded.group(2)!);
      final unit = bounded.group(3)!;
      if (lo != null && hi != null && lo <= hi) {
        final mult = _unitMultiplierDays(unit);
        final hiIsWhole = hi == hi.truncateToDouble();
        return _AgeBracket(
          minDays: lo * mult,
          minInclusive: true,
          maxDays: hiIsWhole ? (hi + 1) * mult : hi * mult,
          maxInclusive: !hiIsWhole,
          isExplicit: true,
        );
      }
    }

    final plus = _plusAgeRegex.firstMatch(clean);
    if (plus != null) {
      final lo = double.tryParse(plus.group(1)!);
      if (lo != null) {
        final mult = _unitMultiplierDays(plus.group(2)!);
        return _AgeBracket(
          minDays: lo * mult,
          minInclusive: true,
          isExplicit: true,
        );
      }
    }

    final upper = _upperAgeRegex.firstMatch(clean);
    if (upper != null) {
      final hi = double.tryParse(upper.group(1)!);
      if (hi != null) {
        final mult = _unitMultiplierDays(upper.group(2)!);
        final raw = upper.group(0)!.toLowerCase();
        final inclusive =
            raw.contains('<=') ||
            raw.contains('≤') ||
            raw.contains('less than or equal') ||
            raw.contains('up to') ||
            raw.contains('upto');
        return _AgeBracket(
          maxDays: hi * mult,
          maxInclusive: inclusive,
          isExplicit: true,
        );
      }
    }

    final lower = _lowerAgeRegex.firstMatch(clean);
    if (lower != null) {
      final lo = double.tryParse(lower.group(1)!);
      if (lo != null) {
        final mult = _unitMultiplierDays(lower.group(2)!);
        final raw = lower.group(0)!.toLowerCase();
        final inclusive =
            raw.contains('>=') ||
            raw.contains('≥') ||
            raw.contains('greater than or equal');
        return _AgeBracket(
          minDays: lo * mult,
          minInclusive: inclusive,
          isExplicit: true,
        );
      }
    }

    if (_newbornRegex.hasMatch(clean)) {
      return const _AgeBracket(minDays: 0, maxDays: 28, maxInclusive: true);
    }
    if (_infantRegex.hasMatch(clean)) {
      return const _AgeBracket(
        minDays: 0,
        maxDays: _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_adolescentRegex.hasMatch(clean)) {
      return const _AgeBracket(
        minDays: 12 * _daysPerYear,
        maxDays: 18 * _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_childRegex.hasMatch(clean)) {
      return const _AgeBracket(
        minDays: 0,
        maxDays: 18 * _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_elderlyRegex.hasMatch(clean)) {
      return const _AgeBracket(minDays: 65 * _daysPerYear, minInclusive: true);
    }
    if (_adultRegex.hasMatch(clean)) {
      return const _AgeBracket(minDays: 18 * _daysPerYear, minInclusive: true);
    }
    return null;
  }

  static PatientSex? _extractSex(String text, {required bool allowShort}) {
    final hasMale =
        _maleWordRegex.hasMatch(text) ||
        (allowShort && _shortMaleRegex.hasMatch(text));
    final hasFemale =
        _femaleWordRegex.hasMatch(text) ||
        (allowShort && _shortFemaleRegex.hasMatch(text));
    if (hasMale && hasFemale) return null;
    if (hasMale) return PatientSex.male;
    if (hasFemale) return PatientSex.female;
    return null;
  }

  static _ClauseMeta _extractMeta(
    RefClause clause, {
    required bool allowShortSex,
  }) {
    // Prefer clause-local sex over subheader context if the clause specifies one.
    final localSex = _extractSex(clause.text, allowShort: allowShortSex);
    final ctxSex = _extractSex(clause.context, allowShort: allowShortSex);
    final sex = localSex ?? ctxSex;

    final localAge = _extractAgeBracket(clause.text);
    final ctxAge = _extractAgeBracket(clause.context);
    final ageBracket = localAge ?? ctxAge;

    final combined = '${clause.context} ${clause.text}';
    final isNonPregnant = _nonPregnantRegex.hasMatch(combined);
    final isPregnant = !isNonPregnant && _pregnantRegex.hasMatch(combined);
    final isCyclePhase = _cyclePhaseRegex.hasMatch(combined);
    final isAdultFallback = _adultRegex.hasMatch(combined);

    return _ClauseMeta(
      sex: sex,
      ageBracket: ageBracket,
      isPregnant: isPregnant,
      isNonPregnant: isNonPregnant,
      isCyclePhase: isCyclePhase,
      isAdultFallback: isAdultFallback,
    );
  }

  /// Whether [text] names a sex, an age group, pregnancy or a cycle phase.
  static bool mentionsPatientGroup(String text) =>
      _maleWordRegex.hasMatch(text) ||
      _femaleWordRegex.hasMatch(text) ||
      _shortMaleRegex.hasMatch(text) ||
      _shortFemaleRegex.hasMatch(text) ||
      _pregnantRegex.hasMatch(text) ||
      _cyclePhaseRegex.hasMatch(text) ||
      _extractAgeBracket(text) != null;

  /// The upper bound of a range printed as "<1-2", which means up to 2.
  static double? upperBoundOfCappedSpan(String text) {
    final match = _cappedSpanRegex.firstMatch(text);
    return match == null ? null : parseFlexibleNumber(match.group(1)!);
  }

  static ({double? low, double? high, bool ok}) parseSingleRangeExpr(
    String text,
  ) {
    if (text.trim().isEmpty) return (low: null, high: null, ok: false);
    final clean = text
        .trim()
        .replaceAll('\u2013', '-')
        .replaceAll('\u2014', '-');
    final cleanNoAge = _stripAgeExpressions(clean);

    final cappedHigh = upperBoundOfCappedSpan(cleanNoAge);
    if (cappedHigh != null) return (low: null, high: cappedHigh, ok: true);

    final betweenLt = _betweenLtRegex.firstMatch(cleanNoAge);
    if (betweenLt != null) {
      final lo = parseFlexibleNumber(betweenLt.group(1)!);
      final hi = parseFlexibleNumber(betweenLt.group(2)!);
      if (lo != null && hi != null && lo <= hi) {
        return (low: lo, high: hi, ok: true);
      }
    }

    final between = _betweenRegex.firstMatch(cleanNoAge);
    if (between != null) {
      final lo = parseFlexibleNumber(between.group(1)!);
      final hi = parseFlexibleNumber(between.group(2)!);
      if (lo != null && hi != null && lo <= hi) {
        return (low: lo, high: hi, ok: true);
      }
    }

    final trailingLower = _trailingLowerRegex.firstMatch(cleanNoAge);
    if (trailingLower != null) {
      final lo = parseFlexibleNumber(trailingLower.group(1)!);
      if (lo != null) return (low: lo, high: null, ok: true);
    }

    final trailingUpper = _trailingUpperRegex.firstMatch(cleanNoAge);
    if (trailingUpper != null) {
      final hi = parseFlexibleNumber(trailingUpper.group(1)!);
      if (hi != null) return (low: null, high: hi, ok: true);
    }

    final upper = _upperRegex.firstMatch(cleanNoAge);
    final lower = _lowerRegex.firstMatch(cleanNoAge);
    if (upper != null && lower == null) {
      final hi = parseFlexibleNumber(upper.group(1)!);
      if (hi != null) return (low: null, high: hi, ok: true);
    }
    if (lower != null && upper == null) {
      final lo = parseFlexibleNumber(lower.group(1)!);
      if (lo != null) return (low: lo, high: null, ok: true);
    }
    if (upper != null && lower != null) {
      final lo = parseFlexibleNumber(lower.group(1)!);
      final hi = parseFlexibleNumber(upper.group(1)!);
      return (low: null, high: hi ?? lo, ok: hi != null || lo != null);
    }

    if (_qualRefRegex.hasMatch(cleanNoAge)) {
      return (low: null, high: null, ok: true);
    }
    return (low: null, high: null, ok: false);
  }

  static List<String> _splitWithSexRegex(String text, RegExp splitRegex) {
    final parts = text
        .split(splitRegex)
        .map((sp) => sp.trim().replaceFirst(RegExp(r'[\s/,;]+$'), '').trim())
        .where((sp) => sp.isNotEmpty)
        .toList();
    if (parts.length < 2) return [text];

    var prefix = '';
    final startsWithSex = RegExp(
      r'^(?:males?|females?|men|women|boys?|girls?|[MF])\s*[:\-]',
      caseSensitive: false,
    );
    if (!startsWithSex.hasMatch(parts.first)) {
      prefix = parts.removeAt(0).replaceFirst(RegExp(r'[\s:\-]+$'), '');
    }
    return [for (final sp in parts) prefix.isNotEmpty ? '$prefix $sp' : sp];
  }

  static List<String> _splitSegmentDelimiters(String segmentText) {
    final parts = segmentText
        .split(RegExp(r'\|\||;'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    final out = <String>[];
    for (final p in parts) {
      final hasWordMale = _maleWordRegex.hasMatch(p);
      final hasWordFemale = _femaleWordRegex.hasMatch(p);
      final hasShortMale = _shortMaleRegex.hasMatch(p);
      final hasShortFemale = _shortFemaleRegex.hasMatch(p);

      List<String> stage1;
      if (hasWordMale && hasWordFemale) {
        final split = _splitWithSexRegex(p, _inlineWordSexSplitRegex);
        stage1 = split.length >= 2 ? split : [p];
      } else if (hasShortMale && hasShortFemale) {
        final split = _splitWithSexRegex(p, _inlineShortSexSplitRegex);
        stage1 = split.length >= 2 ? split : [p];
      } else {
        stage1 = [p];
      }

      for (final piece in stage1) {
        final ageSplit = piece
            .split(_inlineAgeSplitRegex)
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (ageSplit.length >= 2 &&
            ageSplit.every((s) => _extractAgeBracket(s) != null)) {
          out.addAll(ageSplit);
        } else {
          out.add(piece);
        }
      }
    }
    return out;
  }

  static List<RefClause> splitInlineText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];
    return [
      for (final piece in _splitSegmentDelimiters(trimmed))
        RefClause(text: piece),
    ];
  }

  /// Splits one visual line's blocks into atomic clauses on wide horizontal
  /// gaps and inline `||` / `;` / sex / age delimiters.
  static List<RefClause> splitLineClauses(
    List<NormalizedPdfBlock> lineBlocks, {
    double gapPt = 30.0,
  }) {
    if (lineBlocks.isEmpty) return const [];
    final ordered = [...lineBlocks]..sort((a, b) => a.left.compareTo(b.left));
    final segments = <List<NormalizedPdfBlock>>[
      [ordered.first],
    ];
    for (var i = 1; i < ordered.length; i++) {
      final b = ordered[i];
      if (b.left - segments.last.last.right > gapPt) {
        segments.add([b]);
      } else {
        segments.last.add(b);
      }
    }

    final clauses = <RefClause>[];
    for (final seg in segments) {
      final text = seg
          .map((b) => b.text.trim())
          .where((t) => t.isNotEmpty)
          .join(' ');
      if (text.isEmpty) continue;
      final xLeft = seg.map((b) => b.left).reduce(min);
      final xRight = seg.map((b) => b.right).reduce(max);
      for (final piece in _splitSegmentDelimiters(text)) {
        clauses.add(RefClause(text: piece, xLeft: xLeft, xRight: xRight));
      }
    }
    return clauses;
  }

  static final RegExp _numericDateRegex = RegExp(
    r'\b\d{1,4}[-/.]\d{1,2}[-/.]\d{2,4}\b',
  );

  static bool _hasRangeOrTierSignal(String text) {
    final s = text.trim();
    if (s.isEmpty) return false;
    if (parseSingleRangeExpr(s).ok) return true;
    final low = s.toLowerCase();
    const hints = [
      'ada guideline',
      'guidance for',
      'male:',
      'female:',
      'normal',
      'sufficiency',
      'deficiency',
      'prediabetic',
      'diabetic',
      'low risk',
      'good control',
    ];
    return hints.any(low.contains);
  }

  /// Collects intact contiguous reference lines below [startIdx], supporting
  /// both same-column vertical blocks (Pattern 2) and full-width below-row
  /// guideline blocks (Pattern 3) unless [sameColumnOnly] is set.
  static ({List<RefClause> clauses, int consumed}) collectBelowRowRefBlock(
    List<List<NormalizedPdfBlock>> visualLines,
    int startIdx, {
    ({double left, double right})? refColXRange,
    double lineHeight = 12.0,
    bool Function(List<NormalizedPdfBlock>)? isNextAnalyte,
    bool sameColumnOnly = false,
    int maxLines = 10,
  }) {
    if (startIdx + 1 >= visualLines.length) {
      return (clauses: const [], consumed: 0);
    }

    String lineText(List<NormalizedPdfBlock> blocks) {
      final sorted = [...blocks]..sort((a, b) => a.left.compareTo(b.left));
      return sorted
          .map((b) => b.text.trim())
          .where((t) => t.isNotEmpty)
          .join(' ');
    }

    double lineY(List<NormalizedPdfBlock> blocks) =>
        blocks.map((b) => b.top).reduce(min);

    bool inRefCol(List<NormalizedPdfBlock> blocks) {
      if (refColXRange == null || blocks.isEmpty) return false;
      for (final b in blocks) {
        final cx = (b.left + b.right) * 0.5;
        if (cx < refColXRange.left - refColumnPadding ||
            cx > refColXRange.right + refColumnPadding) {
          return false;
        }
      }
      return true;
    }

    var prevY = lineY(visualLines[startIdx]);
    final collectedLines = <List<NormalizedPdfBlock>>[];
    var sawRefCue = false;
    String? mode;
    var consumed = 0;

    final end = min(visualLines.length, startIdx + 1 + maxLines);
    for (var j = startIdx + 1; j < end; j++) {
      final blocks = visualLines[j];
      if (blocks.isEmpty) break;
      final txt = lineText(blocks);
      if (txt.isEmpty) break;
      final curY = lineY(blocks);
      final gap = curY - prevY;
      final maxGap =
          (collectedLines.isEmpty && isRefCueLine(txt)
              ? 6.5
              : (sawRefCue || isRefCueLine(txt))
              ? 3.8
              : 2.5) *
          max(lineHeight, 8.0);
      if (gap > maxGap) break;
      if (isStopCueLine(txt)) break;

      if (isRefCueLine(txt)) {
        sawRefCue = true;
        mode = 'full_width';
        prevY = curY;
        consumed++;
        continue;
      }

      if (isNextAnalyte != null && isNextAnalyte(blocks)) break;
      if (sameColumnOnly &&
          (!_hasRangeOrTierSignal(txt) || _numericDateRegex.hasMatch(txt))) {
        break;
      }

      if (mode == null) {
        if (inRefCol(blocks)) {
          mode = 'same_col';
        } else if (sameColumnOnly) {
          break;
        } else if (sawRefCue ||
            _hasRangeOrTierSignal(txt) ||
            _subheaderOnlyRegex.hasMatch(txt)) {
          mode = 'full_width';
        } else {
          break;
        }
      }

      if (mode == 'same_col') {
        if (!inRefCol(blocks)) break;
      } else {
        if (txt.length > 95 &&
            !_hasRangeOrTierSignal(txt) &&
            !txt.contains('||')) {
          break;
        }
        if (!_hasRangeOrTierSignal(txt) &&
            !_subheaderOnlyRegex.hasMatch(txt) &&
            !sawRefCue) {
          break;
        }
      }

      collectedLines.add(blocks);
      prevY = curY;
      consumed++;
    }

    if (collectedLines.isEmpty) return (clauses: const [], consumed: 0);

    final allClauses = <RefClause>[];
    final subHeaders = <RefClause>[];
    for (final lineBlocks in collectedLines) {
      final rawLineClauses = splitLineClauses(lineBlocks);
      final lineClauses = _pairTwoColumnLabelRangeClauses(rawLineClauses);
      for (final cl in lineClauses) {
        final parsed = parseSingleRangeExpr(cl.text);
        if (!parsed.ok &&
            cl.text.length <= 45 &&
            (_subheaderOnlyRegex.hasMatch(cl.text) ||
                !RegExp(r'\d').hasMatch(cl.text))) {
          subHeaders.add(cl);
          continue;
        }
        var ctx = '';
        for (var k = subHeaders.length - 1; k >= 0; k--) {
          final sh = subHeaders[k];
          final overlap = min(cl.xRight, sh.xRight) - max(cl.xLeft, sh.xLeft);
          if (overlap >= -15.0 || (cl.xLeft - sh.xLeft).abs() <= 35.0) {
            ctx = sh.text;
            break;
          }
        }
        allClauses.add(cl.withContext(ctx));
      }
    }

    return (clauses: allClauses, consumed: consumed);
  }

  static List<RefClause> _pairTwoColumnLabelRangeClauses(
    List<RefClause> clauses,
  ) {
    if (clauses.length < 2) return clauses;
    final paired = <RefClause>[];
    var i = 0;
    while (i < clauses.length) {
      if (i + 1 < clauses.length) {
        final left = clauses[i];
        final right = clauses[i + 1];
        final leftHasDigit = RegExp(r'\d').hasMatch(left.text);
        final rightHasDigit = RegExp(r'\d').hasMatch(right.text);
        if (!leftHasDigit && left.text.length <= 40) {
          final parsedRight = parseSingleRangeExpr(right.text);
          if (parsedRight.ok &&
              (parsedRight.low != null || parsedRight.high != null)) {
            paired.add(
              RefClause(
                text: '${left.text} : ${right.text}',
                xLeft: left.xLeft,
                xRight: right.xRight,
              ),
            );
            i += 2;
            continue;
          }
        }
        if (!rightHasDigit && right.text.length <= 40) {
          final parsedLeft = parseSingleRangeExpr(left.text);
          if (parsedLeft.ok &&
              (parsedLeft.low != null || parsedLeft.high != null)) {
            paired.add(
              RefClause(
                text: '${left.text} : ${right.text}',
                xLeft: left.xLeft,
                xRight: right.xRight,
              ),
            );
            i += 2;
            continue;
          }
        }
      }
      paired.add(clauses[i]);
      i++;
    }
    return paired;
  }

  static final RegExp _parenUnitOnlyRegex = RegExp(
    r'^\(\s*(?:%|[a-zA-Zµμ]+(?:/[a-zA-Z0-9µμ.]+)?)\s*\)$',
  );
  static final RegExp _tierPrefixHintRegex = RegExp(
    r'\b(?:desirable|borderline|optimal|normal|high|low|deficiency|insufficiency|sufficiency|toxicity|prediabet|diabet)\b',
    caseSensitive: false,
  );
  static final RegExp _tierHeaderCellRegex = RegExp(
    r'^(?:desirable|optimal|normal|acceptable|borderline(?:\s+high)?|elevated|high|very\s+high|low|critical|pre-?diabetes|diabetes|deficiency|insufficiency|sufficiency|toxicity)$',
    caseSensitive: false,
  );

  static ({Map<String, List<RefClause>> analyteClauses, int consumed})
  parseMultiAnalyteRefTable(
    List<List<NormalizedPdfBlock>> visualLines,
    int startIdx, {
    double lineHeight = 12.0,
  }) {
    if (startIdx + 1 >= visualLines.length) {
      return (analyteClauses: const {}, consumed: 0);
    }

    List<({double left, double right, String text})> splitCells(
      List<NormalizedPdfBlock> blocks,
    ) {
      if (blocks.isEmpty) return const [];
      final sorted = [...blocks]..sort((a, b) => a.left.compareTo(b.left));
      final groups = <List<NormalizedPdfBlock>>[
        [sorted.first],
      ];
      for (var k = 1; k < sorted.length; k++) {
        final b = sorted[k];
        final prevIsUnit = _parenUnitOnlyRegex.hasMatch(
          groups.last.last.text.trim(),
        );
        final curIsUnit = _parenUnitOnlyRegex.hasMatch(b.text.trim());
        if (b.left - groups.last.last.right > 10.0 || prevIsUnit || curIsUnit) {
          groups.add([b]);
        } else {
          groups.last.add(b);
        }
      }
      return groups
          .map(
            (g) => (
              left: g.map((b) => b.left).reduce(min),
              right: g.map((b) => b.right).reduce(max),
              text: g
                  .map((b) => b.text.trim())
                  .where((t) => t.isNotEmpty)
                  .join(' '),
            ),
          )
          .where((c) => c.text.isNotEmpty)
          .toList();
    }

    double lineY(List<NormalizedPdfBlock> blocks) =>
        blocks.map((b) => b.top).reduce(min);

    String lineText(List<NormalizedPdfBlock> blocks) =>
        ([...blocks]..sort((a, b) => a.left.compareTo(b.left)))
            .map((b) => b.text.trim())
            .where((t) => t.isNotEmpty)
            .join(' ');

    final headerLine = visualLines[startIdx + 1];
    final rawCells = splitCells(headerLine);
    if (rawCells.isEmpty) return (analyteClauses: const {}, consumed: 0);

    final groups = <({double left, double right, String text})>[];
    for (final cell in rawCells) {
      if (groups.isNotEmpty && _parenUnitOnlyRegex.hasMatch(cell.text)) {
        final prev = groups.removeLast();
        groups.add((
          left: prev.left,
          right: max(prev.right, cell.right),
          text: '${prev.text} ${cell.text}',
        ));
        continue;
      }
      if (!RegExp(r'[A-Za-z]').hasMatch(cell.text) ||
          isStopCueLine(cell.text) ||
          (!_tierHeaderCellRegex.hasMatch(cell.text.trim()) &&
              parseSingleRangeExpr(cell.text).ok)) {
        continue;
      }
      groups.add(cell);
    }
    if (groups.isEmpty) return (analyteClauses: const {}, consumed: 0);

    final tierHeaderCount = groups
        .where((g) => _tierHeaderCellRegex.hasMatch(g.text.trim()))
        .length;
    final isRowOriented =
        groups.length >= 2 && tierHeaderCount * 2 >= groups.length;

    if (isRowOriented) {
      final analyteRight = groups.first.left - 6.0;
      final tierSpans = <({String header, double left, double right})>[];
      for (var k = 0; k < groups.length; k++) {
        final left = k == 0
            ? analyteRight
            : max(groups[k - 1].right, groups[k].left - 6.0);
        final right = k == groups.length - 1
            ? 9999.0
            : max(groups[k].right, groups[k + 1].left - 6.0);
        tierSpans.add((header: groups[k].text, left: left, right: right));
      }

      final analyteClauses = <String, List<RefClause>>{};
      String? currentAnalyte;
      var prevY = lineY(headerLine);
      var rowsParsed = 0;
      final maxGap = 3.0 * max(lineHeight, 8.0);
      for (var j = startIdx + 2; j < visualLines.length; j++) {
        final rowBlocks = visualLines[j];
        if (rowBlocks.isEmpty) break;
        final txt = lineText(rowBlocks);
        if (txt.isEmpty) break;
        final curY = lineY(rowBlocks);
        if (curY - prevY > maxGap) break;
        if (isStopCueLine(txt) ||
            _tableHeaderLineRegex.hasMatch(txt) ||
            _refTableStopRegex.hasMatch(txt)) {
          break;
        }

        final analyteBlocks = <NormalizedPdfBlock>[];
        final buckets = [
          for (var k = 0; k < tierSpans.length; k++) <NormalizedPdfBlock>[],
        ];
        for (final b in rowBlocks) {
          final cx = 0.5 * (b.left + b.right);
          if (cx < analyteRight) {
            analyteBlocks.add(b);
            continue;
          }
          var idx = -1;
          var bestDist = double.infinity;
          for (var k = 0; k < tierSpans.length; k++) {
            final sp = tierSpans[k];
            if (cx >= sp.left && cx <= sp.right) {
              idx = k;
              break;
            }
            final d = min((cx - sp.left).abs(), (cx - sp.right).abs());
            if (d < bestDist) {
              bestDist = d;
              idx = k;
            }
          }
          if (idx >= 0) buckets[idx].add(b);
        }

        analyteBlocks.sort((a, b) => a.left.compareTo(b.left));
        final rowAnalyte = analyteBlocks
            .map((b) => b.text.trim())
            .where((t) => t.isNotEmpty)
            .join(' ');
        if (rowAnalyte.isNotEmpty &&
            RegExp(r'[A-Za-z]').hasMatch(rowAnalyte) &&
            !parseSingleRangeExpr(rowAnalyte).ok) {
          currentAnalyte = rowAnalyte;
        }

        var rowHasSignal = false;
        if (currentAnalyte != null) {
          for (var k = 0; k < tierSpans.length; k++) {
            final colBlocks = buckets[k]
              ..sort((a, b) => a.left.compareTo(b.left));
            if (colBlocks.isEmpty) continue;
            final colText = colBlocks
                .map((b) => b.text.trim())
                .where((t) => t.isNotEmpty)
                .join(' ');
            if (colText.isEmpty) continue;
            final colLeft = colBlocks.map((b) => b.left).reduce(min);
            final colRight = colBlocks.map((b) => b.right).reduce(max);
            for (final piece in splitInlineText(colText)) {
              final pieceText = piece.text.trim();
              if (!parseSingleRangeExpr(pieceText).ok) continue;
              rowHasSignal = true;
              final clauseText = _tierPrefixHintRegex.hasMatch(pieceText)
                  ? pieceText
                  : '${tierSpans[k].header} : $pieceText';
              analyteClauses
                  .putIfAbsent(currentAnalyte, () => <RefClause>[])
                  .add(
                    RefClause(
                      text: clauseText,
                      xLeft: colLeft,
                      xRight: colRight,
                    ),
                  );
            }
          }
        }

        if (!rowHasSignal) break;
        rowsParsed++;
        prevY = curY;
      }

      if (rowsParsed == 0) return (analyteClauses: const {}, consumed: 0);
      return (analyteClauses: analyteClauses, consumed: 2 + rowsParsed);
    }

    final spans = <({String header, double left, double right})>[];
    for (var k = 0; k < groups.length; k++) {
      final left = k == 0
          ? 0.0
          : max(groups[k - 1].right, groups[k].left - 6.0);
      final right = k == groups.length - 1
          ? 9999.0
          : max(groups[k].right, groups[k + 1].left - 6.0);
      spans.add((header: groups[k].text, left: left, right: right));
    }

    final analyteClauses = <String, List<RefClause>>{
      for (final s in spans) s.header: <RefClause>[],
    };

    var prevY = lineY(headerLine);
    var rowsParsed = 0;
    final maxGap = 3.0 * max(lineHeight, 8.0);
    for (var j = startIdx + 2; j < visualLines.length; j++) {
      final rowBlocks = visualLines[j];
      if (rowBlocks.isEmpty) break;
      final txt = lineText(rowBlocks);
      if (txt.isEmpty) break;
      final curY = lineY(rowBlocks);
      if (curY - prevY > maxGap) break;
      if (isStopCueLine(txt) ||
          _tableHeaderLineRegex.hasMatch(txt) ||
          _refTableStopRegex.hasMatch(txt)) {
        break;
      }

      final buckets = [
        for (var k = 0; k < spans.length; k++) <NormalizedPdfBlock>[],
      ];
      for (final b in rowBlocks) {
        final cx = 0.5 * (b.left + b.right);
        var idx = -1;
        var bestDist = double.infinity;
        for (var k = 0; k < spans.length; k++) {
          final sp = spans[k];
          if (cx >= sp.left && cx <= sp.right) {
            idx = k;
            break;
          }
          final d = min((cx - sp.left).abs(), (cx - sp.right).abs());
          if (d < bestDist) {
            bestDist = d;
            idx = k;
          }
        }
        if (idx >= 0) buckets[idx].add(b);
      }

      var rowHasSignal = false;
      for (var k = 0; k < spans.length; k++) {
        final colBlocks = buckets[k]..sort((a, b) => a.left.compareTo(b.left));
        if (colBlocks.isEmpty) continue;
        final colText = colBlocks
            .map((b) => b.text.trim())
            .where((t) => t.isNotEmpty)
            .join(' ');
        if (colText.isEmpty) continue;
        final parsed = parseSingleRangeExpr(colText);
        if (parsed.ok) {
          rowHasSignal = true;
          analyteClauses[spans[k].header]!.add(
            RefClause(
              text: colText,
              xLeft: colBlocks.map((b) => b.left).reduce(min),
              xRight: colBlocks.map((b) => b.right).reduce(max),
            ),
          );
        } else if (_tierPrefixHintRegex.hasMatch(colText)) {
          rowHasSignal = true;
        }
      }

      if (!rowHasSignal) break;
      rowsParsed++;
      prevY = curY;
    }

    if (rowsParsed == 0) return (analyteClauses: const {}, consumed: 0);
    return (analyteClauses: analyteClauses, consumed: 2 + rowsParsed);
  }

  static double _scoreBaseKeywords(RefClause clause) {
    final low = '${clause.context} ${clause.text}'.toLowerCase();
    var score = 0.0;
    for (final entry in _posKeywords) {
      if (RegExp('\\b${entry.kw}\\b').hasMatch(low)) score += entry.weight;
    }
    for (final entry in _negKeywords) {
      if (!low.contains(entry.kw)) continue;
      if ((entry.kw == 'diabetic' || entry.kw == 'diabetes') &&
          (low.contains('non-diabetic') || low.contains('non diabetic'))) {
        continue;
      }
      if (entry.kw == 'low:' && low.contains('low risk')) continue;
      score += entry.weight;
    }
    return score;
  }

  static bool _hasDistinctRanges(List<({double? low, double? high})> ranges) {
    if (ranges.length < 2) return false;
    final first = ranges.first;
    for (var i = 1; i < ranges.length; i++) {
      if (ranges[i].low != first.low || ranges[i].high != first.high) {
        return true;
      }
    }
    return false;
  }

  static ({double? low, double? high, String? rawText, bool isAmbiguous})
  parseInlineReference(
    String text, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final clauses = splitInlineText(text);
    if (clauses.isEmpty) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }
    if (clauses.length >= 2) {
      return parseReferenceClauses(clauses, patient: patient, asOf: asOf);
    }
    final tiered = TieredRangeParser.parse(text);
    if (tiered != null) return tiered;
    final parsed = parseSingleRangeExpr(clauses.first.text);
    if (!parsed.ok) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }
    final allowShortSex = false;
    final meta = _extractMeta(clauses.first, allowShortSex: allowShortSex);
    final patientSex = patient?.sex;
    final patientAgeDays = patient?.ageDaysAt(asOf ?? DateTime.now());
    var incompatible = false;
    if (patientSex != null) {
      if (meta.sex != null && meta.sex != patientSex) incompatible = true;
      if (patientSex == PatientSex.male &&
          (meta.isPregnant || meta.isCyclePhase)) {
        incompatible = true;
      }
    }
    if (patientAgeDays != null &&
        meta.ageBracket != null &&
        !meta.ageBracket!.contains(patientAgeDays)) {
      incompatible = true;
    }
    return (
      low: parsed.low,
      high: parsed.high,
      rawText: text.trim(),
      isAmbiguous: incompatible,
    );
  }

  static ({double? low, double? high, String? rawText, bool isAmbiguous})
  parseReferenceClauses(
    List<RefClause> clauses, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final tiered = TieredRangeParser.parseClauses(clauses);
    if (tiered != null) return tiered;

    final hasAnyShortMale = clauses.any(
      (c) => _shortMaleRegex.hasMatch('${c.context} ${c.text}'),
    );
    final hasAnyShortFemale = clauses.any(
      (c) => _shortFemaleRegex.hasMatch('${c.context} ${c.text}'),
    );
    final allowShortSex = hasAnyShortMale && hasAnyShortFemale;

    final patientSex = patient?.sex;
    final patientAgeDays = patient?.ageDaysAt(asOf ?? DateTime.now());

    final candidates =
        <
          ({
            double score,
            RefClause clause,
            double? low,
            double? high,
            _ClauseMeta meta,
            bool incompatible,
          })
        >[];

    for (final cl in clauses) {
      final parsed = parseSingleRangeExpr(cl.text);
      if (!parsed.ok) continue;
      final meta = _extractMeta(cl, allowShortSex: allowShortSex);
      var score = _scoreBaseKeywords(cl);
      var incompatible = false;

      if (patientSex != null) {
        if (meta.sex != null) {
          if (meta.sex == patientSex) {
            score += 4.0;
          } else {
            incompatible = true;
          }
        }
        if (patientSex == PatientSex.male &&
            (meta.isPregnant || meta.isCyclePhase)) {
          incompatible = true;
        }
      }

      if (patientAgeDays != null && meta.ageBracket != null) {
        if (meta.ageBracket!.contains(patientAgeDays)) {
          if (meta.ageBracket!.isExplicit) {
            score += 5.0;
          } else if (meta.isAdultFallback) {
            score += 4.0;
          } else {
            score += 4.5;
          }
        } else {
          incompatible = true;
        }
      } else if (patientAgeDays == null && meta.isAdultFallback) {
        score += 1.5;
      }

      if (patientSex != PatientSex.male) {
        if (meta.isNonPregnant) {
          score += 2.0;
        } else if (meta.isPregnant) {
          score -= 2.0;
        }
      }

      candidates.add((
        score: score,
        clause: cl,
        low: parsed.low,
        high: parsed.high,
        meta: meta,
        incompatible: incompatible,
      ));
    }

    if (candidates.isEmpty) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }

    final compatible = candidates.where((c) => !c.incompatible).toList();
    final allIncompatible = compatible.isEmpty;
    final pool = allIncompatible ? [...candidates] : compatible;

    pool.sort((a, b) => b.score.compareTo(a.score));
    final best = pool.first;

    var isAmbiguous = allIncompatible;

    if (!isAmbiguous && patientSex == null) {
      final maleRanges = pool
          .where((c) => c.meta.sex == PatientSex.male)
          .map((c) => (low: c.low, high: c.high))
          .toList();
      final femaleRanges = pool
          .where((c) => c.meta.sex == PatientSex.female)
          .map((c) => (low: c.low, high: c.high))
          .toList();
      if (maleRanges.isNotEmpty &&
          femaleRanges.isNotEmpty &&
          _hasDistinctRanges([...maleRanges, ...femaleRanges])) {
        isAmbiguous = true;
      }
    }

    if (!isAmbiguous && patientAgeDays == null) {
      final aged = pool.where((c) => c.meta.ageBracket != null).toList();
      if (aged.length >= 2) {
        final distinctBrackets = <_AgeBracket>[];
        for (final c in aged) {
          final br = c.meta.ageBracket!;
          if (!distinctBrackets.any((b) => b.sameBounds(br))) {
            distinctBrackets.add(br);
          }
        }
        if (distinctBrackets.length >= 2 &&
            _hasDistinctRanges(
              aged.map((c) => (low: c.low, high: c.high)).toList(),
            )) {
          isAmbiguous = true;
        }
      }
    }

    if (!isAmbiguous && patientSex != PatientSex.male) {
      final pregnantRanges = pool
          .where((c) => c.meta.isPregnant)
          .map((c) => (low: c.low, high: c.high))
          .toList();
      final nonPregnantRanges = pool
          .where((c) => !c.meta.isPregnant)
          .map((c) => (low: c.low, high: c.high))
          .toList();
      if (pregnantRanges.isNotEmpty &&
          nonPregnantRanges.isNotEmpty &&
          _hasDistinctRanges([...pregnantRanges, ...nonPregnantRanges])) {
        isAmbiguous = true;
      }
    }

    if (!isAmbiguous && patientSex != PatientSex.male) {
      final cycleRanges = pool
          .where((c) => c.meta.isCyclePhase)
          .map((c) => (low: c.low, high: c.high))
          .toList();
      if (cycleRanges.length >= 2 && _hasDistinctRanges(cycleRanges)) {
        isAmbiguous = true;
      }
    }

    if (!isAmbiguous && pool.length >= 2) {
      final second = pool[1];
      if ((best.low != second.low || best.high != second.high) &&
          (best.score - second.score) <= 0.6 &&
          best.score < 2.5) {
        isAmbiguous = true;
      }
    }

    return (
      low: best.low,
      high: best.high,
      rawText: best.clause.text,
      isAmbiguous: isAmbiguous,
    );
  }
}
