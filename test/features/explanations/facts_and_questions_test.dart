import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';

import 'explanations_fixture.dart';

Future<MedlinePlusIndex> _loadMedlinePlusIndex() async {
  final bytes = File('assets/medlineplus/lab_tests.json.gz').readAsBytesSync();
  final repo = AssetLabTestKnowledgeRepository.parseGzip(
    Uint8List.fromList(bytes),
  );
  return MedlinePlusIndex.fromRepository(repo);
}

void main() {
  late ExplanationsFixture fx;
  late MedlinePlusIndex mpIndex;

  setUpAll(() async {
    mpIndex = await _loadMedlinePlusIndex();
  });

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
    final narr = generateReportStructured(facts);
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
    final narr = generateVisitStructured(facts, today: DateTime(2026, 11, 20));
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
      final narr = generateVisitStructured(
        facts,
        today: DateTime(2026, 11, 14),
      );
      expect(narr.hasSalientHomeChange, isFalse);
    },
  );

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

  group('Exhaustive state-space property invariants', () {
    int wc(String s) =>
        s.trim().isEmpty ? 0 : s.trim().split(RegExp(r'\s+')).length;

    String stem3(String text) => text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(3)
        .join(' ');

    test('all 2^6 report signal masks satisfy consistency, EN/ARB parity, and caps', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      const en = EnglishNarrativeStrings();
      final arb = L10nNarrativeStrings(l10n);
      final drawDate = DateTime(2026, 12, 1);
      final prevDate = DateTime(2026, 6, 10);

      for (var mask = 0; mask < 64; mask++) {
        final hasCrit = (mask & 1) != 0;
        final hasOut = (mask & 2) != 0;
        final hasNonAct = (mask & 4) != 0;
        final hasImp = (mask & 8) != 0;
        final hasShift = (mask & 16) != 0;
        final hasUnk = (mask & 32) != 0;

        final results = <ReportResultFact>[
          if (hasCrit)
            ReportResultFact(
              test: 'Potassium',
              canonicalCode: '2823-3',
              current: ResultPoint(
                valueText: '6.5',
                value: 6.5,
                unit: 'mmol/L',
                range: '3.5-5.1',
                date: drawDate,
                status: ResultStatus.high,
              ),
            ),
          if (hasOut)
            ReportResultFact(
              test: 'ALT',
              canonicalCode: '1742-6',
              current: ResultPoint(
                valueText: '72',
                value: 72,
                unit: 'U/L',
                range: '7-55',
                date: drawDate,
                status: ResultStatus.high,
              ),
            ),
          if (hasNonAct)
            ReportResultFact(
              test: 'HDL Cholesterol',
              canonicalCode: '2085-9',
              current: ResultPoint(
                valueText: '78',
                value: 78,
                unit: 'mg/dL',
                range: '40-60',
                date: drawDate,
                status: ResultStatus.high,
              ),
            ),
          if (hasImp)
            ReportResultFact(
              test: 'LDL Cholesterol',
              canonicalCode: '13457-7',
              current: ResultPoint(
                valueText: '90',
                value: 90,
                unit: 'mg/dL',
                range: '<100',
                date: drawDate,
                status: ResultStatus.normal,
              ),
              previous: ResultPoint(
                valueText: '145',
                value: 145,
                unit: 'mg/dL',
                date: prevDate,
                status: ResultStatus.high,
              ),
            ),
          if (hasShift)
            ReportResultFact(
              test: 'Hemoglobin A1c',
              canonicalCode: '4548-4',
              current: ResultPoint(
                valueText: '5.55',
                value: 5.55,
                unit: '%',
                range: '4.0-5.6',
                date: drawDate,
                status: ResultStatus.normal,
              ),
              previous: ResultPoint(
                valueText: '4.7',
                value: 4.7,
                unit: '%',
                date: prevDate,
                status: ResultStatus.normal,
              ),
            ),
          if (hasUnk)
            ReportResultFact(
              test: 'Custom Marker',
              canonicalCode: 'custom:marker',
              current: ResultPoint(
                valueText: '12',
                value: 12,
                unit: 'U/L',
                date: drawDate,
                status: ResultStatus.unknown,
              ),
            ),
        ];
        final facts = ReportFacts(
          title: 'Panel',
          date: drawDate,
          results: results,
        );
        final enRes = generateReportStructured(
          facts,
          mpIndex: mpIndex,
          strings: en,
        );
        final arbRes = generateReportStructured(
          facts,
          mpIndex: mpIndex,
          strings: arb,
        );

        expect(arbRes.summary, enRes.summary, reason: 'mask=$mask summary');
        expect(
          arbRes.highlights,
          enRes.highlights,
          reason: 'mask=$mask highlights',
        );
        expect(enRes.summary.trim(), isNotEmpty, reason: 'mask=$mask');
        expect(enRes.highlights.length, lessThanOrEqualTo(6));
        for (final h in enRes.highlights) {
          expect(h.trim(), isNotEmpty);
          expect(h, isNot(contains('%%')));
          expect(wc(h), lessThanOrEqualTo(36), reason: 'mask=$mask: $h');
        }
        if (hasCrit) {
          expect(enRes.summaryKind, ReportSummaryKind.critical);
        } else if (hasOut) {
          expect(enRes.summaryKind, ReportSummaryKind.outside);
        } else if (hasShift && !hasUnk && !hasNonAct) {
          expect(
            enRes.summaryKind,
            ReportSummaryKind.notableShift,
            reason: 'mask=$mask notable shift must not be buried',
          );
        }
        if (!hasCrit &&
            !hasOut &&
            !hasNonAct &&
            !hasImp &&
            !hasShift &&
            !hasUnk) {
          expect(enRes.summaryKind, ReportSummaryKind.empty);
        }
      }
    });

    test('all 2^7 visit signal masks satisfy consistency, EN/ARB parity, stem hygiene, and caps', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      const en = EnglishNarrativeStrings();
      final arb = L10nNarrativeStrings(l10n);
      final start = DateTime(2026, 6, 15);
      final end = DateTime(2026, 12, 15);
      final today = end;

      for (var mask = 0; mask < 128; mask++) {
        final hasCrit = (mask & 1) != 0;
        final hasShift = (mask & 2) != 0;
        final hasUnret = (mask & 4) != 0;
        final hasA1c = (mask & 8) != 0;
        final hasTrend = (mask & 16) != 0;
        final hasHome = (mask & 32) != 0;
        final hasGap = (mask & 64) != 0;

        final labCount =
            (hasCrit ? 1 : 0) +
            (hasShift ? 1 : 0) +
            (hasUnret ? 1 : 0) +
            (hasA1c ? 1 : 0) +
            (hasTrend ? 1 : 0);

        final facts = VisitFacts(
          start: start,
          end: end,
          totalLabCount: labCount,
          changes: [
            if (hasCrit)
              VisitTestChange(
                test: 'Potassium',
                canonicalCode: '2823-3',
                previous: ResultPoint(
                  valueText: '4.2',
                  value: 4.2,
                  unit: 'mmol/L',
                  date: DateTime(2026, 6, 15),
                  status: ResultStatus.normal,
                ),
                latest: ResultPoint(
                  valueText: '6.5',
                  value: 6.5,
                  unit: 'mmol/L',
                  range: '3.5-5.1',
                  date: DateTime(2026, 12, 1),
                  status: ResultStatus.high,
                ),
                change: const ResultChange(
                  direction: ChangeDirection.up,
                  amount: '2.3',
                ),
              ),
            if (hasShift)
              VisitTestChange(
                test: 'Hemoglobin',
                canonicalCode: '718-7',
                previous: ResultPoint(
                  valueText: '12.6',
                  value: 12.6,
                  unit: 'g/dL',
                  date: DateTime(2026, 6, 15),
                  status: ResultStatus.normal,
                ),
                latest: ResultPoint(
                  valueText: '10.4',
                  value: 10.4,
                  unit: 'g/dL',
                  range: '12-16',
                  date: DateTime(2026, 12, 1),
                  status: ResultStatus.low,
                ),
                change: const ResultChange(
                  direction: ChangeDirection.down,
                  amount: '2.2',
                ),
              ),
          ],
          unretested: [
            if (hasUnret)
              UnretestedResult(
                test: 'Ferritin',
                canonicalCode: '2276-4',
                latest: ResultPoint(
                  valueText: '8',
                  value: 8,
                  unit: 'ng/mL',
                  range: '15-150',
                  date: DateTime(2026, 7, 1),
                  status: ResultStatus.low,
                ),
              ),
          ],
          hba1c: hasA1c
              ? Hba1cFact(
                  percent: '7.4',
                  date: DateTime(2026, 12, 1),
                  estimatedAverageGlucose: '166',
                  homeAverageGlucose: '196',
                  glucoseUnit: 'mg/dL',
                  exceedsMargin: true,
                )
              : null,
          inRangeTrends: [
            if (hasTrend)
              VisitInRangeTrend(
                test: 'TSH',
                canonicalCode: '3016-3',
                direction: ChangeDirection.up,
                unit: 'uIU/mL',
                range: '0.4-4.0',
                points: [
                  ResultPoint(
                    valueText: '1.2',
                    value: 1.2,
                    unit: 'uIU/mL',
                    date: DateTime(2026, 1, 1),
                    status: ResultStatus.normal,
                  ),
                  ResultPoint(
                    valueText: '2.4',
                    value: 2.4,
                    unit: 'uIU/mL',
                    date: DateTime(2026, 6, 15),
                    status: ResultStatus.normal,
                  ),
                  ResultPoint(
                    valueText: '3.8',
                    value: 3.8,
                    unit: 'uIU/mL',
                    date: DateTime(2026, 12, 1),
                    status: ResultStatus.normal,
                  ),
                ],
              ),
          ],
          homeChanges: [
            if (hasHome)
              HomeMetricChange(
                metricId: 'resting_heart_rate',
                metric: 'Resting heart rate',
                previousAverage: '64',
                currentAverage: '78',
                unit: 'bpm',
                previousStart: DateTime(2026, 1, 1),
                previousEnd: DateTime(2026, 6, 14),
                currentStart: start,
                currentEnd: end,
              ),
          ],
          gaps: [
            if (hasGap)
              const TrackingGapFact(
                metricId: 'body_weight',
                metric: 'Weight',
                lastReading: '10 Aug 2026',
              ),
          ],
        );

        final enRes = generateVisitStructured(
          facts,
          mpIndex: mpIndex,
          strings: en,
          today: today,
        );
        final arbRes = generateVisitStructured(
          facts,
          mpIndex: mpIndex,
          strings: arb,
          today: today,
        );

        expect(arbRes.summary, enRes.summary, reason: 'mask=$mask summary');
        expect(
          [for (final q in arbRes.questions) q.text],
          [for (final q in enRes.questions) q.text],
          reason: 'mask=$mask questions',
        );
        expect(enRes.questions.length, inInclusiveRange(1, 4));
        final ids = <String>{};
        String? prev;
        for (final q in enRes.questions) {
          expect(ids.add(q.id), isTrue, reason: 'mask=$mask dup id ${q.id}');
          expect(q.text.endsWith('?'), isTrue, reason: 'mask=$mask: ${q.text}');
          expect(q.text, isNot(contains('??')));
          expect(q.text, isNot(contains('?.')));
          final s = stem3(q.text);
          if (prev != null && q.kind != VisitQuestionKind.mixedOverflow) {
            expect(
              s,
              isNot(equals(prev)),
              reason: 'mask=$mask stem repeat: $s',
            );
          }
          prev = s;
        }
        if (hasCrit) {
          expect(enRes.summaryKind, VisitSummaryKind.critical);
        }
        if (!hasCrit &&
            !hasShift &&
            !hasUnret &&
            !hasA1c &&
            !hasTrend &&
            !hasHome) {
          expect(enRes.summary, isNot(contains('lab results stayed steady')));
        }
      }
    });
  });
}
