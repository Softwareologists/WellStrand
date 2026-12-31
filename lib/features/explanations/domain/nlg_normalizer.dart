import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

final RegExp _firstNumRe = RegExp(r'[-+]?\d+(?:,\d{3})*(?:\.\d+)?');
final RegExp _bpPairRe = RegExp(r'(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)');
final RegExp _periodSplitRe = RegExp(
  r'\s*(?:–|—|\bto\b|\s-\s)\s*',
  caseSensitive: false,
);
final RegExp _periodYearDashRe = RegExp(r'(?<=\d{4})\s*-\s*');
final RegExp _isoDateRe = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _dmyDateRe = RegExp(r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$');
final RegExp _mdyDateRe = RegExp(r'^([A-Za-z]+)\s+(\d{1,2})\s+(\d{4})$');
final RegExp _dayPrefixRe = RegExp(r'^day\s+', caseSensitive: false);

const Set<String> _hba1cCodes = {'4548-4', '17856-6'};
const Set<String> _bloodGlucoseCodes = {
  '2345-7',
  '2339-0',
  '1558-6',
  '41653-7',
};

const Map<String, int> _monthMap = {
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

DateTime? _tryBuildDate(int year, int month, int day) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final d = DateTime(year, month, day);
  if (d.year != year || d.month != month || d.day != day) return null;
  return d;
}

DateTime? parseFactDate(String raw) {
  final t = raw.trim().replaceAll(',', '');
  if (t.isEmpty) return null;
  final mIso = _isoDateRe.firstMatch(t);
  if (mIso != null) {
    return _tryBuildDate(
      int.parse(mIso.group(1)!),
      int.parse(mIso.group(2)!),
      int.parse(mIso.group(3)!),
    );
  }
  final mDmy = _dmyDateRe.firstMatch(t);
  if (mDmy != null) {
    final month = _monthMap[mDmy.group(2)!.toLowerCase()];
    if (month != null) {
      return _tryBuildDate(
        int.parse(mDmy.group(3)!),
        month,
        int.parse(mDmy.group(1)!),
      );
    }
  }
  final mMdy = _mdyDateRe.firstMatch(t);
  if (mMdy != null) {
    final month = _monthMap[mMdy.group(1)!.toLowerCase()];
    if (month != null) {
      return _tryBuildDate(
        int.parse(mMdy.group(3)!),
        month,
        int.parse(mMdy.group(2)!),
      );
    }
  }
  return null;
}

DateTime? parsePeriodEndDate(Object? period) {
  if (period is Map) {
    final endRaw = period['end'];
    return endRaw == null ? null : parseFactDate(endRaw.toString());
  }
  if (period is! String) return null;
  final text = period.trim();
  if (text.isEmpty) return null;
  final direct = parseFactDate(text);
  if (direct != null) return direct;
  final parts = text
      .split(_periodSplitRe)
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length >= 2) {
    final parsed = parseFactDate(parts.last);
    if (parsed != null) return parsed;
  }
  final yearParts = text
      .split(_periodYearDashRe)
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (yearParts.length >= 2) {
    return parseFactDate(yearParts.last);
  }
  return null;
}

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

AroundContextItem normalizeAroundContextItem(Map<String, Object?> raw) {
  final label = (raw['label'] ?? '').toString();
  final value = (raw['value'] ?? '').toString();
  final metricId = (raw['metricId'] ?? '').toString();
  final window = (raw['window'] ?? '').toString();
  final metricKind = resolveAroundContextMetricKind(label, metricId: metricId);
  final windowKind = resolveAroundContextWindowKind(window);
  final normalizedValue = metricKind == AroundContextMetricKind.cycleDay
      ? value.replaceFirst(_dayPrefixRe, '').trim()
      : value.trim();
  return AroundContextItem(
    label: label,
    value: value,
    metricId: metricId,
    window: window,
    metricKind: metricKind,
    windowKind: windowKind,
    normalizedValue: normalizedValue,
  );
}

BetweenVisitMetric normalizeBetweenVisitMetric(Map<String, Object?> raw) {
  final metric = (raw['metric'] ?? '').toString();
  final metricId = (raw['metricId'] ?? '').toString();
  final daysRaw = raw['days'];
  int? days;
  if (daysRaw != null && daysRaw.toString().trim().isNotEmpty) {
    days = int.tryParse(daysRaw.toString().trim());
  }
  return BetweenVisitMetric(
    metric: metric,
    metricId: metricId,
    average: (raw['average'] ?? '').toString(),
    unit: (raw['unit'] ?? '').toString(),
    days: days,
    minValue: (raw['min'] ?? '').toString(),
    maxValue: (raw['max'] ?? '').toString(),
    metricKind: resolveHomeMetricKind(metric, metricId: metricId),
  );
}

TrackingGap normalizeTrackingGap(Map<String, Object?> raw) {
  final metric = (raw['metric'] ?? '').toString();
  final metricId = (raw['metricId'] ?? '').toString();
  return TrackingGap(
    metric: metric,
    metricId: metricId,
    lastReading: (raw['lastReading'] ?? '').toString(),
    metricKind: resolveHomeMetricKind(metric, metricId: metricId),
  );
}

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
  final r = parseReferenceRangeRaw(rangeText);
  return ParsedRange(
    kind: r.kind,
    low: r.low,
    high: r.high,
    inclusive: r.inclusive,
    unit: r.unit,
  );
}

TrajectoryKind computeTrajectory({
  required Severity severity,
  required Direction direction,
  required NlgChangeDirection changeDirection,
  required String? previousValue,
  required bool previousWasOutOfRange,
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
  if (isQualitative) {
    return previousValue.trim().toLowerCase() != value.trim().toLowerCase()
        ? TrajectoryKind.newlyAbnormal
        : TrajectoryKind.persistent;
  }
  final sameUnit =
      previousUnit.isEmpty ||
      unit.isEmpty ||
      normalizeUnit(previousUnit) == normalizeUnit(unit);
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

bool _isBloodGlucoseMetric(String code, String nameLower) {
  if (nameLower.contains('urine')) return false;
  return _bloodGlucoseCodes.contains(code) || nameLower.contains('glucose');
}

TrendDirection _parseTrendDirection(String raw) =>
    switch (raw.trim().toLowerCase()) {
      'up' => TrendDirection.up,
      'down' => TrendDirection.down,
      _ => TrendDirection.none,
    };

InRangeTrend normalizeInRangeTrend(Map<String, Object?> raw) {
  final test = (raw['test'] ?? '').toString();
  final code = (raw['canonicalCode'] ?? '').toString().trim();
  final nameL = test.trim().toLowerCase();
  final rangeText = (raw['range'] ?? '').toString();
  final rawPoints = raw['points'];
  final points = <TrendPoint>[];
  if (rawPoints is List) {
    for (final p in rawPoints) {
      if (p is Map) {
        final v = p['value'];
        points.add(
          TrendPoint(
            value: v == null ? '' : v.toString(),
            unit: (p['unit'] ?? '').toString(),
            date: (p['date'] ?? '').toString(),
          ),
        );
      }
    }
  }
  return InRangeTrend(
    test: test,
    direction: _parseTrendDirection((raw['direction'] ?? '').toString()),
    unit: (raw['unit'] ?? '').toString(),
    rangeText: rangeText,
    panel: (raw['panel'] ?? 'Other Results').toString(),
    canonicalCode: code,
    points: points,
    parsedRange: parseReferenceRange(rangeText),
    polarity: resolveClinicalPolarity(code, nameL),
    isHba1c: _isHba1cMetric(code, nameL),
  );
}

NlgHomeMetricChange normalizeHomeMetricFromMap(Map<String, Object?> data) =>
    normalizeHomeMetric(
      NlgHomeMetricChange(
        metric: (data['metric'] ?? '').toString(),
        metricId: (data['metricId'] ?? '').toString(),
        previousAverage: (data['previousAverage'] ?? '').toString(),
        previousPeriod: (data['previousPeriod'] ?? '').toString(),
        currentAverage: (data['currentAverage'] ?? '').toString(),
        currentPeriod: (data['currentPeriod'] ?? '').toString(),
        unit: (data['unit'] ?? '').toString(),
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
  if (prevUnit.isEmpty && currUnit.isEmpty) {
    return (prev: prevVal, curr: currVal, comparable: true);
  }
  if (prevUnit.isEmpty || currUnit.isEmpty) {
    return (prev: prevVal, curr: currVal, comparable: false);
  }
  if (normalizeUnit(prevUnit) == normalizeUnit(currUnit)) {
    return (prev: prevVal, curr: currVal, comparable: true);
  }
  final pC = toCanonicalValue(
    canonicalCode,
    nameLower,
    prevVal,
    prevUnit.toLowerCase(),
  );
  final cC = toCanonicalValue(
    canonicalCode,
    nameLower,
    currVal,
    currUnit.toLowerCase(),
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

bool _assessPreviousOutOfRange(
  Map<String, Object?>? prev,
  String rangeText,
  String currentUnit, {
  String? previousUnit,
  String testName = '',
  String canonicalCode = '',
}) {
  if (prev == null) return false;
  final prevStatus = (prev['status'] ?? 'unknown')
      .toString()
      .trim()
      .toLowerCase();
  final rawPrevUnit = previousUnit ?? (prev['unit'] ?? '').toString().trim();
  final sameUnit = (rawPrevUnit.isNotEmpty || currentUnit.isNotEmpty)
      ? normalizeUnit(rawPrevUnit) == normalizeUnit(currentUnit)
      : true;
  var prevRange = (prev['range'] ?? '').toString().trim();
  if (prevRange.isEmpty && rangeText.isNotEmpty) {
    if (sameUnit) {
      prevRange = rangeText;
    } else if (rawPrevUnit.isNotEmpty && currentUnit.isNotEmpty) {
      final pvBound = parseNumericBound(prev['value']);
      if (pvBound.value != null) {
        final nameL = testName.trim().toLowerCase();
        final pC = toCanonicalValue(
          canonicalCode,
          nameL,
          pvBound.value!,
          rawPrevUnit.toLowerCase(),
        );
        if (pC.compatible) {
          final conv = fromCanonicalValue(
            canonicalCode,
            nameL,
            pC.value,
            currentUnit.toLowerCase(),
          );
          if (conv.compatible) {
            final prefix = switch (pvBound.boundKind) {
              BoundKind.lt => '<',
              BoundKind.lte => '<=',
              BoundKind.gt => '>',
              BoundKind.gte => '>=',
              BoundKind.exact => '',
            };
            final probe = <String, Object?>{
              'test': testName,
              'canonicalCode': canonicalCode,
              'value': '$prefix${conv.value}',
              'unit': currentUnit,
              'range': rangeText,
              'status': prevStatus.isEmpty ? 'unknown' : prevStatus,
            };
            final tier = classifyResultTriageDetail(probe).tier;
            return tier == TriageTier.critical || tier == TriageTier.actionable;
          }
        }
      }
    }
  }
  final probe = <String, Object?>{
    'test': testName,
    'canonicalCode': canonicalCode,
    'value': prev['value'] ?? '',
    'unit': rawPrevUnit,
    'range': prevRange,
    'status': prevStatus.isEmpty ? 'unknown' : prevStatus,
  };
  final tier = classifyResultTriageDetail(probe).tier;
  return tier == TriageTier.critical || tier == TriageTier.actionable;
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
  if (isHdl(canonicalCode, nameLower) &&
      (direction == Direction.high || s == 'high')) {
    return NonActionableReason.protectiveHighHdl;
  }
  final isCreat =
      canonicalCode == '2160-0' ||
      canonicalCode == '38483-4' ||
      (nameLower.contains('creatinine') &&
          !nameLower.contains('ratio') &&
          !nameLower.contains('urine'));
  if (isCreat && (direction == Direction.low || s == 'low')) {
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
  Map<String, Object?>? rawChange, {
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
      final pBound = parseNumericBound(previousValue);
      final cBound = parseNumericBound(value);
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
    final sameUnit = (previousUnit.isNotEmpty || unit.isNotEmpty)
        ? normalizeUnit(previousUnit) == normalizeUnit(unit)
        : true;
    if (sameUnit && rawChange != null) {
      final d = (rawChange['direction'] ?? '').toString().trim().toLowerCase();
      if (d == 'up') return NlgChangeDirection.up;
      if (d == 'down') return NlgChangeDirection.down;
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

Map<String, Object?>? _asStringMap(Object? raw) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    return {for (final e in raw.entries) e.key.toString(): e.value};
  }
  return null;
}

NormalizedObservation normalizeObservation(
  Map<String, Object?> item, {
  ObservationSourceKind sourceKind = ObservationSourceKind.report,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final name = (item['test'] ?? '').toString().trim();
  final canonicalCode = (item['canonicalCode'] ?? '').toString().trim();
  final panelRaw = (item['panel'] ?? '').toString().trim();
  final panel = panelRaw.isEmpty ? 'Other Results' : panelRaw;
  final value = (item['value'] ?? '').toString().trim();
  final unit = (item['unit'] ?? '').toString().trim();
  final rangeText = (item['range'] ?? '').toString().trim();
  final status = (item['status'] ?? 'unknown').toString().trim().toLowerCase();
  final dateStr = (item['date'] ?? '').toString().trim();
  final nameLower = name.toLowerCase();

  final detail = classifyResultTriageDetail(item);
  final severity = _triageToSeverity(detail.tier);
  final valueBound = parseNumericBound(value);
  final isQual = valueBound.value == null;
  final direction = _statusToDirection(
    status,
    severity,
    value: value,
    rangeText: rangeText,
    unit: unit,
    code: canonicalCode,
    nameLower: nameLower,
    isQualitative: isQual,
    criticalSide: detail.criticalSide,
  );
  final nonActionableReason = _resolveNonActionableReason(
    severity,
    canonicalCode,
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
      final conv = toCanonicalValue(
        canonicalCode,
        nameLower,
        numericValue,
        unit.toLowerCase(),
      );
      unitCompatible = conv.compatible;
      if (unitCompatible) canonicalValue = conv.value;
    }
  }

  final prev = _asStringMap(item['previous']);
  final prevVal = prev != null && prev['value'] != null
      ? prev['value'].toString().trim()
      : null;
  var prevUnit = prev != null ? (prev['unit'] ?? '').toString().trim() : '';
  if (prev != null && prevUnit.isEmpty && prevVal != null) {
    final prevRngUnit = parseReferenceRange(
      (prev['range'] ?? '').toString().trim(),
    ).unit;
    if (prevRngUnit.isNotEmpty) {
      prevUnit = prevRngUnit;
    } else if (unit.isNotEmpty) {
      prevUnit = unit;
    }
  }
  final prevBound = prevVal != null
      ? parseNumericBound(prevVal)
      : (value: null, boundKind: BoundKind.exact);

  final prevOor = _assessPreviousOutOfRange(
    prev,
    rangeText,
    unit,
    previousUnit: prevUnit,
    testName: name,
    canonicalCode: canonicalCode,
  );
  final improved = severity == Severity.normal && prevOor;
  final chgDir = _resolveChangeDirection(
    _asStringMap(item['change']),
    canonicalCode: canonicalCode,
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
    canonicalCode,
    name,
    panel,
    direction: direction,
    mpIndex: mpIndex,
  );
  final parsedRange = parseReferenceRange(rangeText);
  final polarity = resolveClinicalPolarity(canonicalCode, nameLower);
  final trajectory = computeTrajectory(
    severity: severity,
    direction: direction,
    changeDirection: chgDir,
    previousValue: prevVal,
    previousWasOutOfRange: prevOor,
    improvedToNormal: improved,
    value: value,
    unit: unit,
    previousUnit: prevUnit,
    isQualitative: isQual,
  );
  final urineKind = isQual
      ? resolveUrineAnalyteKind(name)
      : UrineAnalyteKind.none;
  final qualGrade = isQual
      ? resolveQualitativeGrade(value)
      : QualitativeGradeKind.none;

  return NormalizedObservation(
    name: name,
    canonicalCode: canonicalCode,
    panel: panel,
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
    isHba1c: _isHba1cMetric(canonicalCode, nameLower),
    isBloodGlucose: _isBloodGlucoseMetric(canonicalCode, nameLower),
    cbcLineage: resolveCbcLineage(canonicalCode, name),
    parsedRange: parsedRange,
    polarity: polarity,
    trajectory: trajectory,
    urineAnalyteKind: urineKind,
    qualitativeGrade: qualGrade,
  );
}

NormalizedObservation normalizeVisitChange(
  Map<String, Object?> item, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final latest = _asStringMap(item['latest']) ?? const {};
  final prev = _asStringMap(item['previous']) ?? const {};
  final prevDict = <String, Object?>{
    'value': prev['value'],
    'date': prev['date'],
    'status': prev['status'] ?? 'unknown',
    if (prev['unit'] != null && prev['unit'].toString().isNotEmpty)
      'unit': prev['unit'],
    if (prev['range'] != null && prev['range'].toString().isNotEmpty)
      'range': prev['range'],
  };
  final probe = <String, Object?>{
    'test': item['test'] ?? '',
    'canonicalCode': item['canonicalCode'] ?? '',
    'panel': item['panel'] ?? 'Other Results',
    'value': latest['value'] ?? '',
    'unit': latest['unit'] ?? '',
    'range': latest['range'] ?? item['range'] ?? '',
    'status': latest['status'] ?? item['status'] ?? 'unknown',
    'date': latest['date'] ?? '',
    'previous': prevDict,
    'change': item['change'],
  };
  return normalizeObservation(
    probe,
    sourceKind: ObservationSourceKind.visitChange,
    mpIndex: mpIndex,
  );
}
