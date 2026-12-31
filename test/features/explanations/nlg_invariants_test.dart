import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_narrative_strings.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/cause_registry.dart';
import 'package:phr/features/explanations/domain/clinical_rules.dart';
import 'package:phr/features/explanations/domain/nlg_content_planner.dart';
import 'package:phr/features/explanations/domain/nlg_microplanner.dart';
import 'package:phr/features/explanations/domain/nlg_normalizer.dart';
import 'package:phr/features/explanations/domain/nlg_pipeline.dart';
import 'package:phr/features/explanations/domain/nlg_schema.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';

Future<MedlinePlusIndex> _loadMedlinePlusIndex() async {
  final bytes = File('assets/medlineplus/lab_tests.json.gz').readAsBytesSync();
  final repo = AssetLabTestKnowledgeRepository.parseGzip(
    Uint8List.fromList(bytes),
  );
  return MedlinePlusIndex.fromRepository(repo);
}

void main() {
  late MedlinePlusIndex mpIndex;

  setUpAll(() async {
    mpIndex = await _loadMedlinePlusIndex();
  });

  group('Stage 1 invariants', () {
    test('hba1c affine conversion round trip', () {
      final canon = toCanonicalValue(
        '4548-4',
        'hemoglobin a1c',
        42.0,
        'mmol/mol',
      );
      expect(canon.compatible, isTrue);
      expect(canon.value, closeTo(0.09148 * 42.0 + 2.152, 1e-4));
      final back = fromCanonicalValue(
        '4548-4',
        'hemoglobin a1c',
        canon.value,
        'mmol/mol',
      );
      expect(back.compatible, isTrue);
      expect(back.value, closeTo(42.0, 1e-4));

      final side = compareValueToRange(
        '6.5',
        '20-42 mmol/mol',
        unit: '%',
        code: '4548-4',
        nameLower: 'hemoglobin a1c',
      );
      expect(side, CriticalSide.high);

      final obs = normalizeObservation({
        'test': 'Hemoglobin A1c',
        'canonicalCode': '4548-4',
        'value': '38',
        'unit': 'mmol/mol',
        'range': '20-42',
        'status': 'normal',
        'previous': {'value': '5.5', 'unit': '%', 'status': 'unknown'},
      }, mpIndex: mpIndex);
      expect(obs.previousWasOutOfRange, isFalse);
      expect(obs.improvedToNormal, isFalse);
      expect(obs.previousNumericValue, 5.5);
      expect(obs.previousBoundKind, BoundKind.exact);
    });

    test('trailing range annotations preserve critical escalation', () {
      expect(
        isValueInRange(
          '450',
          '70-99 (fasting)',
          unit: 'mg/dL',
          code: '2345-7',
          nameLower: 'fasting glucose',
        ),
        isFalse,
      );
      final detail = classifyResultTriageDetail({
        'test': 'Fasting Glucose',
        'canonicalCode': '2345-7',
        'value': '450',
        'unit': 'mg/dL',
        'range': '70-99 (fasting)',
        'status': 'normal',
      });
      expect(detail.tier, TriageTier.critical);
      expect(detail.criticalSide, CriticalSide.high);

      final unk = classifyResultTriageDetail({
        'test': 'Fasting Glucose',
        'canonicalCode': '2345-7',
        'value': '126',
        'unit': 'mg/dL',
        'range': '70-99 mg/dL (fasting)',
        'status': 'unknown',
      });
      expect(unk.tier, TriageTier.actionable);
    });

    test('hdl high fails safe when unbounded or missing unit', () {
      expect(
        classifyResultTriageDetail({
          'test': 'HDL Cholesterol',
          'canonicalCode': '2085-9',
          'value': '<120',
          'unit': 'mg/dL',
          'status': 'high',
        }).tier,
        TriageTier.actionable,
      );
      expect(
        classifyResultTriageDetail({
          'test': 'HDL Cholesterol',
          'canonicalCode': '2085-9',
          'value': '125',
          'unit': '',
          'status': 'high',
        }).tier,
        TriageTier.actionable,
      );
      expect(
        classifyResultTriageDetail({
          'test': 'HDL Cholesterol',
          'canonicalCode': '2085-9',
          'value': '95',
          'unit': 'mg/dL',
          'status': 'high',
        }).tier,
        TriageTier.nonActionableSide,
      );
    });

    test('total ck not cardiac and cbc lineages isolated', () {
      expect(
        mpIndex.causeForPage('creatine-kinase-test'),
        isNot(CauseId.cardiacMarkers),
      );
      expect(mpIndex.areCorrelated('787-2', '6690-2'), isFalse);
      expect(mpIndex.areCorrelated('787-2', '718-7'), isTrue);
    });

    test('normalize visit change preserves previous range', () {
      final obs = normalizeVisitChange({
        'test': 'ALT',
        'canonicalCode': '1742-6',
        'panel': 'Liver Function',
        'previous': {
          'value': '45',
          'unit': 'U/L',
          'range': '7-40',
          'status': 'unknown',
        },
        'latest': {
          'value': '35',
          'unit': 'U/L',
          'range': '7-55',
          'status': 'normal',
        },
      }, mpIndex: mpIndex);
      expect(obs.previousWasOutOfRange, isTrue);
      expect(obs.improvedToNormal, isTrue);
      expect(obs.parsedRange.kind, RangeKind.pair);
      expect(obs.polarity, ClinicalPolarity.highOnly);
      expect(obs.trajectory, TrajectoryKind.improvedToNormal);
    });

    test('missing previous unit uses previous range unit before inheriting current', () {
      final obs = normalizeObservation({
        'test': 'Hemoglobin A1c',
        'canonicalCode': '4548-4',
        'value': '38',
        'unit': 'mmol/mol',
        'range': '20-42 mmol/mol',
        'status': 'normal',
        'previous': {
          'value': '5.5',
          'unit': '',
          'range': '4.0-5.6%',
          'status': 'unknown',
        },
      }, mpIndex: mpIndex);
      expect(obs.previousUnit, '%');
      expect(obs.previousWasOutOfRange, isFalse);
      expect(obs.improvedToNormal, isFalse);
    });
  });

  group('Stage 2 and 3 invariants', () {
    test('midpoint crossing and adverse one-sided trends retained', () {
      final plan = determineVisitContent({
        'period': {'start': '2026-01-01', 'end': '2026-06-01'},
        'changes': <Object?>[],
        'qualitativeChanges': <Object?>[],
        'unretested': <Object?>[],
        'inRangeTrends': [
          {
            'test': 'Hemoglobin',
            'canonicalCode': '718-7',
            'direction': 'up',
            'unit': 'g/dL',
            'range': '12-17.5',
            'panel': 'Complete Blood Count',
            'points': [
              {'value': '13.1'},
              {'value': '16.1'},
            ],
          },
          {
            'test': 'Creatinine',
            'canonicalCode': '2160-0',
            'direction': 'up',
            'unit': 'mg/dL',
            'range': '0.6-1.3',
            'panel': 'Kidney Function',
            'points': [
              {'value': '0.74'},
              {'value': '1.12'},
            ],
          },
          {
            'test': 'Creatinine',
            'canonicalCode': '2160-0',
            'direction': 'down',
            'unit': 'mg/dL',
            'range': '0.6-1.3',
            'panel': 'Kidney Function',
            'points': [
              {'value': '1.12'},
              {'value': '0.74'},
            ],
          },
        ],
      }, mpIndex: mpIndex);
      expect(plan.inRangeTrends, hasLength(2));
      expect(
        {for (final t in plan.inRangeTrends) (t.test, t.direction)},
        {('Hemoglobin', TrendDirection.up), ('Creatinine', TrendDirection.up)},
      );
    });

    test(
      'non-actionable only labs propagated to homes, trends, and quiet summary',
      () {
        final factsHomes = <String, Object?>{
          'changes': [
            {
              'test': 'Creatinine',
              'canonicalCode': '2160-0',
              'panel': 'Kidney Function',
              'previous': {'value': '0.7', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '0.33',
                'unit': 'mg/dL',
                'range': '0.6-1.3',
                'status': 'low',
              },
            },
          ],
          'homeMetricChanges': [
            {
              'metric': 'Systolic blood pressure',
              'previousAverage': '113',
              'currentAverage': '147',
              'unit': 'mmHg',
            },
          ],
        };
        final cp = determineVisitContent(factsHomes, mpIndex: mpIndex);
        expect(cp.hasNonActionableOnlyLabs, isTrue);
        final mp = planVisitClusters(cp, mpIndex: mpIndex);
        expect(mp.hasNonActionableOnlyLabs, isTrue);
        expect(mp.homeChangeSummaryKind, HomeChangeSummaryKind.singleVital);
        final narr = generateVisitStructured(factsHomes, mpIndex: mpIndex);
        expect(narr.summary, contains('needed no follow-up'));

        final factsQuiet = <String, Object?>{
          'changes': [
            {
              'test': 'Creatinine',
              'canonicalCode': '2160-0',
              'panel': 'Kidney Function',
              'previous': {'value': '0.7', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '0.33',
                'unit': 'mg/dL',
                'range': '0.6-1.3',
                'status': 'low',
              },
            },
          ],
        };
        final quietNarr = generateVisitStructured(factsQuiet, mpIndex: mpIndex);
        expect(quietNarr.summary, contains('needed no follow-up'));
      },
    );

    test('gaps deduped against raw betweenVisits on non-quiet visit', () {
      final cp = determineVisitContent({
        'changes': [
          {
            'test': 'ALT',
            'canonicalCode': '1742-6',
            'panel': 'Liver Function',
            'previous': {'value': '30', 'unit': 'U/L', 'status': 'normal'},
            'latest': {
              'value': '75',
              'unit': 'U/L',
              'range': '7-55',
              'status': 'high',
            },
          },
        ],
        'betweenVisits': [
          {
            'metric': 'Systolic blood pressure',
            'average': '118',
            'unit': 'mmHg',
            'days': 26,
          },
        ],
        'notRecordedRecently': [
          {'metric': 'Systolic blood pressure', 'lastReading': '26 Oct 2025'},
        ],
      }, mpIndex: mpIndex);
      expect(cp.gaps, isEmpty);
    });

    test('notable shift order independent and around context preserved', () {
      final cpCrit = determineReportContent({
        'results': [
          {
            'test': 'ALT',
            'canonicalCode': '1742-6',
            'panel': 'Liver Function',
            'value': '52',
            'unit': 'U/L',
            'range': '7-55',
            'status': 'normal',
            'previous': {'value': '20', 'unit': 'U/L', 'status': 'normal'},
          },
          {
            'test': 'Potassium',
            'canonicalCode': '2823-3',
            'panel': 'Electrolytes',
            'value': '6.5',
            'unit': 'mmol/L',
            'range': '3.5-5.0',
            'status': 'high',
          },
        ],
      }, mpIndex: mpIndex);
      expect(cpCrit.notableInRangeShifts, isEmpty);

      final cpShift = determineReportContent({
        'results': [
          {
            'test': 'ALT',
            'canonicalCode': '1742-6',
            'panel': 'Liver Function',
            'value': '52',
            'unit': 'U/L',
            'range': '7-55',
            'status': 'normal',
            'previous': {'value': '20', 'unit': 'U/L', 'status': 'normal'},
          },
        ],
        'aroundThisTest': [
          {'label': 'Sleep', 'value': '4.8 hrs', 'window': '7 days before'},
        ],
      }, mpIndex: mpIndex);
      expect(cpShift.notableInRangeShifts, hasLength(1));
      expect(cpShift.aroundContext, hasLength(1));
      final mpShift = planReportClusters(cpShift, mpIndex: mpIndex);
      expect(mpShift.summaryKind, ReportSummaryKind.notableShift);
      expect(mpShift.aroundGroups, hasLength(1));
    });

    test('notable shift does not override non-actionable only summary', () {
      final mp = planReportClusters(
        determineReportContent({
          'results': [
            {
              'test': 'ALT',
              'canonicalCode': '1742-6',
              'panel': 'Liver Function',
              'value': '52',
              'unit': 'U/L',
              'range': '7-55',
              'status': 'normal',
              'previous': {'value': '20', 'unit': 'U/L', 'status': 'normal'},
            },
            {
              'test': 'Creatinine',
              'canonicalCode': '2160-0',
              'panel': 'Kidney Function',
              'value': '0.4',
              'unit': 'mg/dL',
              'range': '0.6-1.3',
              'status': 'low',
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      expect(mp.summaryKind, ReportSummaryKind.nonActionableOnly);
    });

    test('visit shifts and unretested collision and lipid disambiguation', () {
      final mp = planVisitClusters(
        determineVisitContent({
          'period': {'start': '2026-01-01', 'end': '2026-08-01'},
          'changes': [
            {
              'test': 'Hemoglobin',
              'canonicalCode': '718-7',
              'panel': 'Complete Blood Count',
              'previous': {'value': '14.0', 'unit': 'g/dL', 'status': 'normal'},
              'latest': {
                'value': '10.5',
                'unit': 'g/dL',
                'range': '12-17.5',
                'status': 'low',
              },
            },
            {
              'test': 'eGFR',
              'canonicalCode': '33914-3',
              'panel': 'Kidney Function',
              'previous': {
                'value': '85',
                'unit': 'mL/min/1.73m2',
                'status': 'normal',
              },
              'latest': {
                'value': '45',
                'unit': 'mL/min/1.73m2',
                'range': '60-150',
                'status': 'low',
              },
            },
            {
              'test': 'Total Cholesterol',
              'canonicalCode': '2093-3',
              'panel': 'Lipid Profile',
              'previous': {'value': '180', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '250',
                'unit': 'mg/dL',
                'range': '<199',
                'status': 'high',
              },
            },
            {
              'test': 'Triglycerides',
              'canonicalCode': '2571-8',
              'panel': 'Lipid Profile',
              'previous': {'value': '110', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '190',
                'unit': 'mg/dL',
                'range': '<149',
                'status': 'high',
              },
            },
            {
              'test': 'TSH',
              'canonicalCode': '3016-3',
              'panel': 'Thyroid Panel',
              'previous': {
                'value': '2.0',
                'unit': 'uIU/mL',
                'status': 'normal',
              },
              'latest': {
                'value': '6.5',
                'unit': 'uIU/mL',
                'range': '0.4-4.0',
                'status': 'high',
              },
            },
          ],
          'unretested': [
            {
              'test': 'Platelet Count',
              'canonicalCode': '777-3',
              'panel': 'Complete Blood Count',
              'value': '110',
              'unit': '10*3/uL',
              'range': '150-450',
              'status': 'low',
              'date': '2025-12-01',
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      expect(mp.summaryKind, VisitSummaryKind.shiftsAndUnretested);

      final mpLipid = planVisitClusters(
        determineVisitContent({
          'period': {'start': '2026-01-01', 'end': '2026-08-01'},
          'changes': [
            {
              'test': 'Total Cholesterol',
              'canonicalCode': '2093-3',
              'panel': 'Lipid Profile',
              'previous': {'value': '180', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '250',
                'unit': 'mg/dL',
                'range': '<199',
                'status': 'high',
              },
            },
            {
              'test': 'Triglycerides',
              'canonicalCode': '2571-8',
              'panel': 'Lipid Profile',
              'previous': {'value': '110', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '190',
                'unit': 'mg/dL',
                'range': '<149',
                'status': 'high',
              },
            },
          ],
          'unretested': [
            {
              'test': 'HDL Cholesterol',
              'canonicalCode': '2085-9',
              'panel': 'Lipid Profile',
              'value': '27',
              'unit': 'mg/dL',
              'range': '40-100',
              'status': 'low',
              'date': '2025-12-01',
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      expect(mpLipid.unretestedAreas.first.key, SummaryAreaKey.customAnalytes);
    });

    test('high acuity bp not evicted by borderline hba1c', () {
      final text = generateVisitNarrative({
        'period': {'start': '2026-01-01', 'end': '2026-08-01'},
        'changes': [
          {
            'test': 'eGFR',
            'canonicalCode': '33914-3',
            'panel': 'Kidney Function',
            'previous': {
              'value': '132',
              'unit': 'mL/min/1.73m2',
              'status': 'normal',
            },
            'latest': {
              'value': '26',
              'unit': 'mL/min/1.73m2',
              'range': '60-150',
              'status': 'low',
            },
          },
          {
            'test': 'Total Cholesterol',
            'canonicalCode': '2093-3',
            'panel': 'Lipid Profile',
            'previous': {'value': '122', 'unit': 'mg/dL', 'status': 'normal'},
            'latest': {
              'value': '251',
              'unit': 'mg/dL',
              'range': '<199',
              'status': 'high',
            },
          },
          {
            'test': 'Free T4',
            'canonicalCode': '3024-7',
            'panel': 'Thyroid Panel',
            'previous': {'value': '1.48', 'unit': 'ng/dL', 'status': 'normal'},
            'latest': {
              'value': '2.18',
              'unit': 'ng/dL',
              'range': '0.8-1.8',
              'status': 'high',
            },
          },
        ],
        'hba1c': {
          'hba1cPercent': '5.7',
          'date': '2026-07-01',
          'estimatedAverageGlucose': '117',
          'homeAverageGlucose': '84',
          'glucoseUnit': 'mg/dL',
          'homeReadingsWindow': 'last 90 days',
          'exceedsMargin': true,
        },
        'homeMetricChanges': [
          {
            'metric': 'Systolic blood pressure',
            'previousAverage': '130',
            'currentAverage': '159',
            'unit': 'mmHg',
          },
        ],
      }, mpIndex: mpIndex);
      expect(text, contains('159 mmHg'));
      expect(text, contains('5.7%'));
    });

    test('critical overflow ordered before non-critical extra slots', () {
      final mp = planVisitClusters(
        determineVisitContent({
          'period': {'start': '2026-01-01', 'end': '2026-08-01'},
          'changes': [
            {
              'test': 'eGFR',
              'canonicalCode': '33914-3',
              'panel': 'Kidney Function',
              'previous': {
                'value': '90',
                'unit': 'mL/min/1.73m2',
                'status': 'normal',
              },
              'latest': {
                'value': '12',
                'unit': 'mL/min/1.73m2',
                'range': '60-150',
                'status': 'low',
              },
            },
            {
              'test': 'Potassium',
              'canonicalCode': '2823-3',
              'panel': 'Electrolytes',
              'previous': {
                'value': '4.2',
                'unit': 'mmol/L',
                'status': 'normal',
              },
              'latest': {
                'value': '6.8',
                'unit': 'mmol/L',
                'range': '3.5-5.0',
                'status': 'high',
              },
            },
            {
              'test': 'Hemoglobin',
              'canonicalCode': '718-7',
              'panel': 'Complete Blood Count',
              'previous': {'value': '13.0', 'unit': 'g/dL', 'status': 'normal'},
              'latest': {
                'value': '6.1',
                'unit': 'g/dL',
                'range': '12-17.5',
                'status': 'low',
              },
            },
            {
              'test': 'Platelet Count',
              'canonicalCode': '777-3',
              'panel': 'Complete Blood Count',
              'previous': {
                'value': '200',
                'unit': '10*3/uL',
                'status': 'normal',
              },
              'latest': {
                'value': '35',
                'unit': '10*3/uL',
                'range': '150-450',
                'status': 'low',
              },
            },
          ],
          'homeMetricChanges': [
            {
              'metric': 'Systolic blood pressure',
              'previousAverage': '125',
              'currentAverage': '165',
              'unit': 'mmHg',
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      var seenNonCritExtra = false;
      for (final qp in mp.questions) {
        if (qp.extraSlot != null) seenNonCritExtra = true;
        if (qp.overflow != null && qp.overflow!.severity == Severity.critical) {
          expect(seenNonCritExtra, isFalse);
        }
      }
    });

    test('critical multi-observation visit question marks critically', () {
      final narr = generateVisitStructured({
        'period': {'start': '2026-01-01', 'end': '2026-08-01'},
        'changes': [
          {
            'test': 'Potassium',
            'canonicalCode': '2823-3',
            'panel': 'Electrolytes',
            'previous': {'value': '4.2', 'unit': 'mmol/L', 'status': 'normal'},
            'latest': {
              'value': '6.8',
              'unit': 'mmol/L',
              'range': '3.5-5.0',
              'status': 'high',
            },
          },
          {
            'test': 'eGFR',
            'canonicalCode': '33914-3',
            'panel': 'Kidney Function',
            'previous': {
              'value': '80',
              'unit': 'mL/min/1.73m2',
              'status': 'normal',
            },
            'latest': {
              'value': '10',
              'unit': 'mL/min/1.73m2',
              'range': '60-150',
              'status': 'low',
            },
          },
        ],
      }, mpIndex: mpIndex);
      expect(narr.questions, isNotEmpty);
      expect(narr.questions.first.text, contains('critically high'));
      expect(narr.questions.first.text, contains('critically low'));
    });

    test('improved plus notable shift does not say remained in range', () {
      final narr = generateReportStructured({
        'results': [
          {
            'test': 'ALT',
            'canonicalCode': '1742-6',
            'panel': 'Liver Function',
            'value': '52',
            'unit': 'U/L',
            'range': '7-55',
            'status': 'normal',
            'previous': {'value': '20', 'unit': 'U/L', 'status': 'normal'},
          },
          {
            'test': 'eGFR',
            'canonicalCode': '33914-3',
            'panel': 'Kidney Function',
            'value': '80',
            'unit': 'mL/min/1.73m2',
            'range': '60-150',
            'status': 'normal',
            'previous': {
              'value': '45',
              'unit': 'mL/min/1.73m2',
              'status': 'low',
            },
          },
        ],
      }, mpIndex: mpIndex);
      expect(narr.summary, isNot(contains('remained within range')));
      expect(narr.highlights, hasLength(2));
    });

    test('critical lipid levels suppresses redundant non-critical cholesterol area', () {
      final mpVisit = planVisitClusters(
        determineVisitContent({
          'period': {'start': '2026-01-01', 'end': '2026-08-01'},
          'changes': [
            {
              'test': 'Triglycerides',
              'canonicalCode': '2571-8',
              'panel': 'Lipid Profile',
              'previous': {'value': '150', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '1200',
                'unit': 'mg/dL',
                'range': '<149',
                'status': 'high',
              },
            },
            {
              'test': 'Total Cholesterol',
              'canonicalCode': '2093-3',
              'panel': 'Lipid Profile',
              'previous': {'value': '190', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '500',
                'unit': 'mg/dL',
                'range': '<199',
                'status': 'critical_high',
              },
            },
            {
              'test': 'LDL Cholesterol',
              'canonicalCode': '13457-7',
              'panel': 'Lipid Profile',
              'previous': {'value': '90', 'unit': 'mg/dL', 'status': 'normal'},
              'latest': {
                'value': '160',
                'unit': 'mg/dL',
                'range': '<99',
                'status': 'high',
              },
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      expect(mpVisit.criticalAreas.first.key, SummaryAreaKey.lipidLevels);
      expect(mpVisit.shiftAreas, isEmpty);
      expect(mpVisit.hasAdditionalCriticalOthers, isFalse);

      final mpRep = planReportClusters(
        determineReportContent({
          'results': [
            {
              'test': 'Triglycerides',
              'canonicalCode': '2571-8',
              'panel': 'Lipid Profile',
              'value': '1200',
              'unit': 'mg/dL',
              'range': '<149',
              'status': 'high',
            },
            {
              'test': 'Total Cholesterol',
              'canonicalCode': '2093-3',
              'panel': 'Lipid Profile',
              'value': '500',
              'unit': 'mg/dL',
              'range': '<199',
              'status': 'critical_high',
            },
            {
              'test': 'LDL Cholesterol',
              'canonicalCode': '13457-7',
              'panel': 'Lipid Profile',
              'value': '160',
              'unit': 'mg/dL',
              'range': '<99',
              'status': 'high',
            },
          ],
        }, mpIndex: mpIndex),
        mpIndex: mpIndex,
      );
      expect(mpRep.criticalAreas.first.key, SummaryAreaKey.lipidLevels);
      expect(mpRep.outsideAreas, isEmpty);
    });

    test('censored low-only unknown converts range unit', () {
      final detail = classifyResultTriageDetail({
        'test': 'HDL Cholesterol',
        'canonicalCode': '2085-9',
        'value': '>20',
        'unit': 'mg/dL',
        'range': '1.0-2.6 mmol/L',
        'status': 'unknown',
      });
      expect(detail.tier, TriageTier.unknown);
      expect(detail.criticalSide, isNull);
    });

    test('critical qualitative visit question marks critical', () {
      final narr = generateVisitStructured({
        'changes': [
          {
            'test': 'Blood Culture',
            'panel': 'Microbiology',
            'previous': {'value': 'Negative', 'status': 'normal'},
            'latest': {'value': 'Positive', 'status': 'critical'},
          },
        ],
      }, mpIndex: mpIndex);
      expect(narr.questions.first.text, contains('flagged critical'));
      expect(narr.questions.first.text, contains('urgent follow-up'));

      final urineNarr = generateVisitStructured({
        'changes': [
          {
            'test': 'Urine Ketones',
            'canonicalCode': '5797-6',
            'panel': 'Urine Analysis',
            'previous': {'value': 'Negative', 'status': 'normal'},
            'latest': {'value': 'Large', 'status': 'critical'},
          },
        ],
      }, mpIndex: mpIndex);
      expect(urineNarr.questions.first.text, contains('flagged critical'));
    });

    test('mixed unit trend span preserves both units', () {
      final text = generateVisitNarrative({
        'inRangeTrends': [
          {
            'test': 'Fasting Glucose',
            'canonicalCode': '2345-7',
            'direction': 'up',
            'unit': 'mg/dL',
            'range': '70-99 mg/dL',
            'panel': 'Blood Sugar & Metabolic',
            'points': [
              {'value': '4.2', 'unit': 'mmol/L'},
              {'value': '96', 'unit': 'mg/dL'},
            ],
          },
        ],
      }, mpIndex: mpIndex);
      expect(text, contains('4.2 mmol/L to 96 mg/dL'));
    });

    test('mixed value and range unit preserved in report', () {
      final text = generateReportNarrative({
        'results': [
          {
            'test': 'Fasting Glucose',
            'canonicalCode': '2345-7',
            'panel': 'Blood Sugar & Metabolic',
            'value': '7.5',
            'unit': 'mmol/L',
            'range': '70-99 mg/dL',
            'status': 'high',
          },
        ],
      }, mpIndex: mpIndex);
      expect(text, contains('(normal 70–99 mg/dL)'));
    });

    test('persistent non-urine qualitative says remained', () {
      final rep = generateReportNarrative({
        'results': [
          {
            'test': 'Hepatitis B Surface Antigen',
            'panel': 'Infectious Disease',
            'value': 'Positive',
            'status': 'abnormal',
            'previous': {'value': 'Positive', 'status': 'abnormal'},
          },
        ],
      }, mpIndex: mpIndex);
      expect(rep, contains('remained positive'));

      final vis = generateVisitNarrative({
        'changes': [
          {
            'test': 'Hepatitis B Surface Antigen',
            'panel': 'Infectious Disease',
            'previous': {'value': 'Positive', 'status': 'abnormal'},
            'latest': {'value': 'Positive', 'status': 'abnormal'},
          },
        ],
      }, mpIndex: mpIndex);
      expect(vis, contains('remained positive'));
    });

    test('paired bp opposite sign renders shifted', () {
      final text = generateVisitNarrative({
        'homeMetricChanges': [
          {
            'metric': 'Blood Pressure',
            'previousAverage': '120/75',
            'currentAverage': '118/92',
            'unit': 'mmHg',
          },
        ],
      }, mpIndex: mpIndex);
      expect(text, contains('shifted'));
      expect(text, isNot(contains('dropped')));
    });

    test(
      'non-actionable only summary truthful with unknown and singular normal',
      () {
        final summaryUnk = generateReportStructured({
          'results': [
            {
              'test': 'HDL Cholesterol',
              'canonicalCode': '2085-9',
              'panel': 'Lipid Profile',
              'value': '75',
              'unit': 'mg/dL',
              'range': '40-60',
              'status': 'high',
            },
            {
              'test': 'Sodium',
              'canonicalCode': '2951-2',
              'panel': 'Electrolytes',
              'value': '140',
              'unit': 'mmol/L',
              'range': '136-145',
              'status': 'normal',
            },
            {
              'test': 'Biomarker A',
              'value': '5',
              'unit': 'U/L',
              'range': '',
              'status': 'unknown',
            },
            {
              'test': 'Biomarker B',
              'value': '9',
              'unit': 'U/L',
              'range': '',
              'status': 'unknown',
            },
          ],
        }, mpIndex: mpIndex).summary;
        expect(summaryUnk, contains('2 lacked ranges'));
        expect(summaryUnk, isNot(contains('All other')));

        final summaryOne = generateReportStructured({
          'results': [
            {
              'test': 'HDL Cholesterol',
              'canonicalCode': '2085-9',
              'panel': 'Lipid Profile',
              'value': '75',
              'unit': 'mg/dL',
              'range': '40-60',
              'status': 'high',
            },
            {
              'test': 'Sodium',
              'canonicalCode': '2951-2',
              'panel': 'Electrolytes',
              'value': '140',
              'unit': 'mmol/L',
              'range': '136-145',
              'status': 'normal',
            },
          ],
        }, mpIndex: mpIndex).summary;
        expect(summaryOne, contains('The other result is within range'));
      },
    );

    test('hba1c percent trailing symbol not doubled', () {
      final text = generateVisitNarrative({
        'hba1c': {
          'hba1cPercent': '7.2%',
          'date': '2026-07-01',
          'estimatedAverageGlucose': '160',
          'homeAverageGlucose': '195',
          'glucoseUnit': 'mg/dL',
          'homeReadingsWindow': '90 days',
          'exceedsMargin': true,
        },
      }, mpIndex: mpIndex);
      expect(text, contains('7.2%'));
      expect(text, isNot(contains('%%')));
    });

    test('formatNumericToken respects locale via NumberFormat', () {
      expect(formatNumericToken('1200', locale: 'en_US'), '1,200');
      expect(formatNumericToken('1200', locale: 'de_DE'), '1.200');
      expect(formatNumericToken('<1200', locale: 'en_US'), '<1,200');
    });
  });

  group('Architecture contracts', () {
    List<String> importsOf(String path) {
      final src = File(path).readAsStringSync();
      final matches = RegExp(
        r'''^\s*import\s+['"]([^'"]+)['"]''',
        multiLine: true,
      ).allMatches(src);
      return [for (final m in matches) m.group(1)!];
    }

    test('stage 1 has zero imports from stages 2 to 4 or flutter', () {
      const forbidden = [
        'nlg_content_planner.dart',
        'nlg_microplanner.dart',
        'nlg_realizer.dart',
        'nlg_strings.dart',
        'nlg_pipeline.dart',
        'package:flutter/',
        'package:material_ui/',
      ];
      for (final path in const [
        'lib/features/explanations/domain/clinical_rules.dart',
        'lib/features/explanations/domain/cause_registry.dart',
        'lib/features/explanations/domain/nlg_normalizer.dart',
        'lib/features/explanations/domain/nlg_schema.dart',
      ]) {
        for (final imp in importsOf(path)) {
          for (final bad in forbidden) {
            expect(
              imp.contains(bad),
              isFalse,
              reason: '$path must not import $imp',
            );
          }
        }
      }
    });

    test('stage 2 imports no private symbols or stage 3/4 modules', () {
      const path = 'lib/features/explanations/domain/nlg_content_planner.dart';
      for (final imp in importsOf(path)) {
        expect(imp, isNot(contains('nlg_microplanner.dart')));
        expect(imp, isNot(contains('nlg_realizer.dart')));
        expect(imp, isNot(contains('nlg_strings.dart')));
      }
      // Dart enforces library privacy at compile time; also verify zero member access on private names.
      final src = File(path).readAsStringSync();
      expect(RegExp(r'\b[A-Za-z0-9_]+\._[A-Za-z0-9_]+').hasMatch(src), isFalse);
    });

    test(
      'L10nNarrativeStrings and EnglishNarrativeStrings implement interface',
      () async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        final NarrativeStrings en = const EnglishNarrativeStrings();
        final NarrativeStrings arb = L10nNarrativeStrings(l10n);
        expect(arb.reportEmptySummary(), en.reportEmptySummary());
        expect(arb.reportNoFlagsBullet(), en.reportNoFlagsBullet());
        expect(arb.visitHba1cOnlySummary(), en.visitHba1cOnlySummary());
        expect(
          arb.visitQuietSummary(hasNonActionableOnlyLabs: true),
          en.visitQuietSummary(hasNonActionableOnlyLabs: true),
        );
        expect(arb.visitRoutineQuestion(), en.visitRoutineQuestion());
      },
    );
  });
}
