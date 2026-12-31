import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';

/// A family of printed result words that share an order, such as dipstick
/// grades. [reactivity] and [descriptive] terms have no order.
enum StatusScale { presence, dipstick, quantity, reactivity, descriptive }

/// A printed status result read against the vocabulary.
class StatusReading {
  const StatusReading({
    required this.printed,
    required this.canonical,
    this.ranks = const {},
    this.midpoint,
    this.isInterpretationBand = false,
  });

  final String printed;
  final String canonical;

  /// The term's position on each ordered scale it belongs to.
  final Map<StatusScale, int> ranks;

  /// The middle of a printed count range such as "2-4 /hpf".
  final double? midpoint;

  final bool isInterpretationBand;

  bool get isOrdered => ranks.isNotEmpty;
  bool get isCountRange => midpoint != null;

  /// Neither a healthy nor an abnormal answer, so never an expected value.
  bool get isInconclusive =>
      const {'Borderline', 'Indeterminate', 'Equivocal'}.contains(canonical);
}

class _Term {
  const _Term(
    this.canonical,
    this.synonyms, [
    this.ranks = const {},
    this.isInterpretationBand = false,
  ]);

  final String canonical;
  final List<String> synonyms;
  final Map<StatusScale, int> ranks;
  final bool isInterpretationBand;
}

/// The printed status words the app understands, with the scales they sit on.
abstract final class StatusVocabulary {
  static const _terms = <_Term>[
    _Term(
      'Absent',
      [
        'absent',
        'nil',
        'negative',
        'neg',
        '-ve',
        'not detected',
        'not seen',
        'none seen',
        'none',
        'not present',
        'not found',
      ],
      {
        StatusScale.presence: 0,
        StatusScale.dipstick: 0,
        StatusScale.quantity: 0,
      },
    ),
    _Term(
      'Present',
      ['present', 'positive', 'pos', '+ve', 'detected', 'seen'],
      {StatusScale.presence: 1},
    ),
    _Term('Trace', ['trace', 'traces', 'tr'], {StatusScale.dipstick: 1}),
    _Term('1+', ['1+', '+', '+1'], {StatusScale.dipstick: 2}),
    _Term('2+', ['2+', '++', '+2'], {StatusScale.dipstick: 3}),
    _Term('3+', ['3+', '+++', '+3'], {StatusScale.dipstick: 4}),
    _Term('4+', ['4+', '++++', '+4'], {StatusScale.dipstick: 5}),
    _Term('Few', ['few', 'rare'], {StatusScale.quantity: 1}),
    _Term('Occasional', ['occasional', 'occ'], {StatusScale.quantity: 2}),
    _Term('Moderate', ['moderate', 'mod'], {StatusScale.quantity: 3}),
    _Term(
      'Plenty',
      ['plenty', 'many', 'numerous', 'abundant', 'loaded', 'packed'],
      {StatusScale.quantity: 4},
    ),
    _Term('Non-reactive', ['non reactive', 'non-reactive', 'nonreactive']),
    _Term('Reactive', ['reactive']),
    _Term('Normal', ['normal']),
    _Term('Abnormal', ['abnormal']),
    _Term('Borderline', ['borderline'], {}, true),
    _Term('Indeterminate', ['indeterminate']),
    _Term('Equivocal', ['equivocal']),
  ];

  static const _descriptive = <String>{
    'pale yellow',
    'light yellow',
    'yellow',
    'dark yellow',
    'straw',
    'straw yellow',
    'straw coloured',
    'straw colored',
    'amber',
    'red',
    'reddish',
    'brown',
    'brownish',
    'colourless',
    'colorless',
    'clear',
    'slightly turbid',
    'turbid',
    'cloudy',
    'slightly cloudy',
    'hazy',
    'slightly hazy',
    'formed',
    'semi formed',
    'semi-formed',
    'semi solid',
    'soft',
    'watery',
    'loose',
    'hard',
    'mucoid',
    'acidic',
    'alkaline',
  };

  static const _scaleTerms = <StatusScale, List<String>>{
    StatusScale.presence: ['Absent', 'Present'],
    StatusScale.dipstick: ['Nil', 'Trace', '1+', '2+', '3+', '4+'],
    StatusScale.quantity: ['None', 'Few', 'Occasional', 'Moderate', 'Plenty'],
  };

  static const _scalePreference = [
    StatusScale.presence,
    StatusScale.dipstick,
    StatusScale.quantity,
  ];

  static final RegExp _countRange = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(?:-|–|—|to)\s*(\d+(?:\.\d+)?)(?:\s*/\s*[a-z.]+)?$',
    caseSensitive: false,
  );
  static final RegExp _perFieldSuffix = RegExp(
    r'\s*/\s*(?:hpf|lpf|hpf\.|lpf\.)$',
    caseSensitive: false,
  );

  static final Map<String, _Term> _bySynonym = {
    for (final term in _terms)
      for (final synonym in term.synonyms) synonym: term,
  };

  /// Reads [text] as a status or a count range; null for anything else.
  static StatusReading? parse(String text) {
    final printed = text.trim();
    if (printed.isEmpty) return null;
    final range = _countRange.firstMatch(printed);
    if (range != null) {
      final low = double.parse(range.group(1)!);
      final high = double.parse(range.group(2)!);
      if (low > high) return null;
      return StatusReading(
        printed: printed,
        canonical: printed,
        midpoint: (low + high) / 2,
      );
    }
    final key = printed
        .toLowerCase()
        .replaceAll(_perFieldSuffix, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[.]+$'), '')
        .trim();
    final term = _bySynonym[key];
    if (term != null) {
      return StatusReading(
        printed: printed,
        canonical: term.canonical,
        ranks: term.ranks,
        isInterpretationBand: term.isInterpretationBand,
      );
    }
    if (_descriptive.contains(key)) {
      return StatusReading(printed: printed, canonical: _titleCase(key));
    }
    return null;
  }

  /// Whether [text] is a status word, not a number or a count range.
  static bool isStatus(String text, {bool allowInterpretationBands = true}) {
    final reading = parse(text);
    if (reading == null || reading.isCountRange) return false;
    if (!allowInterpretationBands && reading.isInterpretationBand) return false;
    return true;
  }

  static bool isCountRange(String text) => parse(text)?.isCountRange ?? false;

  /// The ordered scale every reading sits on, preferring the coarsest; null
  /// when any reading is unordered or the readings share no scale.
  static StatusScale? sharedScale(Iterable<StatusReading> readings) {
    Set<StatusScale>? shared;
    for (final reading in readings) {
      if (!reading.isOrdered) return null;
      final scales = reading.ranks.keys.toSet();
      shared = shared == null ? scales : shared.intersection(scales);
    }
    if (shared == null || shared.isEmpty) return null;
    return _scalePreference.firstWhere(shared.contains);
  }

  /// The y-axis terms of an ordered scale, indexed by rank.
  static List<String> scaleTerms(StatusScale scale) =>
      _scaleTerms[scale] ?? const [];

  /// The result a healthy person gets for a status test, when the app knows
  /// one: urine chemistry is absent, infection screens are non-reactive.
  static String? expectedStatusFor(String label, Specimen specimen) {
    final key = normalizeMetricLabel(label);
    final table = switch (specimen) {
      Specimen.urine => _urineExpected,
      Specimen.stool => _stoolExpected,
      Specimen.blood || Specimen.unknown => _bloodExpected,
      Specimen.other => const <String, String>{},
    };
    return table[key];
  }

  static const _urineExpected = <String, String>{
    'glucose': 'Absent',
    'sugar': 'Absent',
    'urine sugar': 'Absent',
    'protein': 'Absent',
    'albumin': 'Absent',
    'urine albumin': 'Absent',
    'ketone': 'Absent',
    'ketones': 'Absent',
    'ketone bodies': 'Absent',
    'acetone': 'Absent',
    'bilirubin': 'Absent',
    'bile salts': 'Absent',
    'bile salt': 'Absent',
    'bile pigments': 'Absent',
    'bile pigment': 'Absent',
    'blood': 'Absent',
    'occult blood': 'Absent',
    'nitrite': 'Absent',
    'nitrites': 'Absent',
    'leukocyte esterase': 'Absent',
    'leucocyte esterase': 'Absent',
    'casts': 'Absent',
    'crystals': 'Absent',
    'bacteria': 'Absent',
    'yeast cells': 'Absent',
  };

  static const _stoolExpected = <String, String>{
    'occult blood': 'Absent',
    'ova': 'Absent',
    'cyst': 'Absent',
    'cysts': 'Absent',
    'ova and cyst': 'Absent',
    'ova cyst': 'Absent',
    'parasites': 'Absent',
    'blood': 'Absent',
    'mucus': 'Absent',
  };

  static const _bloodExpected = <String, String>{
    'hbsag': 'Non-reactive',
    'hepatitis b surface antigen': 'Non-reactive',
    'hiv': 'Non-reactive',
    'hiv 1 2': 'Non-reactive',
    'hiv i ii': 'Non-reactive',
    'anti hcv': 'Non-reactive',
    'hcv': 'Non-reactive',
    'vdrl': 'Non-reactive',
    'rpr': 'Non-reactive',
  };

  static String _titleCase(String text) => text.replaceAllMapped(
    RegExp(r'[a-z]+'),
    (m) => m.group(0)![0].toUpperCase() + m.group(0)!.substring(1),
  );
}
