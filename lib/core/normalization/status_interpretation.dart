import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/status_vocabulary.dart';

/// Judges a status result such as "Positive" or "2+".
///
/// Sources are tried in order: the flag the lab printed, the result's own
/// wording ("Normal", "Abnormal"), the expected value printed as the
/// reference, then the expected status the app knows for the test. Returns
/// null when none of them decides.
ObservationInterpretation? interpretStatus({
  required String value,
  String? printedFlag,
  String? referenceText,
  String? expectedStatus,
}) {
  final flag = printedFlag?.trim().toUpperCase() ?? '';
  if (flag.isNotEmpty) {
    return flag == 'NORMAL' || flag == 'N'
        ? ObservationInterpretation.normal
        : ObservationInterpretation.abnormal;
  }
  final reading = StatusVocabulary.parse(value);
  if (reading == null || reading.isCountRange) return null;
  if (reading.canonical == 'Normal') return ObservationInterpretation.normal;
  if (reading.canonical == 'Abnormal' ||
      reading.canonical == 'Borderline' ||
      reading.canonical == 'Indeterminate' ||
      reading.canonical == 'Equivocal') {
    return ObservationInterpretation.abnormal;
  }
  for (final expectedText in [referenceText, expectedStatus]) {
    if (expectedText == null) continue;
    final expected = StatusVocabulary.parse(expectedText);
    if (expected == null || expected.isCountRange) continue;
    final verdict = _compare(reading, expected);
    if (verdict != null) return verdict;
  }
  return null;
}

/// The expected status for a test: the catalog's, else the built-in table's.
String? expectedStatusOf({
  required String label,
  required Specimen specimen,
  String? catalogExpected,
}) => catalogExpected ?? StatusVocabulary.expectedStatusFor(label, specimen);

/// Reads a printed flag beside a number when the lab gave no usable range.
ObservationInterpretation? interpretPrintedFlag(String? printedFlag) {
  final flag = printedFlag?.trim().toUpperCase() ?? '';
  if (flag.isEmpty) return null;
  return switch (flag) {
    'H' || 'HIGH' => ObservationInterpretation.high,
    'HH' => ObservationInterpretation.criticalHigh,
    'L' || 'LOW' => ObservationInterpretation.low,
    'LL' => ObservationInterpretation.criticalLow,
    'NORMAL' || 'N' => ObservationInterpretation.normal,
    _ => ObservationInterpretation.abnormal,
  };
}

ObservationInterpretation? _compare(
  StatusReading reading,
  StatusReading expected,
) {
  for (final scale in StatusScale.values) {
    final actualRank = reading.ranks[scale];
    final expectedRank = expected.ranks[scale];
    if (actualRank != null && expectedRank != null) {
      return actualRank == expectedRank
          ? ObservationInterpretation.normal
          : ObservationInterpretation.abnormal;
    }
  }
  if (reading.canonical == expected.canonical) {
    return ObservationInterpretation.normal;
  }
  const reactivity = {'Reactive', 'Non-reactive'};
  if (reactivity.contains(reading.canonical) &&
      reactivity.contains(expected.canonical)) {
    return ObservationInterpretation.abnormal;
  }
  return null;
}
