import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/specimen.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/lgbm_tree_evaluator.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/page_section_tracker.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';

PdfTextBlock _block(
  String text,
  double left,
  double top,
  double right,
  double bottom,
) {
  return PdfTextBlock(
    text: text,
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
}

void main() {
  final normalizer = MetricNormalizer();
  final extractor = HeuristicReportExtractor(normalizer);

  group('PageSectionTracker (Stage 0)', () {
    test(
      'strips repeated header/footer and exact-digit chrome on 3+ pages',
      () {
        final pages = [
          for (var i = 1; i <= 4; i++)
            IngestedPdfPage(
              pageNumber: i,
              width: 595,
              height: 800,
              fullText: 'CIN U00000XX2000PLC000001\nHemoglobin 14.2',
              isLikelyScanned: false,
              blocks: [
                _block('CIN U00000XX2000PLC000001', 40, 20, 220, 32),
                _block('Hemoglobin', 40, 200, 120, 212),
                _block('14.$i', 240, 200, 270, 212),
              ],
            ),
        ];
        final cleaned = PageSectionTracker.filterRepeatedBlocks(pages);
        for (final p in cleaned) {
          expect(p.blocks.any((b) => b.text.contains('CIN')), isFalse);
          expect(p.blocks.any((b) => b.text == 'Hemoglobin'), isTrue);
        }
      },
    );

    test('skips negative/medication/disclaimer pages and resets per page', () {
      expect(
        PageSectionTracker.isLikelyNonLabPage([
          'Current Medications',
          'Metformin 500 mg',
          'Lisinopril 10 mg',
        ]),
        isTrue,
      );
      expect(
        PageSectionTracker.isLikelyNonLabPage([
          'TEST NAME  RESULT  UNIT',
          'Hemoglobin  14.2  g/dL',
        ]),
        isFalse,
      );

      final p1 = PageSectionTracker.detectSectionsAndSpecimen([
        'Sample Type: Whole Blood',
        'ABSOLUTE LEUCOCYTE COUNT',
        'Neutrophils  4.2  10*3/uL',
      ]);
      final p2 = PageSectionTracker.detectSectionsAndSpecimen([
        'URINALYSIS',
        'Glucose  Negative',
        'LIPID PROFILE',
        'Cholesterol  180  mg/dL',
      ]);
      expect(p1.lineSections[1], 'Hematology');
      expect(p1.specimen, Specimen.blood);
      expect(p2.lineSections[0], 'Urinalysis');
      expect(p2.specimen, Specimen.urine);
      expect(p2.lineSpecimens[1], Specimen.urine);
      expect(p2.lineSpecimens[3], Specimen.unknown);

      expect(
        PageSectionTracker.isLikelyNonLabPage(['Ferritin 45 ng/mL']),
        isFalse,
      );
      final mixed = PageSectionTracker.detectSectionsAndSpecimen([
        'Thyroid & Glycemic Profile',
        'FBS: 6.1 mmol/L',
        'Urine Ketones: Negative',
      ]);
      expect(mixed.lineSpecimens[1], Specimen.unknown);
    });
  });

  group('Multi-line extraction (Patterns 1, 2, 3)', () {
    test('Pattern 1 merges wrapped name and unit cells on ESR row', () {
      final page = IngestedPdfPage(
        pageNumber: 2,
        width: 595,
        height: 842,
        fullText: 'Test Name Result Unit Bio. Ref. Interval',
        isLikelyScanned: false,
        blocks: [
          _block('Test Name', 40, 230, 110, 240),
          _block('Result', 240, 230, 270, 240),
          _block('Unit', 320, 230, 350, 240),
          _block('Bio. Ref. Interval', 390, 230, 460, 240),
          _block('ERYTHROCYTE', 27, 246, 97, 255),
          _block('SEDIMENTATION', 100, 246, 177, 255),
          _block('13', 248, 246, 258, 255),
          _block('mm at the', 314, 246, 355, 255),
          _block('0-15', 407, 246, 426, 255),
          _block('RATE (ESR)', 27, 257, 80, 266),
          _block('end of 1 hour', 306, 257, 363, 266),
        ],
      );
      final obs = extractor.extractPageObservations(page);
      expect(obs, hasLength(1));
      expect(obs.first.rawLabel, contains('ERYTHROCYTE SEDIMENTATION'));
      expect(obs.first.rawLabel, contains('ESR'));
      expect(obs.first.numericValue, 13.0);
      expect(obs.first.unit, 'mm at the end of 1 hour');
      expect(obs.first.refLow, 0.0);
      expect(obs.first.refHigh, 15.0);
    });

    test('Pattern 2 selects sufficiency band from vertical ref column', () {
      final page = IngestedPdfPage(
        pageNumber: 18,
        width: 595,
        height: 842,
        fullText: 'TEST NAME RESULT REF RANGE UNIT',
        isLikelyScanned: false,
        blocks: [
          _block('TEST NAME', 40, 200, 110, 210),
          _block('RESULT', 250, 200, 290, 210),
          _block('REF RANGE', 360, 200, 430, 210),
          _block('UNIT', 500, 200, 535, 210),
          _block('25 - HYDROXYVITAMIN D', 44, 236, 160, 245),
          _block('41.8', 260, 236, 280, 245),
          _block('Deficiency: < 20.0', 360, 236, 433, 245),
          _block('ng/mL', 505, 236, 531, 245),
          _block('Insufficiency: 20.0 - < 30.0', 359, 246, 470, 255),
          _block('Sufficiency: 30.0 -100.0', 359, 256, 456, 265),
          _block('Toxicity > 100.0', 359, 266, 424, 275),
          _block('METHOD : ECLIA', 47, 278, 160, 287),
        ],
      );
      final obs = extractor.extractPageObservations(page);
      expect(obs, hasLength(1));
      expect(obs.first.numericValue, 41.8);
      expect(obs.first.refLow, 30.0);
      expect(obs.first.refHigh, 100.0);
      expect(obs.first.unit, 'ng/mL');
    });

    test('Pattern 3 splits two-column ADA and || guideline clauses', () {
      const twoColLine = [
        NormalizedPdfBlock(
          text: 'Below 5.7% : Normal',
          left: 48,
          top: 272,
          right: 133,
          bottom: 281,
        ),
        NormalizedPdfBlock(
          text: 'Below 6.5% : Good Control',
          left: 307,
          top: 272,
          right: 408,
          bottom: 281,
        ),
      ];
      final clauses = MultiLineRangeParser.splitLineClauses(twoColLine);
      expect(clauses, hasLength(2));
      expect(clauses[0].text, 'Below 5.7% : Normal');
      expect(clauses[1].text, 'Below 6.5% : Good Control');

      final pipeClauses = [
        ...MultiLineRangeParser.splitLineClauses(const [
          NormalizedPdfBlock(
            text: 'Deficiency : <=20 ng/ml || Insufficiency : 21-29 ng/ml',
            left: 47,
            top: 267,
            right: 254,
            bottom: 276,
          ),
        ]),
        ...MultiLineRangeParser.splitLineClauses(const [
          NormalizedPdfBlock(
            text: 'Sufficiency : >= 30 ng/ml || Toxicity : >100 ng/ml',
            left: 47,
            top: 277,
            right: 240,
            bottom: 286,
          ),
        ]),
      ];
      final picked = MultiLineRangeParser.parseReferenceClauses(pipeClauses);
      expect(picked.low, 30.0);
      expect(picked.high, isNull);
      expect(picked.rawText, contains('Sufficiency'));
    });

    test(
      'parses thousand commas, comparators, Upto, and count-range units',
      () {
        final page = IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Reference',
          isLikelyScanned: false,
          blocks: [
            _block('Test Name', 40, 100, 120, 110),
            _block('Result', 240, 100, 280, 110),
            _block('Unit', 320, 100, 355, 110),
            _block('Reference', 400, 100, 460, 110),
            _block('TOTAL LEUCOCYTE COUNT', 40, 120, 190, 130),
            _block('6,320', 240, 120, 275, 130),
            _block('cells/cu.mm', 320, 120, 375, 130),
            _block('4000-10000', 400, 120, 455, 130),
            _block('SPECIFIC GRAVITY', 40, 136, 150, 146),
            _block('<=1.005', 240, 136, 280, 146),
            _block('1.005 - 1.030', 400, 136, 465, 146),
            _block('BILIRUBIN, TOTAL', 40, 152, 150, 162),
            _block('0.49', 240, 152, 265, 162),
            _block('mg/dL', 320, 152, 350, 162),
            _block('Upto 1.2', 400, 152, 445, 162),
            _block('PUS CELLS', 40, 168, 120, 178),
            _block('1-2', 240, 168, 265, 178),
            _block('/hpf', 320, 168, 345, 178),
            _block('0-5', 400, 168, 430, 178),
          ],
        );
        final obs = extractor.extractPageObservations(page);
        expect(obs, hasLength(4));
        expect(obs[0].numericValue, 6320.0);
        expect(obs[1].numericValue, 1.005);
        expect(obs[2].refHigh, 1.2);
        expect(obs[3].textValue, '1-2');
        expect(obs[3].unit, '/hpf');
      },
    );

    test(
      'falls back to text extraction for single-block pipe-delimited pages',
      () {
        final page = IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText:
              'Test | Result | Unit | Reference Range\n'
              'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
          isLikelyScanned: false,
          blocks: [
            _block('Test | Result | Unit | Reference Range', 40, 100, 320, 112),
            _block('Hemoglobin | 14.2 | g/dL | 12.0 - 15.5', 40, 120, 320, 132),
          ],
        );
        final obs = extractor.extractPageObservations(page);
        expect(obs, hasLength(1));
        expect(obs.first.canonicalCode, '718-7');
        expect(obs.first.numericValue, 14.2);
      },
    );
  });

  group('Stage 3a MetricNormalizer context disambiguation', () {
    test('normalizes clinical spelling and filters urine specimen', () {
      expect(
        normalizer
            .resolveMetricWithContext('HAEMOGLOBIN', unit: 'g/dL')
            ?.loincCode,
        '718-7',
      );
      expect(
        normalizer
            .resolveMetricWithContext(
              'GLUCOSE',
              unit: 'mg/dL',
              specimen: Specimen.blood,
            )
            ?.loincCode,
        '2345-7',
      );
      expect(
        normalizer.resolveMetricWithContext('GLUCOSE', unit: '/hpf'),
        isNull,
      );
      expect(UnitNormalizer.canonicalize('thou/uL'), '10*3/uL');
      expect(UnitNormalizer.canonicalize('mm / hr'), 'mm/h');
      expect(UnitNormalizer.canonicalize('percent'), '%');
    });
  });

  group('Summary-page deduplication & LGBM evaluator', () {
    test('deduplicates multi-panel summary page but keeps sibling pages', () {
      const obs = [
        ExtractedObservationDraft(
          id: '1',
          rawLabel: 'MEAN CORP.HEMO.CONC(MCHC)',
          numericValue: 30.9,
          unit: 'g/dL',
          confidence: 0.9,
          sourcePage: 4,
        ),
        ExtractedObservationDraft(
          id: '2',
          rawLabel: 'MEAN PLATELET VOLUME(MPV)',
          numericValue: 14.2,
          unit: 'fL',
          confidence: 0.9,
          sourcePage: 4,
        ),
        ExtractedObservationDraft(
          id: '3',
          rawLabel: 'RED CELL DISTRIBUTION WIDTH - SD(RDW-SD)',
          numericValue: 46.4,
          unit: 'fL',
          confidence: 0.9,
          sourcePage: 4,
        ),
        ExtractedObservationDraft(
          id: '4',
          rawLabel: 'Mean Corp.Hemo. Conc (MCHC)',
          numericValue: 30.9,
          unit: 'g/dL',
          refLow: 31.5,
          refHigh: 34.5,
          confidence: 0.9,
          sourcePage: 7,
        ),
        ExtractedObservationDraft(
          id: '5',
          rawLabel: 'Mean Platelet Volume (MPV)',
          numericValue: 14.2,
          unit: 'fL',
          refLow: 6.5,
          refHigh: 12.0,
          confidence: 0.9,
          sourcePage: 7,
        ),
        ExtractedObservationDraft(
          id: '6',
          rawLabel: 'Red Cell Distribution Width - SD (RDW-SD)',
          numericValue: 46.4,
          unit: 'fL',
          refLow: 39.0,
          refHigh: 46.0,
          confidence: 0.9,
          sourcePage: 10,
        ),
      ];
      final deduped = HeuristicReportExtractor.deduplicateSummaryPages(obs);
      expect(deduped, hasLength(3));
      expect(
        deduped.every((o) => o.sourcePage == 7 || o.sourcePage == 10),
        isTrue,
      );

      const siblings = [
        ExtractedObservationDraft(
          id: 's1',
          rawLabel: 'CREATININE',
          numericValue: 0.88,
          unit: 'mg/dL',
          confidence: 0.9,
          sourcePage: 7,
        ),
        ExtractedObservationDraft(
          id: 's2',
          rawLabel: 'eGFR',
          numericValue: 112.07,
          unit: 'mL/min/1.73m2',
          confidence: 0.9,
          sourcePage: 7,
        ),
        ExtractedObservationDraft(
          id: 's3',
          rawLabel: 'BUN',
          numericValue: 13.0,
          unit: 'mg/dL',
          confidence: 0.9,
          sourcePage: 7,
        ),
        ExtractedObservationDraft(
          id: 's4',
          rawLabel: 'CREATININE',
          numericValue: 0.88,
          unit: 'mg/dL',
          confidence: 0.9,
          sourcePage: 8,
        ),
        ExtractedObservationDraft(
          id: 's5',
          rawLabel: 'eGFR',
          numericValue: 112.07,
          unit: 'mL/min/1.73m2',
          confidence: 0.9,
          sourcePage: 8,
        ),
      ];
      expect(
        HeuristicReportExtractor.deduplicateSummaryPages(siblings),
        hasLength(5),
      );
    });

    test('LgbmTreeEvaluator parses tree text and applies Platt sigmoid', () {
      const model = '''
tree
Tree=0
num_leaves=2
split_feature=0
threshold=0.5
decision_type=2
left_child=-1
right_child=-2
leaf_value=-2.0 3.0
''';
      final cal = jsonEncode({
        'platt_a': 1.0,
        'platt_b': 0.0,
        'threshold': 0.8,
      });
      final eval = LgbmTreeEvaluator.parse(model, calibrationJson: cal);
      final low = eval.score([0.1]);
      final high = eval.score([0.9]);
      expect(low.probability, lessThan(0.2));
      expect(low.needsReview, isTrue);
      expect(high.probability, greaterThan(0.9));
      expect(high.needsReview, isFalse);
    });
  });
}
