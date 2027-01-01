import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/reference_range_reader.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';

void main() {
  test('reads limits however a lab writes its numbers', () {
    const printed = <String, (double?, double?)>{
      '0,8 - 12': (0.8, 12),
      '3,5–6,5 pmol/L': (3.5, 6.5),
      '0,123 - 0,456': (0.123, 0.456),
      '367-1,328': (367, 1328),
      '1,50,000 - 4,50,000': (150000, 450000),
      '4 000 - 11 000': (4000, 11000),
      '.5 - 1.5': (0.5, 1.5),
      '2.6~36.1 (ng/mL)': (2.6, 36.1),
      '0.2 OR LESS': (null, 0.2),
      '> OR = 40 mg/dL': (40, null),
      '<1-2': (null, 2),
      '≥5.0 <5.0': (null, 5),
      '(Ref Interval: 0-14)': (0, 14),
      '18-60 yrs: 13.0 - 17.0': (13, 17),
      '275 - 295 mOsm/kg': (275, 295),
      'Collected 02-11-2026': (null, null),
      'Tel: +35-911-5473017': (null, null),
      '10-5 mg/dL': (null, null),
    };
    expect({
      for (final text in printed.keys)
        text: (
          ReferenceRangeReader.expression(text).low,
          ReferenceRangeReader.expression(text).high,
        ),
    }, printed);
  });

  test('limits after other words never decide whether a result is normal', () {
    expect(ReferenceRangeReader.limits('Normal: <100').kind, RangeKind.none);
    expect(
      ReferenceRangeReader.limits('<200 200-240 >240 mg/dL').kind,
      RangeKind.none,
    );
    final upper = ReferenceRangeReader.limits('< OR = 17.5 mg/dL');
    expect((upper.high, upper.inclusive), (17.5, true));
    expect(upper.unitResult.unit, 'mg/dL');
  });

  test('a page without word positions reads decimal commas below a result', () {
    final row = HeuristicReportExtractor(MetricNormalizer())
        .extractPageObservations(
          const IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText:
                'Potassium: 3.1 mmol/L\n'
                'Ref. Range:\n'
                '3,5 - 5,1 mmol/L',
            blocks: [],
            isLikelyScanned: false,
          ),
        )
        .single;
    expect((row.refLow, row.refHigh), (3.5, 5.1));
  });
}
