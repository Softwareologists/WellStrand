import 'package:phr/core/normalization/reference_range_reader.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/health_sync/health_record_mapper.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/normalization/clinical_metadata.dart';
import 'package:phr/core/normalization/status_interpretation.dart';
import 'package:phr/core/normalization/unit_parser.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/domain/home_readings.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';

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

    expect(await questions(start, end, DateTime(2026, 1, 1 + 90)), [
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
          periodLabCount: labCount,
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

  group('Clinical safety blind-spot E2E scenarios', () {
    test('single critical lab with null or mislabeled normal status is never dropped in Visit Prep', () async {
      await fx.repo.saveStandaloneObservation(
        FhirObservation(
          id: 'k-null',
          patientId: ExplanationsFixture.profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2823-3')],
            text: 'Potassium',
          ),
          effectiveDateTime: DateTime(2026, 11, 10),
          valueQuantity: const FhirQuantity(value: 6.8, unit: 'mmol/L'),
          provenance: ExplanationsFixture.lab,
        ),
      );
      await fx.repo.saveStandaloneObservation(
        FhirObservation(
          id: 'na-normal',
          patientId: ExplanationsFixture.profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2951-2')],
            text: 'Sodium',
          ),
          effectiveDateTime: DateTime(2026, 11, 11),
          valueQuantity: const FhirQuantity(value: 112, unit: 'mmol/L'),
          interpretation: ObservationInterpretation.normal,
          provenance: ExplanationsFixture.lab,
        ),
      );

      final facts = await fx.visit(
        DateTime(2026, 10, 1),
        DateTime(2026, 11, 20),
      );
      final narr = generateVisitStructured(
        facts,
        mpIndex: mpIndex,
        today: DateTime(2026, 11, 20),
      );
      expect(narr.summaryKind, VisitSummaryKind.critical);
      expect(
        facts.unretested.map((u) => u.canonicalCode),
        containsAll(['2823-3', '2951-2']),
      );
    });

    test('censored valueStrings preserve unit/range, trigger critical triage, and stay non-numeric', () async {
      await fx.report(
        'censored',
        DateTime(2026, 11, 12),
        (id) => [
          FhirObservation(
            id: 'c-egfr',
            patientId: ExplanationsFixture.profileId,
            reportId: id,
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '33914-3')],
              text: 'eGFR',
            ),
            effectiveDateTime: DateTime(2026, 11, 12),
            valueString: '<15',
            referenceRange: const [
              FhirReferenceRange(text: '>=60 mL/min/1.73m2'),
            ],
            provenance: ExplanationsFixture.lab,
          ),
          FhirObservation(
            id: 'c-glu',
            patientId: ExplanationsFixture.profileId,
            reportId: id,
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
              text: 'Glucose',
            ),
            effectiveDateTime: DateTime(2026, 11, 12),
            valueString: '>500 mg/dL',
            referenceRange: const [FhirReferenceRange(text: '70-99 mg/dL')],
            provenance: ExplanationsFixture.lab,
          ),
          FhirObservation(
            id: 'c-tsh',
            patientId: ExplanationsFixture.profileId,
            reportId: id,
            code: const FhirCodeableConcept(
              coding: [FhirCoding(system: 'http://loinc.org', code: '3016-3')],
              text: 'TSH',
            ),
            effectiveDateTime: DateTime(2026, 11, 12),
            valueString: '<.01 uIU/mL',
            referenceRange: const [FhirReferenceRange(text: '0.4-4.0 uIU/mL')],
            provenance: ExplanationsFixture.lab,
          ),
        ],
      );

      final facts = await fx.reportFacts('censored');
      for (final r in facts.results) {
        expect(r.current.value, isNull);
        expect(r.current.isCensoredNumeric, isTrue);
        expect(r.current.unit, isNotEmpty);
        expect(r.current.range, isNotEmpty);
        expect(r.current.toJson()['range'], r.current.range);
      }
      final narr = generateReportStructured(facts, mpIndex: mpIndex);
      expect(narr.summaryKind, ReportSummaryKind.critical);
    });

    test('Creatinine Clearance low is actionable while serum creatinine low is benign', () {
      expect(
        classifyResultTriageDetail(
          const TriageInput(
            status: 'low',
            value: '45',
            unit: 'mL/min',
            canonicalCode: '2164-2',
            name: 'Creatinine Clearance',
          ),
        ).tier,
        TriageTier.actionable,
      );
      expect(
        classifyResultTriageDetail(
          const TriageInput(
            status: 'low',
            value: '45',
            unit: 'mL/min',
            canonicalCode: '35591-7',
            name: 'Creatinine Clearance',
          ),
        ).tier,
        TriageTier.actionable,
      );
      expect(
        classifyResultTriageDetail(
          const TriageInput(
            status: 'low',
            value: '0.4',
            unit: 'mg/dL',
            canonicalCode: '2160-0',
            name: 'Creatinine',
          ),
        ).tier,
        TriageTier.nonActionableSide,
      );
    });

    test('unit disambiguation, unknown range unit fail-closed, and unparseable multi-band panic bounds', () {
      expect(UnitParser.canonicalize('G/L'), '10*9/L');
      expect(UnitParser.canonicalize('g/L'), 'g/L');
      expect(
        ClinicalMetadataRegistry.convertValue(
          value: 0.42,
          fromUnit: '1',
          toUnit: '%',
          code: '4544-3',
        ).value,
        closeTo(42.0, 1e-6),
      );
      expect(
        ClinicalMetadataRegistry.convertValue(
          value: 5.5,
          fromUnit: 'Ratio',
          toUnit: '',
          code: '6301-6',
        ).compatible,
        isTrue,
      );
      expect(
        compareValueToRange(
          '7500',
          '4.0-11.0 bogus/uL',
          unit: '/uL',
          code: '6690-2',
        ),
        isNull,
      );
      expect(
        isValueInRange(
          '7500',
          '4.0-11.0 bogus/uL',
          unit: '/uL',
          code: '6690-2',
        ),
        isNull,
      );
      expect(
        classifyResultTriageDetail(
          const TriageInput(
            status: 'normal',
            value: '5.5',
            unit: 'g/dL',
            rangeText: 'Male: 13-17; Female: 12-16',
            canonicalCode: '718-7',
            name: 'Hemoglobin',
          ),
        ).tier,
        TriageTier.critical,
      );
    });

    test('low-to-high flip is newlyAbnormal, qualitative 1+ to 3+ is persistent, and Borderline stays non-status in PDF parsing', () {
      final flip = normalizeReportResult(
        ReportResultFact(
          test: 'Potassium',
          canonicalCode: '2823-3',
          previous: ResultPoint(
            valueText: '2.9',
            value: 2.9,
            unit: 'mmol/L',
            date: DateTime(2026, 6, 1),
            status: ResultStatus.low,
          ),
          current: ResultPoint(
            valueText: '5.8',
            value: 5.8,
            unit: 'mmol/L',
            range: '3.5-5.1',
            date: DateTime(2026, 11, 1),
            status: ResultStatus.high,
          ),
        ),
        mpIndex: mpIndex,
      );
      expect(flip.trajectory, TrajectoryKind.newlyAbnormal);

      final qualShift = normalizeReportResult(
        ReportResultFact(
          test: 'Urine Protein',
          canonicalCode: '5804-0',
          previous: ResultPoint(
            valueText: '1+',
            unit: '',
            date: DateTime(2026, 6, 1),
            status: ResultStatus.abnormal,
          ),
          current: ResultPoint(
            valueText: '3+',
            unit: '',
            date: DateTime(2026, 11, 1),
            status: ResultStatus.abnormal,
          ),
        ),
        mpIndex: mpIndex,
      );
      expect(qualShift.trajectory, TrajectoryKind.persistent);

      expect(
        interpretStatus(value: 'borderline'),
        ObservationInterpretation.abnormal,
      );
      expect(
        interpretStatus(value: 'indeterminate'),
        ObservationInterpretation.abnormal,
      );
      expect(
        interpretStatus(value: 'equivocal'),
        ObservationInterpretation.abnormal,
      );
      expect(ReportTextUtils.isStatusText('Borderline'), isFalse);

      // Mixed qualitative urine + numeric abnormal cluster never yields "My a small amount".
      final parts = const EnglishNarrativeStrings().visitMultiShiftParts(
        const ObservationCluster(
          severity: Severity.outside,
          causeId: CauseId.urinaryFindings,
          abnormalBucket: [
            NormalizedObservation(
              name: 'Urine Blood',
              canonicalCode: '5794-3',
              panel: 'Urinalysis',
              value: 'Small',
              unit: '',
              rangeText: 'Negative',
              severity: Severity.outside,
              direction: Direction.abnormal,
              candidateCauses: [CauseId.urinaryFindings],
              primaryCause: CauseId.urinaryFindings,
              isQualitative: true,
              urineAnalyteKind: UrineAnalyteKind.blood,
              qualitativeGrade: QualitativeGradeKind.small,
            ),
            NormalizedObservation(
              name: 'Custom Urine Marker',
              canonicalCode: 'custom:urine:marker',
              panel: 'Urinalysis',
              value: '12',
              unit: '/hpf',
              rangeText: '0-5',
              severity: Severity.outside,
              direction: Direction.abnormal,
              candidateCauses: [CauseId.urinaryFindings],
              primaryCause: CauseId.urinaryFindings,
            ),
          ],
        ),
        0,
        compact: false,
      );
      expect(parts.body.toLowerCase(), isNot(contains('my a small amount')));
    });

    test('same-day lab dedup, empty prev.unit guard, and constant formatted trend/home suppression', () async {
      await fx.labResult(
        'TSH',
        DateTime(2026, 1, 10, 8),
        1.2,
        'uIU/mL',
        low: 0.4,
        high: 4.0,
      );
      await fx.labResult(
        'TSH',
        DateTime(2026, 6, 10, 8),
        2.4,
        'uIU/mL',
        low: 0.4,
        high: 4.0,
      );
      await fx.labResult(
        'TSH',
        DateTime(2026, 6, 10, 10),
        2.6,
        'uIU/mL',
        low: 0.4,
        high: 4.0,
      );
      await fx.labResult(
        'Fasting Glucose',
        DateTime(2026, 1, 10),
        90.1,
        'mg/dL',
        low: 70,
        high: 99,
      );
      await fx.labResult(
        'Fasting Glucose',
        DateTime(2026, 6, 10),
        90.2,
        'mg/dL',
        low: 70,
        high: 99,
      );
      await fx.labResult(
        'Fasting Glucose',
        DateTime(2026, 11, 10),
        90.3,
        'mg/dL',
        low: 70,
        high: 99,
      );
      for (var day = 1; day <= 7; day++) {
        await fx.home(
          'blood_pressure_systolic',
          DateTime(2026, 11, day, 8),
          140.1,
        );
        await fx.home(
          'blood_pressure_systolic',
          DateTime(2026, 11, day + 7, 8),
          140.2,
        );
      }

      final facts = await fx.visit(
        DateTime(2026, 11, 8),
        DateTime(2026, 11, 14),
      );
      final gluTrends = facts.inRangeTrends.where(
        (t) => t.canonicalCode == '2345-7',
      );
      expect(gluTrends, isEmpty);
      expect(
        facts.homeChanges.where((h) => h.metricId == 'blood_pressure_systolic'),
        isEmpty,
      );

      final ctx = (await fx.builder.insights.labChangeContext(
        profileId: ExplanationsFixture.profileId,
        canonicalCode: '3016-3',
      ) as Success<LabChangeContext?>).value!;
      expect(readingValue(ctx.previous), closeTo(1.2, 1e-6));
      expect(readingValue(ctx.latest), closeTo(2.6, 1e-6));

      final emptyPrev = normalizeReportResult(
        ReportResultFact(
          test: 'Glucose',
          canonicalCode: '2345-7',
          previous: ResultPoint(
            valueText: '5.5',
            value: 5.5,
            unit: '',
            date: DateTime(2026, 6, 1),
            status: ResultStatus.unknown,
          ),
          current: ResultPoint(
            valueText: '110',
            value: 110,
            unit: 'mg/dL',
            range: '70-99 mg/dL',
            date: DateTime(2026, 11, 1),
            status: ResultStatus.high,
          ),
        ),
        mpIndex: mpIndex,
      );
      expect(emptyPrev.previousUnit, isEmpty);
      expect(emptyPrev.unitCompatible, isTrue);

      final inrPrev = normalizeReportResult(
        ReportResultFact(
          test: 'INR',
          canonicalCode: '6301-6',
          previous: ResultPoint(
            valueText: '2.0',
            value: 2.0,
            unit: '',
            date: DateTime(2026, 6, 1),
            status: ResultStatus.normal,
          ),
          current: ResultPoint(
            valueText: '5.5',
            value: 5.5,
            unit: 'Ratio',
            date: DateTime(2026, 11, 1),
            status: ResultStatus.criticalHigh,
          ),
        ),
        mpIndex: mpIndex,
      );
      expect(inrPrev.previousUnit, 'Ratio');
    });

    test(
      'truthful summaries, EN/ARB formatting parity, and grammar regressions',
      () async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        const en = EnglishNarrativeStrings();
        final arb = L10nNarrativeStrings(l10n);
        final start = DateTime(2026, 6, 1);
        final end = DateTime(2026, 12, 1);

        expect(
          arb.visitQuietSummary(labState: VisitLabState.none),
          'No lab changes in this period.',
        );
        expect(
          en.visitQuietSummary(labState: VisitLabState.none),
          'No lab changes in this period.',
        );
        ReportFacts potassium(double from, double to) => ReportFacts(
          title: 'Panel',
          date: end,
          results: [
            ReportResultFact(
              test: 'Potassium',
              canonicalCode: '2823-3',
              previous: ResultPoint(
                valueText: '$from',
                value: from,
                unit: 'mmol/L',
                date: start,
                status: from < 4 ? ResultStatus.low : ResultStatus.high,
              ),
              current: ResultPoint(
                valueText: '$to',
                value: to,
                unit: 'mmol/L',
                range: '3.5-5.1',
                date: end,
                status: ResultStatus.high,
              ),
              change: ResultChange(
                direction: ChangeDirection.up,
                amount: (to - from).toStringAsFixed(1),
              ),
            ),
          ],
        );
        const otherLabs = [
          SummaryArea(
            causeId: CauseId.otherClinical,
            key: SummaryAreaKey.otherClinical,
          ),
        ];
        const repeatedOtherLabs = [
          SummaryArea(
            causeId: CauseId.otherClinical,
            key: SummaryAreaKey.otherClinical,
            isOtherPrefix: true,
          ),
        ];
        for (final NarrativeStrings strings in [en, arb]) {
          String bullet(double from, double to) => generateReportStructured(
            potassium(from, to),
            strings: strings,
          ).highlights.first;
          expect(bullet(3.1, 5.5), contains('rose above range'));
          expect(bullet(5.3, 5.6), contains('rose further above range'));

          expect(
            strings.visitShiftsAndUnretestedSummary(
              otherLabs,
              repeatedOtherLabs,
              false,
            ),
            'Other lab results shifted outside range; '
            'earlier lab results still need follow-up.',
          );
          expect(
            strings.visitShiftsAndUnretestedSummary(
              otherLabs,
              repeatedOtherLabs,
              true,
            ),
            'Other lab results, and other areas need review at this visit.',
          );
          expect(
            strings.visitUnretestedOnlySummary(otherLabs, false),
            startsWith('Earlier lab results were outside range'),
          );
        }
        const weight = [
          NlgHomeMetricChange(
            metric: 'Weight',
            metricKind: HomeMetricKind.weight,
          ),
        ];
        for (final state in VisitLabState.values) {
          expect(
            arb.visitQuietSummary(labState: state),
            en.visitQuietSummary(labState: state),
          );
          expect(
            arb.visitHomesOnlySummary(weight, labState: state),
            en.visitHomesOnlySummary(weight, labState: state),
          );
          expect(
            arb.visitTrendsOnlySummary(const [
              InRangeTrend(test: 'TSH'),
            ], labState: state),
            en.visitTrendsOnlySummary(const [
              InRangeTrend(test: 'TSH'),
            ], labState: state),
          );
        }
        expect(
          en.visitHomesOnlySummary(weight, labState: VisitLabState.none),
          contains('No lab results in this period'),
        );

        expect(
          arb.visitBetweenVisitsQuestion(const [
            BetweenVisitMetric(
              metric: 'Resting heart rate',
              metricKind: HomeMetricKind.restingHr,
              average: '68',
              unit: 'bpm',
            ),
          ], compact: true),
          'Between visits, how does my resting heart rate look?',
        );
        expect(
          en.visitBetweenVisitsQuestion(const [
            BetweenVisitMetric(
              metric: 'Resting heart rate',
              metricKind: HomeMetricKind.restingHr,
              average: '68',
              unit: 'bpm',
            ),
          ], compact: true),
          'Between visits, how does my resting heart rate look?',
        );
        expect(
          arb.visitBetweenVisitsQuestion(const [
            BetweenVisitMetric(
              metric: 'Daily steps',
              metricKind: HomeMetricKind.steps,
              average: '7500',
              unit: 'steps',
            ),
          ], compact: true),
          'Between visits, how do my daily steps look?',
        );
        expect(
          en.visitBetweenVisitsQuestion(const [
            BetweenVisitMetric(
              metric: 'Daily steps',
              metricKind: HomeMetricKind.steps,
              average: '7500',
              unit: 'steps',
            ),
          ], compact: true),
          'Between visits, how do my daily steps look?',
        );

        expect(
          formatParsedRangeLay(
            const ParsedRange(),
            fallbackText: 'normal 10-20 mg/dL',
          ),
          'normal 10-20 mg/dL',
        );
        expect(
          arb.visitHba1cOnlySummary(
            hasSalientHomeChange: true,
            homeChangeSummaryKind: HomeChangeSummaryKind.singleWeight,
          ),
          en.visitHba1cOnlySummary(
            hasSalientHomeChange: true,
            homeChangeSummaryKind: HomeChangeSummaryKind.singleWeight,
          ),
        );
        expect(
          en.visitHba1cOnlySummary(
            hasSalientHomeChange: true,
            homeChangeSummaryKind: HomeChangeSummaryKind.singleWeight,
          ),
          contains('a notable weight change'),
        );

        // Improving but still critically high never renders worsening wording.
        final improvingCrit = const NormalizedObservation(
          name: 'Potassium',
          canonicalCode: '2823-3',
          panel: 'Electrolytes',
          value: '6.2',
          unit: 'mmol/L',
          rangeText: '3.5-5.1',
          severity: Severity.critical,
          direction: Direction.high,
          candidateCauses: [CauseId.electrolyteFluid],
          primaryCause: CauseId.electrolyteFluid,
          previousValue: '7.1',
          previousUnit: 'mmol/L',
          changeDirection: NlgChangeDirection.down,
          trajectory: TrajectoryKind.partialImprovement,
        );
        expect(selectReportCriticalVariant(improvingCrit), 'partialHigh');
        expect(
          arb.reportSingleObservation(improvingCrit, null, compact: false),
          en.reportSingleObservation(improvingCrit, null, compact: false),
        );
        expect(
          en.reportSingleObservation(improvingCrit, null, compact: false),
          contains('improved'),
        );

        // Notable shift + unknown result does not claim "All ... within range".
        final shiftPlusUnknown = generateReportStructured(
          ReportFacts(
            title: 'Panel',
            date: end,
            results: [
              ReportResultFact(
                test: 'Hemoglobin A1c',
                canonicalCode: '4548-4',
                previous: ResultPoint(
                  valueText: '4.7',
                  value: 4.7,
                  unit: '%',
                  date: start,
                  status: ResultStatus.normal,
                ),
                current: ResultPoint(
                  valueText: '5.55',
                  value: 5.55,
                  unit: '%',
                  range: '4.0-5.6',
                  date: end,
                  status: ResultStatus.normal,
                ),
              ),
              ReportResultFact(
                test: 'Custom Marker',
                canonicalCode: 'custom:marker',
                current: ResultPoint(
                  valueText: '12',
                  value: 12,
                  unit: 'U/L',
                  date: end,
                  status: ResultStatus.unknown,
                ),
              ),
            ],
          ),
          mpIndex: mpIndex,
          strings: arb,
        );
        expect(shiftPlusUnknown.summary, isNot(contains('All ')));
        expect(shiftPlusUnknown.summary, contains('lacked a range'));
        expect(
          shiftPlusUnknown.summaryKind,
          ReportSummaryKind.normalWithUnknown,
        );

        // Same-area critical + outside never claims "with another area outside range".
        final sameAreaCrit = generateReportStructured(
          ReportFacts(
            title: 'Panel',
            date: end,
            results: [
              ReportResultFact(
                test: 'Potassium',
                canonicalCode: '2823-3',
                current: ResultPoint(
                  valueText: '6.8',
                  value: 6.8,
                  unit: 'mmol/L',
                  range: '3.5-5.1',
                  date: end,
                  status: ResultStatus.criticalHigh,
                ),
              ),
              ReportResultFact(
                test: 'Sodium',
                canonicalCode: '2951-2',
                current: ResultPoint(
                  valueText: '148',
                  value: 148,
                  unit: 'mmol/L',
                  range: '135-145',
                  date: end,
                  status: ResultStatus.high,
                ),
              ),
            ],
          ),
          mpIndex: mpIndex,
          strings: arb,
        );
        expect(
          sameAreaCrit.summary,
          isNot(contains('another area outside range')),
        );
      },
    );

    test('migrated insights invariants: sleep overlap/midnight, 3-empty-day period boundary, and home glucose excludes lab glucose', () async {
      final registry = HealthDataTypeRegistry.standard();
      final mapper = const HealthRecordMapper();
      final sleepType = HealthDataTypeRegistry.standardTypes.firstWhere(
        (t) => t.id == 'sleep_duration',
      );
      final periodType = HealthDataTypeRegistry.standardTypes.firstWhere(
        (t) => t.id == 'menstrual_period',
      );

      // Overlapping sleep sessions count once.
      await fx.repo.saveStandaloneObservations([
        mapper.toObservation(
          profileId: ExplanationsFixture.profileId,
          platform: HealthPlatform.healthConnect,
          type: sleepType,
          record: HealthRecord(
            typeId: 'sleep_duration',
            platformRecordId: 'sl-1',
            time: DateTime(2026, 11, 9, 23),
            value: 480,
            unit: sleepType.unit,
          ),
        ),
        mapper.toObservation(
          profileId: ExplanationsFixture.profileId,
          platform: HealthPlatform.healthKit,
          type: sleepType,
          record: HealthRecord(
            typeId: 'sleep_duration',
            platformRecordId: 'sl-2',
            time: DateTime(2026, 11, 9, 23, 30),
            value: 420,
            unit: sleepType.unit,
          ),
        ),
      ]);
      // Period starts after 3 empty days, not 2.
      for (final day in [1, 5, 8]) {
        await fx.repo.saveStandaloneObservation(
          mapper.toObservation(
            profileId: ExplanationsFixture.profileId,
            platform: HealthPlatform.healthKit,
            type: periodType,
            record: HealthRecord(
              typeId: 'menstrual_period',
              platformRecordId: 'mp-$day',
              time: DateTime(2026, 11, day, 9),
              value: 1,
              unit: periodType.unit,
            ),
          ),
        );
      }
      final all = (await fx.repo.listObservationsForProfile(
        ExplanationsFixture.profileId,
      ) as Success<List<IndexedObservation>>).value;
      final home = HomeReadings.from(all, registry: registry);
      final sessions = home.mergedSessions(
        'sleep_duration',
        from: DateTime(2026, 11, 10),
        to: DateTime(2026, 11, 11),
      );
      expect(sessions, hasLength(1));
      expect(sessions.single.duration.inMinutes, 480);
      expect(
        home.periodStarts(before: DateTime(2026, 11, 20), withinDays: 45),
        [DateTime(2026, 11, 1), DateTime(2026, 11, 5)],
      );

      // Home glucose excludes lab glucose.
      for (var i = 1; i <= 14; i++) {
        await fx.home('blood_glucose', DateTime(2026, 11, 10 - i, 8), 112);
      }
      await fx.labResult(
        'Fasting Glucose',
        DateTime(2026, 10, 20),
        300,
        'mg/dL',
      );
      await fx.labResult('HbA1c', DateTime(2026, 11, 10), 6.4, '%');
      final a1c = (await fx.repo.getObservationsByCanonicalCode(
        profileId: ExplanationsFixture.profileId,
        canonicalCode: '4548-4',
      ) as Success<List<IndexedObservation>>).value.last;
      final cmp = (await fx.builder.insights.hba1cComparison(
        profileId: ExplanationsFixture.profileId,
        hba1c: a1c,
      ) as Success<HbA1cComparison?>).value!;
      expect(cmp.homeAverageMgDl, closeTo(112, 0.001));
      expect(cmp.homeDays, 14);
    });

    test(
      'opposite-status value past a panic limit is critical on its real side',
      () {
        expect(ReferenceRangeReader.limits('10-5 mg/dL').kind, RangeKind.none);
        final glucoseCrit = classifyResultTriageDetail(
          const TriageInput(
            status: 'low',
            value: '500',
            unit: 'mg/dL',
            canonicalCode: '2345-7',
            name: 'Glucose',
          ),
        );
        expect(glucoseCrit.tier, TriageTier.critical);
        expect(glucoseCrit.criticalSide, CriticalSide.high);
      },
    );
  });
}
