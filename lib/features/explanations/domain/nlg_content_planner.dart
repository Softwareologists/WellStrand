import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

const int _retestAfterDays = 90;
const double _notableShiftMinRel = 0.30;
const double _notableShiftMinSpanFrac = 0.45;
const double _notableShiftMaxEdgeFrac = 0.15;
const double _trendMidrangeSafeEdgeFrac = 0.25;

Map<String, Object?>? _asMap(Object? raw) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    return {for (final e in raw.entries) e.key.toString(): e.value};
  }
  return null;
}

List<Object?> _asList(Object? raw) => raw is List ? raw : const [];

bool _isNotableInRangeShift(NormalizedObservation obs) {
  if (obs.severity != Severity.normal ||
      obs.improvedToNormal ||
      obs.isQualitative) {
    return false;
  }
  final pr = obs.parsedRange;
  if (obs.previousValue == null || pr.kind == RangeKind.none) return false;
  final prevRaw = obs.previousNumericValue;
  final currRaw = obs.numericValue;
  if (prevRaw == null ||
      currRaw == null ||
      obs.previousBoundKind != BoundKind.exact ||
      obs.valueBoundKind != BoundKind.exact ||
      (pr.kind != RangeKind.pair && prevRaw <= 0) ||
      (pr.kind == RangeKind.pair && prevRaw < 0)) {
    return false;
  }

  final code = obs.canonicalCode;
  final nameL = obs.name.toLowerCase();
  final cmp = areUnitsCanonicallyComparable(
    code,
    nameL,
    prevRaw,
    obs.previousUnit,
    currRaw,
    obs.unit,
  );
  if (!cmp.comparable ||
      (pr.kind != RangeKind.pair && cmp.prev <= 0) ||
      (pr.kind == RangeKind.pair && cmp.prev < 0)) {
    return false;
  }

  final targetUnit = pr.unit.isNotEmpty ? pr.unit : obs.unit;
  double prevInRng;
  if (targetUnit.isNotEmpty &&
      obs.previousUnit.isNotEmpty &&
      normalizeUnit(obs.previousUnit) != normalizeUnit(targetUnit)) {
    final prevCanon = toCanonicalValue(
      code,
      nameL,
      prevRaw,
      obs.previousUnit.toLowerCase(),
    );
    if (!prevCanon.compatible) return false;
    final conv = fromCanonicalValue(
      code,
      nameL,
      prevCanon.value,
      targetUnit.toLowerCase(),
    );
    if (!conv.compatible) return false;
    prevInRng = conv.value;
  } else {
    prevInRng = prevRaw;
  }

  double currInRng;
  if (targetUnit.isNotEmpty &&
      obs.unit.isNotEmpty &&
      normalizeUnit(obs.unit) != normalizeUnit(targetUnit)) {
    final currCanon = toCanonicalValue(
      code,
      nameL,
      currRaw,
      obs.unit.toLowerCase(),
    );
    if (!currCanon.compatible) return false;
    final conv = fromCanonicalValue(
      code,
      nameL,
      currCanon.value,
      targetUnit.toLowerCase(),
    );
    if (!conv.compatible) return false;
    currInRng = conv.value;
  } else {
    currInRng = currRaw;
  }

  final highOnly = obs.polarity == ClinicalPolarity.highOnly;
  final lowOnly = obs.polarity == ClinicalPolarity.lowOnly;

  if (pr.kind == RangeKind.pair && pr.low != null && pr.high != null) {
    final lo = pr.low!;
    final hi = pr.high!;
    final span = hi - lo;
    if (span <= 0) return false;
    if ((currInRng - prevInRng).abs() / span < _notableShiftMinSpanFrac) {
      return false;
    }
    if (currInRng < prevInRng &&
        !highOnly &&
        lo <= currInRng &&
        (currInRng - lo) <= _notableShiftMaxEdgeFrac * span) {
      return true;
    }
    if (currInRng > prevInRng &&
        !lowOnly &&
        currInRng <= hi &&
        (hi - currInRng) <= _notableShiftMaxEdgeFrac * span) {
      return true;
    }
    return false;
  }

  if (prevInRng == 0 ||
      (currInRng - prevInRng).abs() / prevInRng.abs() < _notableShiftMinRel) {
    return false;
  }
  if (pr.kind == RangeKind.upper && pr.high != null && !lowOnly) {
    final hi = pr.high!;
    return hi > 0 &&
        currInRng > prevInRng &&
        currInRng <= hi &&
        (hi - currInRng) <= _notableShiftMaxEdgeFrac * hi;
  }
  if (pr.kind == RangeKind.lower && pr.low != null && !highOnly) {
    final lo = pr.low!;
    return lo > 0 &&
        currInRng < prevInRng &&
        lo <= currInRng &&
        (currInRng - lo) <= _notableShiftMaxEdgeFrac * lo;
  }
  return false;
}

List<AroundContextItem> _filterAroundContext(
  List<Object?> rawItems,
  List<NormalizedObservation> flaggedObs, {
  required bool hasCritical,
}) {
  if (hasCritical || flaggedObs.isEmpty) return const [];
  final items = [
    for (final x in rawItems)
      if (_asMap(x) case final m?) normalizeAroundContextItem(m),
  ];
  if (items.isEmpty) return const [];
  final allowCycleDay = flaggedObs.any(
    (obs) =>
        obs.candidateCauses.contains(CauseId.hematologicCells) ||
        obs.candidateCauses.contains(CauseId.ironStudies) ||
        obs.canonicalCode == '5794-3' ||
        obs.name.toLowerCase().contains('urine blood'),
  );
  return [
    for (final it in items)
      if (isAbnormalVital(it) ||
          (allowCycleDay && contextKey(it.label) == 'cycle_day'))
        it,
  ];
}

bool _isFavorableOrMidrangeTrend(InRangeTrend trend) {
  final d = trend.direction;
  final code = trend.canonicalCode.trim();
  final nameL = trend.test.trim().toLowerCase();
  if (d == TrendDirection.down && trend.polarity == ClinicalPolarity.highOnly) {
    return true;
  }
  if (d == TrendDirection.up && trend.polarity == ClinicalPolarity.lowOnly) {
    if (isHdl(code, nameL)) {
      if (trend.points.isEmpty) return false;
      final latestPt = trend.points.last;
      final latestBound = parseNumericBound(latestPt.value);
      if (latestBound.value == null ||
          (latestBound.boundKind != BoundKind.exact &&
              latestBound.boundKind != BoundKind.lt &&
              latestBound.boundKind != BoundKind.lte)) {
        return false;
      }
      final latestUnit = (latestPt.unit.isNotEmpty ? latestPt.unit : trend.unit)
          .trim()
          .toLowerCase();
      final conv = toCanonicalValue(
        code,
        nameL,
        latestBound.value!,
        latestUnit,
      );
      if (!conv.compatible) return false;
      return conv.value <= extremeHighHdlMgDl;
    }
    return true;
  }

  final pr = trend.parsedRange;
  if (trend.polarity == ClinicalPolarity.twoSided &&
      (d == TrendDirection.up || d == TrendDirection.down) &&
      pr.kind == RangeKind.pair &&
      pr.low != null &&
      pr.high != null &&
      trend.points.length >= 2) {
    final lo = pr.low!;
    final hi = pr.high!;
    final span = hi - lo;
    if (span > 0) {
      final pBound = parseNumericBound(trend.points.first.value);
      final cBound = parseNumericBound(trend.points.last.value);
      if (pBound.value != null &&
          cBound.value != null &&
          pBound.boundKind == BoundKind.exact &&
          cBound.boundKind == BoundKind.exact) {
        final pUnit =
            (trend.points.first.unit.isNotEmpty
                    ? trend.points.first.unit
                    : trend.unit)
                .trim();
        final cUnit =
            (trend.points.last.unit.isNotEmpty
                    ? trend.points.last.unit
                    : trend.unit)
                .trim();
        final cmp = areUnitsCanonicallyComparable(
          code,
          nameL,
          pBound.value!,
          pUnit,
          cBound.value!,
          cUnit,
        );
        if (!cmp.comparable) return false;
        final targetUnit = pr.unit.isNotEmpty ? pr.unit : cUnit;
        double pVal;
        if (targetUnit.isNotEmpty &&
            pUnit.isNotEmpty &&
            normalizeUnit(pUnit) != normalizeUnit(targetUnit)) {
          final pCanon = toCanonicalValue(
            code,
            nameL,
            pBound.value!,
            pUnit.toLowerCase(),
          );
          if (!pCanon.compatible) return false;
          final conv = fromCanonicalValue(
            code,
            nameL,
            pCanon.value,
            targetUnit.toLowerCase(),
          );
          if (!conv.compatible) return false;
          pVal = conv.value;
        } else {
          pVal = pBound.value!;
        }
        double cVal;
        if (targetUnit.isNotEmpty &&
            cUnit.isNotEmpty &&
            normalizeUnit(cUnit) != normalizeUnit(targetUnit)) {
          final cCanon = toCanonicalValue(
            code,
            nameL,
            cBound.value!,
            cUnit.toLowerCase(),
          );
          if (!cCanon.compatible) return false;
          final conv = fromCanonicalValue(
            code,
            nameL,
            cCanon.value,
            targetUnit.toLowerCase(),
          );
          if (!conv.compatible) return false;
          cVal = conv.value;
        } else {
          cVal = cBound.value!;
        }
        final mid = (lo + hi) / 2.0;
        final sameSide = (pVal - mid) * (cVal - mid) >= 0;
        final movingTowardMid = (cVal - mid).abs() < (pVal - mid).abs();
        if (sameSide && movingTowardMid) {
          final edgeDist = d == TrendDirection.up ? (hi - cVal) : (cVal - lo);
          if (edgeDist > _trendMidrangeSafeEdgeFrac * span) {
            return true;
          }
        }
      }
    }
  }
  return false;
}

Set<String> _expandBpCoverage(Set<String> keys) =>
    keys.contains('bp') ? {...keys, 'diastolic_bp'} : keys;

ReportContentPlan determineReportContent(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final rawResults = _asList(facts['results']);
  final rcRaw = facts['resultCount'];
  final totalCount = rcRaw is int
      ? rcRaw
      : (int.tryParse(rcRaw?.toString() ?? '') ?? rawResults.length);

  final critical = <NormalizedObservation>[];
  final outside = <NormalizedObservation>[];
  final nonActionable = <NormalizedObservation>[];
  final improved = <NormalizedObservation>[];
  final normalCandidates = <NormalizedObservation>[];
  var normalCount = 0;
  var unknownCount = 0;
  var hasPrior = false;

  for (final raw in rawResults) {
    final rawMap = _asMap(raw);
    if (rawMap == null) continue;
    final obs = normalizeObservation(
      rawMap,
      sourceKind: ObservationSourceKind.report,
      mpIndex: mpIndex,
    );
    if (obs.previousValue != null) hasPrior = true;
    switch (obs.severity) {
      case Severity.critical:
        critical.add(obs);
      case Severity.outside:
        outside.add(obs);
      case Severity.nonActionable:
        nonActionable.add(obs);
      case Severity.normal:
        normalCount++;
        if (obs.improvedToNormal) {
          improved.add(obs);
        } else {
          normalCandidates.add(obs);
        }
      case Severity.unknown:
        unknownCount++;
    }
  }

  final notableShifts = critical.isNotEmpty
      ? const <NormalizedObservation>[]
      : [
          for (final obs in normalCandidates)
            if (_isNotableInRangeShift(obs)) obs,
        ];

  final selectedNonActionable = (critical.isNotEmpty || outside.isNotEmpty)
      ? const <NormalizedObservation>[]
      : nonActionable;

  final around = _filterAroundContext(_asList(facts['aroundThisTest']), [
    ...outside,
    ...notableShifts,
  ], hasCritical: critical.isNotEmpty);

  return ReportContentPlan(
    totalCount: totalCount,
    normalCount: normalCount,
    unknownCount: unknownCount,
    hasPriorResults: hasPrior,
    criticalObservations: critical,
    outsideObservations: outside,
    nonActionableObservations: selectedNonActionable,
    improvedToNormal: improved,
    aroundContext: around,
    notableInRangeShifts: notableShifts,
  );
}

int _daysBetweenDates(DateTime earlier, DateTime later) {
  final a = DateTime.utc(earlier.year, earlier.month, earlier.day);
  final b = DateTime.utc(later.year, later.month, later.day);
  return b.difference(a).inDays;
}

VisitContentPlan determineVisitContent(
  Map<String, Object?> facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  DateTime? today,
}) {
  final effectiveToday = today ?? parsePeriodEndDate(facts['period']);
  final rawChanges = [
    ..._asList(facts['changes']),
    ..._asList(facts['qualitativeChanges']),
  ];

  final critical = <NormalizedObservation>[];
  final outside = <NormalizedObservation>[];
  var nonActionableCount = 0;
  final changeKeys = <String>{};

  for (final raw in rawChanges) {
    final rawMap = _asMap(raw);
    if (rawMap == null) continue;
    final obs = normalizeVisitChange(rawMap, mpIndex: mpIndex);
    if (obs.canonicalCode.isNotEmpty) changeKeys.add('c:${obs.canonicalCode}');
    if (obs.name.isNotEmpty) changeKeys.add('n:${obs.name.toLowerCase()}');
    if (obs.severity == Severity.critical) {
      critical.add(obs);
    } else if (obs.severity == Severity.outside) {
      outside.add(obs);
    } else if (obs.severity == Severity.nonActionable) {
      nonActionableCount++;
    }
  }

  final unretested = <NormalizedObservation>[];
  final seenUnret = <String>{};
  for (final rawU in _asList(facts['unretested'])) {
    final uMap = _asMap(rawU);
    if (uMap == null) continue;
    final obsU = normalizeObservation(
      uMap,
      sourceKind: ObservationSourceKind.visitUnretested,
      mpIndex: mpIndex,
    );
    if (obsU.severity == Severity.nonActionable) {
      nonActionableCount++;
      continue;
    }
    if (obsU.severity != Severity.critical &&
        obsU.severity != Severity.outside) {
      continue;
    }
    final codeK = obsU.canonicalCode.isNotEmpty
        ? 'c:${obsU.canonicalCode}'
        : '';
    final nameK = obsU.name.isNotEmpty ? 'n:${obsU.name.toLowerCase()}' : '';
    if ((codeK.isNotEmpty && changeKeys.contains(codeK)) ||
        (nameK.isNotEmpty && changeKeys.contains(nameK))) {
      continue;
    }
    if ((codeK.isNotEmpty && seenUnret.contains(codeK)) ||
        (nameK.isNotEmpty && seenUnret.contains(nameK))) {
      continue;
    }
    if (obsU.severity != Severity.critical &&
        uMap['isNewInPeriod'] != true &&
        effectiveToday != null &&
        obsU.date.isNotEmpty) {
      final parsedD = parseFactDate(obsU.date);
      if (parsedD != null &&
          _daysBetweenDates(parsedD, effectiveToday) <= _retestAfterDays) {
        continue;
      }
    }
    if (codeK.isNotEmpty) seenUnret.add(codeK);
    if (nameK.isNotEmpty) seenUnret.add(nameK);
    unretested.add(obsU);
  }

  final hasCriticalLabs =
      critical.isNotEmpty ||
      unretested.any((u) => u.severity == Severity.critical);
  final hasActionableLabs =
      critical.isNotEmpty || outside.isNotEmpty || unretested.isNotEmpty;
  final hasNonActionableOnlyLabs = nonActionableCount > 0 && !hasActionableLabs;

  final rawHba1c = _asMap(facts['hba1c']);
  final hba1c = (rawHba1c != null && rawHba1c['exceedsMargin'] != false)
      ? Hba1cDiscordance.fromMap(rawHba1c)
      : null;

  final trendsFiltered = hasCriticalLabs
      ? const <InRangeTrend>[]
      : [
          for (final rawT in _asList(facts['inRangeTrends']))
            if (_asMap(rawT) case final m?)
              if (normalizeInRangeTrend(m) case final trend
                  when !_isFavorableOrMidrangeTrend(trend))
                trend,
        ];

  final allHomeChanges = [
    for (final h in _asList(facts['homeMetricChanges']))
      if (_asMap(h) case final m?) normalizeHomeMetricFromMap(m),
  ];

  final List<NlgHomeMetricChange> homeChanges;
  if (hasCriticalLabs) {
    homeChanges = [
      for (final h in allHomeChanges)
        if (h.isClinicallySalient && h.isHighAcuityVital) h,
    ];
  } else if (hasActionableLabs) {
    homeChanges = [
      for (final h in allHomeChanges)
        if (h.isClinicallySalient &&
            h.polarity != HomeMetricPolarity.benignImprovement)
          h,
    ];
  } else {
    homeChanges = allHomeChanges;
  }

  final allHomeKeys = _expandBpCoverage({
    for (final h in allHomeChanges)
      metricDedupKey(h.metric, metricId: h.metricId),
  });
  final rawBetween = [
    for (final b in _asList(facts['betweenVisits']))
      if (_asMap(b) case final m?) normalizeBetweenVisitMetric(m),
  ];
  final rawBetweenKeys = {
    for (final b in rawBetween) metricDedupKey(b.metric, metricId: b.metricId),
  };

  final isQuietVisit =
      !hasActionableLabs &&
      hba1c == null &&
      trendsFiltered.isEmpty &&
      homeChanges.isEmpty;

  final betweenFiltered = isQuietVisit
      ? [
          for (final b in rawBetween)
            if (!allHomeKeys.contains(
              metricDedupKey(b.metric, metricId: b.metricId),
            ))
              b,
        ]
      : const <BetweenVisitMetric>[];

  final coveredMetricKeys = _expandBpCoverage({
    ...allHomeKeys,
    ...rawBetweenKeys,
  });

  final gapsFiltered = hasCriticalLabs
      ? const <TrackingGap>[]
      : [
          for (final g in _asList(facts['notRecordedRecently']))
            if (_asMap(g) case final m?)
              if (normalizeTrackingGap(m) case final gap
                  when !coveredMetricKeys.contains(
                    metricDedupKey(gap.metric, metricId: gap.metricId),
                  ))
                gap,
        ];

  return VisitContentPlan(
    criticalChanges: critical,
    outsideChanges: outside,
    unretested: unretested,
    inRangeTrends: trendsFiltered,
    homeMetricChanges: homeChanges,
    hba1c: hba1c,
    betweenVisits: betweenFiltered,
    gaps: gapsFiltered,
    hasNonActionableOnlyLabs: hasNonActionableOnlyLabs,
  );
}

Map<String, Object?> _resultPointToMap(ResultPoint pt) => {
  'value': pt.valueText,
  if (pt.unit.isNotEmpty) 'unit': pt.unit,
  if (pt.range.isNotEmpty) 'range': pt.range,
  'date': formatFactDate(pt.date),
  'status': pt.status.name,
};

ReportContentPlan determineReportContentFromFacts(
  ReportFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) => determineReportContent({
  'report': facts.title,
  'date': formatFactDate(facts.date),
  'resultCount': facts.results.length,
  'results': [
    for (final r in facts.results)
      {
        'test': r.test,
        'canonicalCode': r.canonicalCode,
        'value': r.current.valueText,
        if (r.current.unit.isNotEmpty) 'unit': r.current.unit,
        if (r.current.range.isNotEmpty) 'range': r.current.range,
        'status': r.current.status.name,
        'date': formatFactDate(r.current.date),
        if (r.previous != null) 'previous': _resultPointToMap(r.previous!),
        if (r.change != null && r.change!.direction != ChangeDirection.same)
          'change': r.change!.toJson(),
      },
  ],
  if (facts.around.isNotEmpty)
    'aroundThisTest': [
      for (final line in facts.around)
        {
          'metricId': line.metricId,
          'label': line.label,
          'value': line.formattedValue,
          'window': line.window,
        },
    ],
}, mpIndex: mpIndex);

VisitContentPlan determineVisitContentFromFacts(
  VisitFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  DateTime? today,
}) => determineVisitContent(
  {
    'period': {
      'start': formatFactDate(facts.start),
      'end': formatFactDate(facts.end),
    },
    'changes': [
      for (final c in facts.changes)
        {
          'test': c.test,
          'canonicalCode': c.canonicalCode,
          'previous': _resultPointToMap(c.previous),
          'latest': _resultPointToMap(c.latest),
          'status': c.latest.status.name,
          if (c.latest.range.isNotEmpty) 'range': c.latest.range,
          if (c.change.direction != ChangeDirection.same)
            'change': c.change.toJson(),
        },
    ],
    if (facts.qualitativeChanges.isNotEmpty)
      'qualitativeChanges': [
        for (final c in facts.qualitativeChanges)
          {
            'test': c.test,
            'canonicalCode': c.canonicalCode,
            'previous': _resultPointToMap(c.previous),
            'latest': _resultPointToMap(c.latest),
            'status': c.latest.status.name,
            if (c.latest.range.isNotEmpty) 'range': c.latest.range,
          },
      ],
    if (facts.unretested.isNotEmpty)
      'unretested': [
        for (final u in facts.unretested)
          {
            'test': u.test,
            'canonicalCode': u.canonicalCode,
            'value': u.latest.valueText,
            if (u.latest.unit.isNotEmpty) 'unit': u.latest.unit,
            if (u.latest.range.isNotEmpty) 'range': u.latest.range,
            'status': u.latest.status.name,
            'date': formatFactDate(u.latest.date),
            if (u.isNewInPeriod) 'isNewInPeriod': true,
          },
      ],
    if (facts.inRangeTrends.isNotEmpty)
      'inRangeTrends': [for (final t in facts.inRangeTrends) t.toJson()],
    if (facts.homeChanges.isNotEmpty)
      'homeMetricChanges': [for (final h in facts.homeChanges) h.toJson()],
    if (facts.hba1c != null)
      'hba1c': {
        ...facts.hba1c!.toJson(),
        'exceedsMargin': facts.hba1c!.exceedsMargin,
      },
    if (facts.betweenVisits.isNotEmpty) 'betweenVisits': facts.betweenVisits,
    if (facts.gaps.isNotEmpty) 'notRecordedRecently': facts.gaps,
  },
  mpIndex: mpIndex,
  today: today,
);
