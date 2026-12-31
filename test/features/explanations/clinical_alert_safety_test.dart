import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  final day = DateTime(2026, 6, 14);

  Future<NormalizedObservation> single(
    String name,
    double value,
    String unit, {
    required double low,
    required double high,
    String? loinc,
    Specimen? specimen,
  }) async {
    await fx.report(
      'r',
      day,
      (reportId) => [
        fx.labObservation(
          name,
          day,
          value,
          unit,
          low: low,
          high: high,
          loinc: loinc,
          specimen: specimen,
          reportId: reportId,
        ),
      ],
    );
    return normalizeReportResult((await fx.reportFacts('r')).results.single);
  }

  group('a value past a panic limit is critical', () {
    test('when it has four digits', () async {
      final result = await single(
        'Triglycerides',
        1500,
        'mg/dL',
        low: 0,
        high: 150,
      );
      expect(
        (result.severity, result.direction),
        (Severity.critical, Direction.high),
      );
    });

    test(
      'for a test outside the catalog that carries a sibling LOINC',
      () async {
        final result = await single(
          'Potassium, venous',
          6.9,
          'mmol/L',
          low: 3.5,
          high: 5.1,
          loinc: '39789-3',
        );
        expect(
          (result.severity, result.direction),
          (Severity.critical, Direction.high),
        );
      },
    );
  });

  group('blood panic limits never reach', () {
    test('a urine test imported from a PDF section', () async {
      final result = await single(
        'Creatinine',
        10,
        'mg/dL',
        low: 20,
        high: 300,
        specimen: Specimen.urine,
      );
      expect(result.canonicalCode, 'custom:urine:creatinine');
      expect(result.severity, Severity.outside);
      expect(result.nonActionableReason, NonActionableReason.none);
    });

    test('a urine glucose, which is not blood sugar either', () async {
      final result = await single(
        'Glucose',
        450,
        'mg/dL',
        low: 0,
        high: 15,
        specimen: Specimen.urine,
      );
      expect(result.severity, Severity.outside);
      expect(result.isBloodGlucose, isFalse);
    });

    test('a spinal fluid LOINC printed as plain Glucose', () async {
      final result = await single(
        'Glucose',
        38,
        'mg/dL',
        low: 40,
        high: 70,
        loinc: '2342-4',
      );
      expect(result.severity, Severity.outside);
    });

    test('a different analyte whose name contains the test', () async {
      final result = await single(
        'Ionized Calcium',
        1.35,
        'mmol/L',
        low: 1.12,
        high: 1.32,
      );
      expect(
        (result.severity, result.direction),
        (Severity.outside, Direction.high),
      );
    });
  });

  test('a high LDL/HDL or TC/HDL ratio is not called protective', () async {
    for (final name in ['TC/HDL', 'LDL/HDL']) {
      final result = await single(name, 6.2, 'Ratio', low: 0, high: 5);
      expect(result.severity, Severity.outside, reason: name);
    }
  });
}
