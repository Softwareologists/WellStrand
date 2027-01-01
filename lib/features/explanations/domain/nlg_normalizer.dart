import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/core/normalization/status_vocabulary.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';

final RegExp _firstNumRe = RegExp(
  r'[-+]?\d+(?:(?:,\d{2,3})*,\d{3})?(?:\.\d+)?',
);
final RegExp _bpPairRe = RegExp(r'(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)');
final RegExp _dayPrefixRe = RegExp(r'^day\s+', caseSensitive: false);

const Set<String> _hba1cCodes = {'4548-4', '17856-6'};
const Set<String> _bloodGlucoseCodes = {
  '2345-7',
  '2339-0',
  '1558-6',
  '41653-7',
};

double? _extractFloat(String raw) {
  final m = _firstNumRe.firstMatch(raw);
  if (m == null) return null;
  return double.tryParse(m.group(0)!.replaceAll(',', ''));
}

String metricDedupKey(String rawName, {String metricId = ''}) {
  switch (metricId.trim().toLowerCase()) {
    case 'steps':
      return 'steps';
    case 'sleep_duration':
      return 'sleep';
    case 'body_weight':
      return 'weight';
    case 'resting_heart_rate':
      return 'rhr';
    case 'heart_rate':
      return 'hr';
    case 'oxygen_saturation':
      return 'spo2';
    case 'respiratory_rate':
      return 'resp_rate';
    case 'blood_glucose':
      return 'blood_glucose';
    case 'exercise_minutes':
      return 'exercise';
    case 'blood_pressure_diastolic':
      return 'diastolic_bp';
    case 'blood_pressure_systolic':
      return 'bp';
  }
  final n = rawName.trim().toLowerCase();
  if (n.contains('step')) return 'steps';
  if (n.contains('sleep')) return 'sleep';
  if (n.contains('weight')) return 'weight';
  if (n.contains('resting heart')) return 'rhr';
  if (n == 'heart rate' || n.contains('heart rate (daily average)')) {
    return 'hr';
  }
  if (n.contains('oxygen saturation') || n.contains('spo2')) return 'spo2';
  if (n.contains('respiratory rate')) return 'resp_rate';
  if (n.contains('blood glucose') || n == 'glucose') return 'blood_glucose';
  if (n.contains('exercise')) return 'exercise';
  if (n.contains('diastolic')) return 'diastolic_bp';
  if (n.contains('blood pressure') ||
      n.contains('systolic') ||
      RegExp(r'\bbp\b').hasMatch(n)) {
    return 'bp';
  }
  return n;
}

String contextKey(String rawLabel, {String metricId = ''}) {
  final n = rawLabel.trim().toLowerCase();
  if (n.contains('cycle day') || n == 'cycle') return 'cycle_day';
  if (n.contains('rhr')) return 'rhr';
  final key = metricDedupKey(rawLabel, metricId: metricId);
  return key == 'diastolic_bp' ? 'bp' : key;
}

const Map<String, HomeMetricKind> _homeMetricKindMap = {
  'bp': HomeMetricKind.bloodPressure,
  'diastolic_bp': HomeMetricKind.diastolicBp,
  'rhr': HomeMetricKind.restingHr,
  'hr': HomeMetricKind.heartRate,
  'spo2': HomeMetricKind.oxygenSaturation,
  'resp_rate': HomeMetricKind.respiratoryRate,
  'blood_glucose': HomeMetricKind.bloodGlucose,
  'weight': HomeMetricKind.weight,
  'sleep': HomeMetricKind.sleep,
  'steps': HomeMetricKind.steps,
  'exercise': HomeMetricKind.exercise,
};

HomeMetricKind resolveHomeMetricKind(String rawName, {String metricId = ''}) =>
    _homeMetricKindMap[metricDedupKey(rawName, metricId: metricId)] ??
    HomeMetricKind.other;

AroundContextMetricKind resolveAroundContextMetricKind(
  String label, {
  String metricId = '',
}) {
  switch (metricId.trim().toLowerCase()) {
    case 'sleep_duration':
      return AroundContextMetricKind.sleep;
    case 'blood_pressure_systolic':
    case 'blood_pressure_diastolic':
      return AroundContextMetricKind.bloodPressure;
    case 'steps':
      return AroundContextMetricKind.steps;
    case 'resting_heart_rate':
      return AroundContextMetricKind.restingHeartRate;
    case 'heart_rate':
      return AroundContextMetricKind.heartRate;
    case 'oxygen_saturation':
      return AroundContextMetricKind.oxygenSaturation;
    case 'respiratory_rate':
      return AroundContextMetricKind.respiratoryRate;
    case 'blood_glucose':
      return AroundContextMetricKind.bloodGlucose;
    case 'exercise_minutes':
      return AroundContextMetricKind.exercise;
    case 'body_weight':
      return AroundContextMetricKind.weight;
  }
  final ll = label.trim().toLowerCase();
  if (ll.contains('sleep')) return AroundContextMetricKind.sleep;
  if (ll.contains('blood pressure')) {
    return AroundContextMetricKind.bloodPressure;
  }
  if (ll.contains('step')) return AroundContextMetricKind.steps;
  if (ll.contains('resting heart')) {
    return AroundContextMetricKind.restingHeartRate;
  }
  if (ll.contains('heart rate')) return AroundContextMetricKind.heartRate;
  if (ll.contains('oxygen saturation') || ll.contains('spo2')) {
    return AroundContextMetricKind.oxygenSaturation;
  }
  if (ll.contains('respiratory rate')) {
    return AroundContextMetricKind.respiratoryRate;
  }
  if (ll.contains('blood glucose')) {
    return AroundContextMetricKind.bloodGlucose;
  }
  if (ll.contains('exercise')) return AroundContextMetricKind.exercise;
  if (ll.contains('weight')) return AroundContextMetricKind.weight;
  if (ll.contains('cycle day')) return AroundContextMetricKind.cycleDay;
  return AroundContextMetricKind.other;
}

AroundContextWindowKind resolveAroundContextWindowKind(String window) =>
    switch (window.trim().toLowerCase()) {
      '7 days before' ||
      'average over the 7 days before' ||
      'total over the 7 days before' => AroundContextWindowKind.prior7Days,
      '30 days before' ||
      'average over the 30 days before' => AroundContextWindowKind.prior30Days,
      'nearest within 7 days' ||
      'nearest reading within 7 days' => AroundContextWindowKind.within7Days,
      'nearest reading within 30 days' => AroundContextWindowKind.within30Days,
      'latest height and nearest weight' => AroundContextWindowKind.nearest,
      'at draw date' ||
      'since the latest period start' => AroundContextWindowKind.drawDay,
      _ => AroundContextWindowKind.other,
    };

UrineAnalyteKind resolveUrineAnalyteKind(String name) =>
    switch (name.trim().toLowerCase()) {
      'urine blood' => UrineAnalyteKind.blood,
      'urine glucose' => UrineAnalyteKind.glucose,
      'urine protein' => UrineAnalyteKind.protein,
      'urine ketones' => UrineAnalyteKind.ketones,
      'urine nitrite' || 'urine nitrites' => UrineAnalyteKind.nitrite,
      'urine bilirubin' => UrineAnalyteKind.bilirubin,
      'urine leukocyte esterase' => UrineAnalyteKind.leukocyteEsterase,
      _ => UrineAnalyteKind.none,
    };

QualitativeGradeKind resolveQualitativeGrade(String value) =>
    switch (value.trim().toLowerCase()) {
      'trace' => QualitativeGradeKind.trace,
      'small' => QualitativeGradeKind.small,
      'moderate' => QualitativeGradeKind.moderate,
      'large' => QualitativeGradeKind.large,
      'positive' => QualitativeGradeKind.positive,
      '' => QualitativeGradeKind.none,
      _ => QualitativeGradeKind.other,
    };

AroundContextItem normalizeAroundContextItem(ContextLine line) {
  final metricKind = resolveAroundContextMetricKind(
    line.label,
    metricId: line.metricId,
  );
  final windowKind = resolveAroundContextWindowKind(line.window);
  final normalizedValue = metricKind == AroundContextMetricKind.cycleDay
      ? line.formattedValue.replaceFirst(_dayPrefixRe, '').trim()
      : line.formattedValue.trim();
  return AroundContextItem(
    label: line.label,
    value: line.formattedValue,
    metricId: line.metricId,
    window: line.window,
    metricKind: metricKind,
    windowKind: windowKind,
    normalizedValue: normalizedValue,
  );
}

BetweenVisitMetric normalizeBetweenVisitMetric(BetweenVisitFact fact) =>
    BetweenVisitMetric(
      metric: fact.metric,
      metricId: fact.metricId,
      average: fact.average,
      unit: fact.unit,
      days: fact.days,
      minValue: fact.min,
      maxValue: fact.max,
      metricKind: resolveHomeMetricKind(fact.metric, metricId: fact.metricId),
    );

TrackingGap normalizeTrackingGap(TrackingGapFact fact) => TrackingGap(
  metric: fact.metric,
  metricId: fact.metricId,
  lastReading: fact.lastReading,
  metricKind: resolveHomeMetricKind(fact.metric, metricId: fact.metricId),
);

bool isAbnormalVital(AroundContextItem item) {
  final key = metricDedupKey(item.label, metricId: item.metricId);
  final val = item.value.trim();
  if (val.isEmpty) return false;
  if (key == 'bp' || key == 'diastolic_bp') {
    final mPair = _bpPairRe.firstMatch(val);
    if (mPair != null) {
      final sysV = double.parse(mPair.group(1)!);
      final diaV = double.parse(mPair.group(2)!);
      return sysV >= 140.0 || diaV >= 90.0 || sysV < 90.0 || diaV < 60.0;
    }
    final num = _extractFloat(val);
    if (num == null) return false;
    if (key == 'diastolic_bp') return num >= 90.0 || num < 60.0;
    return num >= 140.0 || num < 90.0;
  }
  final num = _extractFloat(val);
  if (num == null) return false;
  if (key == 'rhr') return num >= 100.0 || num < 50.0;
  if (key == 'spo2') return num < 94.0;
  if (key == 'resp_rate') return num < 12.0 || num > 20.0;
  if (key == 'blood_glucose') {
    final mgDl = val.toLowerCase().contains('mmol') ? num * 18.0182 : num;
    return mgDl < 70.0 || mgDl >= 180.0;
  }
  if (key == 'sleep') {
    final hrs = val.toLowerCase().contains('min') ? num / 60.0 : num;
    return hrs < 6.0 || hrs > 10.0;
  }
  if (key == 'steps') return num < 3000.0;
  return false;
}

double _sleepToHours(double value, String unit, String rawText) {
  final u = (unit.isNotEmpty ? unit : rawText).trim().toLowerCase();
  return u.contains('min') ? value / 60.0 : value;
}

NlgChangeDirection _directionFromDelta(double delta) {
  if (delta > 0) return NlgChangeDirection.up;
  if (delta < 0) return NlgChangeDirection.down;
  return NlgChangeDirection.same;
}

ParsedRange parseReferenceRange(String rangeText) {
  final r = ReferenceRangeReader.limits(rangeText);
  return ParsedRange(
    kind: r.kind,
    low: r.low,
    high: r.high,
    inclusive: r.inclusive,
    unit: r.unitResult.status == RangeUnitStatus.known ? r.unitResult.unit : '',
  );
}

bool _isOppositeSide(Direction? previousSide, Direction currentSide) =>
    (previousSide == Direction.low && currentSide == Direction.high) ||
    (previousSide == Direction.high && currentSide == Direction.low);

TrajectoryKind computeTrajectory({
  required Severity severity,
  required Direction direction,
  required NlgChangeDirection changeDirection,
  required String? previousValue,
  required bool previousWasOutOfRange,
  Direction? previousOutOfRangeSide,
  required bool improvedToNormal,
  required String value,
  required String unit,
  required String previousUnit,
  required bool isQualitative,
}) {
  if (severity == Severity.normal) {
    return improvedToNormal
        ? TrajectoryKind.improvedToNormal
        : TrajectoryKind.none;
  }
  if (severity != Severity.critical && severity != Severity.outside) {
    return TrajectoryKind.none;
  }
  if (previousValue == null) return TrajectoryKind.newlyAbnormal;
  if (_isOppositeSide(previousOutOfRangeSide, direction)) {
    return TrajectoryKind.newlyAbnormal;
  }
  if (isQualitative) {
    if (previousValue.trim().toLowerCase() == value.trim().toLowerCase()) {
      return previousWasOutOfRange
          ? TrajectoryKind.persistent
          : TrajectoryKind.newlyAbnormal;
    }
    if (previousWasOutOfRange) {
      final pReading = StatusVocabulary.parse(previousValue);
      final cReading = StatusVocabulary.parse(value);
      if (pReading != null &&
          cReading != null &&
          StatusVocabulary.sharedScale([pReading, cReading]) != null) {
        return TrajectoryKind.persistent;
      }
    }
    return TrajectoryKind.newlyAbnormal;
  }
  final sameUnit =
      previousUnit.isEmpty ||
      unit.isEmpty ||
      UnitParser.canonicalize(previousUnit, allowDimensionlessOne: true) ==
          UnitParser.canonicalize(unit, allowDimensionlessOne: true);
  final sameVal =
      (sameUnit && previousValue.trim() == value.trim()) ||
      changeDirection == NlgChangeDirection.same;
  if (sameVal && previousWasOutOfRange) return TrajectoryKind.persistent;
  final aligned =
      (direction == Direction.high &&
          changeDirection == NlgChangeDirection.up) ||
      (direction == Direction.low &&
          changeDirection == NlgChangeDirection.down);
  if (aligned) {
    return previousWasOutOfRange
        ? TrajectoryKind.worsening
        : TrajectoryKind.newlyAbnormal;
  }
  final partialImprove =
      (direction == Direction.high &&
          changeDirection == NlgChangeDirection.down) ||
      (direction == Direction.low && changeDirection == NlgChangeDirection.up);
  if (partialImprove &&
      (severity == Severity.critical || previousWasOutOfRange)) {
    return TrajectoryKind.partialImprovement;
  }
  if (previousWasOutOfRange) return TrajectoryKind.persistent;
  return TrajectoryKind.newlyAbnormal;
}

bool _isHba1cMetric(String code, String nameLower) =>
    _hba1cCodes.contains(code) || nameLower.contains('a1c');

bool _isBloodGlucoseMetric(String code, String nameLower) =>
    _bloodGlucoseCodes.contains(code) ||
    ClinicalMetadataRegistry.isGlucose(code: code, name: nameLower);

TrendDirection _mapTrendDirection(ChangeDirection dir) => switch (dir) {
  ChangeDirection.up => TrendDirection.up,
  ChangeDirection.down => TrendDirection.down,
  ChangeDirection.same => TrendDirection.none,
};

InRangeTrend normalizeInRangeTrend(VisitInRangeTrend fact) {
  final code = fact.canonicalCode.trim();
  final nameL = fact.test.trim().toLowerCase();
  return InRangeTrend(
    test: fact.test,
    direction: _mapTrendDirection(fact.direction),
    unit: fact.unit,
    rangeText: fact.range,
    canonicalCode: code,
    points: [
      for (final p in fact.points)
        TrendPoint(
          value: p.valueText,
          unit: p.unit,
          date: formatFactDate(p.date),
        ),
    ],
    parsedRange: parseReferenceRange(fact.range),
    polarity: ClinicalMetadataRegistry.polarityFor(code: code, name: nameL),
    isHba1c: _isHba1cMetric(code, nameL),
  );
}

NlgHomeMetricChange normalizeHomeMetricChange(
  HomeMetricChange fact,
) => normalizeHomeMetric(
  NlgHomeMetricChange(
    metric: fact.metric,
    metricId: fact.metricId,
    previousAverage: fact.previousAverage,
    previousPeriod:
        '${formatFactDate(fact.previousStart)} to ${formatFactDate(fact.previousEnd)}',
    currentAverage: fact.currentAverage,
    currentPeriod:
        '${formatFactDate(fact.currentStart)} to ${formatFactDate(fact.currentEnd)}',
    unit: fact.unit,
  ),
);

NlgHomeMetricChange normalizeHomeMetric(NlgHomeMetricChange item) {
  final key = metricDedupKey(item.metric, metricId: item.metricId);
  final metricKind = _homeMetricKindMap[key] ?? HomeMetricKind.other;
  final current = item.copyWith(metricKind: metricKind);
  final highAcuity =
      key == 'bp' ||
      key == 'diastolic_bp' ||
      key == 'weight' ||
      key == 'rhr' ||
      key == 'spo2' ||
      key == 'resp_rate' ||
      key == 'blood_glucose';

  if (key == 'bp' &&
      (current.currentAverage.contains('/') ||
          current.previousAverage.contains('/'))) {
    final mCurr = _bpPairRe.firstMatch(current.currentAverage);
    if (mCurr == null) {
      return current.copyWith(isHighAcuityVital: highAcuity);
    }
    final cSys = double.parse(mCurr.group(1)!);
    final cDia = double.parse(mCurr.group(2)!);
    final mPrev = _bpPairRe.firstMatch(current.previousAverage);
    if (mPrev != null) {
      final pSys = double.parse(mPrev.group(1)!);
      final pDia = double.parse(mPrev.group(2)!);
      final dSys = cSys - pSys;
      final dDia = cDia - pDia;
      final chgDir = (dSys > 0 && dDia < 0) || (dSys < 0 && dDia > 0)
          ? NlgChangeDirection.same
          : _directionFromDelta(dSys != 0 ? dSys : dDia);
      final steepSysDrop =
          (pSys < 140.0 && dSys <= -20.0) || (dSys <= -15.0 && cSys < 100.0);
      final steepDiaDrop =
          (pDia < 90.0 && dDia <= -15.0) || (dDia <= -10.0 && cDia < 70.0);
      if (cSys >= 140.0 ||
          cDia >= 90.0 ||
          cSys < 90.0 ||
          cDia < 60.0 ||
          dSys >= 15.0 ||
          dDia >= 10.0 ||
          steepSysDrop ||
          steepDiaDrop) {
        return current.copyWith(
          polarity: HomeMetricPolarity.adverse,
          isClinicallySalient: true,
          direction: chgDir,
          isHighAcuityVital: highAcuity,
        );
      }
      final wasElevated = pSys >= 140.0 || pDia >= 90.0;
      final improvedAny =
          (pSys >= 140.0 && dSys < 0) || (pDia >= 90.0 && dDia < 0);
      if (wasElevated && improvedAny && dSys <= 0 && dDia <= 0) {
        return current.copyWith(
          polarity: HomeMetricPolarity.benignImprovement,
          isClinicallySalient: false,
          direction: chgDir,
          isHighAcuityVital: highAcuity,
        );
      }
      return current.copyWith(direction: chgDir, isHighAcuityVital: highAcuity);
    }
    if (cSys >= 140.0 || cDia >= 90.0 || cSys < 90.0 || cDia < 60.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        isHighAcuityVital: highAcuity,
      );
    }
    return current.copyWith(isHighAcuityVital: highAcuity);
  }

  final prev = _extractFloat(current.previousAverage);
  final curr = _extractFloat(current.currentAverage);
  if (prev == null || curr == null) {
    return current.copyWith(isHighAcuityVital: highAcuity);
  }

  final delta = curr - prev;
  final chgDir = _directionFromDelta(delta);
  final rel = prev > 0 ? delta.abs() / prev.abs() : 0.0;

  if (key == 'steps' || key == 'exercise') {
    if (delta > 0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: false,
      );
    }
    if (delta < 0) {
      final salient = rel >= 0.25 || (key == 'steps' && curr < 3000.0);
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: salient,
        direction: chgDir,
        isHighAcuityVital: false,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: false);
  }

  if (key == 'sleep') {
    final prevHrs = _sleepToHours(prev, current.unit, current.previousAverage);
    final currHrs = _sleepToHours(curr, current.unit, current.currentAverage);
    final dHrs = currHrs - prevHrs;
    if (dHrs > 0) {
      if (currHrs <= 10.0) {
        return current.copyWith(
          polarity: HomeMetricPolarity.benignImprovement,
          isClinicallySalient: false,
          direction: chgDir,
          isHighAcuityVital: false,
        );
      }
      if (dHrs >= 1.0) {
        return current.copyWith(
          polarity: HomeMetricPolarity.adverse,
          isClinicallySalient: true,
          direction: chgDir,
          isHighAcuityVital: false,
        );
      }
      return current.copyWith(direction: chgDir, isHighAcuityVital: false);
    }
    if (dHrs < 0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: currHrs < 6.0 || dHrs.abs() >= 1.0,
        direction: chgDir,
        isHighAcuityVital: false,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: false);
  }

  if (key == 'diastolic_bp') {
    final steepDrop =
        (prev < 90.0 && delta <= -15.0) ||
        (prev < 90.0 && delta <= -10.0 && curr < 70.0);
    if (curr >= 90.0 || delta >= 10.0 || curr < 60.0 || steepDrop) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    if (prev >= 90.0 && delta < 0 && curr >= 60.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: true);
  }

  if (key == 'bp') {
    final steepDrop =
        (prev < 140.0 && delta <= -20.0) ||
        (prev < 140.0 && delta <= -15.0 && curr < 100.0);
    if (curr >= 140.0 || delta >= 15.0 || curr < 90.0 || steepDrop) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    if (prev >= 140.0 && delta < 0 && curr >= 90.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: true);
  }

  if (key == 'rhr') {
    final steepDrop = prev < 90.0 && delta <= -10.0 && curr < 60.0;
    if (delta >= 10.0 || curr >= 100.0 || curr < 50.0 || steepDrop) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    if (prev >= 90.0 && delta < 0 && curr >= 50.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: true,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: true);
  }

  if (key == 'spo2') {
    if (curr < 94.0 || (prev >= 95.0 && delta <= -3.0)) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: curr < 90.0,
      );
    }
    if (prev < 94.0 && delta > 0 && curr >= 94.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: false,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: false);
  }

  if (key == 'resp_rate') {
    if (curr < 12.0 || curr > 20.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: curr >= 24.0 || curr < 10.0,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: false);
  }

  if (key == 'blood_glucose') {
    final unitLower = current.unit.trim().toLowerCase();
    final isMmol = unitLower.contains('mmol');
    final prevMg = isMmol ? prev * 18.0182 : prev;
    final currMg = isMmol ? curr * 18.0182 : curr;
    if (currMg < 70.0 || currMg >= 180.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.adverse,
        isClinicallySalient: true,
        direction: chgDir,
        isHighAcuityVital: currMg < 54.0 || currMg >= 250.0,
      );
    }
    if ((prevMg >= 180.0 || prevMg < 70.0) &&
        currMg >= 70.0 &&
        currMg < 180.0) {
      return current.copyWith(
        polarity: HomeMetricPolarity.benignImprovement,
        isClinicallySalient: false,
        direction: chgDir,
        isHighAcuityVital: false,
      );
    }
    return current.copyWith(direction: chgDir, isHighAcuityVital: false);
  }

  if (key == 'weight' && rel >= 0.05) {
    final polarity = delta > 0
        ? HomeMetricPolarity.adverse
        : HomeMetricPolarity.neutral;
    return current.copyWith(
      polarity: polarity,
      isClinicallySalient: true,
      direction: chgDir,
      isHighAcuityVital: true,
    );
  }

  return current.copyWith(direction: chgDir, isHighAcuityVital: highAcuity);
}

(double, bool, double, bool) _boundInterval(double val, BoundKind kind) =>
    switch (kind) {
      BoundKind.lt => (double.negativeInfinity, false, val, false),
      BoundKind.lte => (double.negativeInfinity, false, val, true),
      BoundKind.gt => (val, false, double.infinity, false),
      BoundKind.gte => (val, true, double.infinity, false),
      BoundKind.exact => (val, true, val, true),
    };

int? _compareBounds(double pv, BoundKind pKind, double cv, BoundKind cKind) {
  final (_, _, pHi, pHiInc) = _boundInterval(pv, pKind);
  final (cLo, cLoInc, cHi, cHiInc) = _boundInterval(cv, cKind);
  final (pLo, pLoInc, _, _) = _boundInterval(pv, pKind);
  if (cLo > pHi || (cLo == pHi && (!cLoInc || !pHiInc))) return 1;
  if (cHi < pLo || (cHi == pLo && (!cHiInc || !pLoInc))) return -1;
  return null;
}

typedef UnitComparison = ({double prev, double curr, bool comparable});

UnitComparison areUnitsCanonicallyComparable(
  String canonicalCode,
  String nameLower,
  double prevVal,
  String prevUnit,
  double currVal,
  String currUnit,
) {
  final allowUnitless = ClinicalMetadataRegistry.isUnitlessAllowed(
    code: canonicalCode,
    name: nameLower,
  );
  if (prevUnit.isEmpty && currUnit.isEmpty) {
    return (prev: prevVal, curr: currVal, comparable: true);
  }
  if ((prevUnit.isEmpty || currUnit.isEmpty) && !allowUnitless) {
    return (prev: prevVal, curr: currVal, comparable: false);
  }
  final pTrim = prevUnit.trim();
  final cTrim = currUnit.trim();
  if (pTrim.isNotEmpty &&
      cTrim.isNotEmpty &&
      ClinicalMetadataRegistry.areSameUnit(
        pTrim,
        cTrim,
        code: canonicalCode,
        name: nameLower,
      )) {
    return (prev: prevVal, curr: currVal, comparable: true);
  }
  final pC = ClinicalMetadataRegistry.toCanonical(
    value: prevVal,
    unit: pTrim,
    code: canonicalCode,
    name: nameLower,
  );
  final cC = ClinicalMetadataRegistry.toCanonical(
    value: currVal,
    unit: cTrim,
    code: canonicalCode,
    name: nameLower,
  );
  if (pC.compatible && cC.compatible) {
    return (prev: pC.value, curr: cC.value, comparable: true);
  }
  return (prev: prevVal, curr: currVal, comparable: false);
}

Severity _triageToSeverity(TriageTier tier) => switch (tier) {
  TriageTier.critical => Severity.critical,
  TriageTier.actionable => Severity.outside,
  TriageTier.nonActionableSide => Severity.nonActionable,
  TriageTier.normal => Severity.normal,
  TriageTier.unknown => Severity.unknown,
};

Direction? _assessPreviousOutOfRangeSide(
  ResultPoint? prev,
  String rangeText,
  String currentUnit, {
  required String previousUnit,
  required String testName,
  required String canonicalCode,
}) {
  if (prev == null) return null;
  final prevStatus = prev.status.name;
  final allowUnitless = ClinicalMetadataRegistry.isUnitlessAllowed(
    code: canonicalCode,
    name: testName,
  );
  final sameUnit = (previousUnit.isNotEmpty || currentUnit.isNotEmpty)
      ? (previousUnit.isNotEmpty && currentUnit.isNotEmpty
            ? ClinicalMetadataRegistry.areSameUnit(
                previousUnit,
                currentUnit,
                code: canonicalCode,
                name: testName,
              )
            : allowUnitless)
      : true;
  var prevRange = prev.range.trim();
  if (prevRange.isEmpty && rangeText.isNotEmpty) {
    if (sameUnit) {
      prevRange = rangeText;
    } else if (previousUnit.isNotEmpty && currentUnit.isNotEmpty) {
      final pvBound = UnitParser.parseNumericBound(prev.valueText);
      if (pvBound.value != null) {
        final conv = ClinicalMetadataRegistry.convertValue(
          value: pvBound.value!,
          fromUnit: previousUnit,
          toUnit: currentUnit,
          code: canonicalCode,
          name: testName,
        );
        if (conv.compatible) {
          final prefix = switch (pvBound.boundKind) {
            BoundKind.lt => '<',
            BoundKind.lte => '<=',
            BoundKind.gt => '>',
            BoundKind.gte => '>=',
            BoundKind.exact => '',
          };
          final probeValue = '$prefix${conv.value}';
          final probe = TriageInput(
            name: testName,
            canonicalCode: canonicalCode,
            value: probeValue,
            unit: currentUnit,
            rangeText: rangeText,
            status: prevStatus,
          );
          final detail = classifyResultTriageDetail(probe);
          if (detail.tier != TriageTier.critical &&
              detail.tier != TriageTier.actionable) {
            return null;
          }
          return _statusToDirection(
            prevStatus,
            _triageToSeverity(detail.tier),
            value: probeValue,
            rangeText: rangeText,
            unit: currentUnit,
            code: canonicalCode,
            nameLower: testName.toLowerCase(),
            isQualitative: false,
            criticalSide: detail.criticalSide,
          );
        }
      }
    }
  }
  final probe = TriageInput(
    name: testName,
    canonicalCode: canonicalCode,
    value: prev.valueText,
    unit: previousUnit,
    rangeText: prevRange,
    status: prevStatus,
  );
  final detail = classifyResultTriageDetail(probe);
  if (detail.tier != TriageTier.critical &&
      detail.tier != TriageTier.actionable) {
    return null;
  }
  final isPrevQual = UnitParser.parseNumericBound(prev.valueText).value == null;
  return _statusToDirection(
    prevStatus,
    _triageToSeverity(detail.tier),
    value: prev.valueText,
    rangeText: prevRange,
    unit: previousUnit,
    code: canonicalCode,
    nameLower: testName.toLowerCase(),
    isQualitative: isPrevQual,
    criticalSide: detail.criticalSide,
  );
}

const _minorIndexCodes = {'788-0', '21000-5', '32623-1', '785-6', '786-4'};

final _minorIndexNameRe = RegExp(
  r'\bratio\b|distribution width|\b(?:rdw|pdw|mpv|mchc?|aip)\b|p-?lcr'
  r'|large cell|mean platelet volume|mean corpuscular h|plateletcrit'
  r'|atherogenic',
);

/// Ratios that the bundled MedlinePlus pages describe as a sign of disease in
/// their own right: urine albumin or protein to creatinine, albumin to
/// globulin, kappa to lambda, and INR.
final _explainedRatioNameRe = RegExp(
  r'(?:albumin|protein).*creat|\b[ua]?[ap]cr\b|albumin.*globulin'
  r'|\ba\s*[/:]\s*g\b|kappa|normali[sz]ed ratio|\binr\b',
);

DeviationRank _resolveDeviation({
  required String code,
  required String nameLower,
  required double? value,
  required String unit,
  required String rangeText,
  required String rangeUnit,
}) {
  if (_minorIndexCodes.contains(code) ||
      (_minorIndexNameRe.hasMatch(nameLower) &&
          !_explainedRatioNameRe.hasMatch(nameLower))) {
    return DeviationRank.minorIndex;
  }
  if (value == null) return DeviationRank.outside;
  final range = parseReferenceRange(rangeText);
  final limitUnit = range.unit.isNotEmpty ? range.unit : rangeUnit;
  var comparable = value;
  if (unit != limitUnit) {
    final converted = ClinicalMetadataRegistry.convertValue(
      value: value,
      fromUnit: unit,
      toUnit: limitUnit,
      code: code,
      name: nameLower,
    );
    if (!converted.compatible) return DeviationRank.outside;
    comparable = converted.value;
  }
  final low = range.low;
  final high = range.high;
  return (low != null && low > 0 && comparable <= low / 2) ||
          (high != null && high > 0 && comparable >= high * 2)
      ? DeviationRank.farOutside
      : DeviationRank.outside;
}

NonActionableReason _resolveNonActionableReason(
  Severity severity,
  String canonicalCode,
  String nameLower,
  Direction direction,
  String status,
) {
  if (severity != Severity.nonActionable) return NonActionableReason.none;
  final s = status.trim().toLowerCase();
  if (ClinicalMetadataRegistry.isHdl(code: canonicalCode, name: nameLower) &&
      (direction == Direction.high || s == 'high')) {
    return NonActionableReason.protectiveHighHdl;
  }
  final isCreatinine =
      !nameLower.contains('ratio') &&
      ClinicalMetadataRegistry.lookup(
            code: canonicalCode,
            name: nameLower,
          )?.primaryCode ==
          '2160-0';
  if (isCreatinine && (direction == Direction.low || s == 'low')) {
    return NonActionableReason.lowCreatinine;
  }
  return NonActionableReason.nonActionableSide;
}

Direction _statusToDirection(
  String status,
  Severity severity, {
  required String value,
  required String rangeText,
  String unit = '',
  String code = '',
  String nameLower = '',
  required bool isQualitative,
  CriticalSide? criticalSide,
}) {
  if (isQualitative &&
      (severity == Severity.critical || severity == Severity.outside)) {
    return Direction.abnormal;
  }
  if (severity == Severity.critical && criticalSide != null) {
    return criticalSide == CriticalSide.high ? Direction.high : Direction.low;
  }
  final s = status.trim().toLowerCase();
  if (s == 'high' || s == 'criticalhigh' || s == 'critical_high') {
    return Direction.high;
  }
  if (s == 'low' || s == 'criticallow' || s == 'critical_low') {
    return Direction.low;
  }
  if (s == 'normal') return Direction.normal;
  if (!isQualitative &&
      rangeText.isNotEmpty &&
      (severity == Severity.critical || s.isEmpty || s == 'unknown')) {
    final inferred = compareValueToRange(
      value,
      rangeText,
      unit: unit,
      code: code,
      nameLower: nameLower,
    );
    if (inferred == CriticalSide.high) return Direction.high;
    if (inferred == CriticalSide.low) return Direction.low;
    if ((s.isEmpty || s == 'unknown') &&
        isValueInRange(
              value,
              rangeText,
              unit: unit,
              code: code,
              nameLower: nameLower,
            ) ==
            true) {
      return Direction.normal;
    }
  }
  if (severity == Severity.critical || severity == Severity.outside) {
    return Direction.abnormal;
  }
  return Direction.normal;
}

NlgChangeDirection _resolveChangeDirection(
  ResultChange? rawChange, {
  required String canonicalCode,
  required String nameLower,
  required bool isQualitative,
  required bool improvedToNormal,
  required Severity severity,
  required String value,
  required String? previousValue,
  required String unit,
  required String previousUnit,
}) {
  if (improvedToNormal) return NlgChangeDirection.improvedToNormal;
  if (previousValue != null) {
    if (!isQualitative) {
      final pBound = UnitParser.parseNumericBound(previousValue);
      final cBound = UnitParser.parseNumericBound(value);
      if (pBound.value != null && cBound.value != null) {
        final cmpUnits = areUnitsCanonicallyComparable(
          canonicalCode,
          nameLower,
          pBound.value!,
          previousUnit,
          cBound.value!,
          unit,
        );
        if (cmpUnits.comparable) {
          final cmp = _compareBounds(
            cmpUnits.prev,
            pBound.boundKind,
            cmpUnits.curr,
            cBound.boundKind,
          );
          if (cmp == 1) return NlgChangeDirection.up;
          if (cmp == -1) return NlgChangeDirection.down;
          return NlgChangeDirection.same;
        }
      }
    }
    final allowUnitless = ClinicalMetadataRegistry.isUnitlessAllowed(
      code: canonicalCode,
      name: nameLower,
    );
    final sameUnit = (previousUnit.isNotEmpty || unit.isNotEmpty)
        ? (previousUnit.isNotEmpty && unit.isNotEmpty
              ? ClinicalMetadataRegistry.areSameUnit(
                  previousUnit,
                  unit,
                  code: canonicalCode,
                  name: nameLower,
                )
              : allowUnitless)
        : true;
    if (sameUnit && rawChange != null) {
      if (rawChange.direction == ChangeDirection.up) {
        return NlgChangeDirection.up;
      }
      if (rawChange.direction == ChangeDirection.down) {
        return NlgChangeDirection.down;
      }
    }
  }
  if (isQualitative &&
      previousValue != null &&
      previousValue.toLowerCase() != value.toLowerCase() &&
      (severity == Severity.critical || severity == Severity.outside)) {
    return NlgChangeDirection.newAbnormal;
  }
  return NlgChangeDirection.same;
}

NormalizedObservation normalizeObservation({
  required String name,
  required String canonicalCode,
  required ResultPoint current,
  ResultPoint? previous,
  ResultChange? change,
  String panel = 'Other Results',
  ObservationSourceKind sourceKind = ObservationSourceKind.report,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final trimmedName = name.trim();
  final trimmedCode = canonicalCode.trim();
  final resolvedPanel = panel.trim().isEmpty ? 'Other Results' : panel.trim();
  final value = current.valueText.trim();
  final unit = current.unit.trim();
  final rangeText = current.range.trim();
  final status = current.status.name;
  final dateStr = formatFactDate(current.date);
  final nameLower = trimmedName.toLowerCase();

  final detail = classifyResultTriageDetail(
    TriageInput(
      name: trimmedName,
      canonicalCode: trimmedCode,
      value: value,
      unit: unit,
      rangeText: rangeText,
      status: status,
    ),
  );
  final severity = _triageToSeverity(detail.tier);
  final valueBound = UnitParser.parseNumericBound(value);
  final isQual = valueBound.value == null;
  final direction = _statusToDirection(
    status,
    severity,
    value: value,
    rangeText: rangeText,
    unit: unit,
    code: trimmedCode,
    nameLower: nameLower,
    isQualitative: isQual,
    criticalSide: detail.criticalSide,
  );
  final nonActionableReason = _resolveNonActionableReason(
    severity,
    trimmedCode,
    nameLower,
    direction,
    status,
  );

  double? numericValue;
  var valueBoundKind = BoundKind.exact;
  double? canonicalValue;
  var unitCompatible = false;
  if (!isQual) {
    numericValue = valueBound.value;
    valueBoundKind = valueBound.boundKind;
    if (numericValue != null) {
      final conv = ClinicalMetadataRegistry.toCanonical(
        value: numericValue,
        unit: unit,
        code: trimmedCode,
        name: nameLower,
      );
      unitCompatible = conv.compatible;
      if (unitCompatible) canonicalValue = conv.value;
    }
  }

  final prevVal = previous?.valueText.trim();
  var prevUnit = previous?.unit.trim() ?? '';
  if (previous != null && prevUnit.isEmpty && prevVal != null) {
    final prevRngUnit = parseReferenceRange(previous.range).unit;
    if (prevRngUnit.isNotEmpty) {
      prevUnit = prevRngUnit;
    } else if (unit.isNotEmpty &&
        ClinicalMetadataRegistry.isUnitlessAllowed(
          code: trimmedCode,
          name: nameLower,
        )) {
      prevUnit = unit;
    }
  }
  final prevBound = prevVal != null
      ? UnitParser.parseNumericBound(prevVal)
      : (value: null, boundKind: BoundKind.exact);

  final prevOorSide = _assessPreviousOutOfRangeSide(
    previous,
    rangeText,
    unit,
    previousUnit: prevUnit,
    testName: trimmedName,
    canonicalCode: trimmedCode,
  );
  final prevOor = prevOorSide != null;
  final improved = severity == Severity.normal && prevOor;
  final chgDir = _resolveChangeDirection(
    change,
    canonicalCode: trimmedCode,
    nameLower: nameLower,
    isQualitative: isQual,
    improvedToNormal: improved,
    severity: severity,
    value: value,
    previousValue: prevVal,
    unit: unit,
    previousUnit: prevUnit,
  );

  final candidateCauses = resolveCandidateCauses(
    trimmedCode,
    trimmedName,
    resolvedPanel,
    direction: direction,
    mpIndex: mpIndex,
  );
  final parsedRange = parseReferenceRange(rangeText);
  final polarity = ClinicalMetadataRegistry.polarityFor(
    code: trimmedCode,
    name: nameLower,
  );
  final trajectory = computeTrajectory(
    severity: severity,
    direction: direction,
    changeDirection: chgDir,
    previousValue: prevVal,
    previousWasOutOfRange: prevOor,
    previousOutOfRangeSide: prevOorSide,
    improvedToNormal: improved,
    value: value,
    unit: unit,
    previousUnit: prevUnit,
    isQualitative: isQual,
  );
  final urineKind = isQual
      ? resolveUrineAnalyteKind(trimmedName)
      : UrineAnalyteKind.none;
  final qualGrade = isQual
      ? resolveQualitativeGrade(value)
      : QualitativeGradeKind.none;

  final previousRange = previous?.range.trim() ?? '';

  return NormalizedObservation(
    name: trimmedName,
    canonicalCode: trimmedCode,
    panel: resolvedPanel,
    value: value,
    unit: unit,
    rangeText: rangeText,
    severity: severity,
    direction: direction,
    candidateCauses: candidateCauses,
    primaryCause: candidateCauses.first,
    previousValue: prevVal,
    previousUnit: prevUnit,
    previousNumericValue: prevBound.value,
    previousBoundKind: prevBound.boundKind,
    previousWasOutOfRange: prevOor,
    changeDirection: chgDir,
    isQualitative: isQual,
    improvedToNormal: improved,
    date: dateStr,
    sourceKind: sourceKind,
    nonActionableReason: nonActionableReason,
    numericValue: numericValue,
    valueBoundKind: valueBoundKind,
    canonicalValue: canonicalValue,
    unitCompatible: unitCompatible,
    isHba1c: _isHba1cMetric(trimmedCode, nameLower),
    isBloodGlucose: _isBloodGlucoseMetric(trimmedCode, nameLower),
    cbcLineage: resolveCbcLineage(trimmedCode, trimmedName),
    parsedRange: parsedRange,
    polarity: polarity,
    trajectory: trajectory,
    deviation: _resolveDeviation(
      code: trimmedCode,
      nameLower: nameLower,
      value: numericValue,
      unit: unit,
      rangeText: rangeText,
      rangeUnit: unit,
    ),
    previousDeviation: _resolveDeviation(
      code: trimmedCode,
      nameLower: nameLower,
      value: prevBound.value,
      unit: prevUnit,
      rangeText: previousRange.isEmpty ? rangeText : previousRange,
      rangeUnit: previousRange.isEmpty ? unit : prevUnit,
    ),
    urineAnalyteKind: urineKind,
    qualitativeGrade: qualGrade,
  );
}

NormalizedObservation normalizeReportResult(
  ReportResultFact item, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) => normalizeObservation(
  name: item.test,
  canonicalCode: item.canonicalCode,
  current: item.current,
  previous: item.previous,
  change: item.change,
  sourceKind: ObservationSourceKind.report,
  mpIndex: mpIndex,
);

NormalizedObservation normalizeVisitChange(
  VisitTestChange item, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) => normalizeObservation(
  name: item.test,
  canonicalCode: item.canonicalCode,
  current: item.latest,
  previous: item.previous,
  change: item.change,
  sourceKind: ObservationSourceKind.visitChange,
  mpIndex: mpIndex,
);

NormalizedObservation normalizeUnretested(
  UnretestedResult item, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) => normalizeObservation(
  name: item.test,
  canonicalCode: item.canonicalCode,
  current: item.latest,
  sourceKind: item.hasLaterResult
      ? ObservationSourceKind.visitChange
      : ObservationSourceKind.visitUnretested,
  mpIndex: mpIndex,
);
