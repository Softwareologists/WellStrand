import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/domain/home_readings.dart';
import 'package:phr/features/insights/domain/lab_series.dart';

enum _DayRule { mean, sum, latest, sessions }

/// Combines home readings with lab results. Every data point is optional: a
/// missing one hides its insight and never produces an error. Only a failing
/// repository produces a [Failure].
class HealthInsightsService {
  HealthInsightsService({
    required this.recordRepository,
    required this.formatter,
    required this.preferences,
    HealthDataTypeRegistry? registry,
  }) : _registry = registry ?? HealthDataTypeRegistry.standard();

  final FhirRecordRepository recordRepository;
  final MetricDisplayFormatter formatter;
  final UnitPreferences preferences;
  final HealthDataTypeRegistry _registry;

  static const int _minAverageDays = 3;
  static const int _minGlucoseDays = 14;
  static const int _gapDays = 30;
  static const int _cycleLookbackDays = 45;
  static const Set<String> _hbA1cCodes = {'4548-4', '17856-6'};
  static const double _ifccSlope = 10.929;
  static const double _ifccOffset = 2.15;

  Future<Result<AroundThisTest>> aroundThisTest({
    required String profileId,
    required DateTime drawDate,
    bool includeCycleDay = false,
    HomeReadings? shared,
  }) async {
    final loaded = await _home(profileId, shared);
    if (loaded is Failure<HomeReadings>) return Failure(loaded.error);
    final home = (loaded as Success<HomeReadings>).value;
    return Success(
      AroundThisTest(
        lines: _aroundLines(home, drawDate, includeCycleDay: includeCycleDay),
      ),
    );
  }

  Future<Result<HbA1cComparison?>> hba1cComparison({
    required String profileId,
    required IndexedObservation hba1c,
    HomeReadings? shared,
  }) async {
    if (!_hbA1cCodes.contains(hba1c.canonicalCode)) return const Success(null);
    final unrounded = _hba1cPercent(hba1c);
    if (unrounded == null) return const Success(null);
    final percent = _round(unrounded, 1);
    final loaded = await _home(profileId, shared);
    if (loaded is Failure<HomeReadings>) return Failure(loaded.error);
    final home = (loaded as Success<HomeReadings>).value;
    final day = localDay(readingTime(hba1c));
    final daily = _dailyValues(
      home,
      'blood_glucose',
      from: addDays(day, -89),
      to: addDays(day, 1),
    );
    if (daily.length < _minGlucoseDays) return const Success(null);
    final homeAverage = _mean(daily.values);
    final eag = _round(28.7 * percent - 46.7, 1);
    return Success(
      HbA1cComparison(
        hba1cPercent: percent,
        eagMgDl: eag,
        homeAverageMgDl: homeAverage,
        homeDays: daily.length,
        exceedsMargin: (eag - homeAverage).abs() >= 20,
      ),
    );
  }

  /// The last two results of [canonicalCode], optionally only those on or
  /// before [onOrBefore]. Pass [observations] and [shared] to reuse an already
  /// loaded profile.
  Future<Result<LabChangeContext?>> labChangeContext({
    required String profileId,
    required String canonicalCode,
    DateTime? onOrBefore,
    List<IndexedObservation>? observations,
    HomeReadings? shared,
  }) async {
    var all = observations;
    if (all == null) {
      final loaded = await _load(profileId);
      if (loaded is Failure<List<IndexedObservation>>) {
        return Failure(loaded.error);
      }
      all = (loaded as Success<List<IndexedObservation>>).value;
    }
    final results = deduplicateLabSeriesForCode(
      all,
      canonicalCode,
      onOrBefore: onOrBefore,
      predicate: (item) => readingValue(item) != null,
    );
    if (results.length < 2) return const Success(null);
    final previous = results[results.length - 2];
    final latest = results.last;
    final home = shared ?? HomeReadings.from(all, registry: _registry);
    final previousDate = readingTime(previous);
    final latestDate = readingTime(latest);
    return Success(
      LabChangeContext(
        previous: previous,
        latest: latest,
        weightPrevious: _weightLine(home, previousDate),
        weightLatest: _weightLine(home, latestDate),
        stepsPrevious: _averageLine(home, 'steps', previousDate, 30),
        stepsLatest: _averageLine(home, 'steps', latestDate, 30),
      ),
    );
  }

  Future<Result<BetweenVisits>> betweenVisits({
    required String profileId,
    required DateTime start,
    required DateTime end,
    HomeReadings? shared,
  }) async {
    final loaded = await _home(profileId, shared);
    if (loaded is Failure<HomeReadings>) return Failure(loaded.error);
    final home = (loaded as Success<HomeReadings>).value;
    final from = localDay(start);
    final to = addDays(localDay(end), 1);
    final lastWindowStart = addDays(to, -_gapDays);
    final stats = <MetricPeriodStats>[];
    final gaps = <MetricGap>[];
    final gapKeys = <String>{};
    for (final type in _registry.all) {
      if (nonTrendMetricCodes.contains(type.loincCode)) continue;
      final daily = _dailyValues(home, type.id, from: from, to: to);
      if (daily.length >= _minAverageDays) {
        final values = daily.values.toList();
        final display = [for (final v in values) _display(type.id, v)];
        stats.add(
          MetricPeriodStats(
            metricId: type.id,
            average: _mean(display.map((d) => d.$1)),
            min: display.map((d) => d.$1).reduce((a, b) => a < b ? a : b),
            max: display.map((d) => d.$1).reduce((a, b) => a > b ? a : b),
            days: daily.length,
            unit: display.first.$2,
          ),
        );
      }
      final readings = home.allForMetric(type.id);
      final hasBefore = readings.any((r) => readingTime(r).isBefore(from));
      final hasRecent = readings.any(
        (r) =>
            !readingTime(r).isBefore(lastWindowStart) &&
            readingTime(r).isBefore(to),
      );
      if (hasBefore && !hasRecent && gapKeys.add(type.platformKey)) {
        final last = readings
            .map(readingTime)
            .where((t) => t.isBefore(to))
            .reduce((a, b) => a.isAfter(b) ? a : b);
        gaps.add(MetricGap(metricId: type.id, lastReading: localDay(last)));
      }
    }
    return Success(BetweenVisits(metrics: stats, gaps: gaps));
  }

  Future<Result<List<String>>> overlayMetricIds({
    required String profileId,
    required DateTime start,
    required DateTime end,
  }) async {
    final loaded = await _load(profileId);
    if (loaded is Failure<List<IndexedObservation>>) {
      return Failure(loaded.error);
    }
    final home = HomeReadings.from(
      (loaded as Success<List<IndexedObservation>>).value,
      registry: _registry,
    );
    return Success([
      for (final type in _registry.all)
        if (!nonTrendMetricCodes.contains(type.loincCode) &&
            home.forMetric(type.id, from: start, to: end).isNotEmpty)
          type.id,
    ]);
  }

  Future<Result<OverlaySeries?>> overlaySeries({
    required String profileId,
    required String metricId,
    required DateTime start,
    required DateTime end,
  }) async {
    final type = _registry.byId(metricId);
    if (type == null) return const Success(null);
    final loaded = await _load(profileId);
    if (loaded is Failure<List<IndexedObservation>>) {
      return Failure(loaded.error);
    }
    final home = HomeReadings.from(
      (loaded as Success<List<IndexedObservation>>).value,
      registry: _registry,
    );
    final daily = _dailyValues(
      home,
      metricId,
      from: localDay(start),
      to: addDays(localDay(end), 1),
    );
    if (daily.isEmpty) return const Success(null);
    final days = daily.keys.toList()..sort();
    final points = [
      for (final day in days)
        OverlayPoint(day: day, value: _display(metricId, daily[day]!).$1),
    ];
    return Success(
      OverlaySeries(
        metricId: metricId,
        label: type.label,
        unit: _display(metricId, daily[days.first]!).$2,
        points: points,
      ),
    );
  }

  /// Builds the home readings, or reuses [shared] so one facts build decodes
  /// the profile once.
  Future<Result<HomeReadings>> _home(
    String profileId,
    HomeReadings? shared,
  ) async {
    if (shared != null) return Success(shared);
    final loaded = await _load(profileId);
    if (loaded is Failure<List<IndexedObservation>>) {
      return Failure(loaded.error);
    }
    return Success(
      HomeReadings.from(
        (loaded as Success<List<IndexedObservation>>).value,
        registry: _registry,
      ),
    );
  }

  Future<Result<List<IndexedObservation>>> _load(String profileId) =>
      recordRepository.listObservationsForProfile(profileId);

  List<ContextLine> _aroundLines(
    HomeReadings home,
    DateTime drawDate, {
    required bool includeCycleDay,
  }) {
    final day = localDay(drawDate);
    final to = addDays(day, 1);
    final weight = _nearest(home, 'body_weight', drawDate, 7);
    final lines = <ContextLine?>[
      _weightLine(home, drawDate),
      _bmiLine(home, weight),
      _averageLine(home, 'steps', drawDate, 7),
      _averageLine(home, 'heart_rate', drawDate, 30),
      _bloodPressureLine(home, drawDate),
      _averageLine(home, 'oxygen_saturation', drawDate, 30),
      _averageLine(home, 'respiratory_rate', drawDate, 30),
      _averageLine(home, 'resting_heart_rate', drawDate, 30),
      _averageLine(home, 'hrv_rmssd', drawDate, 30),
      _averageLine(home, 'hrv_sdnn', drawDate, 30),
      _averageLine(home, 'sleep_duration', drawDate, 7),
      _exerciseLine(home, day, to),
      _bodyFatLine(home, drawDate),
      if (includeCycleDay) _cycleDayLine(home, drawDate),
    ];
    return [for (final line in lines) ?line];
  }

  ContextLine? _weightLine(HomeReadings home, DateTime drawDate) {
    final weight = _nearest(home, 'body_weight', drawDate, 7);
    if (weight == null) return null;
    return ContextLine(
      metricId: 'body_weight',
      label: 'Weight',
      formattedValue: _format('body_weight', readingValue(weight)!),
      window: 'nearest reading within 7 days',
    );
  }

  ContextLine? _bmiLine(HomeReadings home, IndexedObservation? weight) {
    if (weight == null) return null;
    final heights = home.allForMetric('body_height');
    if (heights.isEmpty) return null;
    final meters = readingValue(heights.last)! / 100;
    if (meters <= 0) return null;
    final bmi = readingValue(weight)! / (meters * meters);
    return ContextLine(
      metricId: 'bmi',
      label: 'BMI',
      formattedValue: '${_round(bmi, 1)} kg/m²',
      window: 'latest height and nearest weight',
    );
  }

  double? _windowAverage(
    HomeReadings home,
    String metricId,
    DateTime drawDate,
    int days,
  ) {
    final day = localDay(drawDate);
    final daily = _dailyValues(
      home,
      metricId,
      from: addDays(day, -(days - 1)),
      to: addDays(day, 1),
    );
    if (daily.length < _minAverageDays) return null;
    return _mean(daily.values);
  }

  ContextLine? _averageLine(
    HomeReadings home,
    String metricId,
    DateTime drawDate,
    int days,
  ) {
    final average = _windowAverage(home, metricId, drawDate, days);
    if (average == null) return null;
    return ContextLine(
      metricId: metricId,
      label: _registry.byId(metricId)!.label,
      formattedValue: _format(metricId, average),
      window: 'average over the $days days before',
    );
  }

  ContextLine? _bloodPressureLine(HomeReadings home, DateTime drawDate) {
    final systolic = _windowAverage(
      home,
      'blood_pressure_systolic',
      drawDate,
      30,
    );
    if (systolic == null) return null;
    final diastolic = _windowAverage(
      home,
      'blood_pressure_diastolic',
      drawDate,
      30,
    );
    final (systolicNumber, unit) = _formatParts(
      'blood_pressure_systolic',
      systolic,
    );
    final number = diastolic == null
        ? systolicNumber
        : '$systolicNumber/${_formatParts('blood_pressure_diastolic', diastolic).$1}';
    return ContextLine(
      metricId: 'blood_pressure_systolic',
      label: 'Blood pressure',
      formattedValue: unit.isEmpty ? number : '$number $unit',
      window: 'average over the 30 days before',
    );
  }

  ContextLine? _exerciseLine(HomeReadings home, DateTime day, DateTime to) {
    final daily = _dailyValues(
      home,
      'exercise_minutes',
      from: addDays(day, -6),
      to: to,
    );
    if (daily.isEmpty) return null;
    final total = daily.values.fold<double>(0, (a, b) => a + b);
    return ContextLine(
      metricId: 'exercise_minutes',
      label: 'Exercise',
      formattedValue: _format('exercise_minutes', total),
      window: 'total over the 7 days before',
    );
  }

  ContextLine? _bodyFatLine(HomeReadings home, DateTime drawDate) {
    final reading = _nearest(home, 'body_fat', drawDate, 30);
    if (reading == null) return null;
    return ContextLine(
      metricId: 'body_fat',
      label: 'Body fat',
      formattedValue: _format('body_fat', readingValue(reading)!),
      window: 'nearest reading within 30 days',
    );
  }

  ContextLine? _cycleDayLine(HomeReadings home, DateTime drawDate) {
    final starts = home.periodStarts(
      before: drawDate,
      withinDays: _cycleLookbackDays,
    );
    if (starts.isEmpty) return null;
    final cycleDay = daysBetween(starts.last, localDay(drawDate)) + 1;
    return ContextLine(
      metricId: 'menstrual_period',
      label: 'Cycle day',
      formattedValue: 'Day $cycleDay',
      window: 'since the latest period start',
    );
  }

  IndexedObservation? _nearest(
    HomeReadings home,
    String metricId,
    DateTime drawDate,
    int withinDays,
  ) {
    final day = localDay(drawDate);
    final candidates = home.forMetric(
      metricId,
      from: addDays(day, -withinDays),
      to: addDays(day, withinDays + 1),
    );
    if (candidates.isEmpty) return null;
    final target = drawDate.toLocal();
    IndexedObservation? best;
    Duration? bestGap;
    for (final item in candidates) {
      final gap = readingTime(item).difference(target).abs();
      if (bestGap == null || gap < bestGap) {
        best = item;
        bestGap = gap;
      }
    }
    return best;
  }

  _DayRule _ruleFor(String metricId) => switch (metricId) {
    'steps' => _DayRule.sum,
    'sleep_duration' || 'exercise_minutes' => _DayRule.sessions,
    'body_height' || 'body_fat' => _DayRule.latest,
    _ => _DayRule.mean,
  };

  /// One canonical-unit value per local day that has data in [from, to).
  Map<DateTime, double> _dailyValues(
    HomeReadings home,
    String metricId, {
    required DateTime from,
    required DateTime to,
  }) {
    final rule = _ruleFor(metricId);
    if (rule == _DayRule.sessions) {
      return home.sessionMinutesPerDay(
        metricId,
        from: from,
        to: to,
        joinGap: metricId == 'sleep_duration'
            ? const Duration(minutes: 60)
            : Duration.zero,
      );
    }
    final perDay = <DateTime, List<double>>{};
    for (final item in home.forMetric(metricId, from: from, to: to)) {
      perDay
          .putIfAbsent(localDay(readingTime(item)), () => [])
          .add(readingValue(item)!);
    }
    return {
      for (final entry in perDay.entries)
        entry.key: switch (rule) {
          _DayRule.sum => entry.value.fold<double>(0, (a, b) => a + b),
          _DayRule.latest => entry.value.last,
          _ => _mean(entry.value),
        },
    };
  }

  double? _hba1cPercent(IndexedObservation item) {
    final quantity = item.observation.valueQuantity;
    final unit = (item.originalUnit ?? quantity?.unit ?? '').toLowerCase();
    final raw = item.originalValue ?? quantity?.value;
    if (unit.replaceAll(' ', '') == 'mmol/mol' && raw != null) {
      return raw / _ifccSlope + _ifccOffset;
    }
    return item.normalizedValue ?? raw;
  }

  (double, String) _display(String metricId, double canonical) {
    final type = _registry.byId(metricId)!;
    final target = formatter.resolveTargetUnit(
      canonicalCode: type.loincCode,
      preferences: preferences,
      fallbackUnit: type.unit,
    );
    final converted = formatter.convertFromCanonical(
      canonicalCode: type.loincCode,
      canonicalValue: canonical,
      targetUnit: target,
    );
    return converted == null ? (canonical, type.unit) : (converted, target);
  }

  (String, String) _formatParts(String metricId, double canonical) {
    final type = _registry.byId(metricId)!;
    final (value, unit) = _display(metricId, canonical);
    final number = formatter.formatNumber(
      value,
      canonicalCode: type.loincCode,
      unit: unit,
    );
    return (number, unit);
  }

  String _format(String metricId, double canonical) {
    final (number, unit) = _formatParts(metricId, canonical);
    return unit.isEmpty ? number : '$number $unit';
  }

  double _mean(Iterable<double> values) {
    final list = values.toList();
    return list.fold<double>(0, (a, b) => a + b) / list.length;
  }

  double _round(double value, int decimals) {
    var factor = 1.0;
    for (var i = 0; i < decimals; i++) {
      factor *= 10;
    }
    return (value * factor).round() / factor;
  }
}
