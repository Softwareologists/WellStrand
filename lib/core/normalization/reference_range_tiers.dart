import 'dart:math';

import 'package:phr/core/normalization/reference_range_groups.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';

enum _TierKind { favourable, belowNormal, aboveNormal }

typedef _Tier = ({
  _TierKind kind,
  double? low,
  double? high,
  int decimals,
  String text,
});

/// Reads reference blocks made of labelled tiers, such as
/// "Deficiency: < 20 Insufficiency: 20 - 30 Sufficiency: 30 - 100".
abstract final class ReferenceRangeTiers {
  static const _label =
      r'(?:near(?:\s+or\s+above)?\s+optimal|above\s+optimal|very\s+high|'
      r'very\s+low|borderline(?:\s+(?:high|low))?|high|low|average|moderate|'
      r'desirable|optimal|normal|abnormal|acceptable|elevated|deficiency|'
      r'deficient|insufficiency|insufficient|sufficiency|sufficient|toxicity|'
      r'critical)(?:\s+risk)?(?![a-z])';
  static final _tierLabelRegex = RegExp(
    '(?<![a-z/\\-])$_label(?:\\s*/\\s*$_label)*',
    caseSensitive: false,
  );
  static final _favourableRegex = RegExp(
    r'^(?:desirable|optimal|normal|acceptable|sufficien|low\s+risk)',
    caseSensitive: false,
  );
  static final _belowNormalRegex = RegExp(
    r'^(?:very\s+low|low|borderline\s+low|deficien|insufficien)',
    caseSensitive: false,
  );
  static final _unitRegex = RegExp(
    r'%|[a-zµμ]+(?:\s*/\s*[a-z0-9µμ.]+)+',
    caseSensitive: false,
  );
  static final _rangeWordRegex = RegExp(
    r'\b(?:up\s*to|below|above|under|over|less|greater|more|than|or|and|'
    r'equal|to|higher|lower)\b',
    caseSensitive: false,
  );
  static final _numberRegex = RegExp(r'\d+(?:,\d{3})*(?:\.(\d+))?');
  static const _maxLinesBelow = 10;

  static String withoutLabels(String text) =>
      text.replaceAll(_tierLabelRegex, ' ');

  /// Whether [text] is the title of one tier, such as "High Risk".
  static bool isLabel(String text) =>
      _tierLabelRegex.matchAsPrefix(text.trim())?.end == text.trim().length;

  /// Whether [text] is the title of a tier that is normal, such as "Optimal".
  static bool isFavourableLabel(String text) =>
      isLabel(text) && _favourableRegex.hasMatch(text.trim());

  /// The normal range of a block that starts with a tier label, or null when
  /// [text] is any other kind of reference. Adjacent favourable tiers together
  /// form the range. When only abnormal tiers are printed, the range is the
  /// gap between them, and a block that leaves no gap has no range.
  static PickedRange? read(String text) {
    final block = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final labels = _tierLabelRegex.allMatches(block).toList();
    if (labels.isEmpty ||
        labels.first.start != 0 ||
        RangePatientGroup.isNamedIn(block)) {
      return null;
    }

    final tiers = <_Tier>[];
    for (final (i, label) in labels.indexed) {
      final end = i + 1 < labels.length ? labels[i + 1].start : block.length;
      final tier = _parseTier(label.group(0)!, block.substring(label.end, end));
      if (tier == null) return null;
      tiers.add(tier);
    }
    if (_isFlaggedRange(tiers, block)) return null;

    final favourable = tiers
        .where((t) => t.kind == _TierKind.favourable)
        .toList();
    return favourable.isEmpty
        ? _gapBetween(tiers, block)
        : _mergeAdjacent(favourable);
  }

  /// Whether [block] is a whole range after a printed flag, as in
  /// "High 3.5 - 5.1", and not the band of a tier.
  static bool _isFlaggedRange(List<_Tier> tiers, String block) =>
      tiers.length == 1 &&
      tiers.single.kind != _TierKind.favourable &&
      tiers.single.low != null &&
      tiers.single.high != null &&
      !block.contains(':');

  static PickedRange? readClauses(List<RefClause> clauses) {
    final pieces = <String>[];
    for (final clause in clauses) {
      final context = clause.context.trim();
      if (context.isEmpty) {
        pieces.add(clause.text);
        continue;
      }
      if (_tierLabelRegex.matchAsPrefix(context)?.end != context.length) {
        return null;
      }
      pieces.add(
        _tierLabelRegex.matchAsPrefix(clause.text.trim()) == null
            ? '$context ${clause.text}'
            : clause.text,
      );
    }
    return read(pieces.join(' '));
  }

  /// The range of the tiers that start in [firstTier], the reference printed on
  /// the row at [rowIndex], and continue on the lines under it. [consumed]
  /// counts those lines.
  static ({PickedRange range, int consumed})? readWithLinesBelow(
    String firstTier,
    List<String> lines,
    int rowIndex,
  ) {
    ({PickedRange range, int consumed})? best;
    var block = firstTier;
    final end = min(lines.length, rowIndex + 1 + _maxLinesBelow);
    for (var i = rowIndex + 1; i < end; i++) {
      block = '$block ${lines[i].trim()}';
      final range = read(block);
      if (range != null) best = (range: range, consumed: i - rowIndex);
    }
    return best;
  }

  static _Tier? _parseTier(String label, String expression) {
    final withoutUnits = expression.replaceAll(_unitRegex, ' ');
    final leftover = withoutUnits.replaceAll(_rangeWordRegex, ' ');
    final numbers = _numberRegex.allMatches(withoutUnits).toList();
    if (RegExp('[a-zA-Z]').hasMatch(leftover) ||
        numbers.isEmpty ||
        numbers.length > 2) {
      return null;
    }
    final range = ReferenceRangeReader.expression(
      withoutUnits.replaceFirst(RegExp(r'^\s*[:\-–]'), ''),
    );
    if (!range.hasLimits) return null;
    return (
      kind: _favourableRegex.hasMatch(label)
          ? _TierKind.favourable
          : _belowNormalRegex.hasMatch(label) || range.low == null
          ? _TierKind.belowNormal
          : _TierKind.aboveNormal,
      low: range.low,
      high: range.high,
      decimals: numbers.map((n) => n.group(1)?.length ?? 0).reduce(max),
      text: '$label$expression'.trim(),
    );
  }

  static PickedRange? _mergeAdjacent(List<_Tier> tiers) {
    final sorted = [...tiers]
      ..sort(
        (a, b) => (a.low ?? double.negativeInfinity).compareTo(
          b.low ?? double.negativeInfinity,
        ),
      );
    var merged = sorted.first;
    for (final next in sorted.skip(1)) {
      final step = pow(10, -max(merged.decimals, next.decimals)) + 1e-9;
      final high = merged.high;
      if (high != null && next.low != null && next.low! - high > step) {
        return null;
      }
      merged = (
        kind: merged.kind,
        low: merged.low,
        high: high == null || next.high == null ? null : max(high, next.high!),
        decimals: max(merged.decimals, next.decimals),
        text: merged.text,
      );
    }
    return (
      low: merged.low,
      high: merged.high,
      rawText: tiers.map((t) => t.text).join('; '),
      isAmbiguous: false,
    );
  }

  static PickedRange _gapBetween(List<_Tier> tiers, String block) {
    double? low;
    double? high;
    for (final tier in tiers) {
      if (tier.kind == _TierKind.belowNormal) {
        final bound = tier.high;
        if (bound != null) low = max(low ?? bound, bound);
      } else {
        final bound = tier.low;
        if (bound != null) high = min(high ?? bound, bound);
      }
    }
    final hasGap =
        (low != null || high != null) &&
        (low == null || high == null || low < high);
    return (
      low: hasGap ? low : null,
      high: hasGap ? high : null,
      rawText: block,
      isAmbiguous: !hasGap,
    );
  }
}
