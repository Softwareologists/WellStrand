import 'package:phr/core/normalization/status_vocabulary.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/numeric_date_order.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';

class ReportTextUtils {
  const ReportTextUtils._();

  static final RegExp separatorOnlyRegex = RegExp(r'^[\s\-_=*~.|]+$');
  static final RegExp pageFooterRegex = RegExp(
    r'^page\s*:?\s*\d+(\s+of\s+\d+)?$',
    caseSensitive: false,
  );
  static const String _metadataKeys =
      r'patient(\s+name)?|name|dob|date\s+of\s+birth|age|sex|gender|mrn|'
      r'order(\s+id)?|report(\s+id)?|accession|specimen|sample(\s+id)?|'
      r'collected|collection\s+date|reported|report\s+date|date|doctor|'
      r'physician|referred\s+by|clinic|hospital|address|phone|tel|fax|'
      r'email|comment|comments|note|notes|interpretation|status|id|method';
  static final RegExp metadataKeyRegex = RegExp(
    '^($_metadataKeys)(\\s*/\\s*($_metadataKeys))*\\s*:',
    caseSensitive: false,
  );
  static const Set<String> headerTokens = {
    'test',
    'tests',
    'analyte',
    'parameter',
    'investigation',
    'component',
    'result',
    'results',
    'value',
    'unit',
    'units',
    'reference',
    'ref',
    'range',
    'interval',
    'normal',
    'flag',
    'status',
    'method',
    'biological',
  };
  static final RegExp flagTokenRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _abnormalFlagCellRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|\*+)$',
    caseSensitive: false,
  );

  static bool isStatusText(String text) =>
      StatusVocabulary.isStatus(text, allowInterpretationBands: false);

  /// Whether [text] can be the result a reference column asks for.
  static bool isExpectedStatus(String text) =>
      isStatusText(text) && !StatusVocabulary.parse(text)!.isInconclusive;

  static bool isCountRange(String text) => StatusVocabulary.isCountRange(text);

  /// Whether a whole table cell is a printed abnormal flag such as "H".
  static bool isAbnormalFlagCell(String text) =>
      _abnormalFlagCellRegex.hasMatch(text.trim());

  /// The flag printed next to a value, as in "180 H" or "H 180".
  static String? attachedFlagOf(String raw) {
    final text = raw.trim();
    final match =
        _trailingFlagRegex.firstMatch(text) ??
        _leadingFlagRegex.firstMatch(text);
    return match?.group(0)!.trim().toUpperCase();
  }

  static final RegExp numberPrefixRegex = RegExp(
    r'^(?:[<>]=?|≤|≥)?\s*([+-]?\d{1,3}(?:,\d{3})+(?:\.\d+)?|[+-]?\d+(?:[.,]\d+)?)(?:\s+(.*))?$',
  );
  static final RegExp rangePatternRegex = RegExp(
    r'(?:-?\d+(?:[.,]\d+)?\s*(?:-|–|—|\bto\b)\s*-?\d+(?:[.,]\d+)?)|'
    r'(?:^(?:<\s*or\s*=|>\s*or\s*=|<=|<|>=|>|≤|≥|\bup\s*to\b|\bupto\b|\bbelow\b|\babove\b)\s*-?\d+(?:[.,]\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _knownUnitRegex = RegExp(
    r'^(%|percent|cumm|mg/dL|mmol/L|mmol/mol|g/dL|g/L|ng/dL|ng/mL|pg/mL|'
    r'uIU/mL|mIU/L|µIU/mL|U/L|IU/L|umol/L|µmol/L|pmol/L|10\*3/uL|'
    r'10\^3/uL|x10\^3/uL|10\*6/uL|10\^6/uL|x10\^6/uL|10\*9/L|10\^9/L|'
    r'10\*12/L|thou/uL|mil/uL|K/uL|/uL|/hpf|/lpf|mL/min/1\.73m2|mm/h|mm/hr|'
    r'mm\[?Hg\]?|bpm|/min|kg|lbs?|steps|fl|fL|pg|mEq/L|sec|s)$',
    caseSensitive: false,
  );
  static final RegExp _compoundUnitRegex = RegExp(
    r'^(?:mm\s+at\s+(?:the\s+)?end\s+of\s+1\s+hour|mm\s+at\s+1\s*hr|'
    r'mm\s*/\s*hr|mm\s*/\s*h|x\s*10\^?[369]\s*/\s*[uµμ]l|'
    r'10\^?[369]\s*/\s*[uµμ]?l|cells?\s*/\s*cu\.?\s*mm|'
    r'million\s*/\s*cu\.?\s*mm|ml\s*/\s*min\s*/\s*1\.73\s*m\^?2|'
    r'/[hl]pf|percent|cumm)$',
    caseSensitive: false,
  );
  static final RegExp _trailingFlagRegex = RegExp(
    r'\s+(?:H|L|HH|LL|HIGH|LOW|ABNORMAL|NORMAL|\*+)$',
    caseSensitive: false,
  );
  static final RegExp _leadingFlagRegex = RegExp(
    r'^(?:H|L|HH|LL|HIGH|LOW)\s+',
    caseSensitive: false,
  );
  static final RegExp _rangeBetweenRegex = RegExp(
    r'(-?\d+(?:\.\d+)?)\s*(?:-|–|—|\bto\b)\s*(-?\d+(?:\.\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _rangeUpperRegex = RegExp(
    r'(?:<\s*or\s*=|<=|<|≤|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b)\s*(-?\d+(?:[.,]\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _rangeLowerRegex = RegExp(
    r'(?:>\s*or\s*=|>=|>|≥|\babove\b|\bgreater\s+than\b|\bmore\s+than\b)\s*(-?\d+(?:[.,]\d+)?)',
    caseSensitive: false,
  );
  static final RegExp _trailingBracketRangeRegex = RegExp(
    r'[\(\[]([^\)\]]+)[\)\]]\s*$',
  );
  static final RegExp _refPrefixRegex = RegExp(
    r'^ref(?:erence)?(?:\s+range)?\s*:?\s*',
    caseSensitive: false,
  );
  static final RegExp _referenceHeadingRegex = RegExp(
    r'^(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*\s*$',
    caseSensitive: false,
  );
  static final RegExp _rangeLineRegex = RegExp(
    r'^(?:([A-Za-z][A-Za-z .]{0,24}?)\s*:\s*)?'
    r'((?:<=|<|>=|>|≤|≥)\s*-?\d+(?:\.\d+)?|'
    r'-?\d+(?:\.\d+)?\s*(?:-|–|—|\bto\b)\s*-?\d+(?:\.\d+)?)'
    r'(?:\s+(\S.*))?$',
    caseSensitive: false,
  );
  static final RegExp _bandWordsRegex = RegExp(
    r'(?:^|\s)(?:\d+(?:\.\d+)?|to|or|and|above|below|higher|lower)(?:\s|$)',
    caseSensitive: false,
  );
  static final RegExp _bandTailRegex = RegExp(
    r'^(?:(?:to|or|and)\b|[-–—]\s*[<>≤≥]?\s*\d)',
    caseSensitive: false,
  );
  static final RegExp _countUnitRegex = RegExp(r'/\s*[A-Za-z]');
  static final RegExp _generalPopulationRegex = RegExp(
    r'^(?:adults?|normal|reference(?:\s+range)?|ref(?:\.|erence)?\s*range|range)$',
    caseSensitive: false,
  );
  static final RegExp _panelTitleHintRegex = RegExp(
    r'\b(panel|profile|complete blood count|cbc|bmp|cmp|lipid|metabolic|'
    r'thyroid|liver function|kidney|renal|urinalysis|report)\b',
    caseSensitive: false,
  );
  static final RegExp _dateHintRegex = RegExp(
    r'\b(date|reported|collected|sample|issued)\b',
    caseSensitive: false,
  );

  static final RegExp _numericDateRegex = RegExp(
    r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{4})\b',
  );

  static String normalizeLookupLabel(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static bool isTableHeaderLine(String line) {
    final words = line
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toSet();
    return words.intersection(headerTokens).length >= 2;
  }

  static bool isIgnoredNonDataLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return true;
    if (separatorOnlyRegex.hasMatch(trimmed)) return true;
    if (pageFooterRegex.hasMatch(trimmed)) return true;
    if (metadataKeyRegex.hasMatch(trimmed)) return true;
    return false;
  }

  static bool isValidLabel(String label) {
    if (label.length < 2 || label.length > 80) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(label)) return false;
    if (isIgnoredNonDataLine('$label:')) return false;
    if (RegExp(r'^\d{1,2}[:/\-]\d{1,2}').hasMatch(label)) return false;
    if (flagTokenRegex.hasMatch(label)) return false;
    if (_guidelineNoteRegex.hasMatch(label)) return false;
    return true;
  }

  static final RegExp _guidelineNoteRegex = RegExp(
    r'^as\s+per\b',
    caseSensitive: false,
  );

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
    return double.tryParse(s);
  }

  static bool looksLikeUnit(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 35 ||
        flagTokenRegex.hasMatch(trimmed)) {
      return false;
    }
    if (UnitParser.looksLikeUnit(trimmed)) return true;
    if (_compoundUnitRegex.hasMatch(trimmed)) return true;
    if (_bandWordsRegex.hasMatch(trimmed)) return false;
    return _knownUnitRegex.hasMatch(trimmed.replaceAll(' ', '')) ||
        trimmed.contains('/') ||
        trimmed == '%';
  }

  static String stripAbnormalFlag(String raw) {
    var result = raw.trim();
    result = result.replaceFirst(_trailingFlagRegex, '');
    result = result.replaceFirst(_leadingFlagRegex, '');
    return result.trim();
  }

  static String normalizeQualitative(String raw) {
    return raw.trim().replaceAllMapped(RegExp(r'[A-Za-z]+'), (m) {
      final word = m.group(0)!;
      return word[0].toUpperCase() + word.substring(1).toLowerCase();
    });
  }

  static ({double? low, double? high})? parseReferenceRange(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    final cappedHigh = MultiLineRangeParser.upperBoundOfCappedSpan(cleaned);
    if (cappedHigh != null) return (low: null, high: cappedHigh);

    final between = _rangeBetweenRegex.firstMatch(cleaned);
    if (between != null) {
      final low = double.tryParse(between.group(1)!);
      final high = double.tryParse(between.group(2)!);
      if (low != null && high != null && low <= high) {
        return (low: low, high: high);
      }
    }

    final upper = _rangeUpperRegex.firstMatch(cleaned);
    final lower = _rangeLowerRegex.firstMatch(cleaned);
    if (upper != null && lower == null) {
      return (low: null, high: parseFlexibleNumber(upper.group(1)!));
    }
    if (lower != null && upper == null) {
      return (low: parseFlexibleNumber(lower.group(1)!), high: null);
    }
    // Combined cutoffs like "≥5.0 <5.0" encode undesirable vs. desirable upper bound.
    if (upper != null && lower != null) {
      return (low: null, high: parseFlexibleNumber(upper.group(1)!));
    }
    return null;
  }

  static ({
    String remaining,
    double? refLow,
    double? refHigh,
    String? rawReferenceText,
  })
  extractTrailingBracketedRange(String raw) {
    final working = raw.trim();
    final bracketRange = _trailingBracketRangeRegex.firstMatch(working);
    if (bracketRange == null) {
      return (
        remaining: working,
        refLow: null,
        refHigh: null,
        rawReferenceText: null,
      );
    }
    final inner = bracketRange.group(1)!.trim();
    final cleanedInner = inner.replaceFirst(_refPrefixRegex, '').trim();
    final parsedRange = parseReferenceRange(cleanedInner);
    if (parsedRange == null) {
      return (
        remaining: working,
        refLow: null,
        refHigh: null,
        rawReferenceText: null,
      );
    }
    return (
      remaining: working.substring(0, bracketRange.start).trim(),
      refLow: parsedRange.low,
      refHigh: parsedRange.high,
      rawReferenceText: inner,
    );
  }

  /// Whether [value], with [unit], is a range printed without a count unit, as in
  /// "Borderline high: 150 - 199": a band of an interpretation table, not a result.
  /// A count result such as "2-4 /hpf" carries its unit.
  static bool isUnitlessCountRange(String value, String? unit) =>
      isCountRange(value) && !_countUnitRegex.hasMatch('$value ${unit ?? ''}');

  /// Whether [tail], the text after a value and its unit, continues a band such as
  /// "100 mg/dl to 125 mg/dl" or "126 mg/dl or higher".
  static bool continuesBand(String tail) =>
      _bandTailRegex.hasMatch(tail.trim());

  /// Whether [label] names a patient or report detail, such as "Age/Gender", rather than a test.
  static bool isMetadataLabel(String label) =>
      metadataKeyRegex.hasMatch('${label.trim()}:');

  /// The reference range printed on the lines under the result at [rowIndex], as in
  /// "Bio. Ref. Interval. :" followed by "Adults: 136-145 mmol/l", or a bare "98 - 107".
  /// [consumed] counts the lines that belong to the range, so they are not read as results.
  /// When multiple group lines are present (e.g. "Male : 65 - 175" and "Female : 50 - 170"),
  /// delegates to [MultiLineRangeParser.parseReferenceClauses] using [patient] and [asOf].
  static ({
    int consumed,
    double? low,
    double? high,
    String? text,
    bool isAmbiguous,
  })?
  rangeBelowRow(
    List<String> lines,
    int rowIndex, {
    PatientDemographics? patient,
    DateTime? asOf,
  }) {
    var next = rowIndex + 1;
    final hasHeading =
        next < lines.length &&
        _referenceHeadingRegex.hasMatch(lines[next].trim());
    if (hasHeading) next++;

    bool isClean(RegExpMatch match) {
      final unit = match.group(3);
      return unit == null || looksLikeUnit(unit);
    }

    final rangeLines = <RegExpMatch>[];
    for (var i = next; i < lines.length; i++) {
      final match = _rangeLineRegex.firstMatch(lines[i].trim());
      if (match == null) break;
      if (!isClean(match) && !(hasHeading && match.group(1) != null)) break;
      rangeLines.add(match);
    }
    if (rangeLines.isEmpty) return null;

    final consumed = (hasHeading ? 1 : 0) + rangeLines.length;
    final qualifier = rangeLines.first.group(1)?.trim();
    final isSingleGeneralRange =
        rangeLines.length == 1 &&
        isClean(rangeLines.first) &&
        (qualifier == null || _generalPopulationRegex.hasMatch(qualifier));
    if (!isSingleGeneralRange) {
      if (patient == null || !patient.hasAny) {
        return hasHeading
            ? (
                consumed: consumed,
                low: null,
                high: null,
                text: null,
                isAmbiguous: false,
              )
            : null;
      }
      if (!hasHeading && rangeLines.length < 2) return null;
      final clauses = [
        for (final match in rangeLines)
          ...MultiLineRangeParser.splitInlineText(match.group(0)!.trim()),
      ];
      final picked = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: patient,
        asOf: asOf,
      );
      if (picked.rawText == null) {
        return hasHeading
            ? (
                consumed: consumed,
                low: null,
                high: null,
                text: null,
                isAmbiguous: false,
              )
            : null;
      }
      return (
        consumed: consumed,
        low: picked.low,
        high: picked.high,
        text: picked.rawText,
        isAmbiguous: picked.isAmbiguous,
      );
    }
    final range = parseReferenceRange(rangeLines.first.group(2)!);
    if (range == null) return null;
    return (
      consumed: consumed,
      low: range.low,
      high: range.high,
      text: rangeLines.first.group(0)!.trim(),
      isAmbiguous: false,
    );
  }

  static String stemFromFileName(String fileName) {
    final trimmed = fileName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final spaced = trimmed.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    return spaced.isEmpty ? 'Lab Report' : spaced;
  }

  static String extractReportTitle(List<String> lines, String fileName) {
    for (final line in lines.take(12)) {
      if (isIgnoredNonDataLine(line) || isTableHeaderLine(line)) continue;
      if (_panelTitleHintRegex.hasMatch(line) && line.length <= 70) {
        return line;
      }
    }
    return stemFromFileName(fileName);
  }

  /// The order that the unambiguous numeric dates in [documentLines] use, such
  /// as day first for "25/12/2026". Returns [fallback] when there are none or
  /// they disagree.
  static NumericDateOrder numericDateOrderOf(
    Iterable<String> documentLines, {
    required NumericDateOrder fallback,
  }) {
    final orders = <NumericDateOrder>{};
    for (final line in documentLines) {
      for (final match in _numericDateRegex.allMatches(line)) {
        final (:dayFirst, :monthFirst) = _numericDateReadings(match);
        if (dayFirst != null && monthFirst == null) {
          orders.add(NumericDateOrder.dayFirst);
        } else if (monthFirst != null && dayFirst == null) {
          orders.add(NumericDateOrder.monthFirst);
        }
      }
    }
    return orders.length == 1 ? orders.single : fallback;
  }

  /// The first date in the top [lines] of a report, with numeric dates read in
  /// [dateOrder] unless only the other order gives a date up to [today].
  static DateTime? extractReportDate(
    List<String> lines, {
    required NumericDateOrder dateOrder,
    required DateTime today,
  }) {
    final prioritized = <String>[];
    final fallback = <String>[];

    for (final line in lines.take(25)) {
      if (_dateHintRegex.hasMatch(line)) {
        prioritized.add(line);
      } else {
        fallback.add(line);
      }
    }

    for (final line in [...prioritized, ...fallback]) {
      final parsed = _parseDateFromText(
        line,
        dateOrder: dateOrder,
        today: today,
      );
      if (parsed != null) return parsed;
    }
    return null;
  }

  static ({DateTime? dayFirst, DateTime? monthFirst}) _numericDateReadings(
    RegExpMatch match,
  ) {
    final a = int.parse(match.group(1)!);
    final b = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    return (
      dayFirst: safeUtcDate(year, b, a),
      monthFirst: safeUtcDate(year, a, b),
    );
  }

  static DateTime? _parseDateFromText(
    String text, {
    required NumericDateOrder dateOrder,
    required DateTime today,
  }) {
    final iso = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b').firstMatch(text);
    if (iso != null) {
      return safeUtcDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }

    final numeric = _numericDateRegex.firstMatch(text);
    if (numeric != null) {
      final (:dayFirst, :monthFirst) = _numericDateReadings(numeric);
      final (preferred, other) = dateOrder == NumericDateOrder.dayFirst
          ? (dayFirst, monthFirst)
          : (monthFirst, dayFirst);
      if (preferred == null || other == null) return preferred ?? other;
      final lastDay = DateTime.utc(today.year, today.month, today.day);
      return preferred.isAfter(lastDay) && !other.isAfter(lastDay)
          ? other
          : preferred;
    }

    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };

    final dmy = RegExp(
      r'\b(\d{1,2})[\s\-/]([A-Za-z]{3})[a-z]*[\s,\-/]+(\d{4})\b',
    ).firstMatch(text);
    if (dmy != null) {
      final month = months[dmy.group(2)!.toLowerCase()];
      if (month != null) {
        return safeUtcDate(
          int.parse(dmy.group(3)!),
          month,
          int.parse(dmy.group(1)!),
        );
      }
    }

    final mdy = RegExp(r'\b([A-Za-z]{3})[a-z]*\s+(\d{1,2}),?\s+(\d{4})\b')
        .firstMatch(text);
    if (mdy != null) {
      final month = months[mdy.group(1)!.toLowerCase()];
      if (month != null) {
        return safeUtcDate(
          int.parse(mdy.group(3)!),
          month,
          int.parse(mdy.group(2)!),
        );
      }
    }

    return null;
  }

  static DateTime? safeUtcDate(int year, int month, int day) {
    if (year < 1900 ||
        year > 2100 ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return null;
    }
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  static String? nullableTrim(String? raw) {
    final trimmed = raw?.trim();
    return trimmed != null && trimmed.isNotEmpty ? trimmed : null;
  }
}
