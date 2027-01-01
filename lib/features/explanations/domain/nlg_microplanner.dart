import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

const int maxReportHighlights = 5;
const int maxVisitQuestions = 4;
const int maxSummaryCriticalAreas = 3;
const int maxSummaryNonCritAreas = 4;
const int maxSummaryTruncatedAreas = 3;
const int maxSalientNonLabSlots = 2;
const int maxAroundContextItems = 5;

SummaryArea resolveSummaryArea(
  CauseId causeId,
  List<NormalizedObservation> observations,
) {
  if (causeId == CauseId.hematologicCells && observations.length == 1) {
    final code = observations.first.canonicalCode;
    final nameL = observations.first.name.trim().toLowerCase();
    if (code == '718-7' || code == '20509-6' || nameL == 'hemoglobin') {
      return SummaryArea(causeId: causeId, key: SummaryAreaKey.hemoglobin);
    }
    if (code == '6690-2' ||
        code == '26464-8' ||
        nameL == 'white blood cell count' ||
        nameL == 'wbc') {
      return SummaryArea(causeId: causeId, key: SummaryAreaKey.whiteBloodCells);
    }
    if (code == '777-3' ||
        code == '26515-7' ||
        nameL == 'platelet count' ||
        nameL == 'platelets') {
      return SummaryArea(causeId: causeId, key: SummaryAreaKey.platelets);
    }
  }
  if (causeId == CauseId.lipidMetabolism && observations.isNotEmpty) {
    final hasTg = observations.any(
      (o) =>
          o.canonicalCode == '2571-8' ||
          o.name.trim().toLowerCase() == 'triglycerides',
    );
    final hasChol = observations.any(
      (o) =>
          o.canonicalCode != '2571-8' &&
          o.name.trim().toLowerCase() != 'triglycerides',
    );
    if (hasTg && !hasChol) {
      return SummaryArea(causeId: causeId, key: SummaryAreaKey.triglycerides);
    }
    if (hasTg && hasChol) {
      return SummaryArea(causeId: causeId, key: SummaryAreaKey.lipidLevels);
    }
    return SummaryArea(causeId: causeId, key: SummaryAreaKey.cholesterol);
  }
  return SummaryArea(causeId: causeId, key: summaryAreaKeyForCause(causeId));
}

TopicFrameKey _resolveTopicFrameKey(
  CauseId causeId,
  List<NormalizedObservation> observations,
) {
  if (causeId != CauseId.lipidMetabolism || observations.isEmpty) {
    return TopicFrameKey.generic;
  }
  final hasTg = observations.any(
    (o) =>
        o.canonicalCode == '2571-8' ||
        o.name.trim().toLowerCase() == 'triglycerides',
  );
  final hasChol = observations.any(
    (o) =>
        o.canonicalCode != '2571-8' &&
        o.name.trim().toLowerCase() != 'triglycerides',
  );
  if (hasTg && hasChol) return TopicFrameKey.lipids;
  if (hasTg) return TopicFrameKey.triglycerides;
  return TopicFrameKey.cholesterol;
}

int _stableSeed(List<String> parts) {
  final bytes = sha256.convert(utf8.encode(parts.join('|'))).bytes;
  return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
}

int _countMpCorrelatedPairs(
  List<NormalizedObservation> obsList,
  MedlinePlusIndex mpIndex,
) {
  var count = 0;
  for (var i = 0; i < obsList.length; i++) {
    for (var j = i + 1; j < obsList.length; j++) {
      if (mpIndex.areCorrelated(
        obsList[i].canonicalCode,
        obsList[j].canonicalCode,
      )) {
        count++;
      }
    }
  }
  return count;
}

ObservationCluster _buildCluster(
  Severity severity,
  CauseId causeId,
  List<NormalizedObservation> claimed, {
  required MedlinePlusIndex mpIndex,
  required ObservationSourceKind sourceKind,
  LengthBudget budget = LengthBudget.standard,
}) {
  int byName(NormalizedObservation a, NormalizedObservation b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  final highBucket = [
    for (final o in claimed)
      if (o.direction == Direction.high) o,
  ]..sort(byName);
  final lowBucket = [
    for (final o in claimed)
      if (o.direction == Direction.low) o,
  ]..sort(byName);
  final abnormalBucket = [
    for (final o in claimed)
      if (o.direction != Direction.high && o.direction != Direction.low) o,
  ]..sort(byName);

  return ObservationCluster(
    severity: severity,
    causeId: causeId,
    highBucket: highBucket,
    lowBucket: lowBucket,
    abnormalBucket: abnormalBucket,
    medlinePlusCorrelated: _countMpCorrelatedPairs(claimed, mpIndex) > 0,
    sourceKind: sourceKind,
    budget: budget,
    topicFrameKey: _resolveTopicFrameKey(causeId, claimed),
  );
}

bool _hasMarkedlyElevatedGlycemic(List<NormalizedObservation> obsList) {
  for (final o in obsList) {
    if (o.direction != Direction.high) continue;
    final val = (o.unitCompatible && o.canonicalValue != null)
        ? o.canonicalValue
        : o.numericValue;
    if (val == null) continue;
    if (o.isBloodGlucose && val >= 200.0) return true;
    if (o.isHba1c && val >= 7.0) return true;
  }
  return false;
}

int _compareScore((int, int, int, int) a, (int, int, int, int) b) {
  if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
  if (a.$2 != b.$2) return a.$2.compareTo(b.$2);
  if (a.$3 != b.$3) return a.$3.compareTo(b.$3);
  return a.$4.compareTo(b.$4);
}

int _clusterSortCompare(ObservationCluster a, ObservationCluster b) {
  final pa = causeRegistry[a.causeId]!.priority;
  final pb = causeRegistry[b.causeId]!.priority;
  if (pa != pb) return pa.compareTo(pb);
  final lenCmp = b.allObservations.length.compareTo(a.allObservations.length);
  if (lenCmp != 0) return lenCmp;
  final mpA = a.medlinePlusCorrelated ? 1 : 0;
  final mpB = b.medlinePlusCorrelated ? 1 : 0;
  if (mpA != mpB) return mpB.compareTo(mpA);
  final na = a.allObservations.isNotEmpty
      ? a.allObservations.first.name.toLowerCase()
      : '';
  final nb = b.allObservations.isNotEmpty
      ? b.allObservations.first.name.toLowerCase()
      : '';
  return na.compareTo(nb);
}

int _visitClusterSortCompare(ObservationCluster a, ObservationCluster b) {
  final pa = causeRegistry[a.causeId]!.priority;
  final pb = causeRegistry[b.causeId]!.priority;
  if (pa != pb) return pa.compareTo(pb);
  final sa = a.sourceKind == ObservationSourceKind.visitChange ? 0 : 1;
  final sb = b.sourceKind == ObservationSourceKind.visitChange ? 0 : 1;
  if (sa != sb) return sa.compareTo(sb);
  final lenCmp = b.allObservations.length.compareTo(a.allObservations.length);
  if (lenCmp != 0) return lenCmp;
  final na = a.allObservations.isNotEmpty
      ? a.allObservations.first.name.toLowerCase()
      : '';
  final nb = b.allObservations.isNotEmpty
      ? b.allObservations.first.name.toLowerCase()
      : '';
  return na.compareTo(nb);
}

/// Moves the non-critical groups furthest out of range first and keeps the
/// given order otherwise. A group counts as its most deviating member.
List<ObservationCluster> _byDeviation(List<ObservationCluster> clusters) {
  DeviationRank rankOf(ObservationCluster cluster) =>
      cluster.severity == Severity.critical
      ? DeviationRank.values.first
      : DeviationRank.values.firstWhere(
          (rank) => cluster.allObservations.any((o) => o.deviation == rank),
          orElse: () => DeviationRank.values.last,
        );
  return [
    for (final isCritical in const [true, false])
      for (final rank in DeviationRank.values)
        ...clusters.where(
          (c) =>
              (c.severity == Severity.critical) == isCritical &&
              rankOf(c) == rank,
        ),
  ];
}

List<ObservationCluster> clusterBySeverityAndCause(
  List<NormalizedObservation> observations, {
  required Severity severity,
  ObservationSourceKind sourceKind = ObservationSourceKind.report,
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  if (observations.isEmpty) return const [];
  final typedObs = <NormalizedObservation>[];
  final otherObs = <NormalizedObservation>[];
  for (final obs in observations) {
    if (obs.candidateCauses.length == 1 &&
        obs.candidateCauses.first == CauseId.otherClinical) {
      otherObs.add(obs);
    } else {
      typedObs.add(obs);
    }
  }

  var uncovered = List<NormalizedObservation>.of(typedObs);
  final clusters = <ObservationCluster>[];

  while (uncovered.isNotEmpty) {
    final candidateSet = <CauseId>{};
    for (final obs in uncovered) {
      for (final cid in obs.candidateCauses) {
        if (cid != CauseId.otherClinical) candidateSet.add(cid);
      }
    }
    if (candidateSet.isEmpty) {
      otherObs.addAll(uncovered);
      break;
    }
    final candidateIds = candidateSet.toList()
      ..sort(
        (a, b) =>
            causeRegistry[a]!.priority.compareTo(causeRegistry[b]!.priority),
      );

    CauseId? bestCause;
    (int, int, int, int)? bestScore;
    var bestClaimed = <NormalizedObservation>[];

    for (final cid in candidateIds) {
      var claimed = [
        for (final obs in uncovered)
          if (obs.candidateCauses.contains(cid)) obs,
      ];
      if (cid == CauseId.glycemicControl) {
        if (claimed.any(
          (o) => !isUrineGlycemicObservation(o) && o.direction == Direction.low,
        )) {
          claimed = [
            for (final o in claimed)
              if (!isUrineGlycemicObservation(o)) o,
          ];
        } else if (!_hasMarkedlyElevatedGlycemic(claimed)) {
          claimed = [
            for (final o in claimed)
              if (!isTraceOrMildKetones(o)) o,
          ];
        }
      }
      if (claimed.isEmpty) continue;
      final mpPairs = _countMpCorrelatedPairs(claimed, mpIndex);
      final primaryMatches = claimed.where((o) => o.primaryCause == cid).length;
      final score = (
        claimed.length,
        mpPairs,
        primaryMatches,
        -causeRegistry[cid]!.priority,
      );
      if (bestScore == null || _compareScore(score, bestScore) > 0) {
        bestScore = score;
        bestCause = cid;
        bestClaimed = claimed;
      }
    }

    clusters.add(
      _buildCluster(
        severity,
        bestCause!,
        bestClaimed,
        mpIndex: mpIndex,
        sourceKind: sourceKind,
      ),
    );
    final claimedIds = Set<NormalizedObservation>.identity()
      ..addAll(bestClaimed);
    uncovered = [
      for (final o in uncovered)
        if (!claimedIds.contains(o)) o,
    ];
  }

  final otherByPage = <String, List<NormalizedObservation>>{};
  final standaloneOthers = <NormalizedObservation>[];
  for (final obs in otherObs) {
    final pid = obs.canonicalCode.isNotEmpty
        ? mpIndex.pageIdFor(obs.canonicalCode)
        : null;
    if (pid != null) {
      otherByPage.putIfAbsent(pid, () => []).add(obs);
    } else {
      standaloneOthers.add(obs);
    }
  }
  final pageIds = otherByPage.keys.toList()..sort();
  for (final pid in pageIds) {
    clusters.add(
      _buildCluster(
        severity,
        CauseId.otherClinical,
        otherByPage[pid]!,
        mpIndex: mpIndex,
        sourceKind: sourceKind,
      ),
    );
  }
  standaloneOthers.sort(
    (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
  );
  for (final obs in standaloneOthers) {
    clusters.add(
      _buildCluster(
        severity,
        CauseId.otherClinical,
        [obs],
        mpIndex: mpIndex,
        sourceKind: sourceKind,
      ),
    );
  }

  return _byDeviation(clusters..sort(_clusterSortCompare));
}

bool _shouldSplitOppositeDirections(ObservationCluster cluster) {
  if (cluster.highBucket.isEmpty || cluster.lowBucket.isEmpty) return false;
  if (cluster.causeId == CauseId.hematologicCells ||
      cluster.causeId == CauseId.electrolyteFluid) {
    return true;
  }
  if (cluster.causeId == CauseId.glycemicControl) {
    final highA1cLowGlc =
        cluster.highBucket.any((o) => o.isHba1c) &&
        cluster.lowBucket.any((o) => o.isBloodGlucose);
    final lowA1cHighGlc =
        cluster.lowBucket.any((o) => o.isHba1c) &&
        cluster.highBucket.any((o) => o.isBloodGlucose);
    return highA1cLowGlc || lowA1cHighGlc;
  }
  return false;
}

List<ObservationCluster> _splitOppositeDirectionClusters(
  List<ObservationCluster> clusters, {
  required MedlinePlusIndex mpIndex,
}) {
  final result = <ObservationCluster>[];
  for (final c in clusters) {
    if (_shouldSplitOppositeDirections(c)) {
      final highObs = [...c.highBucket, ...c.abnormalBucket];
      final lowObs = c.lowBucket;
      final highPart = c.copyWith(
        lowBucket: const [],
        medlinePlusCorrelated: _countMpCorrelatedPairs(highObs, mpIndex) > 0,
      );
      final lowPart = c.copyWith(
        highBucket: const [],
        abnormalBucket: const [],
        medlinePlusCorrelated: _countMpCorrelatedPairs(lowObs, mpIndex) > 0,
      );
      final pair = [highPart, lowPart]..sort(_clusterSortCompare);
      result.addAll(pair);
    } else {
      result.add(c);
    }
  }
  return _byDeviation(result);
}

String _obsIdentity(NormalizedObservation obs) => obs.canonicalCode.isNotEmpty
    ? 'c:${obs.canonicalCode}'
    : 'n:${obs.name.trim().toLowerCase()}';

String _summaryAreaIdentity(SummaryArea area) {
  final names = [for (final n in area.analyteNames) n.trim().toLowerCase()];
  return '${area.causeId.name}|${area.key.name}|${names.join(',')}|${area.isOtherPrefix}';
}

SummaryArea _resolveDistinctUnretestedArea(
  CauseId causeId,
  List<NormalizedObservation> obsList,
  Set<String> usedKeys,
) {
  SummaryArea? candidate;
  if (causeId == CauseId.glycemicControl) {
    if (obsList.every((o) => o.isHba1c)) {
      candidate = SummaryArea(causeId: causeId, key: SummaryAreaKey.hba1c);
    } else if (obsList.every((o) => o.isBloodGlucose)) {
      candidate = SummaryArea(
        causeId: causeId,
        key: SummaryAreaKey.bloodGlucose,
      );
    }
  }
  if (candidate == null) {
    if (obsList.length == 1 && obsList.first.isHba1c) {
      candidate = SummaryArea(causeId: causeId, key: SummaryAreaKey.hba1c);
    } else if (obsList.length == 1 || obsList.length == 2) {
      final names = [for (final o in obsList) o.name.trim()]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      candidate = SummaryArea(
        causeId: causeId,
        key: SummaryAreaKey.customAnalytes,
        analyteNames: names,
      );
    } else {
      final base = resolveSummaryArea(causeId, obsList);
      candidate = SummaryArea(
        causeId: causeId,
        key: base.key,
        analyteNames: base.analyteNames,
        isOtherPrefix: true,
      );
    }
  }
  if (usedKeys.contains(_summaryAreaIdentity(candidate))) {
    return SummaryArea(
      causeId: causeId,
      key: candidate.key,
      analyteNames: candidate.analyteNames,
      isOtherPrefix: true,
    );
  }
  return candidate;
}

List<SummaryArea> _aggregateSummaryAreas(List<ObservationCluster> clusters) {
  final grouped = <CauseId, List<NormalizedObservation>>{};
  final order = <CauseId>[];
  for (final c in clusters) {
    if (!grouped.containsKey(c.causeId)) {
      grouped[c.causeId] = [];
      order.add(c.causeId);
    }
    grouped[c.causeId]!.addAll(c.allObservations);
  }
  return [for (final cid in order) resolveSummaryArea(cid, grouped[cid]!)];
}

List<OverflowPlan> _buildOverflowPlans(List<ObservationCluster> clusters) {
  if (clusters.isEmpty) return const [];
  final plans = <OverflowPlan>[];
  for (final sev in const [Severity.critical, Severity.outside]) {
    final tier = [
      for (final c in clusters)
        if (c.severity == sev) c,
    ];
    if (tier.isEmpty) continue;
    final shifts = [
      for (final c in tier)
        if (c.sourceKind != ObservationSourceKind.visitUnretested)
          ...c.allObservations,
    ];
    final unretested = [
      for (final c in tier)
        if (c.sourceKind == ObservationSourceKind.visitUnretested)
          ...c.allObservations,
    ];
    plans.add(
      OverflowPlan(
        severity: sev,
        shiftObservations: shifts,
        unretestedObservations: unretested,
      ),
    );
  }
  return plans;
}

List<AroundContextGroup> _groupAroundContext(List<AroundContextItem> items) {
  final grouped =
      <AroundContextWindowKind, (String, List<AroundContextItem>)>{};
  for (final it in items.take(maxAroundContextItems)) {
    final existing = grouped[it.windowKind];
    if (existing != null) {
      existing.$2.add(it);
    } else {
      grouped[it.windowKind] = (it.window.trim().toLowerCase(), [it]);
    }
  }
  return [
    for (final e in grouped.entries)
      AroundContextGroup(
        windowKind: e.key,
        window: e.value.$1,
        items: e.value.$2,
      ),
  ];
}

bool _isHighAcuityHomeSlot(VisitExtraSlot slot) {
  if (slot.kind == VisitExtraSlotKind.hba1c) return true;
  if (slot.kind == VisitExtraSlotKind.homes) {
    return slot.homes.any((h) => h.isHighAcuityVital);
  }
  return false;
}

bool _isBpHomeMetric(NlgHomeMetricChange item) =>
    item.metricKind == HomeMetricKind.bloodPressure ||
    item.metricKind == HomeMetricKind.diastolicBp;

int _salientSlotRank(VisitExtraSlot slot) {
  if (slot.kind == VisitExtraSlotKind.homes &&
      slot.homes.any((h) => _isBpHomeMetric(h) && h.isClinicallySalient)) {
    return 0;
  }
  if (slot.kind == VisitExtraSlotKind.hba1c) {
    final raw = slot.hba1c?.hba1cPercent.trim() ?? '';
    final clean = raw.endsWith('%') ? raw.substring(0, raw.length - 1) : raw;
    final pct = clean.isEmpty ? null : double.tryParse(clean);
    if (pct == null || pct >= 6.5) return 1;
    return 3;
  }
  if (slot.kind == VisitExtraSlotKind.homes &&
      slot.homes.any((h) => h.isHighAcuityVital && h.isClinicallySalient)) {
    return 2;
  }
  return 4;
}

HomeChangeSummaryKind _resolveHomeChangeSummaryKind(
  List<VisitExtraSlot> extraSlots,
) {
  final salientHomes = [
    for (final s in extraSlots)
      if (s.kind == VisitExtraSlotKind.homes)
        for (final h in s.homes)
          if (h.isClinicallySalient) h,
  ];
  if (salientHomes.isEmpty) return HomeChangeSummaryKind.none;
  if (salientHomes.length == 1) {
    final kind = salientHomes.first.metricKind;
    if (kind == HomeMetricKind.weight) {
      return HomeChangeSummaryKind.singleWeight;
    }
    if (kind == HomeMetricKind.bloodPressure ||
        kind == HomeMetricKind.diastolicBp ||
        kind == HomeMetricKind.restingHr) {
      return HomeChangeSummaryKind.singleVital;
    }
    return HomeChangeSummaryKind.singleMeasurement;
  }
  if (salientHomes.every(
    (h) =>
        h.metricKind == HomeMetricKind.bloodPressure ||
        h.metricKind == HomeMetricKind.diastolicBp ||
        h.metricKind == HomeMetricKind.restingHr,
  )) {
    return HomeChangeSummaryKind.multiVitals;
  }
  return HomeChangeSummaryKind.multiMeasurements;
}

(int, String) _trendPriority(InRangeTrend trend, MedlinePlusIndex mpIndex) {
  final causes = resolveCandidateCauses(
    trend.canonicalCode,
    trend.test,
    trend.panel,
    mpIndex: mpIndex,
  );
  return (causeRegistry[causes.first]!.priority, trend.test.toLowerCase());
}

(int, String) _gapPriority(TrackingGap gap) {
  final rank = switch (gap.metricKind) {
    HomeMetricKind.bloodPressure || HomeMetricKind.diastolicBp => 0,
    HomeMetricKind.restingHr || HomeMetricKind.weight => 1,
    _ =>
      (gap.metric.toLowerCase().contains('glucose') ||
              gap.metric.toLowerCase().contains('hba1c'))
          ? 0
          : 2,
  };
  return (rank, gap.metric.toLowerCase());
}

(List<SummaryArea>, List<SummaryArea>, bool) _sliceVisitSummaryAreas(
  List<SummaryArea> shiftAreas,
  List<SummaryArea> unretAreas, {
  required List<CauseId> causeOrder,
  Map<CauseId, List<NormalizedObservation>>? unretObsByCause,
}) {
  final hasExtra =
      shiftAreas.length + unretAreas.length > maxSummaryNonCritAreas;
  if (!hasExtra) return (shiftAreas, unretAreas, false);

  final seenCauses = <CauseId>{};
  final flatShifts = <SummaryArea>[];
  final flatUnrets = <SummaryArea>[];
  for (final a in shiftAreas) {
    if (seenCauses.add(a.causeId)) flatShifts.add(a);
  }
  for (final a in unretAreas) {
    if (seenCauses.add(a.causeId)) {
      final obs = unretObsByCause?[a.causeId];
      flatUnrets.add(obs != null ? resolveSummaryArea(a.causeId, obs) : a);
    }
  }

  if (shiftAreas.isNotEmpty && unretAreas.isNotEmpty) {
    var nShift = math.min(flatShifts.length, 2);
    final nUnret = math.min(
      flatUnrets.length,
      maxSummaryTruncatedAreas - nShift,
    );
    if (nShift + nUnret < maxSummaryTruncatedAreas) {
      nShift = math.min(flatShifts.length, maxSummaryTruncatedAreas - nUnret);
    }
    final keptCombined =
        [...flatShifts.take(nShift), ...flatUnrets.take(nUnret)]..sort(
          (a, b) => causeOrder
              .indexOf(a.causeId)
              .compareTo(causeOrder.indexOf(b.causeId)),
        );
    final dropped =
        nShift < flatShifts.length ||
        nUnret < flatUnrets.length ||
        keptCombined.length < shiftAreas.length + unretAreas.length;
    if (dropped) return (keptCombined, const [], true);
    return (
      flatShifts.take(nShift).toList(),
      flatUnrets.take(nUnret).toList(),
      false,
    );
  }
  if (flatShifts.isNotEmpty) {
    final kept = flatShifts.take(maxSummaryTruncatedAreas).toList();
    return (kept, const [], kept.length < shiftAreas.length);
  }
  final kept = flatUnrets.take(maxSummaryTruncatedAreas).toList();
  return (const [], kept, kept.length < unretAreas.length);
}

Set<String> _expandCoveredAreaKeys(List<SummaryArea> areas) {
  final keys = {for (final a in areas) _summaryAreaIdentity(a)};
  if (areas.any((a) => a.key == SummaryAreaKey.lipidLevels)) {
    for (final subKey in const [
      SummaryAreaKey.cholesterol,
      SummaryAreaKey.triglycerides,
    ]) {
      keys.add(
        _summaryAreaIdentity(
          SummaryArea(causeId: CauseId.lipidMetabolism, key: subKey),
        ),
      );
    }
  }
  return keys;
}

ReportSummaryKind _resolveReportSummaryKind({
  required int totalCount,
  required List<SummaryArea> criticalAreas,
  required List<SummaryArea> outsideAreas,
  required List<NormalizedObservation> notableShifts,
  required List<NormalizedObservation> nonActNotes,
  required List<NormalizedObservation> improved,
  required int unknownCount,
  required int normalCount,
}) {
  if (totalCount == 0) return ReportSummaryKind.empty;
  if (criticalAreas.isNotEmpty) return ReportSummaryKind.critical;
  if (outsideAreas.isNotEmpty) return ReportSummaryKind.outside;
  if (notableShifts.isNotEmpty && unknownCount == 0 && nonActNotes.isEmpty) {
    return ReportSummaryKind.notableShift;
  }
  if (nonActNotes.isNotEmpty && improved.isNotEmpty) {
    return ReportSummaryKind.nonActionableWithImproved;
  }
  if (nonActNotes.isNotEmpty) return ReportSummaryKind.nonActionableOnly;
  if (unknownCount > 0 && improved.isNotEmpty) {
    return ReportSummaryKind.unknownWithImproved;
  }
  if (unknownCount > 0 && normalCount == 0) {
    return ReportSummaryKind.unknownOnly;
  }
  if (unknownCount > 0) return ReportSummaryKind.normalWithUnknown;
  if (improved.isNotEmpty) return ReportSummaryKind.improved;
  return ReportSummaryKind.allNormal;
}

VisitSummaryKind _resolveVisitSummaryKind({
  required List<SummaryArea> critAreas,
  required bool hasShifts,
  required bool hasUnretested,
  required List<VisitExtraSlot> extraSlots,
}) {
  if (critAreas.isNotEmpty) return VisitSummaryKind.critical;
  if (hasShifts && hasUnretested) return VisitSummaryKind.shiftsAndUnretested;
  if (hasShifts) return VisitSummaryKind.shiftsOnly;
  if (hasUnretested) return VisitSummaryKind.unretestedOnly;
  if (extraSlots.any((s) => s.kind == VisitExtraSlotKind.hba1c)) {
    return VisitSummaryKind.hba1cOnly;
  }
  if (extraSlots.any((s) => s.kind == VisitExtraSlotKind.trends)) {
    return VisitSummaryKind.trendsOnly;
  }
  if (extraSlots.any((s) => s.kind == VisitExtraSlotKind.homes)) {
    return VisitSummaryKind.homesOnly;
  }
  return VisitSummaryKind.quiet;
}

ReportMicroPlan planReportClusters(
  ReportContentPlan contentPlan, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final criticalClusters = clusterBySeverityAndCause(
    contentPlan.criticalObservations,
    severity: Severity.critical,
    sourceKind: ObservationSourceKind.report,
    mpIndex: mpIndex,
  );
  final outsideClusters = clusterBySeverityAndCause(
    contentPlan.outsideObservations,
    severity: Severity.outside,
    sourceKind: ObservationSourceKind.report,
    mpIndex: mpIndex,
  );

  final critAreasAll = _aggregateSummaryAreas(criticalClusters);
  final hasExtraCrit = critAreasAll.length > maxSummaryCriticalAreas;
  final critAreas = critAreasAll.take(maxSummaryCriticalAreas).toList();

  final outAreasAll = _aggregateSummaryAreas(outsideClusters);
  final critKeys = _expandCoveredAreaKeys(critAreasAll);
  final outAreasDistinct = [
    for (final a in outAreasAll)
      if (!critKeys.contains(_summaryAreaIdentity(a))) a,
  ];
  final hasExtraOut = outAreasDistinct.length > maxSummaryNonCritAreas;
  final outAreas = outAreasDistinct
      .take(hasExtraOut ? maxSummaryTruncatedAreas : maxSummaryNonCritAreas)
      .toList();

  final allCritObs = [for (final c in criticalClusters) ...c.allObservations];
  Direction? critDirection;
  if (allCritObs.isNotEmpty &&
      allCritObs.every((o) => o.direction == Direction.high)) {
    critDirection = Direction.high;
  } else if (allCritObs.isNotEmpty &&
      allCritObs.every((o) => o.direction == Direction.low)) {
    critDirection = Direction.low;
  }

  final allAbnObs = [
    for (final c in [...criticalClusters, ...outsideClusters])
      ...c.allObservations,
  ];
  final qualOnly =
      allAbnObs.isNotEmpty && allAbnObs.every((o) => o.isQualitative);

  final combined = _splitOppositeDirectionClusters([
    ...criticalClusters,
    ...outsideClusters,
  ], mpIndex: mpIndex);

  var overflowPlans = const <OverflowPlan>[];
  var keptClusters = combined;
  if (combined.length > maxReportHighlights) {
    final tentativeOv = combined.sublist(maxReportHighlights - 1);
    final ovSevs = {for (final c in tentativeOv) c.severity};
    final keepCount = maxReportHighlights - (ovSevs.length > 1 ? 2 : 1);
    overflowPlans = _buildOverflowPlans(combined.sublist(keepCount));
    keptClusters = combined.sublist(0, keepCount);
  }

  var usedSlots = keptClusters.length + overflowPlans.length;

  var nonActNotes = const <NormalizedObservation>[];
  if (keptClusters.isEmpty &&
      overflowPlans.isEmpty &&
      contentPlan.nonActionableObservations.isNotEmpty) {
    nonActNotes = contentPlan.nonActionableObservations
        .take(maxReportHighlights)
        .toList();
    usedSlots += nonActNotes.length;
  }

  var notableShifts = const <NormalizedObservation>[];
  if (contentPlan.notableInRangeShifts.isNotEmpty &&
      usedSlots < maxReportHighlights) {
    notableShifts = contentPlan.notableInRangeShifts;
    usedSlots++;
  }

  var improved = const <NormalizedObservation>[];
  if (contentPlan.improvedToNormal.isNotEmpty &&
      usedSlots < maxReportHighlights) {
    improved = [
      for (final rank in DeviationRank.values)
        ...contentPlan.improvedToNormal.where(
          (o) => o.previousDeviation == rank,
        ),
    ];
    usedSlots++;
  }

  var aroundGroups = const <AroundContextGroup>[];
  if (contentPlan.aroundContext.isNotEmpty && usedSlots < maxReportHighlights) {
    aroundGroups = _groupAroundContext(contentPlan.aroundContext);
    usedSlots++;
  }

  final budgetedClusters = [
    for (final c in keptClusters)
      c.copyWith(
        budget: LengthBudget.standard,
        includeReferenceRange: true,
        includeLayGloss: true,
      ),
  ];

  final summaryKind = _resolveReportSummaryKind(
    totalCount: contentPlan.totalCount,
    criticalAreas: critAreas,
    outsideAreas: outAreas,
    notableShifts: notableShifts,
    nonActNotes: nonActNotes,
    improved: improved,
    unknownCount: contentPlan.unknownCount,
    normalCount: contentPlan.normalCount,
  );

  final seed = _stableSeed(
    allAbnObs.isNotEmpty
        ? [
            for (final o in allAbnObs)
              '${o.canonicalCode.isNotEmpty ? o.canonicalCode : o.name}:${o.value}:${o.severity.name}',
          ]
        : ['${contentPlan.totalCount}'],
  );

  return ReportMicroPlan(
    totalCount: contentPlan.totalCount,
    normalCount: contentPlan.normalCount,
    unknownCount: contentPlan.unknownCount,
    hasPriorResults: contentPlan.hasPriorResults,
    criticalAreas: critAreas,
    criticalDirection: critDirection,
    outsideAreas: outAreas,
    hasExtraOutsideAreas: hasExtraOut,
    qualitativeOnlyAbnormal: qualOnly,
    clusters: budgetedClusters,
    overflowPlans: overflowPlans,
    nonActionableNoteItems: nonActNotes,
    improvedToNormal: improved,
    notableInRangeShifts: notableShifts,
    aroundGroups: aroundGroups,
    hasExtraCriticalAreas: hasExtraCrit,
    summaryKind: summaryKind,
    seed: seed,
  );
}

String _extraSlotSeed(VisitExtraSlot slot) => switch (slot.kind) {
  VisitExtraSlotKind.hba1c when slot.hba1c != null =>
    'hba1c:${slot.hba1c!.hba1cPercent}:${slot.hba1c!.date}',
  VisitExtraSlotKind.trends =>
    'trends:${slot.trends.map((t) => t.canonicalCode.isNotEmpty ? t.canonicalCode : t.test).join(',')}',
  VisitExtraSlotKind.homes =>
    'homes:${slot.homes.map((h) => '${h.metric}:${h.currentAverage}').join(',')}',
  VisitExtraSlotKind.betweenVisits =>
    'between_visits:${slot.betweenVisits.map((b) => '${b.metric}:${b.average}').join(',')}',
  VisitExtraSlotKind.gap when slot.gap != null =>
    'gap:${slot.gap!.metric}:${slot.gap!.lastReading}',
  _ => slot.kind.name,
};

VisitMicroPlan planVisitClusters(
  VisitContentPlan contentPlan, {
  MedlinePlusIndex mpIndex = const MedlinePlusIndex.empty(),
}) {
  final critClusters = clusterBySeverityAndCause(
    contentPlan.criticalChanges,
    severity: Severity.critical,
    sourceKind: ObservationSourceKind.visitChange,
    mpIndex: mpIndex,
  );
  final outClusters = clusterBySeverityAndCause(
    contentPlan.outsideChanges,
    severity: Severity.outside,
    sourceKind: ObservationSourceKind.visitChange,
    mpIndex: mpIndex,
  );
  final unretCrit = [
    for (final u in contentPlan.unretested)
      if (u.severity == Severity.critical) u,
  ];
  final unretOut = [
    for (final u in contentPlan.unretested)
      if (u.severity == Severity.outside) u,
  ];
  final unretCritClusters = clusterBySeverityAndCause(
    unretCrit,
    severity: Severity.critical,
    sourceKind: ObservationSourceKind.visitUnretested,
    mpIndex: mpIndex,
  );
  final unretOutClusters = clusterBySeverityAndCause(
    unretOut,
    severity: Severity.outside,
    sourceKind: ObservationSourceKind.visitUnretested,
    mpIndex: mpIndex,
  );

  final critAll = [...critClusters, ...unretCritClusters]
    ..sort(_visitClusterSortCompare);
  final nonCritAll = _byDeviation(
    [...outClusters, ...unretOutClusters]..sort(_visitClusterSortCompare),
  );

  final critAreasAll = _aggregateSummaryAreas(critAll);
  final hasExtraCrit = critAreasAll.length > maxSummaryCriticalAreas;
  final critAreas = critAreasAll.take(maxSummaryCriticalAreas).toList();

  final shiftAreasAll = _aggregateSummaryAreas(outClusters);
  final critKeys = _expandCoveredAreaKeys(critAreasAll);
  final shiftAreasDedup = [
    for (final a in shiftAreasAll)
      if (!critKeys.contains(_summaryAreaIdentity(a))) a,
  ];

  final higherObsIds = {
    for (final c in [...critAll, ...outClusters])
      for (final o in c.allObservations) _obsIdentity(o),
  };
  final higherAreaKeys = _expandCoveredAreaKeys([
    ...critAreasAll,
    ...shiftAreasDedup,
  ]);
  final unretGrouped = <CauseId, List<NormalizedObservation>>{};
  final unretOrder = <CauseId>[];
  for (final c in unretOutClusters) {
    for (final o in c.allObservations) {
      if (higherObsIds.contains(_obsIdentity(o))) continue;
      if (!unretGrouped.containsKey(c.causeId)) {
        unretGrouped[c.causeId] = [];
        unretOrder.add(c.causeId);
      }
      unretGrouped[c.causeId]!.add(o);
    }
  }
  final unretAreasDedup = <SummaryArea>[];
  for (final cid in unretOrder) {
    final obsList = unretGrouped[cid]!;
    var area = resolveSummaryArea(cid, obsList);
    if (higherAreaKeys.contains(_summaryAreaIdentity(area))) {
      area = _resolveDistinctUnretestedArea(cid, obsList, higherAreaKeys);
    }
    higherAreaKeys.add(_summaryAreaIdentity(area));
    unretAreasDedup.add(area);
  }

  final hasAdditionalCriticalOthers =
      critAreasAll.isNotEmpty &&
      (shiftAreasDedup.isNotEmpty || unretAreasDedup.isNotEmpty);
  final (shiftAreas, unretAreas, hasExtraAreas) = _sliceVisitSummaryAreas(
    shiftAreasDedup,
    unretAreasDedup,
    causeOrder: [for (final c in nonCritAll) c.causeId],
    unretObsByCause: unretGrouped,
  );

  final rawActionable = _splitOppositeDirectionClusters([
    ...critAll,
    ...nonCritAll,
  ], mpIndex: mpIndex);

  final salientSlots = <VisitExtraSlot>[];
  if (contentPlan.hba1c != null) {
    salientSlots.add(
      VisitExtraSlot(kind: VisitExtraSlotKind.hba1c, hba1c: contentPlan.hba1c),
    );
  }
  final salientHomes =
      [
        for (final h in contentPlan.homeMetricChanges)
          if (h.isClinicallySalient) h,
      ]..sort((a, b) {
        final ra = _isBpHomeMetric(a) ? 0 : (a.isHighAcuityVital ? 1 : 2);
        final rb = _isBpHomeMetric(b) ? 0 : (b.isHighAcuityVital ? 1 : 2);
        return ra.compareTo(rb);
      });
  if (salientHomes.isNotEmpty) {
    salientSlots.add(
      VisitExtraSlot(
        kind: VisitExtraSlotKind.homes,
        homes: salientHomes.take(2).toList(),
      ),
    );
  }
  salientSlots.sort(
    (a, b) => _salientSlotRank(a).compareTo(_salientSlotRank(b)),
  );

  final List<VisitExtraSlot> reservable;
  final int reserveCap;
  if (rawActionable.length >= 3) {
    reservable = [
      for (final s in salientSlots)
        if (_isHighAcuityHomeSlot(s)) s,
    ];
    final hasCritRaw = rawActionable.any(
      (c) => c.severity == Severity.critical,
    );
    reserveCap = (!hasCritRaw && reservable.length >= 2) ? 2 : 1;
  } else {
    reservable = salientSlots;
    reserveCap = maxSalientNonLabSlots;
  }

  final splitCrit = [
    for (final c in rawActionable)
      if (c.severity == Severity.critical) c,
  ];
  final splitNonCrit = [
    for (final c in rawActionable)
      if (c.severity == Severity.outside) c,
  ];
  final hasNonCritRaw = splitNonCrit.isNotEmpty;
  final maxReserved = math.max(
    0,
    maxVisitQuestions - splitCrit.length - (hasNonCritRaw ? 1 : 0),
  );
  final reservedSalient = reservable
      .take(math.min(reserveCap, maxReserved))
      .toList();
  final labBudget = maxVisitQuestions - reservedSalient.length;

  var mergedOverflowPlans = const <OverflowPlan>[];
  List<ObservationCluster> keptClusters;
  if (rawActionable.length <= labBudget) {
    keptClusters = rawActionable;
  } else {
    var critOverflow = const <ObservationCluster>[];
    var nonCritOverflow = const <ObservationCluster>[];
    if (splitCrit.length > labBudget) {
      if (hasNonCritRaw) {
        final keepCrit = math.max(0, labBudget - 2);
        keptClusters = splitCrit.take(keepCrit).toList();
        critOverflow = splitCrit.sublist(keepCrit);
        nonCritOverflow = splitNonCrit;
      } else {
        final keepCrit = math.max(0, labBudget - 1);
        keptClusters = splitCrit.take(keepCrit).toList();
        critOverflow = splitCrit.sublist(keepCrit);
      }
    } else if (splitCrit.length == labBudget && hasNonCritRaw) {
      final keepCrit = math.max(0, labBudget - 2);
      keptClusters = splitCrit.take(keepCrit).toList();
      critOverflow = splitCrit.sublist(keepCrit);
      nonCritOverflow = splitNonCrit;
    } else {
      final keepNonCrit = math.max(0, labBudget - splitCrit.length - 1);
      keptClusters = [...splitCrit, ...splitNonCrit.take(keepNonCrit)];
      nonCritOverflow = splitNonCrit.sublist(keepNonCrit);
    }
    mergedOverflowPlans = _buildOverflowPlans([
      ...critOverflow,
      ...nonCritOverflow,
    ]);
  }

  final questionClusters = [
    for (final c in keptClusters)
      c.copyWith(budget: LengthBudget.standard, includeValues: true),
  ];

  var usedSlots = questionClusters.length + mergedOverflowPlans.length;
  final extraSlots = <VisitExtraSlot>[];
  final reservedKinds = {for (final s in reservedSalient) s.kind};
  for (final slot in reservedSalient) {
    if (usedSlots < maxVisitQuestions) {
      extraSlots.add(slot);
      usedSlots++;
    }
  }

  if (!reservedKinds.contains(VisitExtraSlotKind.homes) &&
      critAll.isEmpty &&
      salientHomes.isNotEmpty &&
      usedSlots < maxVisitQuestions) {
    extraSlots.add(
      VisitExtraSlot(
        kind: VisitExtraSlotKind.homes,
        homes: salientHomes.take(2).toList(),
      ),
    );
    usedSlots++;
  }

  if (critAll.isEmpty &&
      contentPlan.inRangeTrends.isNotEmpty &&
      usedSlots < maxVisitQuestions) {
    final sortedTrends = List<InRangeTrend>.of(contentPlan.inRangeTrends)
      ..sort((a, b) {
        final pa = _trendPriority(a, mpIndex);
        final pb = _trendPriority(b, mpIndex);
        final c = pa.$1.compareTo(pb.$1);
        return c != 0 ? c : pa.$2.compareTo(pb.$2);
      });
    extraSlots.add(
      VisitExtraSlot(
        kind: VisitExtraSlotKind.trends,
        trends: sortedTrends.take(2).toList(),
      ),
    );
    usedSlots++;
  }

  if (!reservedKinds.contains(VisitExtraSlotKind.homes) &&
      !extraSlots.any((s) => s.kind == VisitExtraSlotKind.homes) &&
      critAll.isEmpty &&
      contentPlan.homeMetricChanges.isNotEmpty &&
      usedSlots < maxVisitQuestions) {
    final sortedHomes =
        List<NlgHomeMetricChange>.of(contentPlan.homeMetricChanges)..sort((
          a,
          b,
        ) {
          final ra = a.isHighAcuityVital ? 0 : (a.isClinicallySalient ? 1 : 2);
          final rb = b.isHighAcuityVital ? 0 : (b.isClinicallySalient ? 1 : 2);
          return ra.compareTo(rb);
        });
    extraSlots.add(
      VisitExtraSlot(
        kind: VisitExtraSlotKind.homes,
        homes: sortedHomes.take(2).toList(),
      ),
    );
    usedSlots++;
  }

  if (critAll.isEmpty &&
      contentPlan.gaps.isNotEmpty &&
      usedSlots < maxVisitQuestions) {
    final sortedGaps = List<TrackingGap>.of(contentPlan.gaps)
      ..sort((a, b) {
        final pa = _gapPriority(a);
        final pb = _gapPriority(b);
        final c = pa.$1.compareTo(pb.$1);
        return c != 0 ? c : pa.$2.compareTo(pb.$2);
      });
    extraSlots.add(
      VisitExtraSlot(kind: VisitExtraSlotKind.gap, gap: sortedGaps.first),
    );
    usedSlots++;
  }

  if (critAll.isEmpty &&
      questionClusters.isEmpty &&
      mergedOverflowPlans.isEmpty &&
      extraSlots.isEmpty &&
      contentPlan.homeMetricChanges.isEmpty &&
      contentPlan.betweenVisits.isNotEmpty &&
      usedSlots < maxVisitQuestions) {
    extraSlots.add(
      VisitExtraSlot(
        kind: VisitExtraSlotKind.betweenVisits,
        betweenVisits: contentPlan.betweenVisits.take(2).toList(),
      ),
    );
    usedSlots++;
  }

  if (usedSlots == 0) {
    extraSlots.add(const VisitExtraSlot(kind: VisitExtraSlotKind.routine));
  }

  final hasHba1c = extraSlots.any((s) => s.kind == VisitExtraSlotKind.hba1c);
  final hasSalientHome = extraSlots.any(
    (s) =>
        s.kind == VisitExtraSlotKind.homes &&
        s.homes.any((h) => h.isClinicallySalient),
  );
  final homeChangeSummaryKind = _resolveHomeChangeSummaryKind(extraSlots);
  final summaryKind = _resolveVisitSummaryKind(
    critAreas: critAreas,
    hasShifts: shiftAreasDedup.isNotEmpty,
    hasUnretested: unretAreasDedup.isNotEmpty,
    extraSlots: extraSlots,
  );

  final orderedQuestions = <VisitQuestionPlan>[
    for (final c in questionClusters)
      if (c.severity == Severity.critical) VisitQuestionPlan(cluster: c),
    for (final ov in mergedOverflowPlans)
      if (ov.severity == Severity.critical) VisitQuestionPlan(overflow: ov),
    for (final c in questionClusters)
      if (c.severity != Severity.critical) VisitQuestionPlan(cluster: c),
    for (final slot in extraSlots) VisitQuestionPlan(extraSlot: slot),
    for (final ov in mergedOverflowPlans)
      if (ov.severity != Severity.critical) VisitQuestionPlan(overflow: ov),
  ];

  final seedParts = [
    for (final c in questionClusters)
      for (final o in c.allObservations)
        '${o.canonicalCode.isNotEmpty ? o.canonicalCode : o.name}:${o.value}:${o.sourceKind.name}',
    for (final p in mergedOverflowPlans)
      for (final o in p.allObservations)
        '${o.canonicalCode.isNotEmpty ? o.canonicalCode : o.name}:${o.value}:${o.sourceKind.name}',
  ];
  final seed = _stableSeed(
    seedParts.isNotEmpty
        ? seedParts
        : [for (final s in extraSlots) _extraSlotSeed(s)],
  );

  return VisitMicroPlan(
    criticalAreas: critAreas,
    hasAdditionalCriticalOthers: hasAdditionalCriticalOthers,
    shiftAreas: shiftAreas,
    unretestedAreas: unretAreas,
    hasExtraAreas: hasExtraAreas,
    questionClusters: questionClusters,
    mergedOverflowPlans: mergedOverflowPlans,
    extraSlots: extraSlots,
    hasExtraCriticalAreas: hasExtraCrit,
    hasHba1cDiscordance: hasHba1c,
    hasSalientHomeChange: hasSalientHome,
    labState: contentPlan.labState,
    summaryKind: summaryKind,
    seed: seed,
    homeChangeSummaryKind: homeChangeSummaryKind,
    questions: orderedQuestions,
  );
}
