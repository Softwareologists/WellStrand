import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/pdf/pdf_styles.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';
import 'package:phr/l10n/app_localizations.dart';

import 'explanations_fixture.dart';

void main() {
  late ExplanationsFixture fx;

  setUp(() async => fx = await ExplanationsFixture.create());
  tearDown(() async => fx.close());

  const potassium = '2823-3';

  Future<String> visit(DateTime start, DateTime end) async =>
      generateVisitNarrative(await fx.visit(start, end), today: end);

  group('the status shown in tables matches the sentences', () {
    test(
      'when the lab says high and the value is past a panic limit',
      () async {
        await fx.report(
          'r',
          DateTime(2026, 6, 14),
          (reportId) => [
            fx.labObservation(
              'Potassium',
              DateTime(2026, 6, 14),
              6.8,
              'mmol/L',
              low: 3.5,
              high: 5.1,
              loinc: potassium,
              interpretation: ObservationInterpretation.high,
              reportId: reportId,
            ),
          ],
        );
        final facts = await fx.reportFacts('r');
        expect(facts.results.single.current.status, ResultStatus.criticalHigh);
      },
    );

    test('when a value below the reporting limit carries its unit', () async {
      await fx.repo.saveStandaloneObservation(
        FhirObservation(
          id: 'egfr',
          patientId: ExplanationsFixture.profileId,
          code: const FhirCodeableConcept(
            text: 'eGFR',
            coding: [
              FhirCoding(system: MetricNormalizer.loincSystem, code: '33914-3'),
            ],
          ),
          effectiveDateTime: DateTime(2026, 6, 14),
          valueString: '<15 mL/min/1.73m2',
          referenceRange: const [FhirReferenceRange(text: '>= 60')],
          provenance: ExplanationsFixture.lab,
        ),
      );
      final facts = await fx.visit(DateTime(2026, 6, 1), DateTime(2026, 6, 30));
      final point = facts.unretested.single.latest;
      expect(point.status, ResultStatus.criticalLow);
      expect('mL/min'.allMatches(point.valueWithUnit), hasLength(1));
    });

    test('when the range is printed in the unit before conversion', () async {
      await fx.report(
        'r',
        DateTime(2026, 6, 14),
        (reportId) => [
          fx.labObservation(
            'Glucose',
            DateTime(2026, 6, 14),
            5,
            'mmol/L',
            rangeText: '3.9-5.5',
            reportId: reportId,
          ),
        ],
      );
      final point = (await fx.reportFacts('r')).results.single.current;
      expect(point.valueWithUnit, '90 mg/dL');
      expect(point.status, ResultStatus.normal);
    });
  });

  for (final range in ['< 100 (desirable)', '<100 desirable', '70 - 99.']) {
    test(
      'a high glucose shown in mmol/L stays high against "$range"',
      () async {
        final si = await ExplanationsFixture.create(system: UnitSystem.si);
        addTearDown(si.close);
        await si.report(
          'r',
          DateTime(2026, 6, 14),
          (reportId) => [
            si.labObservation(
              'Glucose',
              DateTime(2026, 6, 14),
              130,
              'mg/dL',
              rangeText: range,
              reportId: reportId,
            ),
          ],
        );
        final point = (await si.reportFacts('r')).results.single.current;
        expect(point.unit, 'mmol/L');
        expect(point.status, ResultStatus.high);
      },
    );
  }

  group('a visit never calls labs steady', () {
    final start = DateTime(2026, 4, 1);
    final end = DateTime(2026, 4, 30);

    test('while a recent out-of-range result waits for its retest', () async {
      await fx.labResult(
        'TSH',
        DateTime(2026, 3, 10),
        9,
        'uIU/mL',
        low: 0.4,
        high: 4,
      );
      expect(
        await visit(start, end),
        contains('An out-of-range lab result needs no retest yet.'),
      );
    });

    test('when an out-of-range result was retested after the period', () async {
      for (final (month, value) in [(4, 180.0), (6, 190.0)]) {
        await fx.labResult(
          'LDL',
          DateTime(2026, month, 10),
          value,
          'mg/dL',
          high: 100,
        );
      }
      expect(
        await visit(start, end),
        contains('An out-of-range lab result was retested after this period.'),
      );
    });

    test('when a result has no range to compare with', () async {
      await fx.labResult('Zinc Foo', DateTime(2026, 4, 10), 2, 'mg/dL');
      expect(
        await visit(start, end),
        contains('Some lab results have no range to compare with.'),
      );
    });

    test('when the only result is from before the period', () async {
      await fx.labResult(
        'TSH',
        DateTime(2023, 4, 10),
        2,
        'uIU/mL',
        low: 0.4,
        high: 4,
      );
      expect(
        await visit(start, end),
        contains('No lab changes in this period.'),
      );
    });

    test('but does when every result in the period is in range', () async {
      await fx.labResult(
        'TSH',
        DateTime(2026, 4, 10),
        2,
        'uIU/mL',
        low: 0.4,
        high: 4,
      );
      expect(await visit(start, end), contains('stayed steady'));
    });
  });

  group('a critical reading is raised', () {
    final start = DateTime(2026, 1, 1);
    final end = DateTime(2026, 4, 30);

    test('without asking for a recheck that already happened', () async {
      Future<void> save(DateTime date, double value) => fx.labResult(
        'Potassium',
        date,
        value,
        'mmol/L',
        low: 3.5,
        high: 5.1,
        loinc: potassium,
      );
      await save(DateTime(2026, 3, 1), 7);
      await save(DateTime(2026, 6, 1), 4.2);
      final text = await visit(start, end);
      expect(text, contains('Urgent review needed for'));
      expect(text, contains('do I need urgent follow-up'));
      expect(text, isNot(contains('recheck')));
    });

    test('next to a normal urine test that shares its name', () async {
      for (final month in [3, 4]) {
        await fx.labResult(
          'Potassium',
          DateTime(2026, month),
          30.0 + month,
          'mmol/L',
          low: 20,
          high: 125,
          loinc: '2828-2',
        );
      }
      await fx.labResult(
        'Potassium',
        DateTime(2026, 4),
        7,
        'mmol/L',
        low: 3.5,
        high: 5.1,
        loinc: potassium,
      );
      expect(await visit(start, end), contains('Urgent review needed for'));
    });
  });

  test('a severe vitamin D result is named before minor results', () async {
    Future<void> save(
      String reportId,
      DateTime day,
      List<(String, String, double, String, double, double)> rows,
    ) => fx.report(
      reportId,
      day,
      (id) => [
        for (final (name, loinc, value, unit, low, high) in rows)
          fx.labObservation(
            name,
            day,
            value,
            unit,
            low: low,
            high: high,
            loinc: loinc,
            reportId: id,
          ),
      ],
    );
    final june = DateTime(2026, 6, 14);
    final december = DateTime(2026, 12, 14);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final layers = <NarrativeStrings>[
      const EnglishNarrativeStrings(),
      L10nNarrativeStrings(l10n),
    ];
    void expectVitaminDFirst(String text) {
      expect(text.toLowerCase(), contains('vitamin'));
      expect(
        text.toLowerCase().indexOf('vitamin'),
        lessThan(
          text.toLowerCase().indexOf(
            RegExp('blood cell|rdw|electrolyte|calcium|thyroid|tsh'),
          ),
        ),
        reason: text,
      );
    }

    await save('june', june, [
      ('RDW', '788-0', 29.5, '%', 11.5, 14.5),
      ('MCV', '787-2', 103, 'fL', 80, 100),
      ('Calcium', '17861-6', 10.6, 'mg/dL', 8.5, 10.4),
      ('TSH', '3016-3', 4.6, 'uIU/mL', 0.4, 4.2),
      ('Vitamin D', '1989-3', 6, 'ng/mL', 30, 100),
    ]);
    final visit = await fx.visit(june, june);
    for (final strings in layers) {
      final report = generateReportStructured(
        await fx.reportFacts('june'),
        strings: strings,
      );
      expectVitaminDFirst(report.summary);
      expectVitaminDFirst(report.highlights.join(' '));

      final prep = buildVisitNarrative(visit, today: june, strings: strings);
      expectVitaminDFirst(prep.summary);
      expectVitaminDFirst(prep.questions.map((q) => q.text).join(' '));
    }

    await save('december', december, [
      ('RDW', '788-0', 13, '%', 11.5, 14.5),
      ('MCV', '787-2', 90, 'fL', 80, 100),
      ('Calcium', '17861-6', 9.3, 'mg/dL', 8.5, 10.4),
      ('TSH', '3016-3', 2, 'uIU/mL', 0.4, 4.2),
      ('Vitamin D', '1989-3', 45, 'ng/mL', 30, 100),
    ]);
    for (final strings in layers) {
      final report = generateReportStructured(
        await fx.reportFacts('december'),
        strings: strings,
      );
      expect(
        report.highlights.single,
        allOf(
          startsWith('Vitamin D (45 ng/mL), '),
          endsWith(', and 2 more returned to normal.'),
          isNot(contains('red cell')),
        ),
      );
      expect(report.improvedCount, 5);
    }

    final march = DateTime(2027, 3, 14);
    await save('march', march, [
      ('MCV', '787-2', 103, 'fL', 80, 100),
      ('Calcium', '17861-6', 10.6, 'mg/dL', 8.5, 10.4),
      ('TSH', '3016-3', 4.6, 'uIU/mL', 0.4, 4.2),
      ('Vitamin D', '1989-3', 6, 'ng/mL', 30, 100),
      ('Ferritin', '2276-4', 14, 'ng/mL', 15, 150),
    ]);
    final shortened = buildVisitNarrative(
      await fx.visit(march, march),
      today: march,
    );
    expect(shortened.summary, startsWith('Vitamin levels, '));
    expect(shortened.summary, contains('other areas'));
  });

  test('a report names every non-urgent note and unranged result', () async {
    final day = DateTime(2026, 6, 14);
    await fx.labResult('TSH', DateTime(2026), 9, 'uIU/mL', low: 0.4, high: 4);
    await fx.report('r', day, (reportId) {
      FhirObservation lab(
        String name,
        double value,
        String unit, [
        double? low,
        double? high,
      ]) => fx.labObservation(
        name,
        day,
        value,
        unit,
        low: low,
        high: high,
        reportId: reportId,
      );
      return [
        lab('Creatinine', 0.4, 'mg/dL', 0.6, 1.2),
        lab('HDL Cholesterol', 70, 'mg/dL', 40, 60),
        lab('ALT', 3, 'U/L', 7, 56),
        lab('TSH', 2, 'uIU/mL', 0.4, 4),
        lab('Zinc Foo', 2, 'mg/dL'),
      ];
    });
    final text = generateReportNarrative(await fx.reportFacts('r'));
    expect(text, contains('Creatinine is below range'));
    expect(text, contains('HDL cholesterol is above range'));
    expect(text, contains('ALT is slightly below range'));
    expect(text, contains('1 result lacked a range.'));
  });

  for (final (names, specimen) in [
    (['ALT', 'Bilirubin'], Specimen.blood),
    (['Urine Glucose', 'Urine Ketones'], Specimen.urine),
  ]) {
    test('grouped critical text results $names are called critical', () async {
      final day = DateTime(2026, 6, 14);
      await fx.report(
        'r',
        day,
        (reportId) => [
          for (final name in names)
            FhirObservation(
              id: name,
              patientId: ExplanationsFixture.profileId,
              reportId: reportId,
              specimen: specimen,
              code: FhirCodeableConcept(text: name),
              effectiveDateTime: day,
              valueString: 'Positive',
              interpretation: ObservationInterpretation.criticalHigh,
              provenance: ExplanationsFixture.lab,
            ),
        ],
      );
      final text = generateReportNarrative(await fx.reportFacts('r'));
      final highlights = text.split('HIGHLIGHTS:').last.trim();
      expect(highlights.split('\n'), hasLength(1));
      expect(highlights, contains('critical'));
    });
  }

  test(
    'a range the lab labelled "Normal:" is not called normal twice',
    () async {
      final day = DateTime(2026, 6, 14);
      await fx.report(
        'r',
        day,
        (reportId) => [
          fx.labObservation(
            'Glucose',
            day,
            130,
            'mg/dL',
            rangeText: 'Normal: 70-99',
            interpretation: ObservationInterpretation.high,
            reportId: reportId,
          ),
        ],
      );
      final text = generateReportNarrative(await fx.reportFacts('r'));
      expect(text, contains('(normal 70'));
    },
  );

  test('a PDF prints powers of ten its font has no glyph for', () {
    expect(PdfStyle.safe('150 \u00d710\u2079/L'), '150 \u00d710^9/L');
    expect(PdfStyle.safe('10\u00b9\u2070/L'), '10^10/L');
  });
}
