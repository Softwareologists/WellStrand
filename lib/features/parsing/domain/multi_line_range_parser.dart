import 'dart:math';

import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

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

class MultiLineRangeParser {
  const MultiLineRangeParser._();

  static final RegExp _refCueRegex = RegExp(
    r'^(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*\s*$',
    caseSensitive: false,
  );
  static final RegExp _stopCueRegex = RegExp(
    r'^(?:method|methodology|technology|clinical\s+significance|interpretation|note|notes|comment|comments|please\s+correlate|disclaimer|references?|kit\s+validation|assay\s+note|remark|remarks|end\s+of\s+report)\b',
    caseSensitive: false,
  );
  static final RegExp _tableHeaderLineRegex = RegExp(
    r'\b(?:test\s*name|analyte|parameter|investigation)\b.*\b(?:result|value|observed|unit|units|ref)\b',
    caseSensitive: false,
  );
  static final RegExp _agePrefixRegex = RegExp(
    r'[<>]=?\s*\d+\s*(?:yr|yrs|year|years|mo|mos|month|months|wk|wks|week|weeks|d|day|days)\b\s*[:\-]?',
    caseSensitive: false,
  );
  static final RegExp _inlineSexSplitRegex = RegExp(
    r'(?=\b(?:male|female|males|females)\s*[:\-])',
    caseSensitive: false,
  );
  static final RegExp _betweenLtRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*%?\s*(?:-|–|—|~|\bto\b)\s*(?:<\s*=|≤|<)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _betweenRegex = RegExp(
    r'([+-]?\d+(?:[.,]\d+)?)\s*%?\s*(?:-|–|—|~|\bto\b)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _upperRegex = RegExp(
    r'(?:<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<\s*=|≤|<=|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b|<)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _lowerRegex = RegExp(
    r'(?:>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>\s*=|≥|>=|\babove\b|\bgreater\s+than\b|\bmore\s+than\b|>)\s*([+-]?\d+(?:[.,]\d+)?)\s*%?',
    caseSensitive: false,
  );
  static final RegExp _qualRefRegex = RegExp(
    r'^(?:negative|absent|non-?reactive|nil|clear|normal|not\s+detected|pale\s+yellow|yellow|amber|straw)$',
    caseSensitive: false,
  );
  static final RegExp _subheaderOnlyRegex = RegExp(
    r'^(?:as\s+per|ada\s+guideline|guidance\s+for|guidelines?\s+for|for\s+known|non-?pregnant|pregnant|adults?\s*$)',
    caseSensitive: false,
  );
  static final RegExp _ageUnder50Regex = RegExp(
    r'<\s*50\s*yr',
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
    (kw: 'adult', weight: 1.5),
    (kw: 'adults', weight: 1.5),
    (kw: 'male', weight: 0.6),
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

  static ({double? low, double? high, bool ok}) parseSingleRangeExpr(
    String text,
  ) {
    if (text.trim().isEmpty) return (low: null, high: null, ok: false);
    final clean = text
        .trim()
        .replaceAll('\u2013', '-')
        .replaceAll('\u2014', '-');
    final cleanNoAge = clean
        .replaceAll(_agePrefixRegex, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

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

  static List<String> _splitSegmentDelimiters(String segmentText) {
    final parts = segmentText
        .split(RegExp(r'\|\||;'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    final out = <String>[];
    for (final p in parts) {
      if (RegExp(r'\bmale\s*:', caseSensitive: false).hasMatch(p) &&
          RegExp(r'\bfemale\s*:', caseSensitive: false).hasMatch(p)) {
        final sexParts = p
            .split(_inlineSexSplitRegex)
            .map((sp) => sp.trim())
            .where((sp) => sp.isNotEmpty)
            .toList();
        var prefix = '';
        if (sexParts.isNotEmpty &&
            !RegExp(
              r'^(?:male|female|males|females)\s*:',
              caseSensitive: false,
            ).hasMatch(sexParts.first)) {
          prefix = sexParts.removeAt(0).replaceFirst(RegExp(r'[\s:\-]+$'), '');
        }
        for (final sp in sexParts) {
          out.add(prefix.isNotEmpty ? '$prefix $sp' : sp);
        }
      } else {
        out.add(p);
      }
    }
    return out;
  }

  /// Splits one visual line's blocks into atomic clauses on wide horizontal
  /// gaps and inline `||` / `;` / sex delimiters.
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
  /// guideline blocks (Pattern 3).
  static ({List<RefClause> clauses, int consumed}) collectBelowRowRefBlock(
    List<List<NormalizedPdfBlock>> visualLines,
    int startIdx, {
    ({double left, double right})? refColXRange,
    double lineHeight = 12.0,
    bool Function(List<NormalizedPdfBlock>)? isNextAnalyte,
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
      const pad = 22.0;
      for (final b in blocks) {
        final cx = (b.left + b.right) * 0.5;
        if (cx < refColXRange.left - pad || cx > refColXRange.right + pad) {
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
          ((sawRefCue || isRefCueLine(txt)) ? 3.4 : 2.5) * max(lineHeight, 8.0);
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

      if (mode == null) {
        if (inRefCol(blocks)) {
          mode = 'same_col';
        } else if (sawRefCue || _hasRangeOrTierSignal(txt)) {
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
      for (final cl in splitLineClauses(lineBlocks)) {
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

  static double _scoreClause(RefClause clause) {
    final low = '${clause.context} ${clause.text}'.toLowerCase();
    var score = 0.0;
    for (final entry in _posKeywords) {
      if (low.contains(entry.kw)) score += entry.weight;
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
    if (low.contains('insufficiency')) score -= 4.0;
    if (low.contains('female') && !low.contains('male')) score -= 0.4;
    if (_agePrefixRegex.hasMatch(clause.text) &&
        _ageUnder50Regex.hasMatch(clause.text)) {
      score += 0.5;
    }
    return score;
  }

  static ({double? low, double? high, String? rawText, bool isAmbiguous})
  parseReferenceClauses(List<RefClause> clauses) {
    final candidates =
        <({double score, RefClause clause, double? low, double? high})>[];
    for (final cl in clauses) {
      final parsed = parseSingleRangeExpr(cl.text);
      if (!parsed.ok) continue;
      candidates.add((
        score: _scoreClause(cl),
        clause: cl,
        low: parsed.low,
        high: parsed.high,
      ));
    }
    if (candidates.isEmpty) {
      return (low: null, high: null, rawText: null, isAmbiguous: false);
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    final best = candidates.first;
    var isAmbiguous = false;
    if (candidates.length >= 2) {
      final second = candidates[1];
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
