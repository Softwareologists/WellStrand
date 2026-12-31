import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  test('visit facts never include notes', () async {
    await fx.labResult('Hemoglobin', DateTime(2026, 6, 14), 12.4, 'g/dL');
    await fx.labResult('Hemoglobin', DateTime(2026, 11, 12), 11.2, 'g/dL');

    final facts = await fx.visit(DateTime(2026, 6, 1), DateTime(2026, 11, 20));

    expect(
      facts.toJson().keys,
      everyElement(
        isIn([
          'period',
          'changes',
          'qualitativeChanges',
          'unretested',
          'inRangeTrends',
          'homeMetricChanges',
          'hba1c',
          'betweenVisits',
          'notRecordedRecently',
        ]),
      ),
    );
  });

  test(
    'the cycle day shows next to a ferritin report and not a lipid report',
    () async {
      await fx.home('menstrual_period', DateTime(2026, 11, 3, 7), 1);
      await fx.report(
        'iron',
        DateTime(2026, 11, 12),
        (id) => [
          fx
              .labObservation(
                'Ferritin',
                DateTime(2026, 11, 12),
                8,
                'ng/mL',
                low: 15,
                high: 150,
                reportId: id,
              )
              .copyWith(
                code: const FhirCodeableConcept(
                  coding: [
                    FhirCoding(system: 'http://loinc.org', code: '2276-4'),
                  ],
                  text: 'Ferritin',
                ),
              ),
        ],
      );
      await fx.report(
        'lipids',
        DateTime(2026, 11, 12),
        (id) => [
          fx.labObservation(
            'LDL Cholesterol',
            DateTime(2026, 11, 12),
            118,
            'mg/dL',
            low: 0,
            high: 130,
            reportId: id,
          ),
        ],
      );

      final iron = await fx.reportFacts('iron');
      final lipids = await fx.reportFacts('lipids');

      expect(iron.around.map((l) => l.label), contains('Cycle day'));
      expect(lipids.around.map((l) => l.label), isNot(contains('Cycle day')));
    },
  );

  test(
    'a test with numeric and text results yields one question with its own id',
    () async {
      await fx.labResult(
        'Hemoglobin',
        DateTime(2026, 6, 14),
        12.4,
        'g/dL',
        low: 12,
        high: 16,
      );
      await fx.labResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 8),
        11.2,
        'g/dL',
        low: 12,
        high: 16,
      );
      await fx.qualitativeResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 9),
        'Borderline',
        interpretation: ObservationInterpretation.abnormal,
      );
      await fx.qualitativeResult(
        'Hemoglobin',
        DateTime(2026, 11, 12, 10),
        'Reduced',
        interpretation: ObservationInterpretation.abnormal,
      );

      final facts = await fx.visit(
        DateTime(2026, 6, 1),
        DateTime(2026, 11, 20),
      );
      final ids = [
        for (final q in buildVisitQuestions(
          facts,
          today: DateTime(2026, 11, 20),
        ))
          q.id,
      ];

      expect(ids, isNotEmpty);
      expect(ids.toSet(), hasLength(ids.length));
    },
  );

  test('criticalHigh qualitative result stays critical end-to-end through FactsDocumentBuilder', () async {
    await fx.report(
      'crit-qual',
      DateTime(2026, 11, 12),
      (id) => [
        FhirObservation(
          id: 'crit-qual-obs',
          patientId: ExplanationsFixture.profileId,
          reportId: id,
          code: const FhirCodeableConcept(text: 'Urine Ketones'),
          effectiveDateTime: DateTime(2026, 11, 12),
          valueString: 'Large',
          interpretation: ObservationInterpretation.criticalHigh,
          provenance: ExplanationsFixture.lab,
        ),
      ],
    );
    final facts = await fx.reportFacts('crit-qual');
    final narr = generateReportStructuredFromFacts(facts);
    expect(narr.summaryKind, ReportSummaryKind.critical);
  });

  test('3-point monotonic in-range drift flows end-to-end into VisitFacts and Visit Prep', () async {
    await fx.labResult(
      'TSH',
      DateTime(2026, 1, 10),
      1.2,
      'uIU/mL',
      low: 0.4,
      high: 4.0,
    );
    await fx.labResult(
      'TSH',
      DateTime(2026, 6, 10),
      2.4,
      'uIU/mL',
      low: 0.4,
      high: 4.0,
    );
    await fx.labResult(
      'TSH',
      DateTime(2026, 11, 10),
      3.8,
      'uIU/mL',
      low: 0.4,
      high: 4.0,
    );

    final facts = await fx.visit(DateTime(2026, 6, 1), DateTime(2026, 11, 20));
    expect(facts.inRangeTrends, hasLength(1));
    final narr = generateVisitStructuredFromFacts(
      facts,
      today: DateTime(2026, 11, 20),
    );
    expect(narr.inRangeTrendCount, 1);
    expect(
      narr.questions.any((q) => q.kind == VisitQuestionKind.inRangeTrend),
      isTrue,
    );
  });

  test(
    '6% weight change and 135->148 BP change survive FactsDocumentBuilder',
    () async {
      for (var day = 1; day <= 7; day++) {
        await fx.home('body_weight', DateTime(2026, 11, day, 7), 70.0);
        await fx.home('body_weight', DateTime(2026, 11, day + 7, 7), 74.2);
        await fx.home(
          'blood_pressure_systolic',
          DateTime(2026, 11, day, 8),
          135.0,
        );
        await fx.home(
          'blood_pressure_systolic',
          DateTime(2026, 11, day + 7, 8),
          148.0,
        );
      }

      final facts = await fx.visit(
        DateTime(2026, 11, 8),
        DateTime(2026, 11, 14),
      );
      final ids = {for (final h in facts.homeChanges) h.metricId};
      expect(ids, containsAll(['body_weight', 'blood_pressure_systolic']));
    },
  );

  test(
    'daily average heart_rate does not collide with resting_heart_rate',
    () async {
      for (var day = 1; day <= 7; day++) {
        await fx.home('heart_rate', DateTime(2026, 11, day, 8), 80.0);
        await fx.home('heart_rate', DateTime(2026, 11, day + 7, 8), 85.0);
        await fx.home('resting_heart_rate', DateTime(2026, 11, day, 8), 60.0);
        await fx.home(
          'resting_heart_rate',
          DateTime(2026, 11, day + 7, 8),
          61.0,
        );
      }

      final facts = await fx.visit(
        DateTime(2026, 11, 8),
        DateTime(2026, 11, 14),
      );
      final narr = generateVisitStructuredFromFacts(
        facts,
        today: DateTime(2026, 11, 14),
      );
      expect(narr.hasSalientHomeChange, isFalse);
    },
  );
}
