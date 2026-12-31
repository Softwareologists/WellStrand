import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/features/insights/domain/home_readings.dart';

int _completenessScore(IndexedObservation item) {
  var score = 0;
  if (item.normalizationStatus == ValueNormalizationStatus.normalized &&
      item.normalizedValue != null) {
    score += 4;
  }
  if (item.observation.referenceRange.isNotEmpty) {
    score += 2;
  }
  if (item.interpretation != null) {
    score += 1;
  }
  return score;
}

/// Returns true if [candidate] should replace [existing] for the same
/// `(canonicalCode, localDay)`.
bool _shouldReplaceSameDay(
  IndexedObservation existing,
  IndexedObservation candidate,
) {
  final existingTime = readingTime(existing);
  final candidateTime = readingTime(candidate);
  if (candidateTime.isAfter(existingTime)) return true;
  if (candidateTime.isBefore(existingTime)) return false;
  final existingScore = _completenessScore(existing);
  final candidateScore = _completenessScore(candidate);
  if (candidateScore != existingScore) {
    return candidateScore > existingScore;
  }
  return candidate.observation.id.compareTo(existing.observation.id) > 0;
}

/// Builds deduplicated non-home lab series keyed by `canonicalCode`, sorted
/// oldest-first with at most one reading per `(canonicalCode, localDay)`.
Map<String, List<IndexedObservation>> buildDeduplicatedLabSeries(
  List<IndexedObservation> all, {
  DateTime? onOrBefore,
  bool Function(IndexedObservation)? predicate,
}) {
  final byCodeDay = <String, Map<DateTime, IndexedObservation>>{};
  for (final item in all) {
    if (HomeReadings.isHomeSource(item.observation.provenance.sourceType)) {
      continue;
    }
    if (onOrBefore != null && readingTime(item).isAfter(onOrBefore)) {
      continue;
    }
    if (predicate != null && !predicate(item)) continue;
    final day = localDay(readingTime(item));
    final perDay = byCodeDay.putIfAbsent(item.canonicalCode, () => {});
    final existing = perDay[day];
    if (existing == null || _shouldReplaceSameDay(existing, item)) {
      perDay[day] = item;
    }
  }
  final result = <String, List<IndexedObservation>>{};
  for (final entry in byCodeDay.entries) {
    final list = entry.value.values.toList()
      ..sort((a, b) => readingTime(a).compareTo(readingTime(b)));
    result[entry.key] = list;
  }
  return result;
}

/// Deduplicated non-home lab series for a single [canonicalCode], sorted
/// oldest-first with at most one reading per `localDay`.
List<IndexedObservation> deduplicateLabSeriesForCode(
  List<IndexedObservation> all,
  String canonicalCode, {
  DateTime? onOrBefore,
  bool Function(IndexedObservation)? predicate,
}) {
  final perDay = <DateTime, IndexedObservation>{};
  for (final item in all) {
    if (item.canonicalCode != canonicalCode) continue;
    if (HomeReadings.isHomeSource(item.observation.provenance.sourceType)) {
      continue;
    }
    if (onOrBefore != null && readingTime(item).isAfter(onOrBefore)) {
      continue;
    }
    if (predicate != null && !predicate(item)) continue;
    final day = localDay(readingTime(item));
    final existing = perDay[day];
    if (existing == null || _shouldReplaceSameDay(existing, item)) {
      perDay[day] = item;
    }
  }
  return perDay.values.toList()
    ..sort((a, b) => readingTime(a).compareTo(readingTime(b)));
}
