import 'dart:math';

import 'package:phr/core/normalization/reference_range_groups.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

class MultiLineRangeParser {
  const MultiLineRangeParser._();

  static const String confirmRangeReason =
      'Confirm reference range for this profile';

  /// How far outside the reference column a block may be centred.
  static const double refColumnPadding = 22.0;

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

  static final RegExp _subheaderOnlyRegex = RegExp(
    r'^(?:as\s+per|ada\s+guideline|guidance\s+for|guidelines?\s+for|for\s+known|(?:non-?pregnant|pregnant|adults?|males?|females?|men|women|children|infants?|newborns?|pediatric|paediatric)\s*:?\s*$)',
    caseSensitive: false,
  );

  static bool isRefCueLine(String text) => _refCueRegex.hasMatch(text.trim());

  static bool isRefTableHeadingLine(String text) {
    final s = text.trim();
    return _refTableHeadingRegex.hasMatch(s) &&
        !_tableHeaderLineRegex.hasMatch(s) &&
        !ReferenceRangeReader.expression(s).hasLimits;
  }

  static bool isStopCueLine(String text) {
    final s = text.trim();
    return _stopCueRegex.hasMatch(s) || _tableHeaderLineRegex.hasMatch(s);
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
      for (final piece in RangePatientGroup.splitByGroup(text)) {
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
    if (ReferenceRangeReader.expression(s).isReference) return true;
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
        final parsed = ReferenceRangeReader.expression(cl.text);
        if (!parsed.isReference &&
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
          final parsedRight = ReferenceRangeReader.expression(right.text);
          if (parsedRight.hasLimits) {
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
          final parsedLeft = ReferenceRangeReader.expression(left.text);
          if (parsedLeft.hasLimits) {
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
              ReferenceRangeReader.expression(cell.text).isReference)) {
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
            !ReferenceRangeReader.expression(rowAnalyte).isReference) {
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
            for (final piece in ReferenceRangeReader.splitInline(colText)) {
              final pieceText = piece.text.trim();
              if (!ReferenceRangeReader.expression(pieceText).isReference) {
                continue;
              }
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
        final parsed = ReferenceRangeReader.expression(colText);
        if (parsed.isReference) {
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
}
