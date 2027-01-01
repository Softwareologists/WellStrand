/// The kind of sample a lab result was measured in.
///
/// Blood covers serum, plasma and whole blood. [unknown] marks rows whose
/// report gave no section or specimen.
enum Specimen {
  blood('blood', 'Blood'),
  urine('urine', 'Urine'),
  stool('stool', 'Stool'),
  other('other', 'Other'),
  unknown('unknown', 'Unknown');

  const Specimen(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static Specimen fromWire(String? raw) {
    for (final value in Specimen.values) {
      if (value.wireValue == raw) return value;
    }
    return Specimen.unknown;
  }

  /// Reads a specimen stored as its display label or wire value, or named
  /// by another app, as in "Serum" or "Whole blood".
  static Specimen fromLabel(String raw) {
    final lower = raw.trim().toLowerCase();
    for (final value in Specimen.values) {
      if (value.label.toLowerCase() == lower || value.wireValue == lower) {
        return value;
      }
    }
    final printed = printedIn(raw);
    return printed == Specimen.unknown ? Specimen.other : printed;
  }

  /// The specimen a heading or a sample type line prints, as in "EDTA whole
  /// blood" or "Urine (spot)", or [unknown] when it prints none or several.
  static Specimen printedIn(String text) {
    final words = text.toLowerCase().split(RegExp(r'[^a-z]+')).toSet();
    final found = {
      if (words.intersection(_bloodWords).isNotEmpty) Specimen.blood,
      if (words.intersection(_urineWords).isNotEmpty) Specimen.urine,
      if (words.intersection(_stoolWords).isNotEmpty) Specimen.stool,
      if (words.intersection(_otherFluidWords).isNotEmpty) Specimen.other,
    };
    return found.length == 1 ? found.single : Specimen.unknown;
  }

  /// The specimen a test name states itself, as in "Glucose, UA" or "CSF
  /// Protein", or [unknown] when it states none.
  static Specimen namedIn(String testName) {
    final lower = testName.toLowerCase();
    if (_urineMarkRegex.hasMatch(lower)) return Specimen.urine;
    final words = lower.split(RegExp(r'[^a-z]+')).toSet();
    if (words.intersection(_urineNameWords).isNotEmpty) return Specimen.urine;
    if (words.contains('ua') &&
        words.length > 1 &&
        words.intersection(_uricAcidWords).isEmpty) {
      return Specimen.urine;
    }
    if (words.intersection(_stoolWords).isNotEmpty) return Specimen.stool;
    if (words.intersection(_otherFluidWords).isNotEmpty) return Specimen.other;
    if (namesBloodFluid(testName)) return Specimen.blood;
    return Specimen.unknown;
  }

  /// Whether a test name says it was measured in serum or plasma, the fluid
  /// without the blood cells.
  static bool namesBloodFluid(String testName) =>
      _bloodFluidRegex.hasMatch(testName);

  static final _bloodFluidRegex = RegExp(
    r'(?<![a-z])(?:serum|plasma|serpl|plas)(?![a-z])(?!\s+cells?\b)',
    caseSensitive: false,
  );
  static final _urineMarkRegex = RegExp(r'\(u\)|^u[-.] ?[a-z]');
  static const _urineNameWords = {..._urineWords, 'ur', 'urns'};
  static const _uricAcidWords = {'uric', 'serum', 'plasma', 's'};
  static const _otherFluidWords = {
    'csf',
    'cerebrospinal',
    'sweat',
    'saliva',
    'semen',
    'sputum',
    'synovial',
    'pleural',
    'peritoneal',
    'ascitic',
    'dialysate',
  };

  static const _bloodWords = {'serum', 'plasma', 'blood', 'venous', 'edta'};
  static const _urineWords = {'urine', 'urinary', 'urinalysis', 'midstream'};
  static const _stoolWords = {
    'stool',
    'faeces',
    'feces',
    'faecal',
    'fecal',
    'stl',
  };

  /// Maps a LOINC `SYSTEM` axis value to a specimen.
  static Specimen fromLoincSystem(String system) {
    final lower = system.trim().toLowerCase();
    if (lower.isEmpty) return Specimen.unknown;
    const bloodPrefixes = ['ser', 'plas', 'bld', 'rbc', 'wbc', 'plt'];
    if (bloodPrefixes.any(lower.startsWith)) return Specimen.blood;
    if (lower.startsWith('urine')) return Specimen.urine;
    if (lower.startsWith('stool')) return Specimen.stool;
    return Specimen.other;
  }
}
