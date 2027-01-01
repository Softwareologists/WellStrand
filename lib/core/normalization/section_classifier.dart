import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';

/// One kind of report section. A printed line is its heading when it holds one
/// of [titles]. Text already known to be a heading may also hold one of
/// [hints], which are too common to recognize a heading by.
class _Section {
  const _Section(
    this.label, {
    required this.titles,
    this.hints = const [],
    required this.specimen,
    this.panelName,
  });

  final String label;
  final List<String> titles;
  final List<String> hints;
  final Specimen specimen;
  final String? panelName;
}

/// The app's only dictionary of report section headings, such as "URINE
/// ROUTINE" or "CUE", with the specimen and the app panel each one means.
class SectionClassifier {
  const SectionClassifier();

  static const _sections = [
    _Section(
      'Urinalysis',
      titles: [
        'urinalysis',
        'urine routine',
        'urine examination',
        'urine analysis',
        'urine microscopy',
        'urine complete',
      ],
      hints: ['urine', 'cue'],
      specimen: Specimen.urine,
      panelName: 'Urine Analysis',
    ),
    _Section(
      'Stool Analysis',
      titles: [
        'stool routine',
        'stool examination',
        'stool analysis',
        'faecal',
        'fecal',
      ],
      hints: ['stool', 'motion', 'faeces', 'feces'],
      specimen: Specimen.stool,
      panelName: 'Stool Examination',
    ),
    _Section(
      'Serology',
      titles: [
        'serology',
        'immunology',
        'autoimmune',
        'infectious',
        'viral marker',
        'viral markers',
      ],
      hints: ['serological'],
      specimen: Specimen.blood,
      panelName: 'Serology',
    ),
    _Section(
      'CBC',
      titles: [
        'complete blood count',
        'cbc',
        'complete hemogram',
        'hemogram',
        'haemogram',
      ],
      specimen: Specimen.blood,
      panelName: 'Complete Blood Count',
    ),
    _Section(
      'CBC Differential',
      titles: [
        'differential count',
        'differential leucocyte count',
        'differential leukocyte count',
        'differential wbc count',
        'dlc',
      ],
      specimen: Specimen.blood,
      panelName: 'Complete Blood Count',
    ),
    _Section(
      'Hematology',
      titles: [
        'blood count',
        'blood counts',
        'absolute leucocyte count',
        'absolute leukocyte count',
        'absolute wbc count',
        'rbc and platelet',
        'rbc platelet',
        'erythrocyte indices',
        'haematology',
        'hematology',
      ],
      specimen: Specimen.blood,
    ),
    _Section(
      'Lipid Profile',
      titles: [
        'lipid profile',
        'lipid panel',
        'lipid screen',
        'lipid',
        'lipids',
      ],
      specimen: Specimen.blood,
      panelName: 'Lipid Profile',
    ),
    _Section(
      'Liver Function',
      titles: ['liver function', 'hepatic function', 'lft'],
      specimen: Specimen.blood,
      panelName: 'Liver Function',
    ),
    _Section(
      'Renal Function',
      titles: ['kidney function', 'renal function', 'kft', 'rft'],
      specimen: Specimen.blood,
      panelName: 'Kidney Function',
    ),
    _Section(
      'Thyroid Profile',
      titles: ['thyroid profile', 'thyroid function', 'thyroid panel', 'tft'],
      hints: ['thyroid'],
      specimen: Specimen.blood,
      panelName: 'Thyroid Panel',
    ),
    _Section(
      'Diabetes',
      titles: [
        'diabetes',
        'glycemic',
        'glycaemic',
        'blood sugar',
        'glucose profile',
        'glucose panel',
        'hba1c',
      ],
      specimen: Specimen.blood,
    ),
    _Section(
      'Iron Studies',
      titles: ['iron profile', 'iron studies', 'iron panel', 'iron deficiency'],
      specimen: Specimen.blood,
    ),
    _Section(
      'Vitamins',
      titles: [
        'vitamin profile',
        'vitamin panel',
        'vitamin studies',
        'vitamin',
        'vitamins',
      ],
      specimen: Specimen.blood,
    ),
    _Section(
      'Electrolytes',
      titles: ['electrolyte', 'electrolytes'],
      specimen: Specimen.blood,
    ),
    _Section(
      'Cardiac',
      titles: [
        'cardiac marker',
        'cardiac markers',
        'cardiac risk',
        'cardiac profile',
        'cardiac panel',
      ],
      specimen: Specimen.blood,
    ),
    _Section(
      'Coagulation',
      titles: ['coagulation', 'clotting', 'pt inr'],
      specimen: Specimen.blood,
    ),
    _Section(
      'Biochemistry',
      titles: [
        'biochemistry',
        'clinical chemistry',
        'basic metabolic',
        'comprehensive metabolic',
        'metabolic panel',
        'bmp',
        'cmp',
      ],
      specimen: Specimen.blood,
    ),
  ];

  static final RegExp _listSeparatorRegex = RegExp(
    r'[,;&/+]|\band\b|\bwith\b',
    caseSensitive: false,
  );

  static _Section? _find(
    String text,
    List<String> Function(_Section) phrasesOf,
  ) {
    final padded = ' ${normalizeMetricLabel(text)} ';
    for (final section in _sections) {
      if (phrasesOf(section).any((phrase) => padded.contains(' $phrase '))) {
        return section;
      }
    }
    return null;
  }

  static _Section? _sectionOf(String heading) =>
      _find(heading, (section) => [...section.titles, ...section.hints]);

  /// The name of the section that a printed [line] starts, or null when the
  /// line is not a heading. A line that lists sections starts its first one.
  String? headingLabel(String line) {
    for (final part in [...line.split(_listSeparatorRegex), line]) {
      final section = _find(part, (section) => section.titles);
      if (section != null) return section.label;
    }
    return looksLikeHeading(line) ? _sectionOf(line)?.label : null;
  }

  static final RegExp _headingEndRegex = RegExp(
    r'\b(?:exam(?:ination)?|profile|panel|investigations?|studies)\s*:?$',
    caseSensitive: false,
  );

  /// Whether [line] names a section, known to the app or not.
  bool isHeading(String line) =>
      headingLabel(line) != null || _headingEndRegex.hasMatch(line.trim());

  /// Whether the heading [line] starts a section that the app has no entry for,
  /// such as "ALLERGY PROFILE", or any other words when it [isAfterSection] and
  /// so must end that one. A heading of general words only, such as
  /// "Microscopic Examination", is a part of the section above it.
  bool isUnknownSection(String line, {bool isAfterSection = false}) =>
      headingLabel(line) == null &&
      (isAfterSection || _headingEndRegex.hasMatch(line.trim())) &&
      normalizeMetricLabel(line)
          .split(' ')
          .any((word) => !_headingWords.contains(word));

  /// The app panel that the rows under [heading] belong to.
  String? panelOf(String? heading) =>
      heading == null ? null : _sectionOf(heading)?.panelName;

  /// The specimen of the rows under [heading]. A specimen printed in it, as in
  /// "URINE BIOCHEMISTRY", wins over the one its section usually has. A heading
  /// that lists tests of several specimens has none.
  Specimen specimenOfHeading(String heading) {
    final parts = heading.split(_listSeparatorRegex);
    final specimens = <Specimen>{};
    for (final part in parts) {
      final printed = Specimen.printedIn(part);
      final section = _sectionOf(part);
      if (parts.length == 2 &&
          printed != Specimen.unknown &&
          normalizeMetricLabel(part).split(' ').length == 1) {
        return printed;
      }
      specimens.add(
        printed != Specimen.unknown
            ? printed
            : section?.specimen ?? Specimen.unknown,
      );
    }
    specimens.remove(Specimen.unknown);
    return specimens.length == 1 ? specimens.single : Specimen.unknown;
  }

  /// The specimen of one result: the one its test name states, then the one of
  /// its section [heading], then [sampleType], the one printed for the page.
  Specimen specimenOf(
    String testName, {
    String? heading,
    Specimen sampleType = Specimen.unknown,
  }) {
    final named = Specimen.namedIn(testName);
    if (named != Specimen.unknown) return named;
    final ofHeading = heading == null
        ? Specimen.unknown
        : specimenOfHeading(heading);
    return ofHeading != Specimen.unknown ? ofHeading : sampleType;
  }

  static const _headingWords = {
    'examination',
    'exam',
    'routine',
    'analysis',
    'profile',
    'report',
    'test',
    'tests',
    'panel',
    'function',
    'functions',
    'microscopy',
    'microscopic',
    'macroscopic',
    'sediment',
    'deposit',
    'deposits',
    'cells',
    'casts',
    'crystals',
    'others',
    'parameters',
    'indices',
    'differential',
    'physical',
    'chemical',
    'biochemical',
    'complete',
    'full',
    'and',
    'with',
    'of',
    'the',
    'for',
    're',
    'r',
    'e',
    'count',
    'blood',
    'investigation',
    'investigations',
    'immunology',
    'section',
    'department',
    'screening',
  };

  static final Set<String> _phraseWords = {
    for (final section in _sections)
      for (final phrase in [...section.titles, ...section.hints])
        ...phrase.split(' '),
  };

  /// Whether a report line reads as a section heading rather than a result
  /// row or a sentence: a single cell with no digits, made only of section
  /// names and heading words such as "Examination" or "Routine".
  bool looksLikeHeading(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || RegExp(r'[\d|:\t]|\s{2,}').hasMatch(trimmed)) {
      return false;
    }
    final words = normalizeMetricLabel(trimmed).split(' ');
    if (words.length > 6) return false;
    if (words.any(
      (w) => !_headingWords.contains(w) && !_phraseWords.contains(w),
    )) {
      return false;
    }
    return _sectionOf(trimmed) != null;
  }
}
