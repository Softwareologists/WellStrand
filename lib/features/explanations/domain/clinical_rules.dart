enum TriageTier { critical, actionable, nonActionableSide, normal, unknown }

enum CriticalSide { high, low }

enum BoundKind { exact, lt, lte, gt, gte }

enum ClinicalPolarity { highOnly, lowOnly, twoSided }

enum RangeKind { none, pair, upper, lower }

typedef NumericBound = ({double? value, BoundKind boundKind});
typedef RawParsedRange = ({
  RangeKind kind,
  double? low,
  double? high,
  bool inclusive,
  String unit,
});
typedef TriageDetail = ({TriageTier tier, CriticalSide? criticalSide});
typedef CanonicalConversion = ({double value, bool compatible});

final RegExp _numBoundRe = RegExp(
  r'^\s*(<=|>=|[<>≤≥])?\s*([-+]?\d+(?:,\d{3})*(?:\.\d+)?)\s*%?\s*$',
);
const String _numTokenPart = r'[-+]?\d+(?:,\d{3})*(?:\.\d+)?';
const String _rangeTail = r'(?:%(?:\s+.*)?|\s+.*)?';
final RegExp _rangePairRe = RegExp(
  '^\\s*($_numTokenPart)\\s*(?:[-–—]|to)\\s*($_numTokenPart)$_rangeTail\$',
  caseSensitive: false,
);
final RegExp _rangeUpperRe = RegExp(
  '^\\s*(<=|≤|<)\\s*($_numTokenPart)$_rangeTail\$',
);
final RegExp _rangeLowerRe = RegExp(
  '^\\s*(>=|≥|>)\\s*($_numTokenPart)$_rangeTail\$',
);

/// Consensus CAP/CLIA critical ("panic") value bounds in conventional units.
/// Each entry maps canonical LOINC code -> (lowCritical, highCritical).
const Map<String, (double?, double?)> criticalThresholds = {
  '2345-7': (50.0, 400.0),
  '2339-0': (50.0, 400.0),
  '1558-6': (50.0, 400.0),
  '41653-7': (50.0, 400.0),
  '718-7': (7.0, 20.0),
  '20509-6': (7.0, 20.0),
  '4544-3': (20.0, 60.0),
  '6690-2': (2.0, 30.0),
  '26464-8': (2.0, 30.0),
  '777-3': (50.0, 1000.0),
  '26515-7': (50.0, 1000.0),
  '33914-3': (15.0, null),
  '98979-8': (15.0, null),
  '62238-1': (15.0, null),
  '48643-1': (15.0, null),
  '48642-3': (15.0, null),
  '2160-0': (null, 5.0),
  '38483-4': (null, 5.0),
  '3094-0': (null, 100.0),
  '1742-6': (null, 1000.0),
  '1743-4': (null, 1000.0),
  '1744-2': (null, 1000.0),
  '1920-8': (null, 1000.0),
  '30239-8': (null, 1000.0),
  '1975-2': (null, 12.0),
  '2823-3': (2.8, 6.0),
  '6298-4': (2.8, 6.0),
  '2951-2': (120.0, 160.0),
  '2947-0': (120.0, 160.0),
  '2075-0': (80.0, 120.0),
  '2028-9': (10.0, 40.0),
  '17861-6': (6.0, 13.0),
  '19123-9': (1.0, 4.7),
  '6301-6': (null, 5.0),
  '34714-6': (null, 5.0),
  '2524-7': (null, 4.0),
  '32693-4': (null, 4.0),
  '2571-8': (null, 1000.0),
  '3016-3': (null, 50.0),
  '3024-7': (0.3, 4.0),
  '10839-9': (null, 0.4),
  '30934-4': (null, 400.0),
  '3040-3': (null, 600.0),
};

const Map<String, (double?, double?)> criticalNameFallbacks = {
  'fasting glucose': (50.0, 400.0),
  'glucose': (50.0, 400.0),
  'hemoglobin': (7.0, 20.0),
  'hematocrit': (20.0, 60.0),
  'white blood cell count': (2.0, 30.0),
  'wbc': (2.0, 30.0),
  'platelet count': (50.0, 1000.0),
  'platelets': (50.0, 1000.0),
  'egfr': (15.0, null),
  'creatinine': (null, 5.0),
  'bun': (null, 100.0),
  'blood urea nitrogen': (null, 100.0),
  'alt': (null, 1000.0),
  'ast': (null, 1000.0),
  'total bilirubin': (null, 12.0),
  'potassium': (2.8, 6.0),
  'sodium': (120.0, 160.0),
  'chloride': (80.0, 120.0),
  'co2': (10.0, 40.0),
  'bicarbonate': (10.0, 40.0),
  'calcium': (6.0, 13.0),
  'magnesium': (1.0, 4.7),
  'inr': (null, 5.0),
  'lactate': (null, 4.0),
  'lactic acid': (null, 4.0),
  'triglycerides': (null, 1000.0),
  'tsh': (null, 50.0),
  'free t4': (0.3, 4.0),
  'troponin': (null, 0.4),
  'troponin i': (null, 0.4),
  'bnp': (null, 400.0),
  'lipase': (null, 600.0),
};

const Map<String, double> _wbcConv = {
  '10*3/ul': 1.0,
  '103/ul': 1.0,
  '10e3/ul': 1.0,
  '10x3/ul': 1.0,
  '10*3/mm3': 1.0,
  '103/mm3': 1.0,
  '10e3/mm3': 1.0,
  '10x3/mm3': 1.0,
  '10*9/l': 1.0,
  '109/l': 1.0,
  '10e9/l': 1.0,
  '10x9/l': 1.0,
  'k/ul': 1.0,
  'k/mm3': 1.0,
  'thou/ul': 1.0,
  'thou/mm3': 1.0,
  '/ul': 0.001,
  'cells/ul': 0.001,
  '/mm3': 0.001,
  '/cumm': 0.001,
};
const Map<String, double> _hgbConv = {
  'g/dl': 1.0,
  'g/l': 0.1,
  'mmol/l': 1.6114,
};
const Map<String, double> _hctConv = {'%': 1.0, 'l/l': 100.0};
const Map<String, double> _glcConv = {'mg/dl': 1.0, 'mmol/l': 18.0182};
const Map<String, double> _egfrConv = {'ml/min': 1.0, 'ml/min/1.73m2': 1.0};
const Map<String, double> _creatConv = {'mg/dl': 1.0, 'umol/l': 1.0 / 88.4};
const Map<String, double> _bunConv = {'mg/dl': 1.0, 'mmol/l': 2.801};
const Map<String, double> _electrolyteConv = {'mmol/l': 1.0, 'meq/l': 1.0};
const Map<String, double> _caConv = {'mg/dl': 1.0, 'mmol/l': 4.008};
const Map<String, double> _mgConv = {'mg/dl': 1.0, 'mmol/l': 2.4305};
const Map<String, double> _inrConv = {'ratio': 1.0, 'inr': 1.0, '1': 1.0};
const Map<String, double> _lactateConv = {'mmol/l': 1.0, 'mg/dl': 1.0 / 9.008};
const Map<String, double> _tgConv = {'mg/dl': 1.0, 'mmol/l': 88.57};
const Map<String, double> _cholConv = {'mg/dl': 1.0, 'mmol/l': 38.67};
const Map<String, double> _tshConv = {
  'miu/l': 1.0,
  'uiu/ml': 1.0,
  'mu/l': 1.0,
  'uu/ml': 1.0,
};
const Map<String, double> _ft4Conv = {'ng/dl': 1.0, 'pmol/l': 1.0 / 12.87};
const Map<String, double> _enzymeUConv = {'u/l': 1.0, 'iu/l': 1.0};
const Map<String, double> _biliConv = {'mg/dl': 1.0, 'umol/l': 1.0 / 17.1};
const Map<String, double> _tropConv = {
  'ng/ml': 1.0,
  'ug/l': 1.0,
  'ng/l': 0.001,
  'pg/ml': 0.001,
};
const Map<String, double> _bnpConv = {'pg/ml': 1.0, 'ng/l': 1.0};
const Map<String, double> _hba1cConv = {'%': 1.0};

const Map<String, Map<String, double>> _unitConvertersByCode = {
  '2345-7': _glcConv,
  '2339-0': _glcConv,
  '1558-6': _glcConv,
  '41653-7': _glcConv,
  '718-7': _hgbConv,
  '20509-6': _hgbConv,
  '4544-3': _hctConv,
  '6690-2': _wbcConv,
  '26464-8': _wbcConv,
  '777-3': _wbcConv,
  '26515-7': _wbcConv,
  '33914-3': _egfrConv,
  '98979-8': _egfrConv,
  '62238-1': _egfrConv,
  '48643-1': _egfrConv,
  '48642-3': _egfrConv,
  '2160-0': _creatConv,
  '38483-4': _creatConv,
  '3094-0': _bunConv,
  '1742-6': _enzymeUConv,
  '1743-4': _enzymeUConv,
  '1744-2': _enzymeUConv,
  '1920-8': _enzymeUConv,
  '30239-8': _enzymeUConv,
  '6768-6': _enzymeUConv,
  '3040-3': _enzymeUConv,
  '1975-2': _biliConv,
  '1968-7': _biliConv,
  '2823-3': _electrolyteConv,
  '6298-4': _electrolyteConv,
  '2951-2': _electrolyteConv,
  '2947-0': _electrolyteConv,
  '2075-0': _electrolyteConv,
  '2028-9': _electrolyteConv,
  '17861-6': _caConv,
  '19123-9': _mgConv,
  '6301-6': _inrConv,
  '34714-6': _inrConv,
  '2524-7': _lactateConv,
  '32693-4': _lactateConv,
  '2571-8': _tgConv,
  '2093-3': _cholConv,
  '13457-7': _cholConv,
  '2089-1': _cholConv,
  '2085-9': _cholConv,
  '43396-1': _cholConv,
  '4548-4': _hba1cConv,
  '17856-6': _hba1cConv,
  '3016-3': _tshConv,
  '3024-7': _ft4Conv,
  '10839-9': _tropConv,
  '30934-4': _bnpConv,
};

const Map<String, String> _nameToConvCode = {
  'fasting glucose': '2345-7',
  'glucose': '2339-0',
  'hemoglobin': '718-7',
  'hematocrit': '4544-3',
  'white blood cell count': '6690-2',
  'wbc': '6690-2',
  'platelet count': '777-3',
  'platelets': '777-3',
  'egfr': '33914-3',
  'creatinine': '2160-0',
  'bun': '3094-0',
  'blood urea nitrogen': '3094-0',
  'alt': '1742-6',
  'ast': '1920-8',
  'alp': '6768-6',
  'alkaline phosphatase': '6768-6',
  'lipase': '3040-3',
  'total bilirubin': '1975-2',
  'direct bilirubin': '1968-7',
  'potassium': '2823-3',
  'sodium': '2951-2',
  'chloride': '2075-0',
  'co2': '2028-9',
  'bicarbonate': '2028-9',
  'calcium': '17861-6',
  'magnesium': '19123-9',
  'inr': '6301-6',
  'lactate': '2524-7',
  'lactic acid': '2524-7',
  'triglycerides': '2571-8',
  'total cholesterol': '2093-3',
  'ldl cholesterol': '13457-7',
  'ldl': '13457-7',
  'hdl cholesterol': '2085-9',
  'hdl': '2085-9',
  'non-hdl cholesterol': '43396-1',
  'hemoglobin a1c': '4548-4',
  'hba1c': '4548-4',
  'tsh': '3016-3',
  'free t4': '3024-7',
  'troponin': '10839-9',
  'troponin i': '10839-9',
  'bnp': '30934-4',
};

const Set<String> highOnlyConcernCodes = {
  '2160-0',
  '38483-4',
  '3094-0',
  '13457-7',
  '2089-1',
  '2571-8',
  '2093-3',
  '43396-1',
  '9830-1',
  '1742-6',
  '1743-4',
  '1744-2',
  '1920-8',
  '30239-8',
  '1975-2',
  '1968-7',
  '3084-1',
  '1988-5',
  '30522-7',
  '4537-7',
  '2524-7',
  '32693-4',
  '10839-9',
  '30934-4',
  '3040-3',
};

const Set<String> highOnlyConcernNames = {
  'creatinine',
  'bun',
  'blood urea nitrogen',
  'ldl cholesterol',
  'triglycerides',
  'total cholesterol',
  'non-hdl cholesterol',
  'total cholesterol/hdl ratio',
  'ldl/hdl ratio',
  'alt',
  'ast',
  'total bilirubin',
  'direct bilirubin',
  'uric acid',
  'c-reactive protein',
  'hs-crp',
  'crp',
  'esr',
  'lactate',
  'lactic acid',
  'troponin',
  'troponin i',
  'bnp',
  'nt-probnp',
  'lipase',
};

const Set<String> lowOnlyConcernCodes = {
  '33914-3',
  '98979-8',
  '62238-1',
  '48643-1',
  '48642-3',
  '2085-9',
};

const Set<String> lowOnlyConcernNames = {'egfr', 'hdl cholesterol', 'hdl'};

const Set<String> _knownTwoSidedCodes = {
  '2345-7',
  '2339-0',
  '1558-6',
  '41653-7',
  '4548-4',
  '17856-6',
  '6768-6',
  '718-7',
  '20509-6',
  '4544-3',
  '789-8',
  '6690-2',
  '26464-8',
  '777-3',
  '26515-7',
  '2823-3',
  '6298-4',
  '2951-2',
  '2947-0',
  '2075-0',
  '2028-9',
  '17861-6',
  '19123-9',
  '6301-6',
  '34714-6',
  '3016-3',
  '3024-7',
  '3051-0',
  '2276-4',
  '2498-4',
  '1989-3',
  '2132-9',
};

final Set<String> _knownPolarityCodes = {
  ..._knownTwoSidedCodes,
  ...highOnlyConcernCodes,
  ...lowOnlyConcernCodes,
};

final RegExp _highOnlyNameRe = _buildWordBoundaryRegex(highOnlyConcernNames);
final RegExp _lowOnlyNameRe = _buildWordBoundaryRegex(lowOnlyConcernNames);

RegExp _buildWordBoundaryRegex(Set<String> names) {
  final sorted = names.toList()..sort((a, b) => b.length.compareTo(a.length));
  final pattern = sorted.map(RegExp.escape).join('|');
  return RegExp('\\b(?:$pattern)\\b', caseSensitive: false);
}

/// U-shaped cardiology risk threshold: HDL > 100 mg/dL flagged high is kept
/// actionable; moderately elevated HDL <= 100 mg/dL is favorable.
const double extremeHighHdlMgDl = 100.0;

const Set<String> _urineOrQualCodes = {
  '5792-7',
  '5797-6',
  '5804-0',
  '5794-3',
  '5802-4',
};

NumericBound parseNumericBound(Object? raw) {
  if (raw == null) return (value: null, boundKind: BoundKind.exact);
  final m = _numBoundRe.firstMatch(raw.toString().trim());
  if (m == null) return (value: null, boundKind: BoundKind.exact);
  final op = m.group(1) ?? '';
  final val = double.tryParse(m.group(2)!.replaceAll(',', ''));
  if (val == null) return (value: null, boundKind: BoundKind.exact);
  return switch (op) {
    '<' => (value: val, boundKind: BoundKind.lt),
    '<=' || '≤' => (value: val, boundKind: BoundKind.lte),
    '>' => (value: val, boundKind: BoundKind.gt),
    '>=' || '≥' => (value: val, boundKind: BoundKind.gte),
    _ => (value: val, boundKind: BoundKind.exact),
  };
}

String normalizeUnit(String raw) {
  var s = raw
      .trim()
      .toLowerCase()
      .replaceAll(' ', '')
      .replaceAll('µ', 'u')
      .replaceAll('μ', 'u')
      .replaceAll('²', '2')
      .replaceAll('³', '3')
      .replaceAll('⁹', '9')
      .replaceAll('×', 'x')
      .replaceAll('^', '');
  if (s.startsWith('x10')) {
    s = s.substring(1);
  }
  return s;
}

CanonicalConversion toCanonicalValue(
  String code,
  String nameLower,
  double value,
  String unitLower,
) {
  final convCode = _unitConvertersByCode.containsKey(code)
      ? code
      : (_nameToConvCode[nameLower] ?? '');
  final unitNorm = normalizeUnit(unitLower);
  if (unitNorm.isEmpty &&
      (code == '6301-6' || code == '34714-6' || nameLower == 'inr')) {
    return (value: value, compatible: true);
  }
  if (convCode.isEmpty || unitNorm.isEmpty) {
    return (value: value, compatible: false);
  }
  // HbA1c IFCC (mmol/mol) -> NGSP (%) is an affine conversion.
  if ((convCode == '4548-4' || convCode == '17856-6') &&
      unitNorm == 'mmol/mol') {
    return (value: 0.09148 * value + 2.152, compatible: true);
  }
  final factor = _unitConvertersByCode[convCode]?[unitNorm];
  if (factor == null) return (value: value, compatible: false);
  return (value: value * factor, compatible: true);
}

CanonicalConversion fromCanonicalValue(
  String code,
  String nameLower,
  double canonValue,
  String targetUnitLower,
) {
  final convCode = _unitConvertersByCode.containsKey(code)
      ? code
      : (_nameToConvCode[nameLower] ?? '');
  final unitNorm = normalizeUnit(targetUnitLower);
  if (convCode.isEmpty || unitNorm.isEmpty) {
    return (value: canonValue, compatible: false);
  }
  if ((convCode == '4548-4' || convCode == '17856-6') &&
      unitNorm == 'mmol/mol') {
    return (value: (canonValue - 2.152) / 0.09148, compatible: true);
  }
  final factor = _unitConvertersByCode[convCode]?[unitNorm];
  if (factor == null || factor == 0.0) {
    return (value: canonValue, compatible: false);
  }
  return (value: canonValue / factor, compatible: true);
}

bool _isHighOnly(String code, String nameLower) {
  if (_knownPolarityCodes.contains(code)) {
    return highOnlyConcernCodes.contains(code);
  }
  return highOnlyConcernNames.contains(nameLower) ||
      _highOnlyNameRe.hasMatch(nameLower);
}

bool _isLowOnly(String code, String nameLower) {
  if (_knownPolarityCodes.contains(code)) {
    return lowOnlyConcernCodes.contains(code);
  }
  if (nameLower.contains('non-hdl') ||
      nameLower.contains('non hdl') ||
      nameLower.contains('ratio')) {
    return false;
  }
  return lowOnlyConcernNames.contains(nameLower) ||
      _lowOnlyNameRe.hasMatch(nameLower);
}

bool isHdl(String code, String nameLower) {
  if (_knownPolarityCodes.contains(code)) return code == '2085-9';
  return nameLower.contains('hdl') &&
      !nameLower.contains('non-hdl') &&
      !nameLower.contains('non hdl') &&
      !nameLower.contains('ratio');
}

ClinicalPolarity resolveClinicalPolarity(String code, String nameLower) {
  if (_isHighOnly(code, nameLower)) return ClinicalPolarity.highOnly;
  if (_isLowOnly(code, nameLower)) return ClinicalPolarity.lowOnly;
  return ClinicalPolarity.twoSided;
}

bool _crossesLowStrict(double value, BoundKind boundKind, double limit) =>
    ((boundKind == BoundKind.exact || boundKind == BoundKind.lte) &&
        value < limit) ||
    (boundKind == BoundKind.lt && value <= limit);

bool _crossesHighStrict(double value, BoundKind boundKind, double limit) =>
    ((boundKind == BoundKind.exact || boundKind == BoundKind.gte) &&
        value > limit) ||
    (boundKind == BoundKind.gt && value >= limit);

final Set<String> _knownUnitTokens = _buildKnownUnitTokens();

Set<String> _buildKnownUnitTokens() {
  final tokens = <String>{
    '%',
    'u/l',
    'iu/l',
    'k/ul',
    'm/ul',
    'g/dl',
    'g/l',
    'mg/dl',
    'mg/l',
    'ug/dl',
    'ug/l',
    'ug/ml',
    'ng/dl',
    'ng/ml',
    'ng/l',
    'pg/ml',
    'mg/g',
    'mg/mmol',
    'mmhg',
    'mm[hg]',
    'uiu/ml',
    'miu/l',
    'mu/l',
    'uu/ml',
    'meq/l',
    'mmol/l',
    'umol/l',
    'nmol/l',
    'pmol/l',
    'mmol/mol',
    'ml/min',
    'ml/min/1.73m2',
    '10*3/ul',
    '103/ul',
    '10e3/ul',
    '10x3/ul',
    '10*6/ul',
    '106/ul',
    '10e6/ul',
    '10x6/ul',
    '10*9/l',
    '109/l',
    '10e9/l',
    '10x9/l',
    '10*12/l',
    '1012/l',
    '10e12/l',
    'fl',
    'pg',
    'mm/hr',
    'sec',
    's',
    'ratio',
    'inr',
    'l/l',
  };
  for (final convMap in _unitConvertersByCode.values) {
    tokens.addAll(convMap.keys);
  }
  return tokens;
}

String _stripTrailingPunct(String s) => s.replaceFirst(RegExp(r'[,;.]+$'), '');

final RegExp _rangePairHeadRe = RegExp(
  '^\\s*$_numTokenPart\\s*(?:[-–—]|to)\\s*$_numTokenPart',
  caseSensitive: false,
);
final RegExp _rangeUpperHeadRe = RegExp('^\\s*(?:<=|≤|<)\\s*$_numTokenPart');
final RegExp _rangeLowerHeadRe = RegExp('^\\s*(?:>=|≥|>)\\s*$_numTokenPart');

String _extractRangeUnit(String rangeText) {
  final rng = rangeText.trim();
  String? tail;
  if (_rangePairRe.hasMatch(rng)) {
    final h = _rangePairHeadRe.firstMatch(rng);
    if (h != null) tail = rng.substring(h.end).trim();
  } else if (_rangeUpperRe.hasMatch(rng)) {
    final h = _rangeUpperHeadRe.firstMatch(rng);
    if (h != null) tail = rng.substring(h.end).trim();
  } else if (_rangeLowerRe.hasMatch(rng)) {
    final h = _rangeLowerHeadRe.firstMatch(rng);
    if (h != null) tail = rng.substring(h.end).trim();
  }
  if (tail == null || tail.isEmpty || tail.startsWith('(')) return '';
  if (tail.startsWith('%')) return '%';
  final beforeParen = tail.split('(').first.trim();
  final parts = beforeParen
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '';
  final firstTok = _stripTrailingPunct(parts.first);
  if (firstTok.isEmpty) return '';
  if (_knownUnitTokens.contains(normalizeUnit(firstTok))) return firstTok;
  if (parts.length >= 2) {
    final joined = _stripTrailingPunct('${parts[0]}${parts[1]}');
    if (_knownUnitTokens.contains(normalizeUnit(joined))) {
      return _stripTrailingPunct('${parts[0]} ${parts[1]}');
    }
  }
  return '';
}

RawParsedRange parseReferenceRangeRaw(String rangeText) {
  final rng = rangeText.trim();
  if (rng.isEmpty) {
    return (
      kind: RangeKind.none,
      low: null,
      high: null,
      inclusive: true,
      unit: '',
    );
  }
  final unit = _extractRangeUnit(rng);
  final m = _rangePairRe.firstMatch(rng);
  if (m != null) {
    return (
      kind: RangeKind.pair,
      low: double.parse(m.group(1)!.replaceAll(',', '')),
      high: double.parse(m.group(2)!.replaceAll(',', '')),
      inclusive: true,
      unit: unit,
    );
  }
  final mUp = _rangeUpperRe.firstMatch(rng);
  if (mUp != null) {
    final op = mUp.group(1)!;
    return (
      kind: RangeKind.upper,
      low: null,
      high: double.parse(mUp.group(2)!.replaceAll(',', '')),
      inclusive: op == '<=' || op == '≤',
      unit: unit,
    );
  }
  final mLo = _rangeLowerRe.firstMatch(rng);
  if (mLo != null) {
    final op = mLo.group(1)!;
    return (
      kind: RangeKind.lower,
      low: double.parse(mLo.group(2)!.replaceAll(',', '')),
      high: null,
      inclusive: op == '>=' || op == '≥',
      unit: unit,
    );
  }
  return (
    kind: RangeKind.none,
    low: null,
    high: null,
    inclusive: true,
    unit: '',
  );
}

CanonicalConversion _convertValueToRangeUnit(
  double v,
  String itemUnit,
  String rangeUnit, {
  String code = '',
  String nameLower = '',
}) {
  if (rangeUnit.isEmpty) return (value: v, compatible: true);
  final ruNorm = normalizeUnit(rangeUnit);
  if (ruNorm == '%') {
    if (itemUnit.isEmpty) return (value: v, compatible: true);
    if (normalizeUnit(itemUnit) == '%') return (value: v, compatible: true);
    final vCanon = toCanonicalValue(code, nameLower, v, itemUnit.toLowerCase());
    if (vCanon.compatible) {
      final converted = fromCanonicalValue(code, nameLower, vCanon.value, '%');
      if (converted.compatible) {
        return (value: converted.value, compatible: true);
      }
    }
    return (value: v, compatible: false);
  }
  if (itemUnit.isEmpty) return (value: v, compatible: true);
  if (normalizeUnit(itemUnit) == ruNorm) return (value: v, compatible: true);
  final vCanon = toCanonicalValue(code, nameLower, v, itemUnit.toLowerCase());
  if (vCanon.compatible) {
    final converted = fromCanonicalValue(
      code,
      nameLower,
      vCanon.value,
      rangeUnit.toLowerCase(),
    );
    if (converted.compatible) return (value: converted.value, compatible: true);
  }
  return (value: v, compatible: false);
}

CriticalSide? compareValueToRange(
  Object? value,
  String rangeText, {
  String unit = '',
  String code = '',
  String nameLower = '',
}) {
  final bound = parseNumericBound(value);
  var v = bound.value;
  final boundKind = bound.boundKind;
  final rng = rangeText.trim();
  if (v == null || rng.isEmpty) return null;
  final rngUnit = _extractRangeUnit(rng);
  if (rngUnit.isNotEmpty && unit.isNotEmpty) {
    final conv = _convertValueToRangeUnit(
      v,
      unit,
      rngUnit,
      code: code,
      nameLower: nameLower,
    );
    if (!conv.compatible) return null;
    v = conv.value;
  }
  final m = _rangePairRe.firstMatch(rng);
  if (m != null) {
    final low = double.parse(m.group(1)!.replaceAll(',', ''));
    final high = double.parse(m.group(2)!.replaceAll(',', ''));
    if (_crossesHighStrict(v, boundKind, high)) return CriticalSide.high;
    if (_crossesLowStrict(v, boundKind, low)) return CriticalSide.low;
    return null;
  }
  final mUp = _rangeUpperRe.firstMatch(rng);
  if (mUp != null) {
    final op = mUp.group(1)!;
    final inclusive = op == '<=' || op == '≤';
    final limit = double.parse(mUp.group(2)!.replaceAll(',', ''));
    if (inclusive) {
      if (_crossesHighStrict(v, boundKind, limit)) return CriticalSide.high;
    } else if ((boundKind == BoundKind.exact ||
            boundKind == BoundKind.gt ||
            boundKind == BoundKind.gte) &&
        v >= limit) {
      return CriticalSide.high;
    }
    return null;
  }
  final mLo = _rangeLowerRe.firstMatch(rng);
  if (mLo != null) {
    final op = mLo.group(1)!;
    final inclusive = op == '>=' || op == '≥';
    final limit = double.parse(mLo.group(2)!.replaceAll(',', ''));
    if (inclusive) {
      if (_crossesLowStrict(v, boundKind, limit)) return CriticalSide.low;
    } else if ((boundKind == BoundKind.exact ||
            boundKind == BoundKind.lt ||
            boundKind == BoundKind.lte) &&
        v <= limit) {
      return CriticalSide.low;
    }
    return null;
  }
  return null;
}

bool? isValueInRange(
  Object? value,
  String rangeText, {
  String unit = '',
  String code = '',
  String nameLower = '',
}) {
  final bound = parseNumericBound(value);
  var v = bound.value;
  final boundKind = bound.boundKind;
  final rng = rangeText.trim();
  if (v == null || rng.isEmpty) return null;
  final rngUnit = _extractRangeUnit(rng);
  if (rngUnit.isNotEmpty && unit.isNotEmpty) {
    final conv = _convertValueToRangeUnit(
      v,
      unit,
      rngUnit,
      code: code,
      nameLower: nameLower,
    );
    if (!conv.compatible) return null;
    v = conv.value;
  }
  final side = compareValueToRange(
    value,
    rng,
    unit: unit,
    code: code,
    nameLower: nameLower,
  );
  if (side != null) return false;
  final m = _rangePairRe.firstMatch(rng);
  if (m != null) {
    final low = double.parse(m.group(1)!.replaceAll(',', ''));
    final high = double.parse(m.group(2)!.replaceAll(',', ''));
    if (boundKind == BoundKind.exact) return low <= v && v <= high;
    return null;
  }
  final mUp = _rangeUpperRe.firstMatch(rng);
  if (mUp != null) {
    final op = mUp.group(1)!;
    final inclusive = op == '<=' || op == '≤';
    final limit = double.parse(mUp.group(2)!.replaceAll(',', ''));
    if (inclusive) {
      final isLeq =
          boundKind == BoundKind.exact ||
          boundKind == BoundKind.lt ||
          boundKind == BoundKind.lte;
      return isLeq && v <= limit ? true : null;
    }
    if ((boundKind == BoundKind.exact && v < limit) ||
        (boundKind == BoundKind.lt && v <= limit) ||
        (boundKind == BoundKind.lte && v < limit)) {
      return true;
    }
    return null;
  }
  final mLo = _rangeLowerRe.firstMatch(rng);
  if (mLo != null) {
    final op = mLo.group(1)!;
    final inclusive = op == '>=' || op == '≥';
    final limit = double.parse(mLo.group(2)!.replaceAll(',', ''));
    if (inclusive) {
      final isGeq =
          boundKind == BoundKind.exact ||
          boundKind == BoundKind.gt ||
          boundKind == BoundKind.gte;
      return isGeq && v >= limit ? true : null;
    }
    if ((boundKind == BoundKind.exact && v > limit) ||
        (boundKind == BoundKind.gt && v >= limit) ||
        (boundKind == BoundKind.gte && v > limit)) {
      return true;
    }
    return null;
  }
  return null;
}

(double?, double?)? _lookupCriticalBounds(String code, String nameLower) {
  final bounds = criticalThresholds[code];
  if (bounds == null &&
      !highOnlyConcernCodes.contains(code) &&
      !lowOnlyConcernCodes.contains(code) &&
      !_urineOrQualCodes.contains(code)) {
    return criticalNameFallbacks[nameLower];
  }
  return bounds;
}

TriageDetail classifyResultTriageDetail(Map<String, Object?> item) {
  var status = (item['status'] ?? 'unknown').toString().trim().toLowerCase();
  if (status == 'criticalhigh' || status == 'critical_high') {
    return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
  }
  if (status == 'criticallow' || status == 'critical_low') {
    return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
  }

  final code = (item['canonicalCode'] ?? '').toString().trim();
  final nameLower = (item['test'] ?? '').toString().trim().toLowerCase();
  final unitLower = (item['unit'] ?? '').toString().trim().toLowerCase();
  final rangeText = (item['range'] ?? '').toString().trim();
  final bound = parseNumericBound(item['value']);
  final rawValue = bound.value;
  final boundKind = bound.boundKind;

  if (status == 'normal') {
    if (rawValue != null) {
      final shouldCheckCritical = rangeText.isEmpty
          ? true
          : isValueInRange(
                  item['value'],
                  rangeText,
                  unit: unitLower,
                  code: code,
                  nameLower: nameLower,
                ) ==
                false;
      if (shouldCheckCritical) {
        final bounds = _lookupCriticalBounds(code, nameLower);
        if (bounds != null) {
          final (critLow, critHigh) = bounds;
          final conv = toCanonicalValue(code, nameLower, rawValue, unitLower);
          if (conv.compatible) {
            if (critLow != null &&
                _crossesLowStrict(conv.value, boundKind, critLow)) {
              return (
                tier: TriageTier.critical,
                criticalSide: CriticalSide.low,
              );
            }
            if (critHigh != null &&
                _crossesHighStrict(conv.value, boundKind, critHigh)) {
              return (
                tier: TriageTier.critical,
                criticalSide: CriticalSide.high,
              );
            }
          }
        }
      }
    }
    return (tier: TriageTier.normal, criticalSide: null);
  }

  if (status == 'critical') {
    if (rawValue != null) {
      final bounds = _lookupCriticalBounds(code, nameLower);
      if (bounds != null) {
        final (critLow, critHigh) = bounds;
        final conv = toCanonicalValue(code, nameLower, rawValue, unitLower);
        if (conv.compatible) {
          if (critLow != null &&
              (boundKind == BoundKind.exact ||
                  boundKind == BoundKind.lt ||
                  boundKind == BoundKind.lte) &&
              conv.value <= critLow) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
          }
          if (critHigh != null &&
              (boundKind == BoundKind.exact ||
                  boundKind == BoundKind.gt ||
                  boundKind == BoundKind.gte) &&
              conv.value >= critHigh) {
            return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
          }
        }
      }
      if (rangeText.isNotEmpty) {
        final inferred = compareValueToRange(
          item['value'],
          rangeText,
          unit: unitLower,
          code: code,
          nameLower: nameLower,
        );
        if (inferred != null) {
          return (tier: TriageTier.critical, criticalSide: inferred);
        }
      }
    }
    return (tier: TriageTier.critical, criticalSide: null);
  }

  if ((status.isEmpty || status == 'unknown') &&
      rawValue != null &&
      rangeText.isNotEmpty) {
    final inRng = isValueInRange(
      item['value'],
      rangeText,
      unit: unitLower,
      code: code,
      nameLower: nameLower,
    );
    if (inRng == true) {
      return (tier: TriageTier.normal, criticalSide: null);
    }
    if (inRng == null &&
        _isLowOnly(code, nameLower) &&
        (boundKind == BoundKind.gt || boundKind == BoundKind.gte)) {
      final parsed = parseReferenceRangeRaw(rangeText);
      if (parsed.kind == RangeKind.pair && parsed.low != null) {
        final conv = _convertValueToRangeUnit(
          rawValue,
          unitLower,
          parsed.unit,
          code: code,
          nameLower: nameLower,
        );
        if (conv.compatible && conv.value >= parsed.low!) {
          return (tier: TriageTier.normal, criticalSide: null);
        }
      }
    }
    if (inRng == null &&
        _isHighOnly(code, nameLower) &&
        (boundKind == BoundKind.lt || boundKind == BoundKind.lte)) {
      final parsed = parseReferenceRangeRaw(rangeText);
      if (parsed.kind == RangeKind.pair &&
          parsed.low != null &&
          parsed.low! <= 0 &&
          parsed.high != null) {
        final conv = _convertValueToRangeUnit(
          rawValue,
          unitLower,
          parsed.unit,
          code: code,
          nameLower: nameLower,
        );
        if (conv.compatible && conv.value <= parsed.high!) {
          return (tier: TriageTier.normal, criticalSide: null);
        }
      }
    }
    if (inRng == false) {
      final inferred = compareValueToRange(
        item['value'],
        rangeText,
        unit: unitLower,
        code: code,
        nameLower: nameLower,
      );
      if (inferred != null) {
        status = inferred.name;
      }
    }
  }

  if (rawValue != null) {
    final bounds = _lookupCriticalBounds(code, nameLower);
    if (bounds != null) {
      final (critLow, critHigh) = bounds;
      final conv = toCanonicalValue(code, nameLower, rawValue, unitLower);
      if (conv.compatible) {
        if (status != 'high' &&
            critLow != null &&
            _crossesLowStrict(conv.value, boundKind, critLow)) {
          return (tier: TriageTier.critical, criticalSide: CriticalSide.low);
        }
        if (status != 'low' &&
            critHigh != null &&
            _crossesHighStrict(conv.value, boundKind, critHigh)) {
          return (tier: TriageTier.critical, criticalSide: CriticalSide.high);
        }
      }
    }
  }

  if (status.isEmpty || status == 'unknown') {
    return (tier: TriageTier.unknown, criticalSide: null);
  }
  if (status == 'abnormal') {
    return (tier: TriageTier.actionable, criticalSide: null);
  }
  if (status == 'low') {
    return _isHighOnly(code, nameLower)
        ? (tier: TriageTier.nonActionableSide, criticalSide: null)
        : (tier: TriageTier.actionable, criticalSide: null);
  }
  if (status == 'high') {
    if (_isLowOnly(code, nameLower)) {
      if (isHdl(code, nameLower) && rawValue != null) {
        if (boundKind == BoundKind.exact ||
            boundKind == BoundKind.lt ||
            boundKind == BoundKind.lte) {
          final conv = toCanonicalValue(code, nameLower, rawValue, unitLower);
          if (conv.compatible && conv.value <= extremeHighHdlMgDl) {
            return (tier: TriageTier.nonActionableSide, criticalSide: null);
          }
          return (tier: TriageTier.actionable, criticalSide: null);
        }
        return (tier: TriageTier.actionable, criticalSide: null);
      }
      return (tier: TriageTier.nonActionableSide, criticalSide: null);
    }
    return (tier: TriageTier.actionable, criticalSide: null);
  }

  return (tier: TriageTier.unknown, criticalSide: null);
}

TriageTier classifyResultTriage(Map<String, Object?> item) =>
    classifyResultTriageDetail(item).tier;
