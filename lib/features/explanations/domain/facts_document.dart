import 'package:intl/intl.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/insights/domain/cycle_sensitive_tests.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/domain/health_insights_service.dart';
import 'package:phr/features/insights/domain/home_readings.dart';
import 'package:phr/features/insights/domain/lab_series.dart';

final DateFormat _defaultFactDateFormat = DateFormat('d MMM yyyy', 'en_US');

/// Formats a local calendar date, defaulting to `en_US` (`14 Jun 2026`) so
/// pure-Dart domain callers remain deterministic without locale data setup.
String formatFactDate(DateTime date, {String? locale}) {
  final value = date.toLocal();
  if (locale == null || locale.isEmpty || locale == 'en' || locale == 'en_US') {
    return _defaultFactDateFormat.format(value);
  }
  return DateFormat.yMMMd(locale).format(value);
}

enum ResultStatus {
  criticalLow,
  low,
  high,
  criticalHigh,
  abnormal,
  normal,
  unknown;

  bool get isOutOfRange =>
      this == ResultStatus.criticalLow ||
      this == ResultStatus.low ||
      this == ResultStatus.high ||
      this == ResultStatus.criticalHigh ||
      this == ResultStatus.abnormal;
}

ResultStatus resultStatus(IndexedObservation item) {
  switch (item.interpretation) {
    case ObservationInterpretation.criticalLow:
      return ResultStatus.criticalLow;
    case ObservationInterpretation.low:
      return ResultStatus.low;
    case ObservationInterpretation.criticalHigh:
      return ResultStatus.criticalHigh;
    case ObservationInterpretation.high:
      return ResultStatus.high;
    case ObservationInterpretation.abnormal:
      return ResultStatus.abnormal;
    case ObservationInterpretation.normal:
      return ResultStatus.normal;
    case ObservationInterpretation.unknown:
    case null:
      break;
  }
  final value = item.normalizedValue;
  final low = item.normalizedRefLow;
  final high = item.normalizedRefHigh;
  if (value == null || (low == null && high == null)) {
    return ResultStatus.unknown;
  }
  if (low != null && value < low) return ResultStatus.low;
  if (high != null && value > high) return ResultStatus.high;
  return ResultStatus.normal;
}

/// One lab result as the user's unit preferences display it.
class ResultPoint {
  const ResultPoint({
    required this.valueText,
    required this.unit,
    required this.date,
    required this.status,
    this.value,
    this.range = '',
    this.isCensoredNumeric = false,
  });

  final String valueText;
  final String unit;
  final DateTime date;
  final ResultStatus status;

  /// Null for qualitative and censored-numeric results so charts never plot bounds.
  final double? value;
  final String range;
  final bool isCensoredNumeric;

  String get valueWithUnit => unit.isEmpty ? valueText : '$valueText $unit';

  ResultPoint withStatus(ResultStatus status) => ResultPoint(
    valueText: valueText,
    unit: unit,
    date: date,
    status: status,
    value: value,
    range: range,
    isCensoredNumeric: isCensoredNumeric,
  );

  Map<String, Object?> toJson() => {
    'value': valueText,
    if (unit.isNotEmpty) 'unit': unit,
    if (range.isNotEmpty) 'range': range,
    'date': formatFactDate(date),
    'status': status.name,
  };
}

enum ChangeDirection { down, up, same }

class ResultChange {
  const ResultChange({required this.direction, required this.amount});

  final ChangeDirection direction;
  final String amount;

  Map<String, Object?> toJson() => {
    'direction': direction.name,
    if (direction != ChangeDirection.same) 'amount': amount,
  };
}

class ReportResultFact {
  const ReportResultFact({
    required this.test,
    required this.canonicalCode,
    required this.current,
    this.previous,
    this.change,
  });

  final String test;
  final String canonicalCode;
  final ResultPoint current;
  final ResultPoint? previous;
  final ResultChange? change;

  Map<String, Object?> toJson() => {
    'test': test,
    if (canonicalCode.isNotEmpty) 'canonicalCode': canonicalCode,
    'value': current.valueText,
    if (current.unit.isNotEmpty) 'unit': current.unit,
    if (current.range.isNotEmpty) 'range': current.range,
    'status': current.status.name,
    'date': formatFactDate(current.date),
    if (previous != null) 'previous': previous!.toJson(),
    if (change != null && change!.direction != ChangeDirection.same)
      'change': change!.toJson(),
  };
}

class ReportFacts {
  const ReportFacts({
    required this.title,
    required this.date,
    required this.results,
    this.around = const [],
  });

  final String title;
  final DateTime date;
  final List<ReportResultFact> results;
  final List<ContextLine> around;

  Map<String, Object?> toJson() => {
    'report': title,
    'date': formatFactDate(date),
    'resultCount': results.length,
    'results': [for (final r in results) r.toJson()],
    if (around.isNotEmpty)
      'aroundThisTest': [
        for (final line in around)
          {
            'metricId': line.metricId,
            'label': line.label,
            'value': line.formattedValue,
            'window': line.window,
          },
      ],
  };
}

class VisitTestChange {
  const VisitTestChange({
    required this.test,
    required this.canonicalCode,
    required this.previous,
    required this.latest,
    required this.change,
    this.context = const [],
  });

  final String test;
  final String canonicalCode;
  final ResultPoint previous;
  final ResultPoint latest;
  final ResultChange change;
  final List<String> context;

  Map<String, Object?> toJson() => {
    'test': test,
    if (canonicalCode.isNotEmpty) 'canonicalCode': canonicalCode,
    'previous': previous.toJson(),
    'latest': latest.toJson(),
    'status': latest.status.name,
    if (latest.range.isNotEmpty) 'range': latest.range,
    if (change.direction != ChangeDirection.same) 'change': change.toJson(),
    if (context.isNotEmpty) 'context': context,
  };
}

class UnretestedResult {
  const UnretestedResult({
    required this.test,
    required this.canonicalCode,
    required this.latest,
    this.isNewInPeriod = false,
    this.hasLaterResult = false,
  });

  final String test;
  final String canonicalCode;
  final ResultPoint latest;
  final bool isNewInPeriod;

  /// The test was repeated after the visit period, so asking to recheck it
  /// would be wrong.
  final bool hasLaterResult;

  Map<String, Object?> toJson() => {
    'test': test,
    if (canonicalCode.isNotEmpty) 'canonicalCode': canonicalCode,
    'value': latest.valueText,
    if (latest.unit.isNotEmpty) 'unit': latest.unit,
    if (latest.range.isNotEmpty) 'range': latest.range,
    'status': latest.status.name,
    'date': formatFactDate(latest.date),
    if (isNewInPeriod) 'isNewInPeriod': true,
    if (hasLaterResult) 'hasLaterResult': true,
  };
}

class VisitInRangeTrend {
  const VisitInRangeTrend({
    required this.test,
    required this.canonicalCode,
    required this.direction,
    required this.unit,
    required this.range,
    required this.points,
  });

  final String test;
  final String canonicalCode;
  final ChangeDirection direction;
  final String unit;
  final String range;
  final List<ResultPoint> points;

  Map<String, Object?> toJson() => {
    'test': test,
    if (canonicalCode.isNotEmpty) 'canonicalCode': canonicalCode,
    'direction': direction.name,
    if (unit.isNotEmpty) 'unit': unit,
    if (range.isNotEmpty) 'range': range,
    'points': [
      for (final p in points)
        {
          'value': p.valueText,
          if (p.unit.isNotEmpty) 'unit': p.unit,
          'date': formatFactDate(p.date),
        },
    ],
  };
}

class HomeMetricChange {
  const HomeMetricChange({
    required this.metricId,
    required this.metric,
    required this.unit,
    required this.previousAverage,
    required this.currentAverage,
    required this.previousStart,
    required this.previousEnd,
    required this.currentStart,
    required this.currentEnd,
  });

  final String metricId;
  final String metric;
  final String unit;
  final String previousAverage;
  final String currentAverage;
  final DateTime previousStart;
  final DateTime previousEnd;
  final DateTime currentStart;
  final DateTime currentEnd;

  Map<String, Object?> toJson() => {
    'metricId': metricId,
    'metric': metric,
    if (unit.isNotEmpty) 'unit': unit,
    'previousAverage': previousAverage,
    'previousPeriod':
        '${formatFactDate(previousStart)} to ${formatFactDate(previousEnd)}',
    'currentAverage': currentAverage,
    'currentPeriod':
        '${formatFactDate(currentStart)} to ${formatFactDate(currentEnd)}',
  };
}

class Hba1cFact {
  const Hba1cFact({
    required this.percent,
    required this.date,
    required this.estimatedAverageGlucose,
    required this.homeAverageGlucose,
    required this.glucoseUnit,
    required this.exceedsMargin,
  });

  final String percent;
  final DateTime date;
  final String estimatedAverageGlucose;
  final String homeAverageGlucose;
  final String glucoseUnit;
  final bool exceedsMargin;

  Map<String, Object?> toJson() => {
    'hba1cPercent': percent,
    'date': formatFactDate(date),
    'estimatedAverageGlucose': estimatedAverageGlucose,
    'homeAverageGlucose': homeAverageGlucose,
    'glucoseUnit': glucoseUnit,
    'homeReadingsWindow': '90 days before',
    'exceedsMargin': exceedsMargin,
  };
}

class BetweenVisitFact {
  const BetweenVisitFact({
    required this.metricId,
    required this.metric,
    required this.average,
    required this.min,
    required this.max,
    required this.days,
    this.unit = '',
  });

  final String metricId;
  final String metric;
  final String average;
  final String min;
  final String max;
  final int days;
  final String unit;

  Map<String, Object?> toJson() => {
    'metricId': metricId,
    'metric': metric,
    'average': average,
    'min': min,
    'max': max,
    'days': days,
    if (unit.isNotEmpty) 'unit': unit,
  };
}

class TrackingGapFact {
  const TrackingGapFact({
    required this.metricId,
    required this.metric,
    required this.lastReading,
  });

  final String metricId;
  final String metric;
  final String lastReading;

  Map<String, Object?> toJson() => {
    'metricId': metricId,
    'metric': metric,
    'lastReading': lastReading,
  };
}

/// Facts for a visit. It has no field for the user's notes.
class VisitFacts {
  const VisitFacts({
    required this.start,
    required this.end,
    this.periodLabCount = 0,
    this.unrangedLabCount = 0,
    this.changes = const [],
    this.qualitativeChanges = const [],
    this.unretested = const [],
    this.inRangeTrends = const [],
    this.homeChanges = const [],
    this.hba1c,
    this.betweenVisits = const [],
    this.gaps = const [],
  });

  final DateTime start;
  final DateTime end;

  /// Lab tests with a result inside the period.
  final int periodLabCount;

  /// Those among [periodLabCount] whose latest number has no usable range.
  final int unrangedLabCount;
  final List<VisitTestChange> changes;

  /// Tests whose last two results include text such as Negative or Positive.
  final List<VisitTestChange> qualitativeChanges;
  final List<UnretestedResult> unretested;
  final List<VisitInRangeTrend> inRangeTrends;
  final List<HomeMetricChange> homeChanges;
  final Hba1cFact? hba1c;
  final List<BetweenVisitFact> betweenVisits;
  final List<TrackingGapFact> gaps;

  Map<String, Object?> toJson() => {
    'period': {'start': formatFactDate(start), 'end': formatFactDate(end)},
    'changes': [for (final c in changes) c.toJson()],
    if (qualitativeChanges.isNotEmpty)
      'qualitativeChanges': [for (final c in qualitativeChanges) c.toJson()],
    if (unretested.isNotEmpty)
      'unretested': [for (final u in unretested) u.toJson()],
    if (inRangeTrends.isNotEmpty)
      'inRangeTrends': [for (final t in inRangeTrends) t.toJson()],
    if (homeChanges.isNotEmpty)
      'homeMetricChanges': [for (final h in homeChanges) h.toJson()],
    if (hba1c != null) 'hba1c': hba1c!.toJson(),
    if (betweenVisits.isNotEmpty)
      'betweenVisits': [for (final b in betweenVisits) b.toJson()],
    if (gaps.isNotEmpty)
      'notRecordedRecently': [for (final g in gaps) g.toJson()],
  };
}

/// Builds the facts documents the template summary and the visit questions read.
class FactsDocumentBuilder {
  FactsDocumentBuilder({
    required this.recordRepository,
    required this.insights,
    required this.knowledge,
    required this.formatter,
    required this.preferences,
    HealthDataTypeRegistry? registry,
  }) : _registry = registry ?? HealthDataTypeRegistry.standard();

  final FhirRecordRepository recordRepository;
  final HealthInsightsService insights;
  final LabTestKnowledgeRepository knowledge;
  final MetricDisplayFormatter formatter;
  final UnitPreferences preferences;
  final HealthDataTypeRegistry _registry;

  static const int _minHomeDays = 7;
  static const Set<String> _hbA1cCodes = {'4548-4', '17856-6'};
  static const String _glucoseCode = '2345-7';
  static const String _hbA1cPercentCode = '4548-4';

  Future<Result<ReportFacts>> forReport({
    required String profileId,
    required String reportId,
  }) async {
    final loaded = await recordRepository.getReportWithObservations(
      reportId,
      profileId: profileId,
    );
    if (loaded is Failure<ReportWithObservations?>) {
      return Failure(loaded.error);
    }
    final report = (loaded as Success<ReportWithObservations?>).value;
    if (report == null) {
      return const Failure(
        ValidationFailure(
          'The report does not exist.',
          code: AppFailureCode.reportDoesNotExist,
        ),
      );
    }
    final allResult = await recordRepository.listObservationsForProfile(
      profileId,
    );
    if (allResult is Failure<List<IndexedObservation>>) {
      return Failure(allResult.error);
    }
    final allReadings = (allResult as Success<List<IndexedObservation>>).value;
    final series = _labSeries(allReadings);
    final around = await insights.aroundThisTest(
      shared: HomeReadings.from(allReadings, registry: _registry),
      profileId: profileId,
      drawDate: report.report.effectiveDateTime,
      includeCycleDay: hasCycleSensitiveTest([
        for (final item in report.observations) item.canonicalCode,
      ]),
    );
    if (around is Failure<AroundThisTest>) return Failure(around.error);

    final results = <ReportResultFact>[];
    for (final item in report.observations) {
      final current = _point(item);
      final previousItem = _previousOf(series[item.canonicalCode], item);
      final previous = previousItem == null ? null : _point(previousItem);
      results.add(
        ReportResultFact(
          test: item.canonicalDisplayName,
          canonicalCode: item.canonicalCode,
          current: current,
          previous: previous,
          change: previous == null ? null : _change(item, previous, current),
        ),
      );
    }
    return Success(
      ReportFacts(
        title: report.report.title,
        date: report.report.effectiveDateTime.toLocal(),
        results: results,
        around: (around as Success<AroundThisTest>).value.lines,
      ),
    );
  }

  Future<Result<VisitFacts>> forVisit({
    required String profileId,
    required DateTime start,
    required DateTime end,
  }) async {
    final allResult = await recordRepository.listObservationsForProfile(
      profileId,
    );
    if (allResult is Failure<List<IndexedObservation>>) {
      return Failure(allResult.error);
    }
    final startDay = localDay(start);
    final endDay = localDay(end);
    final cutoff = addDays(endDay, 1);
    final all = (allResult as Success<List<IndexedObservation>>).value;
    final series = _labSeries(all);
    final shared = HomeReadings.from(all, registry: _registry);

    final changes = <VisitTestChange>[];
    final qualitativeChanges = <VisitTestChange>[];
    final unretested = <UnretestedResult>[];
    final inRangeTrends = <VisitInRangeTrend>[];
    var periodLabCount = 0;
    var unrangedLabCount = 0;
    Hba1cFact? hba1c;
    IndexedObservation? latestHba1c;
    for (final entry in series.entries) {
      final upToEnd = [
        for (final o in entry.value)
          if (readingTime(o).isBefore(cutoff)) o,
      ];
      if (upToEnd.isEmpty) continue;
      final latest = upToEnd.last;
      final laterExists = entry.value.length > upToEnd.length;
      final latestPoint = _point(latest);
      final tier = _triage(latest, latestPoint).tier;
      final isInPeriod = !localDay(readingTime(latest)).isBefore(startDay);
      if (isInPeriod) {
        periodLabCount++;
        final isNumeric =
            latestPoint.value != null || latestPoint.isCensoredNumeric;
        if (isNumeric && tier == TriageTier.unknown) unrangedLabCount++;
      }
      final isFlagged =
          tier == TriageTier.critical ||
          tier == TriageTier.actionable ||
          tier == TriageTier.nonActionableSide;
      if (isFlagged && (!laterExists || isInPeriod)) {
        unretested.add(
          UnretestedResult(
            test: latest.canonicalDisplayName,
            canonicalCode: entry.key,
            latest: latestPoint,
            isNewInPeriod: upToEnd.length == 1 && isInPeriod,
            hasLaterResult: laterExists,
          ),
        );
      }
      if (upToEnd.length >= 3) {
        final lastThree = [
          for (final o in upToEnd.sublist(upToEnd.length - 3)) _point(o),
        ];
        final distinctDays = {for (final p in lastThree) localDay(p.date)}
            .length;
        final allNormalNumeric = lastThree.every(
          (p) => p.status == ResultStatus.normal && p.value != null,
        );
        final sameUnit = lastThree.every(
          (p) => ClinicalMetadataRegistry.areSameUnit(
            p.unit,
            lastThree.first.unit,
            code: entry.key,
            name: latest.canonicalDisplayName,
          ),
        );
        final distinctValues =
            lastThree.first.valueText != lastThree.last.valueText;
        if (distinctDays == 3 &&
            allNormalNumeric &&
            sameUnit &&
            distinctValues) {
          final v0 = lastThree[0].value!;
          final v1 = lastThree[1].value!;
          final v2 = lastThree[2].value!;
          final ChangeDirection? dir = (v0 < v1 && v1 < v2)
              ? ChangeDirection.up
              : ((v0 > v1 && v1 > v2) ? ChangeDirection.down : null);
          if (dir != null) {
            inRangeTrends.add(
              VisitInRangeTrend(
                test: latest.canonicalDisplayName,
                canonicalCode: entry.key,
                direction: dir,
                unit: lastThree.last.unit,
                range: lastThree.last.range,
                points: lastThree,
              ),
            );
          }
        }
      }
      if (_hbA1cCodes.contains(entry.key) &&
          (latestHba1c == null ||
              readingTime(latest).isAfter(readingTime(latestHba1c)))) {
        latestHba1c = latest;
      }
      final lastTwo = upToEnd.length < 2
          ? const <IndexedObservation>[]
          : upToEnd.sublist(upToEnd.length - 2);
      if (lastTwo.length == 2 && lastTwo.any((o) => _point(o).value == null)) {
        qualitativeChanges.add(
          VisitTestChange(
            test: lastTwo.last.canonicalDisplayName,
            canonicalCode: entry.key,
            previous: _point(lastTwo.first),
            latest: _point(lastTwo.last),
            change: const ResultChange(
              direction: ChangeDirection.same,
              amount: '',
            ),
          ),
        );
        continue;
      }
      final context = await insights.labChangeContext(
        profileId: profileId,
        canonicalCode: entry.key,
        onOrBefore: cutoff.subtract(const Duration(milliseconds: 1)),
        observations: all,
        shared: shared,
      );
      if (context is Failure<LabChangeContext?>) return Failure(context.error);
      final pair = (context as Success<LabChangeContext?>).value;
      if (pair == null) continue;
      final previous = _point(pair.previous);
      final current = _point(pair.latest);
      changes.add(
        VisitTestChange(
          test: pair.latest.canonicalDisplayName,
          canonicalCode: entry.key,
          previous: previous,
          latest: current,
          change: _change(pair.latest, previous, current),
          context: _contextLines(pair),
        ),
      );
    }

    if (latestHba1c != null) {
      final comparison = await insights.hba1cComparison(
        profileId: profileId,
        hba1c: latestHba1c,
        shared: shared,
      );
      if (comparison is Failure<HbA1cComparison?>) {
        return Failure(comparison.error);
      }
      final value = (comparison as Success<HbA1cComparison?>).value;
      if (value != null) hba1c = _hba1cFact(value, latestHba1c);
    }

    final current = await insights.betweenVisits(
      profileId: profileId,
      start: startDay,
      end: endDay,
      shared: shared,
    );
    if (current is Failure<BetweenVisits>) return Failure(current.error);
    final length = daysBetween(startDay, endDay) + 1;
    final previousStart = addDays(startDay, -length);
    final previousEnd = addDays(startDay, -1);
    final previousResult = await insights.betweenVisits(
      profileId: profileId,
      start: previousStart,
      end: previousEnd,
      shared: shared,
    );
    if (previousResult is Failure<BetweenVisits>) {
      return Failure(previousResult.error);
    }
    final now = (current as Success<BetweenVisits>).value;
    final before = (previousResult as Success<BetweenVisits>).value;

    return Success(
      VisitFacts(
        start: startDay,
        end: endDay,
        periodLabCount: periodLabCount,
        unrangedLabCount: unrangedLabCount,
        changes: _outOfRangeFirst(changes),
        qualitativeChanges: qualitativeChanges,
        unretested: unretested,
        inRangeTrends: inRangeTrends,
        homeChanges: _homeChanges(
          before: before,
          now: now,
          previousStart: previousStart,
          previousEnd: previousEnd,
          start: startDay,
          end: endDay,
        ),
        hba1c: hba1c,
        betweenVisits: [
          for (final m in now.metrics)
            BetweenVisitFact(
              metricId: m.metricId,
              metric: _metricName(m.metricId),
              average: _number(m.metricId, m.average, m.unit),
              min: _number(m.metricId, m.min, m.unit),
              max: _number(m.metricId, m.max, m.unit),
              days: m.days,
              unit: m.unit,
            ),
        ],
        gaps: [
          for (final g in now.gaps)
            TrackingGapFact(
              metricId: g.metricId,
              metric: _metricName(g.metricId),
              lastReading: formatFactDate(g.lastReading),
            ),
        ],
      ),
    );
  }

  Map<String, List<IndexedObservation>> _labSeries(
    List<IndexedObservation> all,
  ) => buildDeduplicatedLabSeries(all);

  IndexedObservation? _previousOf(
    List<IndexedObservation>? series,
    IndexedObservation item,
  ) {
    if (series == null) return null;
    final itemDay = localDay(readingTime(item));
    IndexedObservation? best;
    for (final candidate in series) {
      if (localDay(readingTime(candidate)).isBefore(itemDay)) best = candidate;
    }
    return best;
  }

  ResultPoint _point(IndexedObservation item) {
    final f = formatter.formatIndexedObservation(
      item,
      preferences: preferences,
    );
    final preserveMeta = !f.isQualitative || f.isCensoredNumeric;
    final unit = preserveMeta ? (f.displayUnit ?? '') : '';
    final primaryRefText = item.observation.referenceRange.isNotEmpty
        ? item.observation.referenceRange.first.text
        : null;
    final range = f.isCensoredNumeric
        ? (f.displayRangeText ?? primaryRefText?.trim() ?? '')
        : (f.isQualitative
              ? (primaryRefText?.trim() ?? '')
              : formatter.formatRange(
                  low: f.displayRefLow,
                  high: f.displayRefHigh,
                  unit: unit,
                  canonicalCode: item.canonicalCode,
                  fallbackRawText: _withSourceUnit(
                    primaryRefText,
                    sourceUnit: item.originalUnit ?? '',
                    shownUnit: unit,
                  ),
                ));
    final labStatus = resultStatus(item);
    final point = ResultPoint(
      valueText: f.isCensoredNumeric
          ? UnitParser.withoutInlineUnit(f.formattedValue)
          : f.formattedValue,
      unit: unit,
      date: readingTime(item),
      status: labStatus,
      value: f.isQualitative ? null : f.displayValue,
      range: range,
      isCensoredNumeric: f.isCensoredNumeric,
    );
    return point.withStatus(_reportedStatus(item, point));
  }

  TriageDetail _triage(IndexedObservation item, ResultPoint point) =>
      classifyResultTriageDetail(
        TriageInput(
          status: point.status.name,
          value: point.valueText,
          unit: point.unit,
          rangeText: point.range,
          canonicalCode: item.canonicalCode,
          name: item.canonicalDisplayName,
        ),
      );

  /// The lab's own status, raised to critical past a panic limit and filled in
  /// from the printed range when the lab gave none, so that tables, badges and
  /// sentences agree.
  ResultStatus _reportedStatus(IndexedObservation item, ResultPoint point) {
    final detail = _triage(item, point);
    if (detail.tier == TriageTier.critical && detail.criticalSide != null) {
      return detail.criticalSide == CriticalSide.high
          ? ResultStatus.criticalHigh
          : ResultStatus.criticalLow;
    }
    if (point.status != ResultStatus.unknown) return point.status;
    if (detail.tier == TriageTier.normal) return ResultStatus.normal;
    final side = compareValueToRange(
      point.valueText,
      point.range,
      unit: point.unit,
      code: item.canonicalCode,
      nameLower: item.canonicalDisplayName.toLowerCase(),
    );
    return switch (side) {
      CriticalSide.high => ResultStatus.high,
      CriticalSide.low => ResultStatus.low,
      null => ResultStatus.unknown,
    };
  }

  /// A printed range without a unit is in the unit the lab reported, which
  /// must be named once the value is shown in another one.
  static String? _withSourceUnit(
    String? rangeText, {
    required String sourceUnit,
    required String shownUnit,
  }) {
    if (rangeText == null || sourceUnit.isEmpty) return rangeText;
    final parsed = UnitParser.parseReferenceRangeRaw(rangeText);
    final isSameUnit =
        UnitParser.canonicalize(sourceUnit) ==
        UnitParser.canonicalize(shownUnit);
    return parsed.kind == RangeKind.none ||
            parsed.unitResult.status != RangeUnitStatus.none ||
            isSameUnit
        ? rangeText
        : '${rangeText.trim()} $sourceUnit';
  }

  ResultChange _change(
    IndexedObservation item,
    ResultPoint previous,
    ResultPoint current,
  ) {
    final a = previous.value;
    final b = current.value;
    if (a == null || b == null) {
      return const ResultChange(direction: ChangeDirection.same, amount: '');
    }
    final sameUnit = ClinicalMetadataRegistry.areSameUnit(
      previous.unit,
      current.unit,
      code: item.canonicalCode,
      name: item.canonicalDisplayName,
    );
    if (sameUnit && previous.valueText == current.valueText) {
      return const ResultChange(direction: ChangeDirection.same, amount: '');
    }
    double prevInCurr = a;
    if (!sameUnit) {
      final conv = ClinicalMetadataRegistry.convertValue(
        value: a,
        fromUnit: previous.unit,
        toUnit: current.unit,
        code: item.canonicalCode,
        name: item.canonicalDisplayName,
      );
      if (!conv.compatible) {
        return const ResultChange(direction: ChangeDirection.same, amount: '');
      }
      prevInCurr = conv.value;
    }
    final formattedDiff = formatter.formatNumber(
      (b - prevInCurr).abs(),
      canonicalCode: item.canonicalCode,
      unit: current.unit,
    );
    if ((double.tryParse(formattedDiff) ?? 0) == 0) {
      return const ResultChange(direction: ChangeDirection.same, amount: '');
    }
    return ResultChange(
      direction: b < prevInCurr ? ChangeDirection.down : ChangeDirection.up,
      amount: formattedDiff,
    );
  }

  List<String> _contextLines(LabChangeContext? context) {
    if (context == null) return const [];
    final before = formatFactDate(readingTime(context.previous));
    final after = formatFactDate(readingTime(context.latest));
    return [
      if (context.weightPrevious != null)
        'Weight near $before: ${context.weightPrevious!.formattedValue}',
      if (context.weightLatest != null)
        'Weight near $after: ${context.weightLatest!.formattedValue}',
      if (context.stepsPrevious != null)
        'Average daily steps in the 30 days before $before: '
            '${context.stepsPrevious!.formattedValue}',
      if (context.stepsLatest != null)
        'Average daily steps in the 30 days before $after: '
            '${context.stepsLatest!.formattedValue}',
    ];
  }

  String _metricName(String metricId) {
    final name = _registry.byId(metricId)?.displayName ?? metricId;
    return name.replaceFirst(RegExp(r'\s*\(daily (average|total)\)$'), '');
  }

  String _number(String metricId, double value, String unit) {
    final type = _registry.byId(metricId);
    return formatter.formatNumber(
      value,
      canonicalCode: type?.loincCode,
      unit: unit,
    );
  }

  List<HomeMetricChange> _homeChanges({
    required BetweenVisits before,
    required BetweenVisits now,
    required DateTime previousStart,
    required DateTime previousEnd,
    required DateTime start,
    required DateTime end,
  }) {
    final previousById = {for (final m in before.metrics) m.metricId: m};
    final changes = <HomeMetricChange>[];
    for (final current in now.metrics) {
      final previous = previousById[current.metricId];
      if (previous == null ||
          previous.days < _minHomeDays ||
          current.days < _minHomeDays ||
          previous.average == 0 ||
          current.average == previous.average) {
        continue;
      }
      final prevFormatted = _number(
        current.metricId,
        previous.average,
        previous.unit,
      );
      final currFormatted = _number(
        current.metricId,
        current.average,
        current.unit,
      );
      if (prevFormatted == currFormatted) continue;
      changes.add(
        HomeMetricChange(
          metricId: current.metricId,
          metric: _metricName(current.metricId),
          unit: current.unit,
          previousAverage: prevFormatted,
          currentAverage: currFormatted,
          previousStart: previousStart,
          previousEnd: previousEnd,
          currentStart: start,
          currentEnd: end,
        ),
      );
    }
    return changes;
  }

  Hba1cFact _hba1cFact(HbA1cComparison comparison, IndexedObservation item) {
    final target = formatter.resolveTargetUnit(
      canonicalCode: _glucoseCode,
      preferences: preferences,
      fallbackUnit: 'mg/dL',
    );
    String glucose(double mgDl) {
      final converted = formatter.convertFromCanonical(
        canonicalCode: _glucoseCode,
        canonicalValue: mgDl,
        targetUnit: target,
      );
      return formatter.formatNumber(
        converted ?? mgDl,
        canonicalCode: _glucoseCode,
        unit: converted == null ? 'mg/dL' : target,
      );
    }

    return Hba1cFact(
      percent: formatter.formatNumber(
        comparison.hba1cPercent,
        canonicalCode: _hbA1cPercentCode,
        unit: '%',
      ),
      date: readingTime(item),
      estimatedAverageGlucose: glucose(comparison.eagMgDl),
      homeAverageGlucose: glucose(comparison.homeAverageMgDl),
      glucoseUnit:
          formatter.convertFromCanonical(
                canonicalCode: _glucoseCode,
                canonicalValue: 1,
                targetUnit: target,
              ) ==
              null
          ? 'mg/dL'
          : target,
      exceedsMargin: comparison.exceedsMargin,
    );
  }
}

/// Out-of-range tests first, keeping the given order within each group.
List<VisitTestChange> _outOfRangeFirst(List<VisitTestChange> changes) => [
  ...changes.where((c) => c.latest.status.isOutOfRange),
  ...changes.where((c) => !c.latest.status.isOutOfRange),
];
