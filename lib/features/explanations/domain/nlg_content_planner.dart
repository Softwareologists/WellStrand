import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';

const int _retestAfterDays = 90;
const double _notableShiftMinRel = 0.30;
const double _notableShiftMinSpanFrac = 0.45;
const double _notableShiftMaxEdgeFrac = 0.15;
const double _trendMidrangeSafeEdgeFrac = 0.25;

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
      UnitParser.canonicalize(obs.previousUnit, allowDimensionlessOne: true) !=
          UnitParser.canonicalize(targetUnit, allowDimensionlessOne: true)) {
    final conv = ClinicalMetadataRegistry.convertValue(
      value: prevRaw,
      fromUnit: obs.previousUnit,
      toUnit: targetUnit,
      code: code,
      name: nameL,
    );
    if (!conv.compatible) return false;
    prevInRng = conv.value;
  } else {
    prevInRng = prevRaw;
  }

  double currInRng;
  if (targetUnit.isNotEmpty &&
      obs.unit.isNotEmpty &&
      UnitParser.canonicalize(obs.unit, allowDimensionlessOne: true) !=
          UnitParser.canonicalize(targetUnit, allowDimensionlessOne: true)) {
    final conv = ClinicalMetadataRegistry.convertValue(
      value: currRaw,
      fromUnit: obs.unit,
      toUnit: targetUnit,
      code: code,
      name: nameL,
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
  List<ContextLine> rawItems,
  List<NormalizedObservation> flaggedObs, {
  required bool hasCritical,
}) {
  if (hasCritical || flaggedObs.isEmpty) return const [];
  final items = [for (final line in rawItems) normalizeAroundContextItem(line)];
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
    if (ClinicalMetadataRegistry.isHdl(code: code, name: nameL)) {
      if (trend.points.isEmpty) return false;
      final latestPt = trend.points.last;
      final latestBound = UnitParser.parseNumericBound(latestPt.value);
      if (latestBound.value == null ||
          (latestBound.boundKind != BoundKind.exact &&
              latestBound.boundKind != BoundKind.lt &&
              latestBound.boundKind != BoundKind.lte)) {
        return false;
      }
      final latestUnit = (latestPt.unit.isNotEmpty ? latestPt.unit : trend.unit)
          .trim();
      final conv = ClinicalMetadataRegistry.toCanonical(
        value: latestBound.value!,
        unit: latestUnit,
        code: code,
        name: nameL,
      );
      if (!conv.compatible) return false;
      return conv.value <= ClinicalMetadataRegistry.extremeHighHdlMgDl;
    }
    return true;
  }

  final pr = trend.parsedRange;
  if (trend.polarity == ClinicalPolarity.both &&
      (d == TrendDirection.up || d == TrendDirection.down) &&
      pr.kind == RangeKind.pair &&
      pr.low != null &&
      pr.high != null &&
      trend.points.length >= 2) {
    final lo = pr.low!;
    final hi = pr.high!;
    final span = hi - lo;
    if (span > 0) {
      final pBound = UnitParser.parseNumericBound(trend.points.first.value);
      final cBound = UnitParser.parseNumericBound(trend.points.last.value);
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
            UnitParser.canonicalize(pUnit, allowDimensionlessOne: true) !=
                UnitParser.canonicalize(
                  targetUnit,
                  allowDimensionlessOne: true,
                )) {
          final conv = ClinicalMetadataRegistry.convertValue(
            value: pBound.value!,
            fromUnit: pUnit,
            toUnit: targetUnit,
            code: code,
            name: nameL,
          );
          if (!conv.compatible) return false;
          pVal = conv.value;
        } else {
          pVal = pBound.value!;
        }
        double cVal;
        if (targetUnit.isNotEmpty &&
            cUnit.isNotEmpty &&
            UnitParser.canonicalize(cUnit, allowDimensionlessOne: true) !=
                UnitParser.canonicalize(
                  targetUnit,
                  allowDimensionlessOne: true,
                )) {
          final conv = ClinicalMetadataRegistry.convertValue(
            value: cBound.value!,
            fromUnit: cUnit,
            toUnit: targetUnit,
            code: code,
            name: nameL,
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
  ReportFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final totalCount = facts.results.length;
  final critical = <NormalizedObservation>[];
  final outside = <NormalizedObservation>[];
  final nonActionable = <NormalizedObservation>[];
  final improved = <NormalizedObservation>[];
  final normalCandidates = <NormalizedObservation>[];
  var normalCount = 0;
  var unknownCount = 0;
  var hasPrior = false;

  for (final raw in facts.results) {
    final obs = normalizeReportResult(raw, mpIndex: mpIndex);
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

  final around = _filterAroundContext(facts.around, [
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
  VisitFacts facts, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
  DateTime? today,
}) {
  final effectiveToday = today ?? facts.end;
  final rawChanges = [...facts.changes, ...facts.qualitativeChanges];

  final critical = <NormalizedObservation>[];
  final outside = <NormalizedObservation>[];
  var nonActionableCount = 0;
  final changeKeys = <String>{};

  for (final raw in rawChanges) {
    final obs = normalizeVisitChange(raw, mpIndex: mpIndex);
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
  for (final rawU in facts.unretested) {
    final obsU = normalizeUnretested(rawU, mpIndex: mpIndex);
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
        !rawU.isNewInPeriod &&
        _daysBetweenDates(rawU.latest.date, effectiveToday) <=
            _retestAfterDays) {
      continue;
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

  final hba1c = (facts.hba1c != null && facts.hba1c!.exceedsMargin)
      ? Hba1cDiscordance.fromFact(facts.hba1c!)
      : null;

  final trendsFiltered = hasCriticalLabs
      ? const <InRangeTrend>[]
      : [
          for (final rawT in facts.inRangeTrends)
            if (normalizeInRangeTrend(rawT) case final trend
                when !_isFavorableOrMidrangeTrend(trend))
              trend,
        ];

  final allHomeChanges = [
    for (final h in facts.homeChanges) normalizeHomeMetricChange(h),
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
    for (final b in facts.betweenVisits) normalizeBetweenVisitMetric(b),
  ];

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

  final emittedHomeKeys = {
    for (final h in homeChanges) metricDedupKey(h.metric, metricId: h.metricId),
  };
  final emittedBetweenKeys = {
    for (final b in betweenFiltered)
      metricDedupKey(b.metric, metricId: b.metricId),
  };
  final coveredMetricKeys = _expandBpCoverage({
    ...emittedHomeKeys,
    ...emittedBetweenKeys,
  });

  final gapsFiltered = hasCriticalLabs
      ? const <TrackingGap>[]
      : [
          for (final g in facts.gaps)
            if (normalizeTrackingGap(g) case final gap
                when !coveredMetricKeys.contains(
                  metricDedupKey(gap.metric, metricId: gap.metricId),
                ))
              gap,
        ];

  final hasAnyLabs =
      facts.totalLabCount > 0 ||
      facts.changes.isNotEmpty ||
      facts.qualitativeChanges.isNotEmpty ||
      facts.unretested.isNotEmpty ||
      facts.inRangeTrends.isNotEmpty ||
      facts.hba1c != null ||
      nonActionableCount > 0;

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
    hasAnyLabs: hasAnyLabs,
  );
}
