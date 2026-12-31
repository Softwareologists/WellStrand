import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_content_planner.dart';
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

  group('HDL', () {
    test('above range is reassuring, up to 100 mg/dL', () async {
      final high = await single('HDL', 78, 'mg/dL', low: 40, high: 60);
      expect(high.severity, Severity.nonActionable);
    });

    test('above 100 mg/dL is worth raising', () async {
      final extreme = await single('HDL', 110, 'mg/dL', low: 40, high: 60);
      expect(extreme.severity, Severity.outside);
    });

    test('rising inside its range is not a trend to watch', () async {
      for (final (month, hdl, ldl) in [(3, 45, 70), (4, 50, 80), (5, 56, 90)]) {
        final date = DateTime(2026, month, 10);
        await fx.labResult('HDL', date, hdl.toDouble(), 'mg/dL', low: 40);
        await fx.labResult('LDL', date, ldl.toDouble(), 'mg/dL', high: 100);
      }
      final end = DateTime(2026, 5, 31);
      final facts = await fx.visit(DateTime(2026, 2, 1), end);
      expect(facts.inRangeTrends, hasLength(2));
      final plan = determineVisitContent(facts, today: end);
      expect(plan.inRangeTrends.single.test, contains('LDL'));
    });
  });

  group('a range in a unit the app cannot read decides nothing', () {
    Future<Severity> severityOf(
      String name,
      String rangeText, {
      double? value,
      String? text,
    }) async {
      await fx.report(
        'r',
        day,
        (reportId) => [
          FhirObservation(
            id: 'odd-unit',
            patientId: ExplanationsFixture.profileId,
            reportId: reportId,
            code: FhirCodeableConcept(text: name),
            effectiveDateTime: day,
            valueQuantity: value == null
                ? null
                : FhirQuantity(value: value, unit: ''),
            valueString: text,
            referenceRange: [FhirReferenceRange(text: rangeText)],
            provenance: ExplanationsFixture.lab,
          ),
        ],
      );
      return normalizeReportResult((await fx.reportFacts('r')).results.single)
          .severity;
    }

    test('for a number without a unit', () async {
      expect(
        await severityOf('Zinc Foo', '4.0-11.0 bogus/uL', value: 15),
        Severity.unknown,
      );
    });

    test('for an eGFR reported as above a limit', () async {
      expect(
        await severityOf('eGFR', '60-120 bogus/uL', text: '>90'),
        Severity.unknown,
      );
    });
  });

  test('the same number in another unit is not an unchanged result', () async {
    await fx.labResult('Zinc Foo', DateTime(2026, 3, 1), 5, 'g/dL', high: 9);
    await fx.labResult('Zinc Foo', DateTime(2026, 4, 1), 5, 'mg/dL', high: 9);
    final facts = await fx.visit(DateTime(2026, 2, 1), DateTime(2026, 4, 30));
    expect(facts.changes.single.change.direction, ChangeDirection.down);
  });
}
