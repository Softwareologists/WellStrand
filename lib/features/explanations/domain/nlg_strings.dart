import 'package:intl/intl.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

final RegExp _plainCapitalizedWordRe = RegExp(r'^[A-Z][a-z]+$');
final RegExp _intStrRe = RegExp(r'^(<=|>=|[<>≤≥])?(\d{4,})$');

const GrammaticalNumber _s = GrammaticalNumber.singular;
const GrammaticalNumber _p = GrammaticalNumber.plural;

const Map<String, (String, GrammaticalNumber)> _metricLayPhraseByCode = {
  '2160-0': ('kidney marker creatinine', _s),
  '38483-4': ('kidney marker creatinine', _s),
  '33914-3': ('kidney filtration (eGFR)', _s),
  '98979-8': ('kidney filtration (eGFR)', _s),
  '62238-1': ('kidney filtration (eGFR)', _s),
  '48643-1': ('kidney filtration (eGFR)', _s),
  '48642-3': ('kidney filtration (eGFR)', _s),
  '3094-0': ('kidney marker BUN', _s),
  '1742-6': ('liver enzyme ALT', _s),
  '1743-4': ('liver enzyme ALT', _s),
  '1744-2': ('liver enzyme ALT', _s),
  '1920-8': ('liver enzyme AST', _s),
  '30239-8': ('liver enzyme AST', _s),
  '6768-6': ('liver enzyme ALP', _s),
  '1975-2': ('liver marker bilirubin', _s),
  '1968-7': ('liver marker bilirubin', _s),
  '718-7': ('oxygen-carrying hemoglobin', _s),
  '20509-6': ('oxygen-carrying hemoglobin', _s),
  '6690-2': ('white blood cells', _p),
  '26464-8': ('white blood cells', _p),
  '777-3': ('platelets', _p),
  '26515-7': ('platelets', _p),
  '4548-4': ('average blood sugar (HbA1c)', _s),
  '17856-6': ('average blood sugar (HbA1c)', _s),
  '2345-7': ('blood sugar (glucose)', _s),
  '2339-0': ('blood sugar (glucose)', _s),
  '1558-6': ('fasting blood sugar', _s),
  '41653-7': ('blood sugar (glucose)', _s),
  '2093-3': ('total cholesterol', _s),
  '13457-7': ('LDL cholesterol', _s),
  '2089-1': ('LDL cholesterol', _s),
  '2085-9': ('protective HDL cholesterol', _s),
  '2571-8': ('blood fats (triglycerides)', _p),
  '3016-3': ('thyroid hormone TSH', _s),
  '3024-7': ('thyroid hormone Free T4', _s),
  '3051-0': ('thyroid hormone Free T3', _s),
  '2823-3': ('potassium', _s),
  '6298-4': ('potassium', _s),
  '2951-2': ('sodium', _s),
  '2947-0': ('sodium', _s),
};

const Map<String, (String, GrammaticalNumber)> _metricLayPhraseByName = {
  'creatinine': ('kidney marker creatinine', _s),
  'egfr': ('kidney filtration (eGFR)', _s),
  'bun': ('kidney marker BUN', _s),
  'alt': ('liver enzyme ALT', _s),
  'ast': ('liver enzyme AST', _s),
  'alp': ('liver enzyme ALP', _s),
  'alkaline phosphatase': ('liver enzyme ALP', _s),
  'total bilirubin': ('liver marker bilirubin', _s),
  'direct bilirubin': ('direct bilirubin', _s),
  'hemoglobin': ('oxygen-carrying hemoglobin', _s),
  'white blood cell count': ('white blood cells', _p),
  'wbc': ('white blood cells', _p),
  'platelet count': ('platelets', _p),
  'platelets': ('platelets', _p),
  'hemoglobin a1c': ('average blood sugar (HbA1c)', _s),
  'hba1c': ('average blood sugar (HbA1c)', _s),
  'fasting glucose': ('fasting blood sugar', _s),
  'glucose': ('blood sugar (glucose)', _s),
  'total cholesterol': ('total cholesterol', _s),
  'ldl cholesterol': ('LDL cholesterol', _s),
  'hdl cholesterol': ('protective HDL cholesterol', _s),
  'triglycerides': ('blood fats (triglycerides)', _p),
  'tsh': ('thyroid hormone TSH', _s),
  'free t4': ('thyroid hormone Free T4', _s),
  'free t3': ('thyroid hormone Free T3', _s),
  'potassium': ('potassium', _s),
  'sodium': ('sodium', _s),
};

(String, GrammaticalNumber)? resolveLayMetricPhrase(
  String canonicalCode,
  String testName,
) {
  if (canonicalCode.isNotEmpty) {
    final byCode = _metricLayPhraseByCode[canonicalCode];
    if (byCode != null) return byCode;
  }
  return _metricLayPhraseByName[testName.trim().toLowerCase()];
}

const Map<String, String> _shortAcronymGlossByCode = {
  '33914-3': 'kidney filtration (eGFR)',
  '98979-8': 'kidney filtration (eGFR)',
  '62238-1': 'kidney filtration (eGFR)',
  '48643-1': 'kidney filtration (eGFR)',
  '48642-3': 'kidney filtration (eGFR)',
  '3016-3': 'thyroid hormone TSH',
  '3024-7': 'thyroid hormone Free T4',
  '3051-0': 'thyroid hormone Free T3',
  '1742-6': 'liver enzyme ALT',
  '1743-4': 'liver enzyme ALT',
  '1744-2': 'liver enzyme ALT',
  '1920-8': 'liver enzyme AST',
  '30239-8': 'liver enzyme AST',
  '6768-6': 'liver enzyme ALP',
  '3094-0': 'kidney marker BUN',
};

const Map<String, String> _preserveCaseMetrics = {
  'free t4': 'Free T4',
  'free t3': 'Free T3',
};

const Set<String> _pluralMetricNames = {
  'triglycerides',
  'platelets',
  'urine ketones',
  'ketones',
  'white blood cells',
  'red blood cells',
  'neutrophils',
  'lymphocytes',
  'monocytes',
  'eosinophils',
  'basophils',
  'reticulocytes',
  'lipids',
  'electrolytes',
  'bilirubins',
  'daily steps',
  'steps',
  'exercise minutes',
};

const Map<SummaryAreaKey, (String, GrammaticalNumber)> _summaryAreaLabels = {
  SummaryAreaKey.cardiacMarkers: ('heart markers', _p),
  SummaryAreaKey.renalFiltration: ('kidney function', _s),
  SummaryAreaKey.electrolyteFluid: ('electrolyte levels', _p),
  SummaryAreaKey.hematologicCells: ('blood cell levels', _p),
  SummaryAreaKey.glycemicControl: ('blood sugar', _s),
  SummaryAreaKey.hepaticFunction: ('liver tests', _p),
  SummaryAreaKey.lipidMetabolism: ('cholesterol levels', _p),
  SummaryAreaKey.thyroidRegulation: ('thyroid tests', _p),
  SummaryAreaKey.urinaryFindings: ('urine test results', _p),
  SummaryAreaKey.coagulation: ('clotting tests', _p),
  SummaryAreaKey.inflammationMarkers: ('inflammation tests', _p),
  SummaryAreaKey.ironStudies: ('iron levels', _p),
  SummaryAreaKey.vitaminsNutrients: ('vitamin levels', _p),
  SummaryAreaKey.pancreaticEnzymes: ('pancreas enzymes', _p),
  SummaryAreaKey.uricAcid: ('uric acid', _s),
  SummaryAreaKey.metabolicMarkers: ('metabolic tests', _p),
  SummaryAreaKey.otherClinical: ('other lab results', _p),
  SummaryAreaKey.hemoglobin: ('hemoglobin', _s),
  SummaryAreaKey.whiteBloodCells: ('white blood cells', _p),
  SummaryAreaKey.platelets: ('platelets', _p),
  SummaryAreaKey.triglycerides: ('triglycerides', _p),
  SummaryAreaKey.lipidLevels: ('cholesterol and triglycerides', _p),
  SummaryAreaKey.cholesterol: ('cholesterol levels', _p),
  SummaryAreaKey.hba1c: ('HbA1c', _s),
  SummaryAreaKey.bloodGlucose: ('blood glucose', _s),
};

const Map<CauseId, String> _domainLabels = {
  CauseId.cardiacMarkers: 'Heart tests:',
  CauseId.renalFiltration: 'Kidney tests:',
  CauseId.electrolyteFluid: 'Electrolytes:',
  CauseId.hematologicCells: 'Blood cell levels:',
  CauseId.glycemicControl: 'Blood sugar:',
  CauseId.hepaticFunction: 'Liver tests:',
  CauseId.lipidMetabolism: 'Cholesterol:',
  CauseId.thyroidRegulation: 'Thyroid tests:',
  CauseId.urinaryFindings: 'Urine tests:',
  CauseId.coagulation: 'Clotting tests:',
  CauseId.inflammationMarkers: 'Inflammation tests:',
  CauseId.ironStudies: 'Iron tests:',
  CauseId.vitaminsNutrients: 'Vitamin levels:',
  CauseId.pancreaticEnzymes: 'Pancreas enzymes:',
  CauseId.uricAcid: 'Uric acid:',
  CauseId.metabolicMarkers: 'Metabolic tests:',
  CauseId.otherClinical: 'Other lab results:',
};

String humanizeUnit(String unit) {
  var u = unit.trim();
  if (u.isEmpty) return '';
  u = u
      .replaceAll('mm[Hg]', 'mmHg')
      .replaceAll('10*3/uL', 'K/µL')
      .replaceAll('10^3/uL', 'K/µL')
      .replaceAll('10*6/uL', 'M/µL')
      .replaceAll('10^6/uL', 'M/µL')
      .replaceAll('10*9/L', '×10⁹/L')
      .replaceAll('10^9/L', '×10⁹/L')
      .replaceAll('uIU/mL', 'µIU/mL')
      .replaceAll('umol/L', 'µmol/L')
      .replaceAll('mL/min/1.73m2', 'mL/min/1.73m²');
  return u == '/min' ? 'bpm' : u;
}

String formatNumericToken(String value, {String locale = 'en_US'}) {
  final v = value.trim();
  final m = _intStrRe.firstMatch(v);
  if (m != null) {
    final prefix = m.group(1) ?? '';
    final parsed = int.tryParse(m.group(2)!);
    if (parsed != null) {
      return '$prefix${NumberFormat.decimalPattern(locale).format(parsed)}';
    }
  }
  return v;
}

String formatValueUnit(String value, String unit, {String locale = 'en_US'}) {
  final v = formatNumericToken(value, locale: locale);
  final u = humanizeUnit(unit);
  if (u.isEmpty) return v;
  if (u == '%') return '$v%';
  return '$v $u';
}

String formatValueSpan(
  String prevValue,
  String prevUnit,
  String currValue,
  String currUnit, {
  String locale = 'en_US',
}) {
  final huCurr = humanizeUnit(currUnit);
  final huPrev = prevUnit.isNotEmpty ? humanizeUnit(prevUnit) : huCurr;
  if (huPrev.isNotEmpty && huPrev != huCurr) {
    return '${formatValueUnit(prevValue, prevUnit, locale: locale)} to ${formatValueUnit(currValue, currUnit, locale: locale)}';
  }
  if (huCurr == '%') {
    return '${formatNumericToken(prevValue, locale: locale)}% to ${formatValueUnit(currValue, currUnit, locale: locale)}';
  }
  return '${formatNumericToken(prevValue, locale: locale)} to ${formatValueUnit(currValue, currUnit, locale: locale)}';
}

bool isMixedUnitObservation(NormalizedObservation obs) {
  if (obs.previousUnit.isEmpty || obs.unit.isEmpty) return false;
  return UnitParser.canonicalize(
        obs.previousUnit,
        allowDimensionlessOne: true,
      ) !=
      UnitParser.canonicalize(obs.unit, allowDimensionlessOne: true);
}

String selectReportCriticalVariant(NormalizedObservation obs) {
  if (obs.direction != Direction.high && obs.direction != Direction.low) {
    return 'other';
  }
  final alignedChange =
      (obs.direction == Direction.high &&
          obs.changeDirection == NlgChangeDirection.up) ||
      (obs.direction == Direction.low &&
          obs.changeDirection == NlgChangeDirection.down);
  if (obs.previousValue != null &&
      alignedChange &&
      (obs.trajectory == TrajectoryKind.worsening ||
          obs.trajectory == TrajectoryKind.newlyAbnormal)) {
    return obs.direction == Direction.high ? 'worseningUp' : 'worseningDown';
  }
  if (obs.previousValue != null &&
      obs.trajectory == TrajectoryKind.partialImprovement) {
    return obs.direction == Direction.high ? 'partialHigh' : 'partialLow';
  }
  return obs.direction == Direction.high ? 'high' : 'low';
}

final RegExp _leadingNormalRegex = RegExp(
  r'^normal\b\s*[:\-\u2013]?\s*',
  caseSensitive: false,
);

({String unitSuffix, String? formattedFallback}) prepareParsedRangeLay(
  ParsedRange parsed, {
  String fallbackText = '',
  String unit = '',
  bool forceUnit = false,
}) {
  final parsedU = humanizeUnit(parsed.unit);
  final obsU = humanizeUnit(unit);
  final effectiveU = parsedU.isNotEmpty ? parsedU : (forceUnit ? obsU : '');
  final String unitSuffix;
  if (parsedU == '%' || (parsedU.isEmpty && obsU == '%')) {
    unitSuffix = '%';
  } else if (effectiveU.isNotEmpty && (forceUnit || effectiveU != obsU)) {
    unitSuffix = ' $effectiveU';
  } else {
    unitSuffix = '';
  }
  final r = humanizeUnit(fallbackText.trim());
  final cleanedFallback = r.isEmpty
      ? null
      : r.replaceFirst(_leadingNormalRegex, '');
  return (unitSuffix: unitSuffix, formattedFallback: cleanedFallback);
}

String formatRangeNum(double val, {String locale = 'en_US'}) {
  if (val == val.truncateToDouble()) {
    return formatNumericToken(val.toInt().toString(), locale: locale);
  }
  var s = val.toStringAsPrecision(6);
  if (s.contains('.') && !s.contains('e') && !s.contains('E')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s;
}

String formatParsedRangeLay(
  ParsedRange parsed, {
  String fallbackText = '',
  String unit = '',
  String locale = 'en_US',
  bool forceUnit = false,
}) {
  final prep = prepareParsedRangeLay(
    parsed,
    fallbackText: fallbackText,
    unit: unit,
    forceUnit: forceUnit,
  );
  if (parsed.kind == RangeKind.upper && parsed.high != null) {
    final num = formatRangeNum(parsed.high!, locale: locale);
    return parsed.inclusive
        ? 'normal $num${prep.unitSuffix} or below'
        : 'normal under $num${prep.unitSuffix}';
  }
  if (parsed.kind == RangeKind.lower && parsed.low != null) {
    final num = formatRangeNum(parsed.low!, locale: locale);
    return parsed.inclusive
        ? 'normal $num${prep.unitSuffix} or above'
        : 'normal over $num${prep.unitSuffix}';
  }
  if (parsed.kind == RangeKind.pair &&
      parsed.low != null &&
      parsed.high != null) {
    final lo = formatRangeNum(parsed.low!, locale: locale);
    final hi = formatRangeNum(parsed.high!, locale: locale);
    return 'normal $lo–$hi${prep.unitSuffix}';
  }
  if (prep.formattedFallback == null || prep.formattedFallback!.isEmpty) {
    return '';
  }
  return 'normal ${prep.formattedFallback}';
}

GrammaticalNumber metricNumber(String name) =>
    _pluralMetricNames.contains(name.trim().toLowerCase()) ? _p : _s;

String inSentenceMetricName(String name) {
  final stripped = name.trim();
  final preserved = _preserveCaseMetrics[stripped.toLowerCase()];
  if (preserved != null) return preserved;
  return stripped
      .split(RegExp(r'\s+'))
      .map((w) => _plainCapitalizedWordRe.hasMatch(w) ? w.toLowerCase() : w)
      .join(' ');
}

String sentenceStartMetricName(String name) {
  final mid = inSentenceMetricName(name);
  if (mid.isEmpty) return mid;
  final first = mid.split(' ').first;
  if (first.length > 1 && first.substring(1).contains(RegExp(r'[A-Z]'))) {
    return mid;
  }
  return '${mid[0].toUpperCase()}${mid.substring(1)}';
}

String capitalizeFirst(String text) {
  final s = text.trim();
  if (s.isEmpty) return s;
  final first = s.split(' ').first;
  if (first.length > 1 && first.substring(1).contains(RegExp(r'[A-Z]'))) {
    return s;
  }
  return '${s[0].toUpperCase()}${s.substring(1)}';
}

String stripInnerParens(String name) {
  final open = name.indexOf(' (');
  if (name.endsWith(')') && open >= 0) {
    return name.substring(open + 2, name.length - 1);
  }
  return name;
}

bool _isQualQuantityGrade(QualitativeGradeKind grade) =>
    grade == QualitativeGradeKind.trace ||
    grade == QualitativeGradeKind.small ||
    grade == QualitativeGradeKind.moderate ||
    grade == QualitativeGradeKind.large;

String _urineAnalyteWord(UrineAnalyteKind kind) => switch (kind) {
  UrineAnalyteKind.blood => 'blood',
  UrineAnalyteKind.glucose => 'glucose',
  UrineAnalyteKind.protein => 'protein',
  UrineAnalyteKind.ketones => 'ketones',
  UrineAnalyteKind.nitrite => 'nitrites',
  UrineAnalyteKind.bilirubin => 'bilirubin',
  UrineAnalyteKind.leukocyteEsterase => 'leukocyte esterase',
  UrineAnalyteKind.none => '',
};

GrammaticalNumber _urineAnalyteNumber(UrineAnalyteKind kind) =>
    (kind == UrineAnalyteKind.ketones || kind == UrineAnalyteKind.nitrite)
    ? _p
    : _s;

String _urinePatientPhrase(
  UrineAnalyteKind kind, {
  required bool withMy,
  String fallbackName = '',
}) {
  if (kind == UrineAnalyteKind.none) {
    final base = inSentenceMetricName(fallbackName);
    return withMy ? 'my $base' : base;
  }
  final word = _urineAnalyteWord(kind);
  return withMy ? '$word in my urine' : '$word in urine';
}

String _windowShortTag(AroundContextWindowKind kind, String rawWindow) =>
    switch (kind) {
      AroundContextWindowKind.prior7Days => 'prior 7 days',
      AroundContextWindowKind.prior30Days => 'prior 30 days',
      AroundContextWindowKind.within7Days => 'within 7 days',
      AroundContextWindowKind.within30Days => 'within 30 days',
      AroundContextWindowKind.nearest => 'nearest',
      AroundContextWindowKind.drawDay => 'draw day',
      AroundContextWindowKind.other => rawWindow.trim().toLowerCase(),
    };

String _aroundMetricLabel(AroundContextMetricKind kind, String rawLabel) =>
    switch (kind) {
      AroundContextMetricKind.sleep => 'sleep',
      AroundContextMetricKind.bloodPressure => 'blood pressure',
      AroundContextMetricKind.steps => 'steps',
      AroundContextMetricKind.restingHeartRate => 'resting heart rate',
      AroundContextMetricKind.heartRate => 'heart rate',
      AroundContextMetricKind.oxygenSaturation => 'oxygen saturation',
      AroundContextMetricKind.respiratoryRate => 'respiratory rate',
      AroundContextMetricKind.bloodGlucose => 'blood glucose',
      AroundContextMetricKind.exercise => 'exercise',
      AroundContextMetricKind.weight => 'weight',
      AroundContextMetricKind.cycleDay => 'cycle day',
      AroundContextMetricKind.other => rawLabel.trim().toLowerCase(),
    };

String _friendlyHomeMetric(HomeMetricKind kind, String rawMetric) =>
    switch (kind) {
      HomeMetricKind.steps => 'daily steps',
      HomeMetricKind.exercise => 'daily exercise',
      HomeMetricKind.sleep => 'sleep',
      _ => inSentenceMetricName(rawMetric),
    };

abstract interface class NarrativeStrings {
  String get locale;
  String get disclaimer;

  String listItems(List<String> items, {String conjunction = 'and'});
  String summaryAreaLabel(SummaryArea area);
  GrammaticalNumber summaryAreaNumber(SummaryArea area);
  String topicFrame(
    CauseId causeId,
    List<NormalizedObservation> obsList, {
    TopicFrameKey frameKey = TopicFrameKey.generic,
  });

  // Report summary
  String reportEmptySummary();
  String reportUnknownOnlySummary();
  String reportNormalWithUnknownSummary(int normalCount, int unknownCount);
  String reportNonActionableOnlySummary(
    int count, {
    int normalCount = 0,
    int unknownCount = 0,
  });
  String reportNonActionableWithImprovedSummary(
    int nonActionableCount,
    int improvedCount, {
    int unknownCount = 0,
  });
  String reportUnknownWithImprovedSummary(
    int normalCount,
    int unknownCount,
    int improvedCount,
  );
  String reportCriticalSummary(
    List<SummaryArea> areas,
    Direction? direction,
    int extraOutsideCount, {
    bool hasExtraCritical = false,
  });
  String reportOutsideSummary(
    List<SummaryArea> areas, {
    required bool qualitativeOnly,
    required bool hasExtraAreas,
  });
  String reportImprovedSummary(int improvedCount, int totalCount);
  String reportNotableShiftSummary(
    int totalCount,
    List<NormalizedObservation> shifts,
  );
  String reportAllNormalSummary(int totalCount, {required bool hasPrior});
  String reportNoFlagsBullet();
  String reportNonActionableBullet(NormalizedObservation obs);
  String reportSingleObservation(
    NormalizedObservation obs,
    (String, GrammaticalNumber)? layPhrase, {
    required bool compact,
    bool? includeRef,
    bool? includeLayGloss,
  });
  String reportClusterBullet(ObservationCluster cluster, {int maxWords = 34});
  String reportOverflowBullet(OverflowPlan overflow, {int maxWords = 34});
  String reportImprovedBullet(
    List<NormalizedObservation> improved,
    (String, GrammaticalNumber)? layPhraseForSolo,
  );
  String reportNotableShiftBullet(
    List<NormalizedObservation> shifts,
    (String, GrammaticalNumber)? layPhraseForSolo,
  );
  String reportAroundGroups(
    List<AroundContextGroup> groups, {
    int maxWords = 34,
  });

  // Visit prep
  String visitCriticalSummary(
    List<SummaryArea> critAreas,
    bool hasOthers, {
    bool hasExtraCritical = false,
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitShiftsAndUnretestedSummary(
    List<SummaryArea> shiftAreas,
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitShiftsOnlySummary(
    List<SummaryArea> shiftAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitUnretestedOnlySummary(
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitHba1cOnlySummary({
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitTrendsOnlySummary(
    List<InRangeTrend> trends, {
    VisitLabState labState = VisitLabState.steady,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  });
  String visitHomesOnlySummary(
    List<NlgHomeMetricChange> homes, {
    VisitLabState labState = VisitLabState.steady,
  });
  String visitQuietSummary({VisitLabState labState = VisitLabState.steady});
  String visitSingleShiftQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  });
  String visitMultiShiftQuestion(
    ObservationCluster cluster,
    int frameIndex, {
    required bool compact,
    int maxWords = 26,
  });
  String visitSingleUnretestedQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  });
  String visitMultiUnretestedQuestion(
    List<NormalizedObservation> obsList,
    int frameIndex, {
    required bool compact,
  });
  String visitOverflowQuestion(OverflowPlan overflow, {int maxWords = 26});
  String visitHba1cQuestion(Hba1cDiscordance hba1c, {bool compact = false});
  String visitTrendsQuestion(
    List<InRangeTrend> trends, {
    int frameIndex = 0,
    bool compact = false,
  });
  String visitHomesQuestion(
    List<NlgHomeMetricChange> homes, {
    required bool hasActionable,
    int frameIndex = 0,
    bool compact = false,
  });
  String visitBetweenVisitsQuestion(
    List<BetweenVisitMetric> items, {
    bool compact = false,
  });
  String visitGapQuestion(TrackingGap gap, {bool compact = false});
  String visitRoutineQuestion();
}

int _wordCount(String text) =>
    text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

/// How many recovered results a report names before it counts the rest.
const maxNamedImproved = 3;

class EnglishNarrativeStrings implements NarrativeStrings {
  const EnglishNarrativeStrings({this.locale = 'en_US'});

  @override
  final String locale;

  @override
  String get disclaimer => 'This is not medical advice. Consult your doctor.';

  @override
  String listItems(List<String> items, {String conjunction = 'and'}) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    if (items.length == 2) return '${items[0]} $conjunction ${items[1]}';
    return '${items.sublist(0, items.length - 1).join(', ')}, $conjunction ${items.last}';
  }

  @override
  String summaryAreaLabel(SummaryArea area) {
    final base =
        (area.key == SummaryAreaKey.customAnalytes &&
            area.analyteNames.isNotEmpty)
        ? listItems([
            for (final n in area.analyteNames) inSentenceMetricName(n),
          ])
        : _summaryAreaLabels[area.key]!.$1;
    return area.isOtherPrefix && area.key != SummaryAreaKey.otherClinical
        ? 'other $base'
        : base;
  }

  @override
  GrammaticalNumber summaryAreaNumber(SummaryArea area) {
    if (area.key == SummaryAreaKey.customAnalytes) {
      return area.analyteNames.length == 1
          ? metricNumber(area.analyteNames.first)
          : _p;
    }
    return _summaryAreaLabels[area.key]!.$2;
  }

  List<String> _areaLabels(List<SummaryArea> areas) {
    if (areas.length > 1) {
      return [
        for (final a in areas)
          a.key == SummaryAreaKey.lipidLevels
              ? (a.isOtherPrefix ? 'other blood lipids' : 'blood lipids')
              : summaryAreaLabel(a),
      ];
    }
    return [for (final a in areas) summaryAreaLabel(a)];
  }

  /// Labels that follow the word "earlier", which "other" cannot follow.
  List<String> _earlierAreaLabels(List<SummaryArea> areas) {
    final labels = _areaLabels(areas);
    return [
      if (areas.first.key == SummaryAreaKey.otherClinical)
        'lab results'
      else
        labels.first,
      ...labels.skip(1),
    ];
  }

  @override
  String topicFrame(
    CauseId causeId,
    List<NormalizedObservation> obsList, {
    TopicFrameKey frameKey = TopicFrameKey.generic,
  }) {
    if (causeId == CauseId.lipidMetabolism) {
      return switch (frameKey) {
        TopicFrameKey.lipids => 'Cholesterol and triglycerides:',
        TopicFrameKey.triglycerides => 'Triglycerides:',
        TopicFrameKey.cholesterol => 'Cholesterol:',
        TopicFrameKey.generic => _domainLabels[causeId]!,
      };
    }
    return _domainLabels[causeId]!;
  }

  // --- Report Summary ---

  @override
  String reportEmptySummary() => 'No lab results were recorded in this report.';

  @override
  String reportUnknownOnlySummary() =>
      'Reference ranges were missing, so range status could not be checked.';

  @override
  String reportNormalWithUnknownSummary(int normalCount, int unknownCount) {
    final nWord = normalCount == 1 ? 'result is' : 'results are';
    final uWord = unknownCount == 1 ? 'lacked a range' : 'lacked ranges';
    return '$normalCount $nWord within range, while $unknownCount $uWord.';
  }

  @override
  String reportNonActionableOnlySummary(
    int count, {
    int normalCount = 0,
    int unknownCount = 0,
  }) {
    final note = count == 1 ? 'a non-urgent note is' : 'non-urgent notes are';
    if (unknownCount > 0) {
      if (normalCount > 0) {
        final nWord = normalCount == 1 ? 'result is' : 'results are';
        final uWord = unknownCount == 1 ? 'lacked a range' : 'lacked ranges';
        return '$normalCount $nWord within range, $unknownCount $uWord, and $note listed below.';
      }
      final uWord = unknownCount == 1
          ? 'result lacked a range'
          : 'results lacked ranges';
      return '$unknownCount $uWord; $note listed below.';
    }
    if (normalCount == 1) {
      return 'The other result is within range; $note listed below.';
    }
    if (normalCount > 1) {
      return 'All other $normalCount results are within range; $note listed below.';
    }
    return 'No results needed action; $note listed below.';
  }

  @override
  String reportNonActionableWithImprovedSummary(
    int nonActionableCount,
    int improvedCount, {
    int unknownCount = 0,
  }) {
    final note = nonActionableCount == 1
        ? 'a non-urgent note is'
        : 'non-urgent notes are';
    final imp = improvedCount == 1
        ? 'A previously out-of-range result returned to normal.'
        : 'Previously out-of-range results returned to normal.';
    final unranged = switch (unknownCount) {
      0 => '',
      1 => ' 1 result lacked a range.',
      _ => ' $unknownCount results lacked ranges.',
    };
    return 'No results needed action; $note listed below. $imp$unranged';
  }

  @override
  String reportUnknownWithImprovedSummary(
    int normalCount,
    int unknownCount,
    int improvedCount,
  ) {
    final imp = improvedCount == 1
        ? 'A previously out-of-range result returned to normal.'
        : 'Previously out-of-range results returned to normal.';
    if (normalCount == 0) {
      return 'Reference ranges were missing, so range status could not be checked. $imp';
    }
    final nWord = normalCount == 1 ? 'result is' : 'results are';
    final uWord = unknownCount == 1 ? 'lacked a range' : 'lacked ranges';
    return '$normalCount $nWord within range, while $unknownCount $uWord. $imp';
  }

  @override
  String reportCriticalSummary(
    List<SummaryArea> areas,
    Direction? direction,
    int extraOutsideCount, {
    bool hasExtraCritical = false,
  }) {
    final labels = _areaLabels(areas);
    final areaText = hasExtraCritical
        ? '${labels.join(', ')}, and other areas'
        : listItems(labels);
    final plural =
        hasExtraCritical ||
        areas.length > 1 ||
        summaryAreaNumber(areas.first) == _p;
    final verb = plural ? 'are' : 'is';
    final critPhrase = switch (direction) {
      Direction.low => 'critically low',
      Direction.high => 'critically high',
      _ => 'critically outside range',
    };
    final tail = switch (extraOutsideCount) {
      1 => ', with another area outside range below',
      > 1 => ', with other areas outside range below',
      _ => '',
    };
    return 'Urgent consultation needed — $areaText $verb $critPhrase$tail.';
  }

  @override
  String reportOutsideSummary(
    List<SummaryArea> areas, {
    required bool qualitativeOnly,
    required bool hasExtraAreas,
  }) {
    final labels = _areaLabels(areas);
    final areaText = hasExtraAreas
        ? '${labels.join(', ')}, and other areas'
        : listItems(labels);
    final plural =
        hasExtraAreas ||
        areas.length > 1 ||
        summaryAreaNumber(areas.first) == _p;
    if (qualitativeOnly) {
      final verb = plural ? 'were' : 'was';
      return '${capitalizeFirst(areaText)} $verb abnormal — review with your doctor.';
    }
    final verb = plural ? 'are' : 'is';
    return '${capitalizeFirst(areaText)} $verb outside range — review with your doctor.';
  }

  @override
  String reportImprovedSummary(int improvedCount, int totalCount) {
    if (totalCount == 1) {
      return 'A result that was previously outside range is back to normal.';
    }
    if (improvedCount == 1) {
      return 'A result that was previously outside range is back to normal; all $totalCount results are in range.';
    }
    return 'Previously out-of-range results are back to normal; all $totalCount results are in range.';
  }

  @override
  String reportNotableShiftSummary(
    int totalCount,
    List<NormalizedObservation> shifts,
  ) {
    final prefix = totalCount == 1
        ? 'Your result is within range'
        : 'All $totalCount results are within range';
    if (shifts.length == 1) {
      final o = shifts.first;
      final edge = o.changeDirection == NlgChangeDirection.down
          ? 'lower'
          : 'upper';
      return '$prefix, though ${inSentenceMetricName(o.name)} shifted close to the $edge limit.';
    }
    final names = [
      for (final o in shifts.take(2)) inSentenceMetricName(o.name),
    ];
    if (shifts.length > 2) {
      return '$prefix, though ${names.join(', ')}, and other results shifted close to a range limit.';
    }
    return '$prefix, though ${listItems(names)} shifted close to a range limit.';
  }

  @override
  String reportAllNormalSummary(int totalCount, {required bool hasPrior}) {
    if (totalCount == 1) {
      return hasPrior
          ? 'Your result remained within range.'
          : 'Your result is within range.';
    }
    final verb = hasPrior ? 'remained' : 'are';
    return 'All $totalCount results $verb within range.';
  }

  @override
  String reportNoFlagsBullet() => 'No results were outside range.';

  @override
  String reportNonActionableBullet(NormalizedObservation obs) {
    final name = sentenceStartMetricName(obs.name);
    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final rngTxt = formatParsedRangeLay(
      obs.parsedRange,
      fallbackText: obs.rangeText,
      unit: obs.unit,
      locale: locale,
    );
    final rng = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
    final verb = metricNumber(obs.name) == _p ? 'are' : 'is';
    if (obs.nonActionableReason == NonActionableReason.protectiveHighHdl) {
      return 'Protective ${inSentenceMetricName(obs.name)} $verb above range at $val$rng, generally favorable.';
    }
    if (obs.nonActionableReason == NonActionableReason.lowCreatinine) {
      return '$name $verb below range at $val$rng, often seen with lower muscle mass — typically non-urgent.';
    }
    final side = obs.direction == Direction.low ? 'below' : 'above';
    return '$name $verb slightly $side range at $val$rng — typically non-urgent.';
  }

  String _prevPairText(NormalizedObservation obs) =>
      'from ${formatValueSpan(obs.previousValue!, obs.previousUnit.isNotEmpty ? obs.previousUnit : obs.unit, obs.value, obs.unit, locale: locale)}';

  String _qualitativeUrineReport(NormalizedObservation obs) {
    final valL = obs.value.toLowerCase();
    final prevPart = obs.previousValue != null
        ? ' (previously ${obs.previousValue!.toLowerCase()})'
        : '';
    if (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
        obs.qualitativeGrade == QualitativeGradeKind.small) {
      return 'A small amount of blood was detected in urine$prevPart.';
    }
    if (obs.urineAnalyteKind != UrineAnalyteKind.none) {
      final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
      final verb = _urineAnalyteNumber(obs.urineAnalyteKind) == _p
          ? 'were'
          : 'was';
      if (_isQualQuantityGrade(obs.qualitativeGrade)) {
        return '${capitalizeFirst(valL)} $analyte $verb detected in urine$prevPart.';
      }
      return '${capitalizeFirst(analyte)} tested $valL in urine$prevPart.';
    }
    final name = sentenceStartMetricName(obs.name);
    if (obs.trajectory == TrajectoryKind.persistent ||
        (obs.previousValue != null &&
            obs.previousValue!.trim().toLowerCase() == valL)) {
      return '$name remained $valL.';
    }
    if (obs.previousValue != null) {
      return '$name changed from ${obs.previousValue!.toLowerCase()} to $valL.';
    }
    return '$name tested $valL.';
  }

  @override
  String reportSingleObservation(
    NormalizedObservation obs,
    (String, GrammaticalNumber)? layPhrase, {
    required bool compact,
    bool? includeRef,
    bool? includeLayGloss,
  }) {
    final useGloss = includeLayGloss ?? !compact;
    final useRef = includeRef ?? !compact;

    final String subject;
    final GrammaticalNumber num;
    if (!obs.isQualitative && layPhrase != null && useGloss) {
      subject = capitalizeFirst(layPhrase.$1);
      num = layPhrase.$2;
    } else {
      subject = sentenceStartMetricName(obs.name);
      num = metricNumber(obs.name);
    }
    final isPlural = num == _p;
    final bePres = isPlural ? 'are' : 'is';
    final bePast = isPlural ? 'were' : 'was';

    // Dispatch on (severity, trajectory) BEFORE numeric vs. qualitative.
    if (obs.severity == Severity.critical) {
      if (obs.isQualitative) {
        final prevP = obs.previousValue != null
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        return '$subject tested ${obs.value.toLowerCase()} and $bePast flagged critical$prevP.';
      }
      final val = formatValueUnit(obs.value, obs.unit, locale: locale);
      final isMixedUnit = isMixedUnitObservation(obs);
      final rngTxt = useRef
          ? formatParsedRangeLay(
              obs.parsedRange,
              fallbackText: obs.rangeText,
              unit: obs.unit,
              locale: locale,
              forceUnit: isMixedUnit,
            )
          : '';
      final rng = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
      return switch (selectReportCriticalVariant(obs)) {
        'other' => '$subject $bePres critically outside range at $val$rng.',
        'worseningUp' =>
          '$subject rose critically high ${_prevPairText(obs)}$rng.',
        'worseningDown' =>
          '$subject dropped critically low ${_prevPairText(obs)}$rng.',
        'partialHigh' =>
          '$subject improved ${_prevPairText(obs)}, though still critically high$rng.',
        'partialLow' =>
          '$subject improved ${_prevPairText(obs)}, though still critically low$rng.',
        'high' => '$subject $bePres critically high at $val$rng.',
        _ => '$subject $bePres critically low at $val$rng.',
      };
    }

    if (obs.isQualitative) {
      return _qualitativeUrineReport(obs);
    }

    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final isMixedUnit = isMixedUnitObservation(obs);
    final rngTxt = useRef
        ? formatParsedRangeLay(
            obs.parsedRange,
            fallbackText: obs.rangeText,
            unit: obs.unit,
            locale: locale,
            forceUnit: isMixedUnit,
          )
        : '';
    final rng = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';

    if (obs.trajectory == TrajectoryKind.persistent &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final side = obs.direction == Direction.high ? 'above' : 'below';
      return '$subject stayed $side range at $val$rng.';
    }
    if ((obs.trajectory == TrajectoryKind.worsening ||
            (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                ((obs.direction == Direction.high &&
                        obs.changeDirection == NlgChangeDirection.up) ||
                    (obs.direction == Direction.low &&
                        obs.changeDirection == NlgChangeDirection.down)))) &&
        obs.previousValue != null &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final verb = obs.direction == Direction.high ? 'rose' : 'fell';
      final side = obs.direction == Direction.high ? 'above' : 'below';
      final qualifier = obs.trajectory == TrajectoryKind.worsening
          ? 'further '
          : '';
      return '$subject $verb $qualifier$side range ${_prevPairText(obs)}$rng.';
    }
    if (obs.trajectory == TrajectoryKind.partialImprovement &&
        obs.previousValue != null &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final side = obs.direction == Direction.high ? 'above' : 'below';
      return '$subject improved ${_prevPairText(obs)}, still $side range$rng.';
    }
    if (obs.direction == Direction.high) {
      return '$subject $bePres above range at $val$rng.';
    }
    if (obs.direction == Direction.low) {
      return '$subject $bePres below range at $val$rng.';
    }
    return '$subject $bePres outside range at $val$rng.';
  }

  String _reportMetricToken(
    NormalizedObservation obs, {
    required bool isUrineFrame,
    required bool includeRef,
    required bool includePrev,
    CauseId? clusterCause,
  }) {
    String name;
    if (isUrineFrame && obs.urineAnalyteKind != UrineAnalyteKind.none) {
      name = _urineAnalyteWord(obs.urineAnalyteKind);
    } else if (clusterCause == CauseId.hepaticFunction ||
        clusterCause == CauseId.thyroidRegulation ||
        clusterCause == CauseId.renalFiltration) {
      name = inSentenceMetricName(obs.name);
    } else {
      name =
          _shortAcronymGlossByCode[obs.canonicalCode] ??
          inSentenceMetricName(obs.name);
    }
    name = stripInnerParens(name);
    if (obs.isQualitative) {
      if (includePrev && obs.previousValue != null) {
        return '$name (${obs.value.toLowerCase()}, previously ${obs.previousValue!.toLowerCase()})';
      }
      return '$name (${obs.value.toLowerCase()})';
    }
    final parts = [formatValueUnit(obs.value, obs.unit, locale: locale)];
    if (includeRef) {
      final rngTxt = formatParsedRangeLay(
        obs.parsedRange,
        fallbackText: obs.rangeText,
        unit: obs.unit,
        locale: locale,
      );
      if (rngTxt.isNotEmpty) parts.add(rngTxt);
    }
    if (includePrev &&
        obs.previousValue != null &&
        obs.previousValue != obs.value) {
      final prevU = obs.previousUnit.isNotEmpty
          ? humanizeUnit(obs.previousUnit)
          : humanizeUnit(obs.unit);
      final currU = humanizeUnit(obs.unit);
      final prevTxt = (prevU.isNotEmpty && currU.isNotEmpty && prevU != currU)
          ? formatValueUnit(
              obs.previousValue!,
              obs.previousUnit,
              locale: locale,
            )
          : (currU == '%'
                ? '${formatNumericToken(obs.previousValue!, locale: locale)}%'
                : formatNumericToken(obs.previousValue!, locale: locale));
      parts.add('previously $prevTxt');
    }
    return '$name (${parts.join(', ')})';
  }

  String _urineDetectedPhrase(
    NormalizedObservation obs, {
    required bool includePrev,
  }) {
    final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
    final valL = obs.value.toLowerCase();
    final base =
        (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
            obs.qualitativeGrade == QualitativeGradeKind.small)
        ? 'a small amount of blood'
        : '$valL $analyte';
    if (includePrev && obs.previousValue != null) {
      return '$base (previously ${obs.previousValue!.toLowerCase()})';
    }
    return base;
  }

  String _reportBucketClause(
    List<NormalizedObservation> obsList, {
    required Severity severity,
    required String directionWord,
    required bool isUrineFrame,
    required bool includeRef,
    required bool includePrev,
    CauseId? clusterCause,
  }) {
    if (directionWord == 'abnormal') {
      if (isUrineFrame && obsList.every((o) => o.isQualitative)) {
        final prevs = {
          for (final o in obsList)
            if (o.previousValue != null) o.previousValue!.toLowerCase(),
        };
        final allHavePrev = obsList.every((o) => o.previousValue != null);
        var sharedPrevTail = '';
        var perItemPrev = includePrev;
        if (includePrev && allHavePrev && prevs.length == 1) {
          final quant = obsList.length == 2 ? 'both' : 'all';
          sharedPrevTail = ' ($quant previously ${prevs.first})';
          perItemPrev = false;
        }
        final qtyItems = [
          for (final o in obsList)
            if (_isQualQuantityGrade(o.qualitativeGrade)) o,
        ];
        final posItems = [
          for (final o in obsList)
            if (!_isQualQuantityGrade(o.qualitativeGrade)) o,
        ];
        final clauses = <String>[];
        if (qtyItems.isNotEmpty) {
          final qtyPhrases = [
            for (final o in qtyItems)
              _urineDetectedPhrase(o, includePrev: perItemPrev),
          ];
          clauses.add('detected ${listItems(qtyPhrases)}');
        }
        if (posItems.isNotEmpty) {
          final allPositive = posItems.every(
            (o) => o.qualitativeGrade == QualitativeGradeKind.positive,
          );
          if (allPositive && posItems.length > 1 && !perItemPrev) {
            final analytes = [
              for (final o in posItems) _urineAnalyteWord(o.urineAnalyteKind),
            ];
            clauses.add('tested positive for ${listItems(analytes)}');
          } else {
            final posPhrases = [
              for (final o in posItems)
                () {
                  final analyte = _urineAnalyteWord(o.urineAnalyteKind);
                  final valL = o.value.toLowerCase();
                  final prevS = (perItemPrev && o.previousValue != null)
                      ? ' (previously ${o.previousValue!.toLowerCase()})'
                      : '';
                  return o.qualitativeGrade == QualitativeGradeKind.positive
                      ? 'positive for $analyte$prevS'
                      : '$valL for $analyte$prevS';
                }(),
            ];
            clauses.add('tested ${listItems(posPhrases)}');
          }
        }
        final flag = severity == Severity.critical ? ', flagged critical' : '';
        return '${clauses.join(' and ')}$sharedPrevTail$flag';
      }
      final tokens = [
        for (final o in obsList)
          _reportMetricToken(
            o,
            isUrineFrame: isUrineFrame,
            includeRef: includeRef,
            includePrev: includePrev,
            clusterCause: clusterCause,
          ),
      ];
      final plural =
          obsList.length > 1 || metricNumber(obsList.first.name) == _p;
      final word = severity == Severity.critical
          ? 'critically abnormal'
          : 'abnormal';
      return '${listItems(tokens)} ${plural ? 'were' : 'was'} $word';
    }
    final tokens = [
      for (final o in obsList)
        _reportMetricToken(
          o,
          isUrineFrame: isUrineFrame,
          includeRef: includeRef,
          includePrev: includePrev,
          clusterCause: clusterCause,
        ),
    ];
    final plural = obsList.length > 1 || metricNumber(obsList.first.name) == _p;
    final be = plural ? 'are' : 'is';
    if (severity == Severity.critical) {
      return '${listItems(tokens)} $be critically $directionWord';
    }
    return '${listItems(tokens)} $be $directionWord';
  }

  ({String kind, String lead, String body}) reportClusterParts(
    ObservationCluster cluster, {
    int maxWords = 34,
  }) {
    final obsAll = cluster.allObservations;
    final isUrine = cluster.causeId == CauseId.urinaryFindings;
    final lead = topicFrame(
      cluster.causeId,
      obsAll,
      frameKey: cluster.topicFrameKey,
    );

    final buckets = <(String, List<NormalizedObservation>)>[
      if (cluster.highBucket.isNotEmpty) ('high', cluster.highBucket),
      if (cluster.lowBucket.isNotEmpty) ('low', cluster.lowBucket),
      if (cluster.abnormalBucket.isNotEmpty)
        ('abnormal', cluster.abnormalBucket),
    ];

    ({String kind, String lead, String body}) build(bool incRef, bool incPrev) {
      final clauses = [
        for (final (dw, bObs) in buckets)
          _reportBucketClause(
            bObs,
            severity: cluster.severity,
            directionWord: dw,
            isUrineFrame: isUrine,
            includeRef: incRef,
            includePrev: incPrev,
            clusterCause: cluster.causeId,
          ),
      ];
      final String body;
      if (clauses.length == 1) {
        body = clauses.first;
      } else if (clauses.length == 2) {
        final conn =
            (buckets[0].$1 == 'abnormal' || buckets[1].$1 == 'abnormal')
            ? ' and '
            : ' while ';
        body = '${clauses[0]}$conn${clauses[1]}';
      } else {
        body = '${clauses[0]}, ${clauses[1]}, and ${clauses[2]}';
      }
      if (clauses.length == 1 && isUrine) {
        if (clauses.first.startsWith('tested ')) {
          return (
            kind: 'urineTested',
            lead: lead,
            body: clauses.first.substring('tested '.length),
          );
        }
        if (clauses.first.startsWith('detected ')) {
          return (kind: 'urineDetected', lead: lead, body: clauses.first);
        }
      }
      return (kind: 'cluster', lead: lead, body: body);
    }

    final attempts = cluster.includeReferenceRange
        ? const [(true, true), (false, true), (true, false), (false, false)]
        : const [(false, true), (false, false)];
    var parts = build(false, false);
    for (final (incRef, incPrev) in attempts) {
      parts = build(incRef, incPrev);
      final line = switch (parts.kind) {
        'urineTested' => 'Urine tests were ${parts.body}.',
        'urineDetected' => 'Urine tests ${parts.body}.',
        _ => '${parts.lead} ${parts.body}.',
      };
      if (_wordCount(line) <= maxWords) return parts;
    }
    return parts;
  }

  @override
  String reportClusterBullet(ObservationCluster cluster, {int maxWords = 34}) {
    final parts = reportClusterParts(cluster, maxWords: maxWords);
    return switch (parts.kind) {
      'urineTested' => 'Urine tests were ${parts.body}.',
      'urineDetected' => 'Urine tests ${parts.body}.',
      _ => '${parts.lead} ${parts.body}.',
    };
  }

  String _compactOverflowObsToken(
    NormalizedObservation obs, {
    required bool includeDir,
    required bool includeVal,
    required bool firstPerson,
  }) {
    if (obs.isQualitative && obs.urineAnalyteKind != UrineAnalyteKind.none) {
      final valL = obs.value.toLowerCase();
      final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
      final loc = firstPerson ? 'in my urine' : 'in urine';
      if (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
          obs.qualitativeGrade == QualitativeGradeKind.small &&
          includeVal) {
        return 'a small amount of blood $loc';
      }
      if (includeVal) {
        if (_isQualQuantityGrade(obs.qualitativeGrade)) {
          return '$valL $analyte $loc';
        }
        if (obs.qualitativeGrade == QualitativeGradeKind.positive) {
          return '$analyte $loc';
        }
        return '$analyte ($valL) $loc';
      }
      return _urinePatientPhrase(obs.urineAnalyteKind, withMy: firstPerson);
    }

    final String name;
    if (firstPerson) {
      name = _visitMetricName(obs);
    } else if (obs.canonicalCode == '3016-3' ||
        obs.name.trim().toLowerCase() == 'tsh') {
      name = 'thyroid hormone TSH';
    } else {
      name = inSentenceMetricName(obs.name);
    }
    var dirPrefix = '';
    if (includeDir && !obs.isQualitative) {
      if (obs.direction == Direction.high) dirPrefix = 'high ';
      if (obs.direction == Direction.low) dirPrefix = 'low ';
    }
    if (!includeVal) return '$dirPrefix$name';
    if (obs.isQualitative) return '$name (${obs.value.toLowerCase()})';
    return '$dirPrefix$name (${formatValueUnit(obs.value, obs.unit, locale: locale)})';
  }

  String reportOverflowItems(OverflowPlan overflow, {int maxWords = 34}) {
    final prefix = overflow.severity == Severity.critical
        ? 'Also critically flagged'
        : 'Also outside range';
    final obsAll = overflow.allObservations;
    var items = '';
    for (final (incDir, incVal) in const [
      (true, true),
      (true, false),
      (false, false),
    ]) {
      final tokens = [
        for (final o in obsAll)
          _compactOverflowObsToken(
            o,
            includeDir: incDir,
            includeVal: incVal,
            firstPerson: false,
          ),
      ];
      items = listItems(tokens);
      if (_wordCount('$prefix: $items.') <= maxWords) return items;
    }
    return items;
  }

  @override
  String reportOverflowBullet(OverflowPlan overflow, {int maxWords = 34}) {
    final prefix = overflow.severity == Severity.critical
        ? 'Also critically flagged'
        : 'Also outside range';
    return '$prefix: ${reportOverflowItems(overflow, maxWords: maxWords)}.';
  }

  /// The first [maxNamedImproved] results by name. The caller adds how many
  /// more there are.
  String reportImprovedMultiItems(List<NormalizedObservation> improved) {
    final parts = [
      for (final o in improved.take(maxNamedImproved))
        '${stripInnerParens(_shortAcronymGlossByCode[o.canonicalCode] ?? inSentenceMetricName(o.name))} (${formatValueUnit(o.value, o.unit, locale: locale)})',
    ];
    return capitalizeFirst(
      improved.length > maxNamedImproved ? parts.join(', ') : listItems(parts),
    );
  }

  @override
  String reportImprovedBullet(
    List<NormalizedObservation> improved,
    (String, GrammaticalNumber)? layPhraseForSolo,
  ) {
    if (improved.length == 1) {
      final o = improved.first;
      final subject = layPhraseForSolo != null
          ? capitalizeFirst(layPhraseForSolo.$1)
          : sentenceStartMetricName(o.name);
      if (o.previousValue != null &&
          (o.previousValue != o.value ||
              UnitParser.canonicalize(
                    o.previousUnit,
                    allowDimensionlessOne: true,
                  ) !=
                  UnitParser.canonicalize(
                    o.unit,
                    allowDimensionlessOne: true,
                  ))) {
        return '$subject improved ${_prevPairText(o)}, back in range.';
      }
      return '$subject (${formatValueUnit(o.value, o.unit, locale: locale)}) returned to normal.';
    }
    final more = improved.length - maxNamedImproved;
    final moreText = more > 0 ? ', and $more more' : '';
    return '${reportImprovedMultiItems(improved)}$moreText returned to normal.';
  }

  @override
  String reportNotableShiftBullet(
    List<NormalizedObservation> shifts,
    (String, GrammaticalNumber)? layPhraseForSolo,
  ) {
    if (shifts.length == 1) {
      final o = shifts.first;
      final subject = layPhraseForSolo != null
          ? capitalizeFirst(layPhraseForSolo.$1)
          : sentenceStartMetricName(o.name);
      final rngTxt = formatParsedRangeLay(
        o.parsedRange,
        fallbackText: o.rangeText,
        unit: o.unit,
        locale: locale,
      );
      final rng = rngTxt.isNotEmpty ? ' ($rngTxt)' : '';
      if (o.previousValue != null) {
        return '$subject stayed in range, shifting ${_prevPairText(o)}$rng.';
      }
      return '$subject stayed in range at ${formatValueUnit(o.value, o.unit, locale: locale)}$rng.';
    }
    final parts = [
      for (final o in shifts.take(2))
        o.previousValue != null
            ? '${inSentenceMetricName(o.name)} (${_prevPairText(o).replaceFirst('from ', '')})'
            : '${inSentenceMetricName(o.name)} (${formatValueUnit(o.value, o.unit, locale: locale)})',
    ];
    if (shifts.length > 2) {
      return 'In-range shifts near limits: ${parts.join(', ')}, and others.';
    }
    return 'In-range shifts near limits: ${listItems(parts)}.';
  }

  @override
  String reportAroundGroups(
    List<AroundContextGroup> groups, {
    int maxWords = 34,
  }) {
    final renderedGroups = <(String, List<String>)>[];
    for (final grp in groups) {
      final tag = _windowShortTag(grp.windowKind, grp.window);
      final vals = <String>[];
      for (final it in grp.items) {
        if (it.label.trim().isEmpty || it.value.trim().isEmpty) continue;
        final lbl = _aroundMetricLabel(it.metricKind, it.label);
        final val = it.normalizedValue.isNotEmpty
            ? it.normalizedValue
            : it.value.trim();
        vals.add('$lbl $val');
      }
      if (vals.isNotEmpty) renderedGroups.add((tag, vals));
    }
    if (renderedGroups.isEmpty) return '';

    String format(List<(String, List<String>)> grps) {
      final parts = [
        for (final (tag, vals) in grps)
          tag.isNotEmpty ? '${vals.join(', ')} ($tag)' : vals.join(', '),
      ];
      return 'Around this test: ${parts.join('; ')}.';
    }

    var line = format(renderedGroups);
    while (_wordCount(line) > maxWords &&
        renderedGroups.fold<int>(0, (sum, g) => sum + g.$2.length) > 1) {
      final last = renderedGroups.last;
      if (last.$2.length > 1) {
        renderedGroups[renderedGroups.length - 1] = (
          last.$1,
          last.$2.sublist(0, last.$2.length - 1),
        );
      } else {
        renderedGroups.removeLast();
      }
      line = format(renderedGroups);
    }
    return line;
  }

  // --- Visit Prep ---

  String _visitExtraSignalTail({
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final extras = <String>[
      if (hasHba1cDiscordance) 'an HbA1c–home glucose gap',
      if (hasSalientHomeChange ||
          homeChangeSummaryKind != HomeChangeSummaryKind.none)
        switch (homeChangeSummaryKind) {
          HomeChangeSummaryKind.singleWeight => 'a notable weight change',
          HomeChangeSummaryKind.singleVital => 'a notable home vital change',
          HomeChangeSummaryKind.singleMeasurement =>
            'a notable home measurement change',
          HomeChangeSummaryKind.multiVitals => 'notable home vital changes',
          HomeChangeSummaryKind.multiMeasurements =>
            'notable home health changes',
          HomeChangeSummaryKind.none => 'notable home vital changes',
        },
    ];
    return extras.isEmpty ? '' : ', alongside ${listItems(extras)}';
  }

  @override
  String visitCriticalSummary(
    List<SummaryArea> critAreas,
    bool hasOthers, {
    bool hasExtraCritical = false,
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final labels = _areaLabels(critAreas);
    final areaText = hasExtraCritical
        ? '${labels.join(', ')}, and other critical areas'
        : listItems(labels);
    final tail = hasOthers ? ', plus other areas outside range' : '';
    final extra = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    return 'Urgent review needed for $areaText$tail$extra.';
  }

  @override
  String visitShiftsAndUnretestedSummary(
    List<SummaryArea> shiftAreas,
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final extra = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    if (hasExtra) {
      final labels = _areaLabels([...shiftAreas, ...unretAreas]).toSet();
      return '${capitalizeFirst(labels.join(', '))}, and other areas need review at this visit$extra.';
    }
    final sText = capitalizeFirst(listItems(_areaLabels(shiftAreas)));
    final uText = listItems(_earlierAreaLabels(unretAreas));
    final uPlural =
        unretAreas.length > 1 || summaryAreaNumber(unretAreas.first) == _p;
    final needVerb = uPlural ? 'need' : 'needs';
    return '$sText shifted outside range; earlier $uText still $needVerb follow-up$extra.';
  }

  @override
  String visitShiftsOnlySummary(
    List<SummaryArea> shiftAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final labels = _areaLabels(shiftAreas);
    final extra = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    if (hasExtra) {
      return '${capitalizeFirst(labels.join(', '))}, and other areas shifted outside range$extra — review at this visit.';
    }
    return '${capitalizeFirst(listItems(labels))} shifted outside range$extra — review at this visit.';
  }

  @override
  String visitUnretestedOnlySummary(
    List<SummaryArea> unretAreas,
    bool hasExtra, {
    bool hasHba1cDiscordance = false,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final extra = _visitExtraSignalTail(
      hasHba1cDiscordance: hasHba1cDiscordance,
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    if (hasExtra) {
      final labels = _earlierAreaLabels(unretAreas);
      return "Earlier ${labels.join(', ')}, and other areas were outside range and haven't been rechecked$extra.";
    }
    final uText = listItems(_earlierAreaLabels(unretAreas));
    final uPlural =
        unretAreas.length > 1 || summaryAreaNumber(unretAreas.first) == _p;
    final beV = uPlural ? 'were' : 'was';
    final haveV = uPlural ? "haven't" : "hasn't";
    return 'Earlier $uText $beV outside range and $haveV been rechecked$extra.';
  }

  @override
  String visitHba1cOnlySummary({
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final tail = _visitExtraSignalTail(
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    return 'Your HbA1c and home glucose averages differ — review at this visit$tail.';
  }

  String _visitTrendMetricName(InRangeTrend trend) {
    if (trend.isHba1c) return 'HbA1c';
    return inSentenceMetricName(
      trend.test.trim().isNotEmpty ? trend.test : 'a result',
    );
  }

  @override
  String visitTrendsOnlySummary(
    List<InRangeTrend> trends, {
    VisitLabState labState = VisitLabState.steady,
    bool hasSalientHomeChange = false,
    HomeChangeSummaryKind homeChangeSummaryKind = HomeChangeSummaryKind.none,
  }) {
    final names = [for (final t in trends) _visitTrendMetricName(t)];
    final prefix =
        _unsettledLabsClause(labState) ?? 'Your results stayed in range';
    final base = '$prefix, though ${listItems(names)} shifted — worth watching';
    final tail = _visitExtraSignalTail(
      hasSalientHomeChange: hasSalientHomeChange,
      homeChangeSummaryKind: homeChangeSummaryKind,
    );
    return '$base$tail.';
  }

  @override
  String visitHomesOnlySummary(
    List<NlgHomeMetricChange> homes, {
    VisitLabState labState = VisitLabState.steady,
  }) {
    final names = [
      for (final h in homes) _friendlyHomeMetric(h.metricKind, h.metric),
    ];
    final prefix = labState == VisitLabState.none
        ? 'No lab results in this period'
        : _unsettledLabsClause(labState) ?? 'Your labs stayed in range';
    return '$prefix, while ${listItems(names)} shifted — worth talking about.';
  }

  @override
  String visitQuietSummary({VisitLabState labState = VisitLabState.steady}) {
    return switch (labState) {
      VisitLabState.nonUrgent =>
        'Your labs needed no follow-up since your last visit.',
      VisitLabState.none => 'No lab changes in this period.',
      VisitLabState.outsideNotDue ||
      VisitLabState.retestedLater ||
      VisitLabState.unranged => '${_unsettledLabsClause(labState)}.',
      VisitLabState.steady =>
        'Your lab results stayed steady since your last visit.',
    };
  }

  /// The opening that replaces "stayed in range" when that is not true.
  String? _unsettledLabsClause(VisitLabState state) => switch (state) {
    VisitLabState.nonUrgent => 'Your labs needed no follow-up',
    VisitLabState.outsideNotDue =>
      'An out-of-range lab result needs no retest yet',
    VisitLabState.retestedLater =>
      'An out-of-range lab result was retested after this period',
    VisitLabState.unranged => 'Some lab results have no range to compare with',
    VisitLabState.steady || VisitLabState.none => null,
  };

  String _visitMetricName(NormalizedObservation obs) =>
      obs.isHba1c ? 'HbA1c' : inSentenceMetricName(obs.name);

  (String, GrammaticalNumber) _visitSubject(NormalizedObservation obs) {
    if (obs.isQualitative && obs.urineAnalyteKind != UrineAnalyteKind.none) {
      return (
        _urinePatientPhrase(obs.urineAnalyteKind, withMy: true),
        _urineAnalyteNumber(obs.urineAnalyteKind),
      );
    }
    return ('my ${_visitMetricName(obs)}', metricNumber(obs.name));
  }

  String _visitClauseText(
    NormalizedObservation obs, {
    required bool withMy,
    required bool includeVal,
    bool isCritical = false,
  }) {
    final critQual = isCritical ? ' (critically abnormal)' : '';
    if (obs.isQualitative && obs.urineAnalyteKind != UrineAnalyteKind.none) {
      final subj = _urinePatientPhrase(obs.urineAnalyteKind, withMy: withMy);
      final isPlural = _urineAnalyteNumber(obs.urineAnalyteKind) == _p;
      if (!includeVal) {
        return '$subj tested ${isCritical ? 'critically abnormal' : 'abnormal'}';
      }
      final valL = obs.value.toLowerCase();
      final loc = withMy ? 'in my urine' : 'in urine';
      if (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
          obs.qualitativeGrade == QualitativeGradeKind.small) {
        return 'a small amount of blood appeared $loc$critQual';
      }
      if (_isQualQuantityGrade(obs.qualitativeGrade)) {
        final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
        final bePast = isPlural ? 'were' : 'was';
        return '$valL $analyte $bePast detected $loc$critQual';
      }
      return '$subj tested $valL$critQual';
    }

    final nm = inSentenceMetricName(obs.name);
    final subj = withMy ? 'my $nm' : nm;
    final bePres = metricNumber(obs.name) == _p ? 'are' : 'is';
    if (obs.isQualitative) {
      if (!includeVal) {
        return '$subj tested ${isCritical ? 'critically abnormal' : 'abnormal'}';
      }
      return '$subj tested ${obs.value.toLowerCase()}$critQual';
    }

    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final alignedUp =
        obs.direction == Direction.high &&
        obs.changeDirection == NlgChangeDirection.up;
    final alignedDown =
        obs.direction == Direction.low &&
        obs.changeDirection == NlgChangeDirection.down;
    if (alignedUp) {
      if (isCritical) {
        return includeVal
            ? '$subj rose critically high to $val'
            : '$subj rose critically high';
      }
      return includeVal ? '$subj rose to $val' : '$subj rose above range';
    }
    if (alignedDown) {
      if (isCritical) {
        return includeVal
            ? '$subj dropped critically low to $val'
            : '$subj dropped critically low';
      }
      return includeVal ? '$subj fell to $val' : '$subj dropped below range';
    }
    final side = isCritical
        ? switch (obs.direction) {
            Direction.high => 'critically high',
            Direction.low => 'critically low',
            _ => 'critically outside range',
          }
        : switch (obs.direction) {
            Direction.high => 'high',
            Direction.low => 'low',
            _ => 'outside range',
          };
    return includeVal ? '$subj $bePres $side at $val' : '$subj $bePres $side';
  }

  String visitCriticalUrineBase(NormalizedObservation obs) {
    final valL = obs.value.toLowerCase();
    final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
    if (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
        obs.qualitativeGrade == QualitativeGradeKind.small) {
      return 'a small amount of blood was detected in my urine';
    }
    if (_isQualQuantityGrade(obs.qualitativeGrade)) {
      final verb = _urineAnalyteNumber(obs.urineAnalyteKind) == _p
          ? 'were'
          : 'was';
      return '$valL $analyte $verb detected in my urine';
    }
    return '$analyte tested $valL in my urine';
  }

  @override
  String visitSingleShiftQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  }) {
    final isCrit = obs.severity == Severity.critical;
    final (subj, num) = _visitSubject(obs);
    final isPlural = num == _p;
    final bePres = isPlural ? 'are' : 'is';
    final bePast = isPlural ? 'were' : 'was';
    final pronObj = isPlural ? 'them' : 'it';

    // Dispatch on (severity, trajectory) BEFORE numeric vs. qualitative.
    if (isCrit) {
      if (obs.isQualitative) {
        final valL = obs.value.toLowerCase();
        if (obs.urineAnalyteKind != UrineAnalyteKind.none) {
          final prevP = (obs.previousValue != null && !compact)
              ? ' (previously ${obs.previousValue!.toLowerCase()})'
              : '';
          final base = visitCriticalUrineBase(obs);
          return '${capitalizeFirst(base)} and flagged critical$prevP — do I need urgent follow-up?';
        }
        return '${capitalizeFirst(subj)} tested $valL and $bePast flagged critical — do I need urgent follow-up?';
      }
      final val = formatValueUnit(obs.value, obs.unit, locale: locale);
      if (obs.direction != Direction.high && obs.direction != Direction.low) {
        return '${capitalizeFirst(subj)} $bePres critically outside range at $val — do I need urgent follow-up?';
      }
      final dirWord = obs.direction == Direction.high ? 'high' : 'low';
      final alignedChange =
          (obs.direction == Direction.high &&
              obs.changeDirection == NlgChangeDirection.up) ||
          (obs.direction == Direction.low &&
              obs.changeDirection == NlgChangeDirection.down);
      if (obs.previousValue != null &&
          !compact &&
          alignedChange &&
          (obs.trajectory == TrajectoryKind.worsening ||
              obs.trajectory == TrajectoryKind.newlyAbnormal)) {
        final verb = obs.direction == Direction.high ? 'rose' : 'dropped';
        return (frameIndex % 2 == 0)
            ? '${capitalizeFirst(subj)} $verb critically $dirWord ${_prevPairText(obs)} — do I need urgent follow-up?'
            : 'How urgently should we act since $subj $verb critically $dirWord ${_prevPairText(obs)}?';
      }
      if (obs.previousValue != null &&
          !compact &&
          obs.trajectory == TrajectoryKind.partialImprovement) {
        return '${capitalizeFirst(subj)} improved ${_prevPairText(obs)}, though still critically $dirWord — how urgently should we act?';
      }
      return (frameIndex % 2 == 0)
          ? '${capitalizeFirst(subj)} $bePres critically $dirWord at $val — do I need urgent follow-up?'
          : 'Do I need urgent follow-up for $subj at $val (critically $dirWord)?';
    }

    if (obs.isQualitative) {
      final valL = obs.value.toLowerCase();
      if (obs.urineAnalyteKind != UrineAnalyteKind.none) {
        final analyte = _urineAnalyteWord(obs.urineAnalyteKind);
        final prevP = (obs.previousValue != null && !compact)
            ? ' (previously ${obs.previousValue!.toLowerCase()})'
            : '';
        final String base;
        if (obs.urineAnalyteKind == UrineAnalyteKind.blood &&
            obs.qualitativeGrade == QualitativeGradeKind.small) {
          base = 'a small amount of blood was detected in my urine';
        } else if (_isQualQuantityGrade(obs.qualitativeGrade)) {
          final verb = _urineAnalyteNumber(obs.urineAnalyteKind) == _p
              ? 'were'
              : 'was';
          base = '$valL $analyte $verb detected in my urine';
        } else {
          base = '$analyte tested $valL in my urine';
        }
        return switch (frameIndex % 3) {
          0 => '${capitalizeFirst(base)}$prevP — should we check why?',
          1 => 'Could we check why $base$prevP?',
          _ => 'Should we follow up because $base$prevP?',
        };
      }
      if (obs.trajectory == TrajectoryKind.persistent ||
          (obs.previousValue != null &&
              obs.previousValue!.trim().toLowerCase() == valL)) {
        return '${capitalizeFirst(subj)} remained $valL — should we check why?';
      }
      if (obs.previousValue != null && !compact) {
        return '${capitalizeFirst(subj)} changed from ${obs.previousValue!.toLowerCase()} to $valL — should we check why?';
      }
      return 'Should we check why $subj tested $valL?';
    }

    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    if ((obs.trajectory == TrajectoryKind.worsening ||
            (obs.trajectory == TrajectoryKind.newlyAbnormal &&
                ((obs.direction == Direction.high &&
                        obs.changeDirection == NlgChangeDirection.up) ||
                    (obs.direction == Direction.low &&
                        obs.changeDirection == NlgChangeDirection.down)))) &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final verb = obs.direction == Direction.high ? 'rose' : 'fell';
      final verbIng = obs.direction == Direction.high ? 'rising' : 'dropping';
      final span = (!compact && obs.previousValue != null)
          ? _prevPairText(obs)
          : 'to $val';
      return switch (frameIndex % 4) {
        0 => '${capitalizeFirst(subj)} $verb $span — should we follow up?',
        1 => 'Could we review $subj, which $verb $span?',
        2 => 'Should we check why $subj $verb $span?',
        _ =>
          (!compact && obs.previousValue != null)
              ? 'What might explain $subj $verbIng $span?'
              : 'Why did $subj shift $span?',
      };
    }

    if (obs.trajectory == TrajectoryKind.partialImprovement &&
        obs.previousValue != null &&
        !compact &&
        (obs.direction == Direction.high || obs.direction == Direction.low)) {
      final side = obs.direction == Direction.high ? 'high' : 'low';
      return (frameIndex % 2 == 0)
          ? '${capitalizeFirst(subj)} improved ${_prevPairText(obs)}, still $side — should we follow up?'
          : 'Since $subj improved ${_prevPairText(obs)} but $bePres still $side, should we keep checking $pronObj?';
    }

    final side = switch (obs.direction) {
      Direction.high => 'above',
      Direction.low => 'below',
      _ => 'outside',
    };
    if (obs.trajectory == TrajectoryKind.persistent) {
      return '${capitalizeFirst(subj)} stayed $side range at $val — should we follow up?';
    }
    return (frameIndex % 2 == 0)
        ? 'Could we check why $subj $bePres $side range at $val?'
        : '${capitalizeFirst(subj)} $bePres $side range at $val — should we follow up?';
  }

  String _bucketShiftVerb(
    List<NormalizedObservation> obsList,
    Direction direction, {
    bool isCritical = false,
  }) {
    if (direction == Direction.high) {
      if (isCritical) {
        return obsList.every((o) => o.changeDirection == NlgChangeDirection.up)
            ? 'rose critically high'
            : 'are critically high';
      }
      return obsList.every((o) => o.changeDirection == NlgChangeDirection.up)
          ? 'rose above range'
          : 'are high';
    }
    if (isCritical) {
      return obsList.every((o) => o.changeDirection == NlgChangeDirection.down)
          ? 'dropped critically low'
          : 'are critically low';
    }
    return obsList.every((o) => o.changeDirection == NlgChangeDirection.down)
        ? 'dropped below range'
        : 'are low';
  }

  ({String variant, String body}) visitMultiShiftParts(
    ObservationCluster cluster,
    int frameIndex, {
    required bool compact,
    int maxWords = 26,
  }) {
    final isCrit = cluster.severity == Severity.critical;

    String renderBody(bool includeVal) {
      final bucketParts = <String>[];
      final hasOppositePair =
          cluster.highBucket.isNotEmpty &&
          cluster.lowBucket.isNotEmpty &&
          cluster.abnormalBucket.isEmpty;

      if (cluster.highBucket.isNotEmpty) {
        if (cluster.highBucket.length == 1) {
          bucketParts.add(
            _visitClauseText(
              cluster.highBucket.first,
              withMy: true,
              includeVal: includeVal,
              isCritical: isCrit,
            ),
          );
        } else {
          final items = [
            for (final o in cluster.highBucket)
              includeVal
                  ? '${_visitMetricName(o)} (${formatValueUnit(o.value, o.unit, locale: locale)})'
                  : _visitMetricName(o),
          ];
          final verb = _bucketShiftVerb(
            cluster.highBucket,
            Direction.high,
            isCritical: isCrit,
          );
          bucketParts.add('my ${listItems(items)} $verb');
        }
      }

      if (cluster.lowBucket.isNotEmpty) {
        final keepMy = bucketParts.isEmpty || hasOppositePair;
        if (cluster.lowBucket.length == 1) {
          bucketParts.add(
            _visitClauseText(
              cluster.lowBucket.first,
              withMy: keepMy,
              includeVal: includeVal,
              isCritical: isCrit,
            ),
          );
        } else {
          final items = [
            for (final o in cluster.lowBucket)
              includeVal
                  ? '${_visitMetricName(o)} (${formatValueUnit(o.value, o.unit, locale: locale)})'
                  : _visitMetricName(o),
          ];
          final prefix = keepMy ? 'my ' : '';
          final verb = _bucketShiftVerb(
            cluster.lowBucket,
            Direction.low,
            isCritical: isCrit,
          );
          bucketParts.add('$prefix${listItems(items)} $verb');
        }
      }

      if (cluster.abnormalBucket.isNotEmpty) {
        if (cluster.abnormalBucket.length == 1) {
          bucketParts.add(
            _visitClauseText(
              cluster.abnormalBucket.first,
              withMy: bucketParts.isEmpty,
              includeVal: includeVal,
              isCritical: isCrit,
            ),
          );
        } else {
          final abnLabel = isCrit
              ? 'tested critically abnormal'
              : 'tested abnormal';
          final allUrineQual = cluster.abnormalBucket.every(
            (o) =>
                o.isQualitative && o.urineAnalyteKind != UrineAnalyteKind.none,
          );
          if (allUrineQual) {
            final items = [
              for (final o in cluster.abnormalBucket)
                () {
                  final analyte = _urineAnalyteWord(o.urineAnalyteKind);
                  if (!includeVal) return analyte;
                  final valL = o.value.toLowerCase();
                  if (o.urineAnalyteKind == UrineAnalyteKind.blood &&
                      o.qualitativeGrade == QualitativeGradeKind.small) {
                    return 'a small amount of blood';
                  }
                  if (_isQualQuantityGrade(o.qualitativeGrade)) {
                    return '$valL $analyte';
                  }
                  if (o.qualitativeGrade == QualitativeGradeKind.positive) {
                    return analyte;
                  }
                  return '$analyte ($valL)';
                }(),
            ];
            final critTail = isCrit ? ' (critically abnormal)' : '';
            bucketParts.add(
              'urine tests detected ${listItems(items)}$critTail',
            );
          } else {
            final hasNonQual = cluster.abnormalBucket.any(
              (o) => !o.isQualitative,
            );
            final items = [
              for (final o in cluster.abnormalBucket)
                o.isQualitative
                    ? _compactOverflowObsToken(
                        o,
                        includeDir: false,
                        includeVal: includeVal,
                        firstPerson: true,
                      )
                    : (includeVal
                          ? '${inSentenceMetricName(o.name)} (${formatValueUnit(o.value, o.unit, locale: locale)})'
                          : inSentenceMetricName(o.name)),
            ];
            final firstIsQual = cluster.abnormalBucket.first.isQualitative;
            final prefix = (hasNonQual && !firstIsQual && bucketParts.isEmpty)
                ? 'my '
                : '';
            bucketParts.add('$prefix${listItems(items)} $abnLabel');
          }
        }
      }

      if (bucketParts.length == 1) return bucketParts.first;
      if (bucketParts.length == 2) {
        final conn =
            (cluster.highBucket.isNotEmpty && cluster.lowBucket.isNotEmpty)
            ? ' while '
            : ' and ';
        return '${bucketParts[0]}$conn${bucketParts[1]}';
      }
      return '${bucketParts[0]}, ${bucketParts[1]}, and ${bucketParts[2]}';
    }

    ({String variant, String body}) wrap(String body) {
      if (isCrit) return (variant: 'critical', body: body);
      final slot = frameIndex % 4;
      if (slot == 1 && !body.startsWith('urine ')) {
        return (variant: 's1', body: body);
      }
      if (slot == 2) return (variant: 's2', body: body);
      if (slot == 3 && !body.startsWith('urine ')) {
        return (variant: 's3', body: body);
      }
      return (variant: 'tail${frameIndex % 3}', body: body);
    }

    String formatEnglish(({String variant, String body}) p) =>
        switch (p.variant) {
          'critical' =>
            '${capitalizeFirst(p.body)} — do I need urgent follow-up?',
          's1' => 'Could we review why ${p.body}?',
          's2' => '${capitalizeFirst(p.body)} — should we look into that?',
          's3' => 'Should we check why ${p.body}?',
          'tail0' => '${capitalizeFirst(p.body)} — should we follow up?',
          'tail1' => '${capitalizeFirst(p.body)} — should we look into that?',
          _ => '${capitalizeFirst(p.body)} — should we talk about that?',
        };

    final full = wrap(renderBody(!compact));
    if (_wordCount(formatEnglish(full)) <= maxWords) return full;
    return wrap(renderBody(false));
  }

  @override
  String visitMultiShiftQuestion(
    ObservationCluster cluster,
    int frameIndex, {
    required bool compact,
    int maxWords = 26,
  }) {
    final p = visitMultiShiftParts(
      cluster,
      frameIndex,
      compact: compact,
      maxWords: maxWords,
    );
    return switch (p.variant) {
      'critical' => '${capitalizeFirst(p.body)} — do I need urgent follow-up?',
      's1' => 'Could we review why ${p.body}?',
      's2' => '${capitalizeFirst(p.body)} — should we look into that?',
      's3' => 'Should we check why ${p.body}?',
      'tail0' => '${capitalizeFirst(p.body)} — should we follow up?',
      'tail1' => '${capitalizeFirst(p.body)} — should we look into that?',
      _ => '${capitalizeFirst(p.body)} — should we talk about that?',
    };
  }

  @override
  String visitSingleUnretestedQuestion(
    NormalizedObservation obs,
    int frameIndex, {
    required bool compact,
  }) {
    final (subj, num) = _visitSubject(obs);
    final isPlural = num == _p;
    final bePast = isPlural ? 'were' : 'was';
    final pronObj = isPlural ? 'them' : 'it';
    final pronSubj = isPlural ? 'they' : 'it';
    final val = formatValueUnit(obs.value, obs.unit, locale: locale);
    final datePart = compact
        ? ''
        : (obs.severity == Severity.critical && obs.date.isNotEmpty
              ? ' on ${obs.date}'
              : '');

    if (obs.severity == Severity.critical) {
      final critClause = obs.isQualitative
          ? 'tested ${obs.value.toLowerCase()} and $bePast flagged critical'
          : switch (obs.direction) {
              Direction.high => '$bePast critically high at $val',
              Direction.low => '$bePast critically low at $val',
              _ => '$bePast critically outside range at $val',
            };
      return (frameIndex % 2 == 0)
          ? '${capitalizeFirst(subj)} $critClause$datePart — should we recheck $pronObj right away?'
          : 'Do we need to repeat $subj right away since $pronSubj $critClause$datePart?';
    }
    if (obs.isQualitative) {
      return '${capitalizeFirst(subj)} tested ${obs.value.toLowerCase()} — should we recheck $pronObj?';
    }
    final (flagTxt, side) = switch (obs.direction) {
      Direction.high => ('high at $val', 'high'),
      Direction.low => ('low at $val', 'low'),
      _ => ('outside range at $val', 'abnormal'),
    };
    if (compact) {
      return (frameIndex % 2 == 0)
          ? 'Should we recheck my $side ${_visitMetricName(obs)}?'
          : 'Could we repeat $subj?';
    }
    return (frameIndex % 2 == 0)
        ? 'Should we recheck my $side ${_visitMetricName(obs)} ($val)?'
        : 'Could we repeat $subj, which $bePast $flagTxt?';
  }

  ({String variant, String items}) visitMultiUnretestedParts(
    List<NormalizedObservation> obsList,
    int frameIndex, {
    required bool compact,
  }) {
    final isCritical = obsList.any((o) => o.severity == Severity.critical);
    final allUrineQual = obsList.every(
      (o) => o.isQualitative && o.urineAnalyteKind != UrineAnalyteKind.none,
    );
    final hasUrineQual = obsList.any(
      (o) => o.isQualitative && o.urineAnalyteKind != UrineAnalyteKind.none,
    );
    final dirs = {for (final o in obsList) o.direction};
    final adj = (!allUrineQual && !isCritical && dirs.length == 1)
        ? (dirs.contains(Direction.high)
              ? 'high '
              : (dirs.contains(Direction.low) ? 'low ' : ''))
        : '';

    final items = [
      for (final o in obsList)
        (o.isQualitative && o.urineAnalyteKind != UrineAnalyteKind.none)
            ? _compactOverflowObsToken(
                o,
                includeDir: false,
                includeVal: !compact,
                firstPerson: true,
              )
            : () {
                final nm = _visitMetricName(o);
                final tok = !compact
                    ? '$nm (${formatValueUnit(o.value, o.unit, locale: locale)})'
                    : nm;
                return hasUrineQual ? 'my $adj$tok' : tok;
              }(),
    ];

    final rendered = hasUrineQual
        ? listItems(items)
        : 'my $adj${listItems(items)}';
    if (isCritical) return (variant: 'critical', items: rendered);
    return (variant: frameIndex % 2 == 0 ? 's0' : 'other', items: rendered);
  }

  @override
  String visitMultiUnretestedQuestion(
    List<NormalizedObservation> obsList,
    int frameIndex, {
    required bool compact,
  }) {
    final p = visitMultiUnretestedParts(obsList, frameIndex, compact: compact);
    return switch (p.variant) {
      'critical' =>
        '${capitalizeFirst(p.items)} were critically flagged — should we recheck them right away?',
      's0' => 'Should we recheck ${p.items}?',
      _ => 'Could we repeat ${p.items}?',
    };
  }

  String visitOverflowItems(OverflowPlan overflow, {int maxWords = 26}) {
    final prefix = overflow.severity == Severity.critical
        ? 'Do we also need to urgently check'
        : 'Could we also check';
    final shifts = overflow.shiftObservations;
    final unret = overflow.unretestedObservations;
    var items = '';
    for (final (incDir, incVal) in const [
      (true, true),
      (true, false),
      (false, false),
    ]) {
      final combinedTokens = <String>[];
      if (shifts.isNotEmpty) {
        for (var i = 0; i < shifts.length; i++) {
          final o = shifts[i];
          var tok = _compactOverflowObsToken(
            o,
            includeDir: incDir,
            includeVal: incVal,
            firstPerson: true,
          );
          if (i == 0 &&
              !(o.isQualitative &&
                  o.urineAnalyteKind != UrineAnalyteKind.none)) {
            tok = 'my $tok';
          }
          combinedTokens.add(tok);
        }
      }
      if (unret.isNotEmpty) {
        final unretTokens = [
          for (final o in unret)
            _compactOverflowObsToken(
              o,
              includeDir: incDir,
              includeVal: incVal,
              firstPerson: true,
            ),
        ];
        final shiftsAllUrine =
            shifts.isNotEmpty &&
            shifts.every(
              (o) =>
                  o.isQualitative &&
                  o.urineAnalyteKind != UrineAnalyteKind.none,
            );
        final firstUnretIsUrine =
            unret.first.isQualitative &&
            unret.first.urineAnalyteKind != UrineAnalyteKind.none;
        final myPrefix = (shiftsAllUrine && !firstUnretIsUrine) ? 'my ' : '';
        combinedTokens.add('${myPrefix}earlier ${listItems(unretTokens)}');
      }
      items = listItems(combinedTokens);
      if (_wordCount('$prefix $items?') <= maxWords) return items;
    }
    return items;
  }

  @override
  String visitOverflowQuestion(OverflowPlan overflow, {int maxWords = 26}) {
    final prefix = overflow.severity == Severity.critical
        ? 'Do we also need to urgently check'
        : 'Could we also check';
    return '$prefix ${visitOverflowItems(overflow, maxWords: maxWords)}?';
  }

  @override
  String visitHba1cQuestion(Hba1cDiscordance hba1c, {bool compact = false}) {
    final pct = hba1c.hba1cPercent.trim();
    final eag = hba1c.estimatedAverageGlucose.trim();
    final home = hba1c.homeAverageGlucose.trim();
    final unit = humanizeUnit(
      hba1c.glucoseUnit.isNotEmpty ? hba1c.glucoseUnit : 'mg/dL',
    );
    final winDays = hba1c.homeWindowDays ?? 90;
    if (eag.isNotEmpty && !compact) {
      return 'My HbA1c of $pct% points to an average glucose around $eag $unit, while my $winDays-day home average is $home $unit — why might they differ?';
    }
    return 'My HbA1c of $pct% and $winDays-day home glucose average of $home $unit differ — why might that be?';
  }

  String _trendSpan(InRangeTrend t, {bool withFrom = true}) {
    if (t.points.length >= 2 &&
        t.points.first.value.isNotEmpty &&
        t.points.last.value.isNotEmpty) {
      final u0 = t.points.first.unit.isNotEmpty ? t.points.first.unit : t.unit;
      final u1 = t.points.last.unit.isNotEmpty ? t.points.last.unit : t.unit;
      final span = formatValueSpan(
        t.points.first.value,
        u0,
        t.points.last.value,
        u1,
        locale: locale,
      );
      return withFrom ? 'from $span' : '($span)';
    }
    return '';
  }

  @override
  String visitTrendsQuestion(
    List<InRangeTrend> trends, {
    int frameIndex = 0,
    bool compact = false,
  }) {
    if (trends.length == 1) {
      final t = trends.first;
      final nm = _visitTrendMetricName(t);
      final verb = switch (t.direction) {
        TrendDirection.up => 'trended up',
        TrendDirection.down => 'trended down',
        TrendDirection.none => 'shifted',
      };
      final sp = compact ? '' : _trendSpan(t);
      final clauses = [
        '$nm $verb',
        if (sp.isNotEmpty) sp,
        'while still in range',
      ];
      if (frameIndex % 2 == 0) {
        return 'My ${clauses.join(' ')} — is that trend worth watching?';
      }
      final relClauses = [verb, if (sp.isNotEmpty) sp, 'while still in range'];
      return 'Could we talk about my $nm, which ${relClauses.join(' ')}?';
    }

    final dirs = {for (final t in trends) t.direction};
    if (dirs.length == 1) {
      final verb = switch (dirs.first) {
        TrendDirection.up => 'trended up',
        TrendDirection.down => 'trended down',
        TrendDirection.none => 'shifted',
      };
      final parts = [
        for (final t in trends)
          compact
              ? _visitTrendMetricName(t)
              : '${_visitTrendMetricName(t)} ${_trendSpan(t, withFrom: false)}'
                    .trim(),
      ];
      return 'My ${listItems(parts)} $verb while still in range — is either trend worth watching?';
    }

    if (!compact) {
      final parts = [
        for (final t in trends)
          () {
            final nm = _visitTrendMetricName(t);
            final verb = switch (t.direction) {
              TrendDirection.up => 'rose',
              TrendDirection.down => 'dropped',
              TrendDirection.none => 'shifted',
            };
            final sp = _trendSpan(t, withFrom: false);
            return 'my $nm $verb $sp'.trim();
          }(),
      ];
      final candidate =
          'While still in range, ${listItems(parts)} — should we keep an eye on either?';
      if (_wordCount(candidate) <= 26) return candidate;
    }

    final verbParts = [
      for (final t in trends)
        '${_visitTrendMetricName(t)} ${switch (t.direction) {
          TrendDirection.up => 'rose',
          TrendDirection.down => 'dropped',
          TrendDirection.none => 'shifted',
        }}',
    ];
    return 'While still in range, my ${listItems(verbParts)} — should we watch either?';
  }

  String _homeVerb(NlgHomeMetricChange h) {
    final useIncDec =
        h.metricKind == HomeMetricKind.sleep ||
        h.metricKind == HomeMetricKind.exercise ||
        h.metricKind == HomeMetricKind.steps;
    return switch (h.direction) {
      NlgChangeDirection.up => useIncDec ? 'increased' : 'rose',
      NlgChangeDirection.down => useIncDec ? 'decreased' : 'dropped',
      _ => 'shifted',
    };
  }

  String _homeValSpan(
    HomeMetricKind kind,
    String prevAvg,
    String currAvg,
    String unit,
  ) {
    final u =
        (kind == HomeMetricKind.steps && unit.trim().toLowerCase() == 'steps')
        ? ''
        : unit;
    return formatValueSpan(prevAvg, u, currAvg, u, locale: locale);
  }

  String _homeClause(
    NlgHomeMetricChange h, {
    required bool compact,
    required bool withMy,
  }) {
    final m = _friendlyHomeMetric(h.metricKind, h.metric);
    final rawSpan = _homeValSpan(
      h.metricKind,
      h.previousAverage,
      h.currentAverage,
      h.unit,
    );
    final span = compact ? '' : ' from $rawSpan';
    final parenSpan = compact ? '' : ' ($rawSpan)';
    if (h.metricKind == HomeMetricKind.weight &&
        h.direction == NlgChangeDirection.up) {
      return withMy ? 'I gained weight$span' : 'I gained weight$parenSpan';
    }
    if (h.metricKind == HomeMetricKind.weight &&
        h.direction == NlgChangeDirection.down) {
      return withMy ? 'I lost weight$span' : 'I lost weight$parenSpan';
    }
    final verb = _homeVerb(h);
    return withMy ? 'my $m $verb$span' : '$m $verb$parenSpan';
  }

  @override
  String visitHomesQuestion(
    List<NlgHomeMetricChange> homes, {
    required bool hasActionable,
    int frameIndex = 0,
    bool compact = false,
  }) {
    if (homes.length == 1) {
      final h = homes.first;
      final clause = _homeClause(h, compact: compact, withMy: true);
      if (h.polarity == HomeMetricPolarity.benignImprovement &&
          !hasActionable) {
        return '${capitalizeFirst(clause)} — does that look good?';
      }
      final slot = frameIndex % 3;
      if (slot == 0) {
        return '${capitalizeFirst(clause)} — should we talk about that?';
      }
      if (slot == 1 &&
          !clause.contains('I gained') &&
          !clause.contains('I lost')) {
        final m = _friendlyHomeMetric(h.metricKind, h.metric);
        final verb = _homeVerb(h);
        final span = compact
            ? ''
            : ' from ${_homeValSpan(h.metricKind, h.previousAverage, h.currentAverage, h.unit)}';
        return 'Could we talk about my $m, which $verb$span?';
      }
      return '${capitalizeFirst(clause)} — is that worth discussing?';
    }

    final parts = <String>[];
    var prevWasMy = false;
    for (var i = 0; i < homes.length; i++) {
      final h = homes[i];
      if (h.metricKind == HomeMetricKind.weight &&
          (h.direction == NlgChangeDirection.up ||
              h.direction == NlgChangeDirection.down)) {
        final verbW = h.direction == NlgChangeDirection.up
            ? 'I gained weight'
            : 'I lost weight';
        final spanW = compact
            ? ''
            : ' (${_homeValSpan(h.metricKind, h.previousAverage, h.currentAverage, h.unit)})';
        parts.add('$verbW$spanW');
        prevWasMy = false;
      } else {
        final m = _friendlyHomeMetric(h.metricKind, h.metric);
        final verb = _homeVerb(h);
        final prefix = (i == 0 || !prevWasMy) ? 'my ' : '';
        if (compact) {
          parts.add('$prefix$m $verb');
        } else {
          final span = _homeValSpan(
            h.metricKind,
            h.previousAverage,
            h.currentAverage,
            h.unit,
          );
          parts.add('$prefix$m $verb ($span)');
        }
        prevWasMy = true;
      }
    }
    final body = listItems(parts);
    return (frameIndex % 2 == 0)
        ? '${capitalizeFirst(body)} — should we talk about those?'
        : 'Could we talk about why $body?';
  }

  @override
  String visitBetweenVisitsQuestion(
    List<BetweenVisitMetric> items, {
    bool compact = false,
  }) {
    final parts = [
      for (final it in items)
        () {
          final m = _friendlyHomeMetric(it.metricKind, it.metric);
          final u =
              (it.metricKind == HomeMetricKind.steps &&
                  it.unit.trim().toLowerCase() == 'steps')
              ? ''
              : it.unit;
          return compact
              ? 'my $m'
              : 'my $m averaged ${formatValueUnit(it.average, u, locale: locale)}';
        }(),
    ];
    final isPlural =
        items.length > 1 ||
        (items.isNotEmpty &&
            (items.first.metricKind == HomeMetricKind.steps ||
                metricNumber(items.first.metric) == _p));
    if (compact) {
      final verb = isPlural ? 'do' : 'does';
      return 'Between visits, how $verb ${listItems(parts)} look?';
    }
    final pronDemo = isPlural ? 'do those' : 'does that';
    return '${capitalizeFirst(listItems(parts))} between visits — $pronDemo look on track?';
  }

  @override
  String visitGapQuestion(TrackingGap gap, {bool compact = false}) {
    final m = _friendlyHomeMetric(gap.metricKind, gap.metric);
    final pron =
        (gap.metricKind == HomeMetricKind.steps ||
            metricNumber(gap.metric) == _p)
        ? 'them'
        : 'it';
    final last = gap.lastReading.trim();
    if (last.isNotEmpty && !compact) {
      return "I haven't logged my $m since $last — should I start tracking $pron again?";
    }
    return "I haven't logged my $m recently — should I start tracking $pron again?";
  }

  @override
  String visitRoutineQuestion() =>
      'Are there any routine checks to keep in mind before the next visit?';
}
