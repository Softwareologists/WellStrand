import 'package:phr/core/normalization/patient_demographics.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';

class AgeBracket {
  const AgeBracket({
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

  bool sameBounds(AgeBracket other) =>
      minDays == other.minDays &&
      minInclusive == other.minInclusive &&
      maxDays == other.maxDays &&
      maxInclusive == other.maxInclusive;
}

/// The sex, age or pregnancy group that one printed reference clause is for.
class RangePatientGroup {
  const RangePatientGroup({
    this.sex,
    this.ageBracket,
    this.isPregnant = false,
    this.isNonPregnant = false,
    this.isCyclePhase = false,
    this.isAdultFallback = false,
  });

  final PatientSex? sex;
  final AgeBracket? ageBracket;
  final bool isPregnant;
  final bool isNonPregnant;
  final bool isCyclePhase;
  final bool isAdultFallback;

  static const double _daysPerYear = 365.25;
  static const double _daysPerMonth = 30.4375;

  static const String _ageUnitPattern =
      r'(?:(?:years?|yrs?|months?|mos?|weeks?|wks?|days?)(?![A-Za-z])|(?:[yYdD](?=\s*[:\-\)\],;]|$)))';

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

  static double _unitMultiplierDays(String unit) {
    final u = unit.trim().toLowerCase();
    if (u.startsWith('y')) return _daysPerYear;
    if (u.startsWith('mo')) return _daysPerMonth;
    if (u.startsWith('w')) return 7.0;
    return 1.0;
  }

  static String withoutAges(String text) {
    return text
        .replaceAll(_boundedAgeRegex, ' ')
        .replaceAll(_plusAgeRegex, ' ')
        .replaceAll(_upperAgeRegex, ' ')
        .replaceAll(_lowerAgeRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool hasAges(String text) =>
      _boundedAgeRegex.hasMatch(text) ||
      _plusAgeRegex.hasMatch(text) ||
      _upperAgeRegex.hasMatch(text) ||
      _lowerAgeRegex.hasMatch(text);

  static AgeBracket? _extractAgeBracket(String text) {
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
        return AgeBracket(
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
        return AgeBracket(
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
        return AgeBracket(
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
        return AgeBracket(
          minDays: lo * mult,
          minInclusive: inclusive,
          isExplicit: true,
        );
      }
    }

    if (_newbornRegex.hasMatch(clean)) {
      return const AgeBracket(minDays: 0, maxDays: 28, maxInclusive: true);
    }
    if (_infantRegex.hasMatch(clean)) {
      return const AgeBracket(
        minDays: 0,
        maxDays: _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_adolescentRegex.hasMatch(clean)) {
      return const AgeBracket(
        minDays: 12 * _daysPerYear,
        maxDays: 18 * _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_childRegex.hasMatch(clean)) {
      return const AgeBracket(
        minDays: 0,
        maxDays: 18 * _daysPerYear,
        maxInclusive: false,
      );
    }
    if (_elderlyRegex.hasMatch(clean)) {
      return const AgeBracket(minDays: 65 * _daysPerYear, minInclusive: true);
    }
    if (_adultRegex.hasMatch(clean)) {
      return const AgeBracket(minDays: 18 * _daysPerYear, minInclusive: true);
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

  /// The group a clause is printed for. A sex in the clause itself wins over
  /// one in the subheader above it.
  static RangePatientGroup of(RefClause clause, {required bool allowShortSex}) {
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

    return RangePatientGroup(
      sex: sex,
      ageBracket: ageBracket,
      isPregnant: isPregnant,
      isNonPregnant: isNonPregnant,
      isCyclePhase: isCyclePhase,
      isAdultFallback: isAdultFallback,
    );
  }

  /// Whether [text] names a sex, an age group, pregnancy or a cycle phase.
  static bool isNamedIn(String text) =>
      _maleWordRegex.hasMatch(text) ||
      _femaleWordRegex.hasMatch(text) ||
      _shortMaleRegex.hasMatch(text) ||
      _shortFemaleRegex.hasMatch(text) ||
      _pregnantRegex.hasMatch(text) ||
      _cyclePhaseRegex.hasMatch(text) ||
      _extractAgeBracket(text) != null;

  static String withoutGroups(String text) => [
    _maleWordRegex,
    _femaleWordRegex,
    _nonPregnantRegex,
    _pregnantRegex,
    _cyclePhaseRegex,
    _newbornRegex,
    _infantRegex,
    _childRegex,
    _adolescentRegex,
    _elderlyRegex,
    _adultRegex,
    RegExp(r'\b[MF]\b'),
  ].fold(withoutAges(text), (rest, group) => rest.replaceAll(group, ' '));

  static bool mentionsBothShortSexes(Iterable<String> texts) =>
      texts.any(_shortMaleRegex.hasMatch) &&
      texts.any(_shortFemaleRegex.hasMatch);

  /// Splits a line at `||`, `;` and where a new sex or age group starts.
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

  static List<String> splitByGroup(String text) {
    final parts = text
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
}
