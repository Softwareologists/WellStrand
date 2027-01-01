import 'package:phr/core/normalization/patient_demographics.dart';
import 'package:phr/core/normalization/reference_range_groups.dart';
import 'package:phr/core/normalization/reference_range_tiers.dart';
import 'package:phr/core/normalization/unit_parser.dart';

enum RangeKind { none, pair, upper, lower }

enum RangeUnitStatus { none, known, unknown }

typedef RangeUnitResult = ({RangeUnitStatus status, String unit});

/// The limits a summary compares a value with.
typedef RangeLimits = ({
  RangeKind kind,
  double? low,
  double? high,
  bool inclusive,
  RangeUnitResult unitResult,
});

typedef PickedRange = ({
  double? low,
  double? high,
  String? rawText,
  bool isAmbiguous,
});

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

/// The first limits found in a printed text. [before] and [after] hold the rest
/// of the text, and [isStatus] marks a reference such as "Negative".
class RangeExpression {
  const RangeExpression({
    this.kind = RangeKind.none,
    this.low,
    this.high,
    this.inclusive = true,
    this.before = '',
    this.after = '',
    this.isStatus = false,
  });

  final RangeKind kind;
  final double? low;
  final double? high;
  final bool inclusive;
  final String before;
  final String after;
  final bool isStatus;

  bool get hasLimits => kind != RangeKind.none;
  bool get isReference => hasLimits || isStatus;
}

/// Reads every printed reference range in the app.
///
/// [expression] finds the first limits in a text. [limits] accepts only a text
/// that starts with its limits, so a word such as "Borderline" in front of them
/// never decides whether a result is normal. [read] and [readClauses] also
/// handle tiers and the patient's sex and age.
abstract final class ReferenceRangeReader {
  static const String confirmRangeReason =
      'Confirm reference range for this profile';

  static const String _number =
      r'[+-]?(?:\d{1,3}(?:,\d{2,3})+(?:\.\d+)?|\d+(?:[.,]\d+)?|\.\d+)';
  static const String _start = r'(?<![\d.,\-/])';
  static const String _limitUnit =
      r'\s*(?:%|(?:[a-zA-Zµμ]+/[a-zA-Z0-9µμ.]+))?\s*';

  /// Keeps the parts of a date or a phone number, such as "02-11-2026", from
  /// being read as limits.
  static const String _notInSeries = r'(?![\d.,]*-\d)';

  static final RegExp _spacedThousandsRegex = RegExp(
    r'(?<![\d.,])\d{1,3}(?: \d{3})+\s*-\s*\d{1,3}(?: \d{3})+(?!\d)',
  );
  static final RegExp _cappedSpanRegex = RegExp(
    '(?:<\\s*/?\\s*=?|≤)\\s*$_number\\s*-\\s*($_number)$_notInSeries',
  );
  static final RegExp _pairRegex = RegExp(
    '$_start($_number)$_limitUnit(?:-|~|\\bto\\b)\\s*(?:<\\s*=|≤|<)?\\s*'
    '($_number)$_notInSeries',
    caseSensitive: false,
  );
  static final RegExp _trailingLowerRegex = RegExp(
    '$_start($_number)$_limitUnit(?:or\\s+higher|or\\s+more|and\\s+above)\\b',
    caseSensitive: false,
  );
  static final RegExp _trailingUpperRegex = RegExp(
    '$_start($_number)$_limitUnit(?:or\\s+lower|or\\s+less|and\\s+below)\\b',
    caseSensitive: false,
  );
  static final RegExp _upperRegex = RegExp(
    r'(<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<\s*/?\s*=|≤|\bup\s*to\b|'
    r'\bupto\b|\bbelow\b|\bless\s+than\b|<)'
    '\\s*($_number)',
    caseSensitive: false,
  );
  static final RegExp _lowerRegex = RegExp(
    r'(>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>\s*/?\s*=|≥|\babove\b|'
    r'\bgreater\s+than\b|\bmore\s+than\b|>)'
    '\\s*($_number)',
    caseSensitive: false,
  );
  static final RegExp _inclusiveRegex = RegExp(
    r'=|≤|≥|equal|up\s*to',
    caseSensitive: false,
  );
  static final RegExp _statusRegex = RegExp(
    r'^(?:negative|absent|non-?reactive|nil|clear|normal|not\s+detected|pale\s+yellow|yellow|amber|straw)$',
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

  static double? parseFlexibleNumber(String raw) {
    var s = raw.trim().replaceAll(' ', '');
    if (s.isEmpty) return null;
    if (s.contains(',') && s.contains('.')) {
      s = s.replaceAll(',', '');
    } else if (s.contains(',')) {
      final parts = s.split(',');
      if (parts.length == 2 &&
          parts[1].length == 3 &&
          double.tryParse(parts[0]) != 0 &&
          RegExp(r'^[+-]?\d+$').hasMatch(parts[0])) {
        s = parts.join();
      } else if (parts.length == 2 &&
          (parts[1].length <= 2 || double.tryParse(parts[0]) == 0)) {
        s = s.replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    }
    final parsed = double.tryParse(s);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return null;
    return parsed;
  }

  static final RegExp _labelWordRegex = RegExp(
    r'\b(?:bio(?:logical)?|ref(?:erence)?|ranges?|intervals?|values?|impaired|'
    r'fasting|(?:pre-?)?diabet(?:es|ic)|extreme\s+risk|'
    r'(?:good|fair|poor|unsatisfactory)\s+control|'
    r'(?:mild|severe)\s+decrease|kidney\s+failure|or|and|to|yrs?|years?)\b',
    caseSensitive: false,
  );

  /// Whether [text] only says who or what a range is for, as in "Adult Male:",
  /// "Deficiency" or "Ref. Range:", so it cannot be the name of a test.
  static bool isLabel(String text) {
    final letters = RegExp('[A-Za-z]');
    return letters.hasMatch(text) &&
        !letters.hasMatch(
          ReferenceRangeTiers.withoutLabels(
            RangePatientGroup.withoutGroups(text),
          ).replaceAll(_labelWordRegex, ' '),
        );
  }

  static RangeExpression expression(String text) {
    final clean =
        RangePatientGroup.withoutAges(
          text.trim().replaceAll(RegExp('[–—]'), '-'),
        ).replaceFirstMapped(
          _spacedThousandsRegex,
          (m) => m[0]!.replaceAllMapped(
            RegExp(r'(\d) (?=\d)'),
            (digits) => digits[1]!,
          ),
        );
    if (clean.isEmpty) return const RangeExpression();

    RangeExpression at(
      RegExpMatch match,
      RangeKind kind, {
      double? low,
      double? high,
      bool inclusive = true,
    }) => RangeExpression(
      kind: kind,
      low: low,
      high: high,
      inclusive: inclusive,
      before: clean.substring(0, match.start).trim(),
      after: clean.substring(match.end).trim(),
    );

    final capped = _cappedSpanRegex.firstMatch(clean);
    final cappedHigh = capped == null ? null : parseFlexibleNumber(capped[1]!);
    if (cappedHigh != null) {
      return at(capped!, RangeKind.upper, high: cappedHigh);
    }

    final pair = _pairRegex.firstMatch(clean);
    if (pair != null) {
      final low = parseFlexibleNumber(pair[1]!);
      final high = parseFlexibleNumber(pair[2]!);
      if (low != null && high != null && low <= high) {
        return at(pair, RangeKind.pair, low: low, high: high);
      }
    }

    final trailingLower = _trailingLowerRegex.firstMatch(clean);
    if (trailingLower != null) {
      final low = parseFlexibleNumber(trailingLower[1]!);
      if (low != null) return at(trailingLower, RangeKind.lower, low: low);
    }
    final trailingUpper = _trailingUpperRegex.firstMatch(clean);
    if (trailingUpper != null) {
      final high = parseFlexibleNumber(trailingUpper[1]!);
      if (high != null) return at(trailingUpper, RangeKind.upper, high: high);
    }

    final upper = _upperRegex.firstMatch(clean);
    final lower = _lowerRegex.firstMatch(clean);
    final high = upper == null ? null : parseFlexibleNumber(upper[2]!);
    if (high != null) {
      return at(
        upper!,
        RangeKind.upper,
        high: high,
        inclusive: _inclusiveRegex.hasMatch(upper[1]!),
      );
    }
    final low = lower == null ? null : parseFlexibleNumber(lower[2]!);
    if (low != null) {
      return at(
        lower!,
        RangeKind.lower,
        low: low,
        inclusive: _inclusiveRegex.hasMatch(lower[1]!),
      );
    }
    return RangeExpression(isStatus: _statusRegex.hasMatch(clean));
  }

  static RangeLimits limits(String text) {
    final range = expression(text);
    if (!range.hasLimits ||
        range.before.isNotEmpty ||
        RangePatientGroup.hasAges(text)) {
      return (
        kind: RangeKind.none,
        low: null,
        high: null,
        inclusive: true,
        unitResult: (status: RangeUnitStatus.none, unit: ''),
      );
    }
    return (
      kind: range.kind,
      low: range.low,
      high: range.high,
      inclusive: range.inclusive,
      unitResult: _unitAfterLimits(range.after),
    );
  }

  /// Names [unit] as the unit of a printed range that has none, ahead of any
  /// remark: `<100 (desirable)` becomes `<100 mg/dL (desirable)`. A range that
  /// names a unit, or is not one, comes back unchanged.
  static String withUnit(String rangeText, String unit) {
    final text = rangeText.trim();
    final parsed = limits(text);
    if (unit.trim().isEmpty ||
        parsed.kind == RangeKind.none ||
        parsed.unitResult.status != RangeUnitStatus.none) {
      return rangeText;
    }
    final remark = expression(text).after;
    final printed = text.substring(0, text.length - remark.length).trim();
    return '$printed ${unit.trim()} '
            '${remark.replaceFirst(RegExp(r'^[.,;]+'), '')}'
        .trim();
  }

  static RangeUnitResult _unitAfterLimits(String tail) {
    final beforeParen = tail.split('(').first.trim();
    if (beforeParen.isEmpty) {
      return (status: RangeUnitStatus.none, unit: '');
    }
    if (beforeParen.startsWith('%')) {
      return (status: RangeUnitStatus.known, unit: '%');
    }
    final parts = beforeParen.split(RegExp(r'\s+'));
    final firstTok = _stripTrailingPunct(parts.first);
    if (firstTok.isEmpty) return (status: RangeUnitStatus.none, unit: '');
    final parsedFirst = UnitParser.parse(firstTok);
    if (parsedFirst != null) {
      return (status: RangeUnitStatus.known, unit: parsedFirst.canonicalUcum);
    }
    if (parts.length >= 2) {
      final joined = _stripTrailingPunct('${parts[0]} ${parts[1]}');
      final parsedJoined = UnitParser.parse(joined);
      if (parsedJoined != null) {
        return (
          status: RangeUnitStatus.known,
          unit: parsedJoined.canonicalUcum,
        );
      }
    }
    return !firstTok.contains('/') && _looksLikeDescriptiveRangeTail(firstTok)
        ? (status: RangeUnitStatus.none, unit: '')
        : (status: RangeUnitStatus.unknown, unit: firstTok);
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

  static List<RefClause> splitInline(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];
    return [
      for (final piece in RangePatientGroup.splitByGroup(trimmed))
        RefClause(text: piece),
    ];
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

  static PickedRange read(
    String text, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final clauses = splitInline(text);
    if (clauses.isEmpty) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }
    if (clauses.length >= 2) {
      return readClauses(clauses, patient: patient, asOf: asOf);
    }
    final tiered = ReferenceRangeTiers.read(text);
    if (tiered != null) return tiered;
    final parsed = expression(clauses.first.text);
    if (!parsed.isReference) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }
    final meta = RangePatientGroup.of(clauses.first, allowShortSex: false);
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

  static PickedRange readClauses(
    List<RefClause> clauses, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    final tiered = ReferenceRangeTiers.readClauses(clauses);
    if (tiered != null) return tiered;

    final allowShortSex = RangePatientGroup.mentionsBothShortSexes([
      for (final c in clauses) '${c.context} ${c.text}',
    ]);

    final patientSex = patient?.sex;
    final patientAgeDays = patient?.ageDaysAt(asOf ?? DateTime.now());

    final candidates =
        <
          ({
            double score,
            RefClause clause,
            double? low,
            double? high,
            RangePatientGroup meta,
            bool incompatible,
          })
        >[];

    for (final cl in clauses) {
      final parsed = expression(cl.text);
      if (!parsed.isReference) continue;
      final meta = RangePatientGroup.of(cl, allowShortSex: allowShortSex);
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
        final distinctBrackets = <AgeBracket>[];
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
