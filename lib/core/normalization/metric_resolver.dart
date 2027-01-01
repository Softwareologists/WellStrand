import 'package:equatable/equatable.dart';
import 'package:phr/core/normalization/loinc_knowledge_base.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/normalization/metric_catalog.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/utils/result.dart';

/// The matching step that produced a match or a suggestion.
enum MatchTier { rule, overlay, loinc, fuzzy, ai }

/// A metric a printed test name may belong to.
class MatchCandidate extends Equatable {
  const MatchCandidate({
    required this.code,
    required this.name,
    required this.tier,
    this.panelName,
  });

  final String code;
  final String name;
  final String? panelName;
  final MatchTier tier;

  /// The rule source to record when the user accepts this candidate.
  MatchSource get ruleSource => switch (tier) {
    MatchTier.fuzzy => MatchSource.fuzzy,
    MatchTier.ai => MatchSource.ai,
    MatchTier.loinc => MatchSource.loinc,
    MatchTier.rule || MatchTier.overlay => MatchSource.manual,
  };

  @override
  List<Object?> get props => [code, name, panelName, tier];
}

sealed class MatchOutcome {
  const MatchOutcome();
}

final class MatchedOutcome extends MatchOutcome {
  const MatchedOutcome(this.candidate);

  final MatchCandidate candidate;
}

/// Suggestions the user must accept. [candidates] are the first
/// [MetricResolver.maxSuggestions] of [pool], every candidate the tier found
/// up to [MetricResolver.maxRanked], in resolver order.
final class SuggestedOutcome extends MatchOutcome {
  const SuggestedOutcome(this.candidates, {List<MatchCandidate>? pool})
    : pool = pool ?? candidates;

  final List<MatchCandidate> candidates;
  final List<MatchCandidate> pool;
}

/// A confident match the import applies without asking. [candidates] lists
/// the applied pick first, then the alternatives the user may change to.
/// [pool] holds every candidate the tier found, up to
/// [MetricResolver.maxRanked], in resolver order.
final class AutoMatchedOutcome extends MatchOutcome {
  const AutoMatchedOutcome(this.candidates, {List<MatchCandidate>? pool})
    : pool = pool ?? candidates;

  final List<MatchCandidate> candidates;
  final List<MatchCandidate> pool;

  MatchCandidate get candidate => candidates.first;
}

final class NoMatchOutcome extends MatchOutcome {
  const NoMatchOutcome({this.keptSeparate = false});

  /// True when a user rule keeps this name apart; no tier may suggest.
  final bool keptSeparate;
}

/// Finds the metric a printed test name belongs to, trying the user's rules,
/// the curated catalog, exact LOINC names and then similar names.
///
/// Rules, the catalog and a single exact LOINC term match outright. Several
/// exact LOINC terms, or one similar name clearly ahead of the rest, match
/// automatically with the others as alternatives. Other similar names come
/// back as suggestions the user must accept.
class MetricResolver {
  MetricResolver({required this.normalizer, this.knowledgeBase});

  final MetricNormalizer normalizer;
  final LoincKnowledgeBase? knowledgeBase;

  static const double fuzzyThreshold = 0.5;
  static const int maxSuggestions = 3;

  /// The most candidates a tier hands to the AI to rank.
  static const int maxRanked = 15;

  /// The lowest similarity at which the top similar name is applied
  /// automatically.
  static const double autoMatchThreshold = 0.9;

  /// How far the top similar name must lead the second to be applied
  /// automatically.
  static const double autoMatchMargin = 0.1;

  static const _stopTokens = loincIndexStopTokens;
  static const _bloodPrefixes = {'s', 'sr', 'serum', 'plasma', 'blood', 'b'};
  static const _bloodSuffixes = {
    'serum',
    'plasma',
    'serpl',
    'edta',
    'fluoride',
    'naf',
  };
  static const _urineWords = {'urine', 'urinary', 'spot'};
  static const _trailingNoise = {'level', 'levels', 'test', 'value'};
  static final _bloodAfterNameRegex = RegExp(
    r'(?<=\S)\s*[,(\-–—]\s*(?:(?:whole|venous|capillary|edta|fluoride|naf)\s+)*blood\b(?=\W*(?:edta\W*)?$)',
    caseSensitive: false,
  );
  static final _dottedAcronymRegex = RegExp(r'\b(?:[a-z]\.){2,}[a-z]?\b');
  static const _abbreviations = {'vit': 'vitamin'};

  MatchOutcome resolve({
    required String label,
    Specimen specimen = Specimen.unknown,
    String? unit,
    bool isStatus = false,
  }) {
    final rule = normalizer.matchRules.lookup(label, specimen);
    specimen = specimenFromLabel(label, specimen);
    if (rule != null) {
      final target = rule.targetCode;
      if (rule.decision == MatchDecision.separate || target == null) {
        return const NoMatchOutcome(keptSeparate: true);
      }
      final def = normalizer.definitionForCode(target);
      return MatchedOutcome(
        MatchCandidate(
          code: target,
          name: rule.targetName ?? def?.canonicalName ?? target,
          panelName: def?.panelName,
          tier: MatchTier.rule,
        ),
      );
    }

    final cleaned = cleanLabel(label, specimen);
    final overlay =
        normalizer.resolveMetric(label, specimen: specimen) ??
        (cleaned.isEmpty
            ? null
            : normalizer.resolveMetric(cleaned, specimen: specimen));
    if (overlay != null && !contradictsWholeBlood(label, overlay.loincCode)) {
      return MatchedOutcome(_fromDefinition(overlay, MatchTier.overlay));
    }

    final kb = knowledgeBase;
    if (kb != null && !kb.isEmpty) {
      final exact = <String, LoincTerm>{
        for (final term in [
          ...kb.exactMatches(label),
          if (cleaned.isNotEmpty) ...kb.exactMatches(cleaned),
        ])
          if (_fits(term, label, specimen, unit, isStatus)) term.code: term,
      }.values.toList()..sort(_byRank);
      if (exact.length == 1) {
        return MatchedOutcome(_fromTerm(exact.single, MatchTier.loinc));
      }
      if (exact.length > 1) {
        final pool = [
          for (final term in exact.take(maxRanked))
            _fromTerm(term, MatchTier.loinc),
        ];
        final candidates = pool.take(maxSuggestions).toList();
        return exact.first.commonTestRank > 0
            ? AutoMatchedOutcome(candidates, pool: pool)
            : SuggestedOutcome(candidates, pool: pool);
      }
    }

    final fuzzy = _fuzzy(label, cleaned, specimen, unit, isStatus);
    if (fuzzy.isEmpty) return const NoMatchOutcome();
    final pool = [for (final s in fuzzy) s.$3];
    final candidates = pool.take(maxSuggestions).toList();
    final top = fuzzy.first.$1;
    final lead = fuzzy.length == 1 ? top : top - fuzzy[1].$1;
    if (top >= autoMatchThreshold && lead >= autoMatchMargin - _epsilon) {
      return AutoMatchedOutcome(candidates, pool: pool);
    }
    return SuggestedOutcome(candidates, pool: pool);
  }

  /// Candidates sharing any meaningful word with [label], most common first,
  /// for the AI tier to choose from.
  List<MatchCandidate> aiCandidates({
    required String label,
    Specimen specimen = Specimen.unknown,
    String? unit,
    bool isStatus = false,
    int limit = 15,
  }) {
    specimen = specimenFromLabel(label, specimen);
    final tokens = _tokens(cleanLabel(label, specimen));
    if (tokens.isEmpty) return const [];
    final byCode = <String, MatchCandidate>{};
    for (final def in normalizer.definitions) {
      if (isStatus ||
          !MetricNormalizer.matchesSpecimen(def, specimen) ||
          contradictsWholeBlood(label, def.loincCode)) {
        continue;
      }
      final names = [def.canonicalName, ...def.aliases];
      if (names.any((n) => _tokens(n).intersection(tokens).isNotEmpty)) {
        byCode[def.loincCode] = _fromDefinition(def, MatchTier.ai);
      }
    }
    final kb = knowledgeBase;
    if (kb != null && !kb.isEmpty) {
      final terms = <String, LoincTerm>{
        for (final token in tokens)
          for (final term in kb.termsForToken(token))
            if (_fits(term, label, specimen, unit, isStatus)) term.code: term,
      }.values.toList()..sort(_byRank);
      for (final term in terms) {
        if (byCode.length >= limit) break;
        byCode.putIfAbsent(term.code, () => _fromTerm(term, MatchTier.ai));
      }
    }
    return byCode.values.take(limit).toList();
  }

  /// The specimen a label names itself, as in "Urine Glucose", when the
  /// report section gave none.
  static Specimen specimenFromLabel(String label, Specimen specimen) {
    if (specimen != Specimen.unknown) return specimen;
    return Specimen.namedIn(label);
  }

  /// The label without the specimen printed on either side of it, with regional
  /// spellings and filler words removed, as in "S. Haemoglobin level" and
  /// "Haemoglobin, EDTA blood" to "hemoglobin".
  static String cleanLabel(String label, Specimen specimen) {
    final bloodLike =
        specimen == Specimen.blood || specimen == Specimen.unknown;
    final text = normalizeMetricLabel(
      (bloodLike ? label.replaceFirst(_bloodAfterNameRegex, '') : label)
          .toLowerCase()
          .replaceAllMapped(
            _dottedAcronymRegex,
            (m) => m[0]!.replaceAll('.', ''),
          ),
    );
    final words = [
      for (final word
          in text
              .replaceAll('haemo', 'hemo')
              .replaceAll('haema', 'hema')
              .replaceAll('leuco', 'leuko')
              .replaceAll('oe', 'e')
              .replaceAll('ae', 'e')
              .split(' '))
        if (word.isNotEmpty) _abbreviations[word] ?? word,
    ];
    final (before, after) = bloodLike
        ? (_bloodPrefixes, _bloodSuffixes)
        : specimen == Specimen.urine
        ? (_urineWords, _urineWords)
        : (const <String>{}, const <String>{});
    while (words.length > 1 && before.contains(words.first)) {
      words.removeAt(0);
    }
    while (words.length > 1 &&
        (_trailingNoise.contains(words.last) || after.contains(words.last))) {
      words.removeLast();
    }
    return words.join(' ');
  }

  /// Whether [label] names serum or plasma while [code] is measured in whole
  /// blood. "Hemoglobin, Plasma" is free hemoglobin, another test than
  /// "Hemoglobin".
  static bool contradictsWholeBlood(String label, String code) =>
      _wholeBloodCodes.contains(code) && Specimen.namesBloodFluid(label);

  static final Set<String> _wholeBloodCodes = {
    for (final definition in MetricCatalog.builtIn)
      if (definition.panelName == 'Complete Blood Count') definition.loincCode,
  };

  /// Similar names with their scores from the catalog and LOINC, best
  /// first. The profile's own tests are never candidates.
  List<(double, int, MatchCandidate)> _fuzzy(
    String label,
    String cleaned,
    Specimen specimen,
    String? unit,
    bool isStatus,
  ) {
    final tokens = _tokens(cleaned);
    if (tokens.isEmpty) return const [];
    final scored = <(double, int, MatchCandidate)>[];
    final seen = <String>{};
    void consider(double score, int rank, MatchCandidate candidate) {
      if (score < fuzzyThreshold || !seen.add(candidate.code)) return;
      scored.add((score, rank, candidate));
    }

    for (final def in normalizer.definitions) {
      if (isStatus ||
          !MetricNormalizer.matchesSpecimen(def, specimen) ||
          contradictsWholeBlood(label, def.loincCode)) {
        continue;
      }
      final best = [
        def.canonicalName,
        ...def.aliases,
      ].map((n) => _similarity(tokens, n, specimen)).fold(0.0, _max);
      consider(best, 0, _fromDefinition(def, MatchTier.fuzzy));
    }
    final kb = knowledgeBase;
    if (kb != null && !kb.isEmpty) {
      final terms = <String, LoincTerm>{
        for (final token in tokens)
          for (final term in kb.termsForToken(token)) term.code: term,
      };
      for (final term in terms.values) {
        if (!_fits(term, label, specimen, unit, isStatus)) continue;
        consider(
          _termSimilarity(tokens, term, specimen),
          term.commonTestRank,
          _fromTerm(term, MatchTier.fuzzy),
        );
      }
    }
    scored.sort((a, b) {
      final byScore = b.$1.compareTo(a.$1);
      if (byScore != 0) return byScore;
      return _rankOrder(a.$2).compareTo(_rankOrder(b.$2));
    });
    return scored.take(maxRanked).toList();
  }

  static const _epsilon = 1e-9;

  static double _max(double a, double b) => a > b ? a : b;

  static int _rankOrder(int rank) => rank <= 0 ? 1 << 30 : rank;

  static int _byRank(LoincTerm a, LoincTerm b) =>
      _rankOrder(a.commonTestRank).compareTo(_rankOrder(b.commonTestRank));

  static double _similarity(Set<String> tokens, String name, Specimen s) {
    final other = _tokens(cleanLabel(name, s));
    if (other.isEmpty) return 0;
    final shared = tokens.intersection(other).length;
    if (shared == 0) return 0;
    return shared / tokens.union(other).length;
  }

  /// How closely [tokens] match the best of [term]'s names. The words of a
  /// multi-word LOINC synonym that the printed name contains whole, such as
  /// "Post prandial", count as shared.
  static double _termSimilarity(
    Set<String> tokens,
    LoincTerm term,
    Specimen specimen,
  ) {
    final phrases = <String>{
      for (final related in term.relatedNames)
        if (_tokens(related) case final words
            when words.length > 1 && tokens.containsAll(words))
          ...words,
    };
    var best = 0.0;
    for (final name in [term.component, term.shortName, term.longCommonName]) {
      final other = _tokens(cleanLabel(name, specimen));
      if (other.isEmpty) continue;
      final shared = tokens.intersection(other.union(phrases)).length;
      if (shared == 0) continue;
      best = _max(best, shared / tokens.union(other).length);
    }
    return best;
  }

  static Set<String> _tokens(String text) => {
    for (final word in normalizeMetricLabel(text).split(' '))
      if (word.isNotEmpty && !_stopTokens.contains(word)) word,
  };

  bool _fits(
    LoincTerm term,
    String label,
    Specimen specimen,
    String? unit,
    bool isStatus,
  ) {
    if (_isWholeBlood(term) && Specimen.namesBloodFluid(label)) return false;
    final effective = MatchRule.ruleSpecimen(specimen);
    if (MatchRule.ruleSpecimen(term.specimen) != effective) return false;
    final kind = term.valueKind;
    if (isStatus) {
      if (kind != LoincValueKind.graded && kind != LoincValueKind.status) {
        return false;
      }
    } else if (kind != LoincValueKind.numeric) {
      return false;
    }
    final printedUnit = unit?.trim() ?? '';
    if (isStatus || printedUnit.isEmpty || term.exampleUcumUnits.isEmpty) {
      return true;
    }
    return term.exampleUcumUnits.any(
      (example) =>
          normalizer.convertUnits(value: 1, from: printedUnit, to: example)
              is Success<double>,
    );
  }

  static bool _isWholeBlood(LoincTerm term) =>
      term.system.startsWith('Bld') || term.system == 'RBC';

  MatchCandidate _fromDefinition(MetricDefinition def, MatchTier tier) =>
      MatchCandidate(
        code: def.loincCode,
        name: def.canonicalName,
        panelName: def.panelName,
        tier: tier,
      );

  MatchCandidate _fromTerm(LoincTerm term, MatchTier tier) {
    final def = normalizer.definitionForCode(term.code);
    if (def != null) return _fromDefinition(def, tier);
    return MatchCandidate(
      code: term.code,
      name: term.longCommonName.isNotEmpty
          ? term.longCommonName
          : term.shortName,
      tier: tier,
    );
  }
}
