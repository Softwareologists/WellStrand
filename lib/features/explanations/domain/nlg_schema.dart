import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';

enum Severity { critical, outside, nonActionable, normal, unknown }

enum Direction { high, low, abnormal, normal }

/// How much attention an out-of-range result needs next to the others, most
/// first.
enum DeviationRank {
  /// At most half the lower limit or at least twice the upper limit.
  farOutside,
  outside,

  /// An index such as RDW or the cholesterol to HDL ratio, which only refines
  /// another result.
  minorIndex,
}

enum NlgChangeDirection { up, down, same, newAbnormal, improvedToNormal }

enum TrendDirection { up, down, none }

enum VisitQuestionKind {
  labChange,
  notRetested,
  homeMetricChange,
  hba1cDifference,
  inRangeTrend,
  betweenVisits,
  gap,
  routine,
  mixedOverflow,
}

enum ObservationSourceKind { report, visitChange, visitUnretested }

enum CbcLineage { none, rbc, wbc, platelet }

enum TopicFrameKey { generic, lipids, cholesterol, triglycerides }

enum ReportSummaryKind {
  empty,
  critical,
  outside,
  notableShift,
  nonActionableWithImproved,
  nonActionableOnly,
  unknownWithImproved,
  unknownOnly,
  normalWithUnknown,
  improved,
  allNormal,
}

enum VisitSummaryKind {
  critical,
  shiftsAndUnretested,
  shiftsOnly,
  unretestedOnly,
  hba1cOnly,
  trendsOnly,
  homesOnly,
  quiet,
}

enum CauseId {
  cardiacMarkers,
  renalFiltration,
  hepaticFunction,
  glycemicControl,
  lipidMetabolism,
  hematologicCells,
  thyroidRegulation,
  electrolyteFluid,
  urinaryFindings,
  coagulation,
  inflammationMarkers,
  ironStudies,
  vitaminsNutrients,
  pancreaticEnzymes,
  uricAcid,
  metabolicMarkers,
  otherClinical,
}

enum SummaryAreaKey {
  cardiacMarkers,
  renalFiltration,
  hepaticFunction,
  glycemicControl,
  lipidMetabolism,
  hematologicCells,
  thyroidRegulation,
  electrolyteFluid,
  urinaryFindings,
  coagulation,
  inflammationMarkers,
  ironStudies,
  vitaminsNutrients,
  pancreaticEnzymes,
  uricAcid,
  metabolicMarkers,
  otherClinical,
  hemoglobin,
  whiteBloodCells,
  platelets,
  triglycerides,
  lipidLevels,
  cholesterol,
  hba1c,
  bloodGlucose,
  customAnalytes,
}

enum NonActionableReason {
  none,
  protectiveHighHdl,
  lowCreatinine,
  nonActionableSide,
}

enum GrammaticalNumber { singular, plural }

enum LengthBudget { standard, compact }

enum HomeMetricPolarity { adverse, benignImprovement, neutral }

enum TrajectoryKind {
  none,
  newlyAbnormal,
  worsening,
  partialImprovement,
  persistent,
  improvedToNormal,
}

enum HomeMetricKind {
  bloodPressure,
  diastolicBp,
  restingHr,
  heartRate,
  oxygenSaturation,
  respiratoryRate,
  bloodGlucose,
  weight,
  sleep,
  steps,
  exercise,
  other,
}

enum HomeChangeSummaryKind {
  none,
  singleWeight,
  singleVital,
  singleMeasurement,
  multiVitals,
  multiMeasurements,
}

enum VisitExtraSlotKind { hba1c, trends, homes, betweenVisits, gap, routine }

enum AroundContextMetricKind {
  sleep,
  bloodPressure,
  steps,
  restingHeartRate,
  heartRate,
  oxygenSaturation,
  respiratoryRate,
  bloodGlucose,
  exercise,
  weight,
  cycleDay,
  other,
}

enum AroundContextWindowKind {
  prior7Days,
  prior30Days,
  within7Days,
  within30Days,
  nearest,
  drawDay,
  other,
}

enum UrineAnalyteKind {
  none,
  blood,
  glucose,
  protein,
  ketones,
  nitrite,
  bilirubin,
  leukocyteEsterase,
}

enum QualitativeGradeKind {
  none,
  trace,
  small,
  moderate,
  large,
  positive,
  other,
}

SummaryAreaKey summaryAreaKeyForCause(CauseId causeId) => switch (causeId) {
  CauseId.cardiacMarkers => SummaryAreaKey.cardiacMarkers,
  CauseId.renalFiltration => SummaryAreaKey.renalFiltration,
  CauseId.hepaticFunction => SummaryAreaKey.hepaticFunction,
  CauseId.glycemicControl => SummaryAreaKey.glycemicControl,
  CauseId.lipidMetabolism => SummaryAreaKey.lipidMetabolism,
  CauseId.hematologicCells => SummaryAreaKey.hematologicCells,
  CauseId.thyroidRegulation => SummaryAreaKey.thyroidRegulation,
  CauseId.electrolyteFluid => SummaryAreaKey.electrolyteFluid,
  CauseId.urinaryFindings => SummaryAreaKey.urinaryFindings,
  CauseId.coagulation => SummaryAreaKey.coagulation,
  CauseId.inflammationMarkers => SummaryAreaKey.inflammationMarkers,
  CauseId.ironStudies => SummaryAreaKey.ironStudies,
  CauseId.vitaminsNutrients => SummaryAreaKey.vitaminsNutrients,
  CauseId.pancreaticEnzymes => SummaryAreaKey.pancreaticEnzymes,
  CauseId.uricAcid => SummaryAreaKey.uricAcid,
  CauseId.metabolicMarkers => SummaryAreaKey.metabolicMarkers,
  CauseId.otherClinical => SummaryAreaKey.otherClinical,
};

String causeIdSnakeName(CauseId causeId) => switch (causeId) {
  CauseId.cardiacMarkers => 'cardiac_markers',
  CauseId.renalFiltration => 'renal_filtration',
  CauseId.hepaticFunction => 'hepatic_function',
  CauseId.glycemicControl => 'glycemic_control',
  CauseId.lipidMetabolism => 'lipid_metabolism',
  CauseId.hematologicCells => 'hematologic_cells',
  CauseId.thyroidRegulation => 'thyroid_regulation',
  CauseId.electrolyteFluid => 'electrolyte_fluid',
  CauseId.urinaryFindings => 'urinary_findings',
  CauseId.coagulation => 'coagulation',
  CauseId.inflammationMarkers => 'inflammation_markers',
  CauseId.ironStudies => 'iron_studies',
  CauseId.vitaminsNutrients => 'vitamins_nutrients',
  CauseId.pancreaticEnzymes => 'pancreatic_enzymes',
  CauseId.uricAcid => 'uric_acid',
  CauseId.metabolicMarkers => 'metabolic_markers',
  CauseId.otherClinical => 'other_clinical',
};

class ParsedRange {
  const ParsedRange({
    this.kind = RangeKind.none,
    this.low,
    this.high,
    this.inclusive = true,
    this.unit = '',
  });

  final RangeKind kind;
  final double? low;
  final double? high;
  final bool inclusive;
  final String unit;
}

class AroundContextItem {
  const AroundContextItem({
    required this.label,
    required this.value,
    this.metricId = '',
    this.window = '',
    this.metricKind = AroundContextMetricKind.other,
    this.windowKind = AroundContextWindowKind.other,
    this.normalizedValue = '',
  });

  final String label;
  final String value;
  final String metricId;
  final String window;
  final AroundContextMetricKind metricKind;
  final AroundContextWindowKind windowKind;
  final String normalizedValue;
}

class TrendPoint {
  const TrendPoint({required this.value, this.unit = '', this.date = ''});

  final String value;
  final String unit;
  final String date;
}

class InRangeTrend {
  const InRangeTrend({
    required this.test,
    this.direction = TrendDirection.none,
    this.unit = '',
    this.rangeText = '',
    this.panel = 'Other Results',
    this.canonicalCode = '',
    this.points = const [],
    this.parsedRange = const ParsedRange(),
    this.polarity = ClinicalPolarity.both,
    this.isHba1c = false,
  });

  final String test;
  final TrendDirection direction;
  final String unit;
  final String rangeText;
  final String panel;
  final String canonicalCode;
  final List<TrendPoint> points;
  final ParsedRange parsedRange;
  final ClinicalPolarity polarity;
  final bool isHba1c;

  InRangeTrend copyWith({
    ParsedRange? parsedRange,
    ClinicalPolarity? polarity,
    bool? isHba1c,
  }) => InRangeTrend(
    test: test,
    direction: direction,
    unit: unit,
    rangeText: rangeText,
    panel: panel,
    canonicalCode: canonicalCode,
    points: points,
    parsedRange: parsedRange ?? this.parsedRange,
    polarity: polarity ?? this.polarity,
    isHba1c: isHba1c ?? this.isHba1c,
  );
}

class NlgHomeMetricChange {
  const NlgHomeMetricChange({
    required this.metric,
    this.metricId = '',
    this.previousAverage = '',
    this.previousPeriod = '',
    this.currentAverage = '',
    this.currentPeriod = '',
    this.unit = '',
    this.polarity = HomeMetricPolarity.neutral,
    this.isClinicallySalient = false,
    this.direction = NlgChangeDirection.same,
    this.isHighAcuityVital = false,
    this.metricKind = HomeMetricKind.other,
  });

  final String metric;
  final String metricId;
  final String previousAverage;
  final String previousPeriod;
  final String currentAverage;
  final String currentPeriod;
  final String unit;
  final HomeMetricPolarity polarity;
  final bool isClinicallySalient;
  final NlgChangeDirection direction;
  final bool isHighAcuityVital;
  final HomeMetricKind metricKind;

  NlgHomeMetricChange copyWith({
    HomeMetricPolarity? polarity,
    bool? isClinicallySalient,
    NlgChangeDirection? direction,
    bool? isHighAcuityVital,
    HomeMetricKind? metricKind,
  }) => NlgHomeMetricChange(
    metric: metric,
    metricId: metricId,
    previousAverage: previousAverage,
    previousPeriod: previousPeriod,
    currentAverage: currentAverage,
    currentPeriod: currentPeriod,
    unit: unit,
    polarity: polarity ?? this.polarity,
    isClinicallySalient: isClinicallySalient ?? this.isClinicallySalient,
    direction: direction ?? this.direction,
    isHighAcuityVital: isHighAcuityVital ?? this.isHighAcuityVital,
    metricKind: metricKind ?? this.metricKind,
  );
}

class Hba1cDiscordance {
  const Hba1cDiscordance({
    this.hba1cPercent = '',
    this.date = '',
    this.estimatedAverageGlucose = '',
    this.homeAverageGlucose = '',
    this.glucoseUnit = '',
    this.homeReadingsWindow = '',
    this.exceedsMargin = true,
    this.homeWindowDays,
  });

  final String hba1cPercent;
  final String date;
  final String estimatedAverageGlucose;
  final String homeAverageGlucose;
  final String glucoseUnit;
  final String homeReadingsWindow;
  final bool exceedsMargin;
  final int? homeWindowDays;

  factory Hba1cDiscordance.fromFact(Hba1cFact fact) {
    final pctRaw = fact.percent.trim();
    final pct = pctRaw.endsWith('%')
        ? pctRaw.substring(0, pctRaw.length - 1).trim()
        : pctRaw;
    return Hba1cDiscordance(
      hba1cPercent: pct,
      date: formatFactDate(fact.date),
      estimatedAverageGlucose: fact.estimatedAverageGlucose,
      homeAverageGlucose: fact.homeAverageGlucose,
      glucoseUnit: fact.glucoseUnit,
      homeReadingsWindow: '90 days before',
      exceedsMargin: fact.exceedsMargin,
      homeWindowDays: 90,
    );
  }
}

class BetweenVisitMetric {
  const BetweenVisitMetric({
    required this.metric,
    this.metricId = '',
    this.average = '',
    this.unit = '',
    this.days,
    this.minValue = '',
    this.maxValue = '',
    this.metricKind = HomeMetricKind.other,
  });

  final String metric;
  final String metricId;
  final String average;
  final String unit;
  final int? days;
  final String minValue;
  final String maxValue;
  final HomeMetricKind metricKind;
}

class TrackingGap {
  const TrackingGap({
    required this.metric,
    this.metricId = '',
    this.lastReading = '',
    this.metricKind = HomeMetricKind.other,
  });

  final String metric;
  final String metricId;
  final String lastReading;
  final HomeMetricKind metricKind;
}

class NormalizedObservation {
  const NormalizedObservation({
    required this.name,
    required this.canonicalCode,
    required this.panel,
    required this.value,
    required this.unit,
    required this.rangeText,
    required this.severity,
    required this.direction,
    required this.candidateCauses,
    required this.primaryCause,
    this.previousValue,
    this.previousUnit = '',
    this.previousNumericValue,
    this.previousBoundKind = BoundKind.exact,
    this.previousWasOutOfRange = false,
    this.changeDirection = NlgChangeDirection.same,
    this.isQualitative = false,
    this.improvedToNormal = false,
    this.date = '',
    this.sourceKind = ObservationSourceKind.report,
    this.nonActionableReason = NonActionableReason.none,
    this.numericValue,
    this.valueBoundKind = BoundKind.exact,
    this.canonicalValue,
    this.unitCompatible = false,
    this.isHba1c = false,
    this.isBloodGlucose = false,
    this.cbcLineage = CbcLineage.none,
    this.parsedRange = const ParsedRange(),
    this.polarity = ClinicalPolarity.both,
    this.trajectory = TrajectoryKind.none,
    this.urineAnalyteKind = UrineAnalyteKind.none,
    this.qualitativeGrade = QualitativeGradeKind.none,
    this.deviation = DeviationRank.outside,
    this.previousDeviation = DeviationRank.outside,
  });

  final String name;
  final String canonicalCode;
  final String panel;
  final String value;
  final String unit;
  final String rangeText;
  final Severity severity;
  final Direction direction;
  final List<CauseId> candidateCauses;
  final CauseId primaryCause;
  final String? previousValue;
  final String previousUnit;
  final double? previousNumericValue;
  final BoundKind previousBoundKind;
  final bool previousWasOutOfRange;
  final NlgChangeDirection changeDirection;
  final bool isQualitative;
  final bool improvedToNormal;
  final String date;
  final ObservationSourceKind sourceKind;
  final NonActionableReason nonActionableReason;
  final double? numericValue;
  final BoundKind valueBoundKind;
  final double? canonicalValue;
  final bool unitCompatible;
  final bool isHba1c;
  final bool isBloodGlucose;
  final CbcLineage cbcLineage;
  final ParsedRange parsedRange;
  final ClinicalPolarity polarity;
  final TrajectoryKind trajectory;
  final UrineAnalyteKind urineAnalyteKind;
  final QualitativeGradeKind qualitativeGrade;
  final DeviationRank deviation;
  final DeviationRank previousDeviation;
}

class ReportContentPlan {
  const ReportContentPlan({
    required this.totalCount,
    required this.normalCount,
    required this.unknownCount,
    required this.hasPriorResults,
    required this.criticalObservations,
    required this.outsideObservations,
    required this.nonActionableObservations,
    required this.improvedToNormal,
    this.aroundContext = const [],
    this.notableInRangeShifts = const [],
  });

  final int totalCount;
  final int normalCount;
  final int unknownCount;
  final bool hasPriorResults;
  final List<NormalizedObservation> criticalObservations;
  final List<NormalizedObservation> outsideObservations;
  final List<NormalizedObservation> nonActionableObservations;
  final List<NormalizedObservation> improvedToNormal;
  final List<AroundContextItem> aroundContext;
  final List<NormalizedObservation> notableInRangeShifts;
}

/// What a visit summary may say about the labs it raises no question about.
enum VisitLabState {
  /// Every numeric result from the period is in range.
  steady,

  /// Results are outside their range only on a side that needs no action.
  nonUrgent,

  /// An out-of-range result is too recent for a question to ask for a retest.
  outsideNotDue,

  /// An out-of-range result has a newer one from after the period.
  retestedLater,

  /// A numeric result from the period has no range to compare with.
  unranged,

  /// The period has no lab results.
  none,
}

class VisitContentPlan {
  const VisitContentPlan({
    required this.criticalChanges,
    required this.outsideChanges,
    required this.unretested,
    this.inRangeTrends = const [],
    this.homeMetricChanges = const [],
    this.hba1c,
    this.betweenVisits = const [],
    this.gaps = const [],
    this.labState = VisitLabState.none,
  });

  final List<NormalizedObservation> criticalChanges;
  final List<NormalizedObservation> outsideChanges;
  final List<NormalizedObservation> unretested;
  final List<InRangeTrend> inRangeTrends;
  final List<NlgHomeMetricChange> homeMetricChanges;
  final Hba1cDiscordance? hba1c;
  final List<BetweenVisitMetric> betweenVisits;
  final List<TrackingGap> gaps;
  final VisitLabState labState;
}

class AroundContextGroup {
  const AroundContextGroup({
    required this.windowKind,
    required this.window,
    required this.items,
  });

  final AroundContextWindowKind windowKind;
  final String window;
  final List<AroundContextItem> items;
}

class VisitExtraSlot {
  const VisitExtraSlot({
    required this.kind,
    this.hba1c,
    this.trends = const [],
    this.homes = const [],
    this.betweenVisits = const [],
    this.gap,
  });

  final VisitExtraSlotKind kind;
  final Hba1cDiscordance? hba1c;
  final List<InRangeTrend> trends;
  final List<NlgHomeMetricChange> homes;
  final List<BetweenVisitMetric> betweenVisits;
  final TrackingGap? gap;
}

class ObservationCluster {
  const ObservationCluster({
    required this.severity,
    required this.causeId,
    this.highBucket = const [],
    this.lowBucket = const [],
    this.abnormalBucket = const [],
    this.medlinePlusCorrelated = false,
    this.sourceKind = ObservationSourceKind.report,
    this.budget = LengthBudget.standard,
    this.includeReferenceRange = true,
    this.includeLayGloss = true,
    this.includeValues = true,
    this.topicFrameKey = TopicFrameKey.generic,
  });

  final Severity severity;
  final CauseId causeId;
  final List<NormalizedObservation> highBucket;
  final List<NormalizedObservation> lowBucket;
  final List<NormalizedObservation> abnormalBucket;
  final bool medlinePlusCorrelated;
  final ObservationSourceKind sourceKind;
  final LengthBudget budget;
  final bool includeReferenceRange;
  final bool includeLayGloss;
  final bool includeValues;
  final TopicFrameKey topicFrameKey;

  List<NormalizedObservation> get allObservations => [
    ...highBucket,
    ...lowBucket,
    ...abnormalBucket,
  ];

  ObservationCluster copyWith({
    List<NormalizedObservation>? highBucket,
    List<NormalizedObservation>? lowBucket,
    List<NormalizedObservation>? abnormalBucket,
    bool? medlinePlusCorrelated,
    LengthBudget? budget,
    bool? includeReferenceRange,
    bool? includeLayGloss,
    bool? includeValues,
  }) => ObservationCluster(
    severity: severity,
    causeId: causeId,
    highBucket: highBucket ?? this.highBucket,
    lowBucket: lowBucket ?? this.lowBucket,
    abnormalBucket: abnormalBucket ?? this.abnormalBucket,
    medlinePlusCorrelated: medlinePlusCorrelated ?? this.medlinePlusCorrelated,
    sourceKind: sourceKind,
    budget: budget ?? this.budget,
    includeReferenceRange: includeReferenceRange ?? this.includeReferenceRange,
    includeLayGloss: includeLayGloss ?? this.includeLayGloss,
    includeValues: includeValues ?? this.includeValues,
    topicFrameKey: topicFrameKey,
  );
}

class OverflowPlan {
  const OverflowPlan({
    required this.severity,
    this.shiftObservations = const [],
    this.unretestedObservations = const [],
  });

  final Severity severity;
  final List<NormalizedObservation> shiftObservations;
  final List<NormalizedObservation> unretestedObservations;

  List<NormalizedObservation> get allObservations => [
    ...shiftObservations,
    ...unretestedObservations,
  ];
}

class SummaryArea {
  const SummaryArea({
    required this.causeId,
    required this.key,
    this.analyteNames = const [],
    this.isOtherPrefix = false,
  });

  final CauseId causeId;
  final SummaryAreaKey key;
  final List<String> analyteNames;
  final bool isOtherPrefix;
}

class ReportMicroPlan {
  const ReportMicroPlan({
    required this.totalCount,
    required this.normalCount,
    required this.unknownCount,
    required this.hasPriorResults,
    required this.criticalAreas,
    required this.criticalDirection,
    required this.outsideAreas,
    required this.hasExtraOutsideAreas,
    required this.qualitativeOnlyAbnormal,
    required this.clusters,
    this.overflowPlans = const [],
    this.nonActionableNoteItems = const [],
    this.improvedToNormal = const [],
    this.notableInRangeShifts = const [],
    this.aroundGroups = const [],
    this.hasExtraCriticalAreas = false,
    this.summaryKind = ReportSummaryKind.allNormal,
    this.seed = 0,
  });

  final int totalCount;
  final int normalCount;
  final int unknownCount;
  final bool hasPriorResults;
  final List<SummaryArea> criticalAreas;
  final Direction? criticalDirection;
  final List<SummaryArea> outsideAreas;
  final bool hasExtraOutsideAreas;
  final bool qualitativeOnlyAbnormal;
  final List<ObservationCluster> clusters;
  final List<OverflowPlan> overflowPlans;
  final List<NormalizedObservation> nonActionableNoteItems;
  final List<NormalizedObservation> improvedToNormal;
  final List<NormalizedObservation> notableInRangeShifts;
  final List<AroundContextGroup> aroundGroups;
  final bool hasExtraCriticalAreas;
  final ReportSummaryKind summaryKind;
  final int seed;
}

class VisitQuestionPlan {
  const VisitQuestionPlan({this.cluster, this.extraSlot, this.overflow});

  final ObservationCluster? cluster;
  final VisitExtraSlot? extraSlot;
  final OverflowPlan? overflow;
}

class VisitMicroPlan {
  const VisitMicroPlan({
    required this.criticalAreas,
    required this.hasAdditionalCriticalOthers,
    required this.shiftAreas,
    required this.unretestedAreas,
    required this.hasExtraAreas,
    required this.questionClusters,
    this.mergedOverflowPlans = const [],
    this.extraSlots = const [],
    this.hasExtraCriticalAreas = false,
    this.hasHba1cDiscordance = false,
    this.hasSalientHomeChange = false,
    this.labState = VisitLabState.none,
    this.summaryKind = VisitSummaryKind.quiet,
    this.seed = 0,
    this.homeChangeSummaryKind = HomeChangeSummaryKind.none,
    this.questions = const [],
  });

  final List<SummaryArea> criticalAreas;
  final bool hasAdditionalCriticalOthers;
  final List<SummaryArea> shiftAreas;
  final List<SummaryArea> unretestedAreas;
  final bool hasExtraAreas;
  final List<ObservationCluster> questionClusters;
  final List<OverflowPlan> mergedOverflowPlans;
  final List<VisitExtraSlot> extraSlots;
  final bool hasExtraCriticalAreas;
  final bool hasHba1cDiscordance;
  final bool hasSalientHomeChange;
  final VisitLabState labState;
  final VisitSummaryKind summaryKind;
  final int seed;
  final HomeChangeSummaryKind homeChangeSummaryKind;
  final List<VisitQuestionPlan> questions;
}

enum ReportHighlightKind {
  critical,
  outside,
  improved,
  notableShift,
  note,
  context,
  allClear,
}

class ReportHighlight {
  const ReportHighlight({required this.kind, required this.text});

  final ReportHighlightKind kind;
  final String text;
}

class ReportNarrative {
  const ReportNarrative({
    required this.summary,
    required this.highlights,
    this.summaryKind = ReportSummaryKind.allNormal,
    this.highlightItems = const [],
    this.improvedCount = 0,
    this.notableShiftCount = 0,
    this.unknownCount = 0,
    this.nonActionableCount = 0,
  });

  final String summary;
  final List<String> highlights;
  final ReportSummaryKind summaryKind;
  final List<ReportHighlight> highlightItems;
  final int improvedCount;
  final int notableShiftCount;
  final int unknownCount;
  final int nonActionableCount;

  String toWireText() => [
    'SUMMARY:',
    summary,
    'HIGHLIGHTS:',
    for (final h in highlights) '- $h',
  ].join('\n');
}

class VisitQuestionItem {
  const VisitQuestionItem({
    required this.id,
    required this.kind,
    required this.text,
  });

  final String id;
  final VisitQuestionKind kind;
  final String text;
}

class VisitNarrative {
  const VisitNarrative({
    required this.summary,
    required this.questions,
    this.summaryKind = VisitSummaryKind.quiet,
    this.hasHba1cDiscordance = false,
    this.hasSalientHomeChange = false,
    this.inRangeTrendCount = 0,
    this.trackingGapCount = 0,
  });

  final String summary;
  final List<VisitQuestionItem> questions;
  final VisitSummaryKind summaryKind;
  final bool hasHba1cDiscordance;
  final bool hasSalientHomeChange;
  final int inRangeTrendCount;
  final int trackingGapCount;

  String toWireText() => [
    'SUMMARY:',
    summary,
    'QUESTIONS:',
    for (final q in questions) '- ${q.text}',
  ].join('\n');
}
