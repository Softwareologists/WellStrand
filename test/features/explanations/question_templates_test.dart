import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  Future<List<String>> questions(
    DateTime start,
    DateTime end,
    DateTime today,
  ) async {
    final facts = await fx.visit(start, end);
    return [for (final q in buildVisitQuestions(facts, today: today)) q.text];
  }

  test('question templates match the NLG pipeline output', () async {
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
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    expect(
      await questions(
        DateTime(2026, 6, 1),
        DateTime(2026, 11, 20),
        DateTime(2026, 11, 20),
      ),
      ['Could we review my hemoglobin, which fell from 12.4 to 11.2 g/dL?'],
    );
  });

  test('not-retested waits 90 days for pre-period labs', () async {
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 1, 1),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    final start = DateTime(2026, 2, 1);
    final end = DateTime(2026, 6, 1);

    expect(await questions(start, end, DateTime(2026, 1, 1 + 89)), [
      'Are there any routine checks to keep in mind before the next visit?',
    ]);
    final after90 = await questions(start, end, DateTime(2026, 1, 1 + 91));
    expect(after90.single, contains('hemoglobin'));
    expect(after90.single, contains('11.2 g/dL'));
  });

  test('a new single-reading abnormal lab in the visit period surfaces immediately', () async {
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 11, 10),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    final asked = await questions(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 20),
      DateTime(2026, 11, 20),
    );
    expect(asked.single, contains('hemoglobin'));
    expect(asked.single, contains('11.2 g/dL'));
  });

  test(
    'a home metric average that moved 10% asks a home vital question',
    () async {
      for (var day = 1; day <= 7; day++) {
        await fx.home('heart_rate', DateTime(2026, 11, day, 8), 60);
        await fx.home('heart_rate', DateTime(2026, 11, day + 7, 8), 70);
      }

      expect(
        await questions(
          DateTime(2026, 11, 8),
          DateTime(2026, 11, 14),
          DateTime(2026, 11, 14),
        ),
        ['My heart rate rose from 60 to 70 bpm — should we talk about that?'],
      );
    },
  );

  test('an HbA1c coded 17856-6 shows one decimal in its question', () async {
    final base = fx.labObservation(
      'Glycated Hb by HPLC',
      DateTime(2026, 11, 10),
      7.0,
      '%',
    );
    await fx.repo.saveStandaloneObservation(
      base.copyWith(
        code: const FhirCodeableConcept(
          text: 'Glycated Hb by HPLC',
          coding: [
            FhirCoding(
              system: 'http://loinc.org',
              code: '17856-6',
              display: 'Hemoglobin A1c/Hemoglobin.total in Blood by HPLC',
            ),
          ],
        ),
      ),
    );
    for (var day = 1; day <= 20; day++) {
      await fx.home('blood_glucose', DateTime(2026, 11, 10 - day, 8), 110);
    }

    final asked = await questions(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 20),
      DateTime(2026, 11, 20),
    );
    expect(
      asked.single,
      'My HbA1c of 7.0% points to an average glucose around 154 mg/dL, '
      'while my 90-day home average is 110 mg/dL — why might they differ?',
    );
  });

  test('an HbA1c far from home glucose asks a discordance question', () async {
    await fx.labResult('Hemoglobin A1c', DateTime(2026, 11, 10), 7.0, '%');
    for (var day = 1; day <= 20; day++) {
      await fx.home('blood_glucose', DateTime(2026, 11, 10 - day, 8), 110);
    }

    final asked = await questions(
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 20),
      DateTime(2026, 11, 20),
    );
    expect(
      asked,
      contains(
        'My HbA1c of 7.0% points to an average glucose around 154 mg/dL, '
        'while my 90-day home average is 110 mg/dL — why might they differ?',
      ),
    );
  });

  test('a text result that turned positive asks a urine protein question with no unit', () async {
    await fx.qualitativeResult(
      'Urine Protein',
      DateTime(2026, 6, 14),
      'Negative',
      interpretation: ObservationInterpretation.normal,
    );
    await fx.qualitativeResult(
      'Urine Protein',
      DateTime(2026, 11, 12),
      'Positive',
      interpretation: ObservationInterpretation.abnormal,
    );

    expect(
      await questions(
        DateTime(2026, 6, 1),
        DateTime(2026, 11, 20),
        DateTime(2026, 11, 20),
      ),
      [
        'Should we follow up because protein tested positive in my urine '
            '(previously negative)?',
      ],
    );
  });

  test('persistent abnormal and unretested results ask follow-up questions', () async {
    await fx.qualitativeResult(
      'Urine Protein',
      DateTime(2026, 1, 1),
      'Positive',
      interpretation: ObservationInterpretation.abnormal,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 6, 14),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 7, 14),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    expect(
      await questions(
        DateTime(2026, 5, 1),
        DateTime(2026, 7, 20),
        DateTime(2026, 7, 20),
      ),
      [
        'My hemoglobin stayed below range at 11.2 g/dL — should we follow up?',
        'Protein in my urine tested positive — should we recheck it?',
      ],
    );
  });

  test('a profile that prefers pounds sees lb, never kg', () async {
    for (var day = 1; day <= 7; day++) {
      await fx.home('body_weight', DateTime(2026, 11, day, 8), 60);
      await fx.home('body_weight', DateTime(2026, 11, day + 7, 8), 70);
    }
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 11, 2),
      13,
      'g/dL',
      low: 12,
      high: 16,
    );
    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );

    await fx.labResult(
      'Hemoglobin',
      DateTime(2026, 12, 1),
      9,
      'g/dL',
      low: 12,
      high: 16,
    );

    final facts = await fx.visit(DateTime(2026, 11, 8), DateTime(2026, 11, 14));
    final text =
        jsonEncode(facts.toJson()) +
        buildVisitQuestions(
          facts,
          today: DateTime(2026, 11, 14),
        ).map((q) => q.text).join();

    expect(text, contains('hemoglobin, which fell from 13.0 to 11.2 g/dL'));
    expect(text, contains('Weight near 2 Nov 2026'));
    expect(text, contains(' lb'));
    expect(text, isNot(contains('kg')));
  });
}
