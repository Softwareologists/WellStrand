import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';

void main() {
  late MetricNormalizer normalizer;
  late HeuristicReportExtractor extractor;
  late DraftToFhirMapper mapper;

  setUp(() {
    normalizer = MetricNormalizer();
    extractor = HeuristicReportExtractor(normalizer);
    mapper = DraftToFhirMapper(normalizer);
  });

  test('extracts multi-space tabular Quest-style layout with flags and upper-bound ranges', () async {
    final doc = _docFromText(
      fileName: 'quest_metabolic.pdf',
      text: '''
Quest Diagnostics Laboratory Report
Patient: Jane Doe
DOB: 1990-04-12
Reported: 2026-10-14
Comprehensive Metabolic & Lipid Panel

Test Name                 Result    Flag   Units     Reference Range
Hemoglobin                14.4             g/dL      12.0 - 17.5
Fasting Glucose           118       H      mg/dL     70 - 99
LDL Cholesterol           132       HIGH   mg/dL     < 100
Potassium                 3.2       L      mmol/L    3.5 - 5.1
White Blood Cell Count    6.8              10*3/uL   4.0 - 11.0
''',
    );

    final result = await extractor.extract(doc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(draft.vendorName, contains('Quest Diagnostics'));
    expect(draft.reportDate, equals(DateTime.utc(2026, 10, 14)));
    expect(draft.observations, hasLength(5));

    final glucose = draft.observations[1];
    expect(glucose.canonicalCode, equals('2345-7'));
    expect(glucose.numericValue, equals(118));
    expect(glucose.unit, equals('mg/dL'));
    expect(glucose.refLow, equals(70));
    expect(glucose.refHigh, equals(99));

    final ldl = draft.observations[2];
    expect(ldl.canonicalCode, equals('13457-7'));
    expect(ldl.numericValue, equals(132));
    expect(ldl.refLow, isNull);
    expect(ldl.refHigh, equals(100));

    final potassium = draft.observations[3];
    expect(potassium.rawLabel, equals('Potassium'));
    expect(potassium.numericValue, equals(3.2));
    expect(potassium.unit, equals('mmol/L'));
    expect(potassium.refLow, equals(3.5));
    expect(potassium.refHigh, equals(5.1));
  });

  test('extracts colon key-value layout with parenthesized/bracketed ranges and qualitative values', () async {
    final doc = _docFromText(
      fileName: 'portal_export.pdf',
      text: '''
Apollo Medical Clinic
Report Date: 18 Nov 2026
Thyroid & Glycemic Profile
FBS: 6.1 mmol/L (Ref: 3.9 - 5.5)
HbA1c: 48 mmol/mol [20 - 42]
TSH: 2.1 mIU/L (0.4 - 4.0)
Urine Ketones: Negative
''',
    );

    final result = await extractor.extract(doc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(draft.vendorName, equals('Apollo Medical Clinic'));
    expect(draft.reportDate, equals(DateTime.utc(2026, 11, 18)));
    expect(draft.observations, hasLength(4));

    final fbs = draft.observations[0];
    expect(fbs.canonicalCode, equals('2345-7'));
    expect(fbs.numericValue, equals(6.1));
    expect(fbs.unit, equals('mmol/L'));
    expect(fbs.refLow, equals(3.9));
    expect(fbs.refHigh, equals(5.5));

    final hba1c = draft.observations[1];
    expect(hba1c.canonicalCode, equals('4548-4'));
    expect(hba1c.numericValue, equals(48));
    expect(hba1c.unit, equals('mmol/mol'));
    expect(hba1c.refLow, equals(20));
    expect(hba1c.refHigh, equals(42));

    final ketones = draft.observations[3];
    expect(ketones.rawLabel, equals('Urine Ketones'));
    expect(ketones.textValue, equals('Negative'));
  });

  test('extracts pipe-delimited multi-page report and normalizes via DraftToFhirMapper', () async {
    const doc = IngestedPdfDocument(
      fileName: 'synlab_panel.pdf',
      sha256: 'deadbeef',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
SYNLAB Diagnostics
Collected: 05/12/2026
Analyte | Result | Unit | Reference
Hemoglobin | 142 | g/L | 120 - 175
Creatinine | 88.4 | µmol/L | 53 - 115
Page 1 of 2
''',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: '''
eGFR | 85 | mL/min/1.73m2 | >= 60
Hepatitis B Surface Antigen | Non-Reactive | | Non-Reactive
Page 2 of 2
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final extracted = await extractor.extract(doc);
    expect(extracted, isA<Success<ParsedReportDraft>>());
    final draft = (extracted as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(4));
    expect(draft.observations[2].sourcePage, equals(2));
    expect(draft.observations[2].refLow, equals(60));
    expect(draft.observations[3].textValue, equals('Non-Reactive'));

    final mapped = mapper.map(
      draft: draft,
      patientId: 'p1',
      reportId: 'rep-synlab',
      attachmentSha256: doc.sha256,
    );

    expect(
      mapped.report.provenance.sourceType,
      equals(RecordSourceType.labPdf),
    );
    expect(mapped.report.provenance.sourceName, equals('SYNLAB Diagnostics'));
    expect(mapped.report.attachmentSha256, equals('deadbeef'));
    expect(mapped.observations, hasLength(4));

    final normHb = normalizer.normalizeObservation(mapped.observations[0]);
    expect(normHb.canonicalCode, equals('718-7'));
    expect(normHb.normalizedValue, closeTo(14.2, 0.01));
    expect(normHb.normalizedUnit, equals('g/dL'));
    expect(normHb.interpretation, equals(ObservationInterpretation.normal));

    final normCr = normalizer.normalizeObservation(mapped.observations[1]);
    expect(normCr.canonicalCode, equals('2160-0'));
    expect(normCr.normalizedValue, closeTo(1.0, 0.01));
    expect(normCr.normalizedUnit, equals('mg/dL'));
  });

  test('skips malformed rows, comments, and metadata noise without producing garbage observations', () async {
    final doc = _docFromText(
      fileName: 'noisy_report.pdf',
      text: '''
City Pathology Lab
Patient Name: John Smith
Phone: 555-0199
---
Test         Result     Units     Range
ALT          Pending    U/L       7 - 55
AST          ---        U/L       8 - 48
Comment: Sample slightly hemolyzed
Triglycerides  180  H   mg/dL     < 150
12345
''',
    );

    final result = await extractor.extract(doc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(1));
    expect(draft.observations.first.canonicalCode, equals('2571-8'));
    expect(draft.observations.first.numericValue, equals(180));
  });

  test('reconstructs tabular rows from spatial blocks even when fullText is scrambled and handles bottom-up coordinates', () async {
    const scrambledTopDown = IngestedPdfDocument(
      fileName: 'labsmart_vertical.pdf',
      sha256: 'hash-vertical',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          // Scrambled vertical stream: labels first, values later
          fullText: 'Labsmart LIS\nHemoglobin\nGlucose\n13.6\n98',
          blocks: [
            PdfTextBlock(
              text: 'Labsmart LIS',
              left: 40,
              top: 30,
              right: 200,
              bottom: 44,
            ),
            PdfTextBlock(
              text: 'Test',
              left: 40,
              top: 60,
              right: 90,
              bottom: 74,
            ),
            PdfTextBlock(
              text: 'Result',
              left: 220,
              top: 60,
              right: 260,
              bottom: 74,
            ),
            PdfTextBlock(
              text: 'Units',
              left: 310,
              top: 60,
              right: 350,
              bottom: 74,
            ),
            PdfTextBlock(
              text: 'Reference',
              left: 400,
              top: 60,
              right: 470,
              bottom: 74,
            ),
            // Intentionally unordered blocks on row 1 and row 2
            PdfTextBlock(
              text: '13.6',
              left: 220,
              top: 90,
              right: 250,
              bottom: 104,
            ),
            PdfTextBlock(
              text: 'Hemoglobin',
              left: 40,
              top: 90,
              right: 120,
              bottom: 104,
            ),
            PdfTextBlock(
              text: '12.0 - 15.5',
              left: 400,
              top: 90,
              right: 470,
              bottom: 104,
            ),
            PdfTextBlock(
              text: 'g/dL',
              left: 310,
              top: 90,
              right: 345,
              bottom: 104,
            ),
            PdfTextBlock(
              text: 'Glucose',
              left: 40,
              top: 112,
              right: 95,
              bottom: 126,
            ),
            PdfTextBlock(
              text: '98',
              left: 220,
              top: 112,
              right: 240,
              bottom: 126,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 310,
              top: 112,
              right: 350,
              bottom: 126,
            ),
            PdfTextBlock(
              text: '70 - 99',
              left: 400,
              top: 112,
              right: 450,
              bottom: 126,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );

    final topDownResult = await extractor.extract(scrambledTopDown);
    expect(topDownResult, isA<Success<ParsedReportDraft>>());
    final topDownDraft = (topDownResult as Success<ParsedReportDraft>).value;
    expect(topDownDraft.observations, hasLength(2));
    expect(topDownDraft.observations[0].canonicalCode, equals('718-7'));
    expect(topDownDraft.observations[0].numericValue, equals(13.6));
    expect(topDownDraft.observations[0].unit, equals('g/dL'));
    expect(topDownDraft.observations[0].refLow, equals(12.0));
    expect(topDownDraft.observations[1].canonicalCode, equals('2345-7'));
    expect(topDownDraft.observations[1].numericValue, equals(98));

    // Bottom-up PDF coordinates (higher y = higher on page, top > bottom)
    const bottomUpDoc = IngestedPdfDocument(
      fileName: 'bottom_up.pdf',
      sha256: 'hash-bu',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'unstructured',
          blocks: [
            PdfTextBlock(
              text: 'Creatinine',
              left: 40,
              top: 700,
              right: 110,
              bottom: 688,
            ),
            PdfTextBlock(
              text: '0.85',
              left: 200,
              top: 700,
              right: 230,
              bottom: 688,
            ),
            PdfTextBlock(
              text: 'mg/dL',
              left: 280,
              top: 700,
              right: 320,
              bottom: 688,
            ),
            PdfTextBlock(
              text: '0.6 - 1.2',
              left: 370,
              top: 700,
              right: 430,
              bottom: 688,
            ),
            PdfTextBlock(
              text: 'ALT',
              left: 40,
              top: 680,
              right: 70,
              bottom: 668,
            ),
            PdfTextBlock(
              text: '24',
              left: 200,
              top: 680,
              right: 220,
              bottom: 668,
            ),
            PdfTextBlock(
              text: 'U/L',
              left: 280,
              top: 680,
              right: 310,
              bottom: 668,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );

    final bottomUpResult = await extractor.extract(bottomUpDoc);
    expect(bottomUpResult, isA<Success<ParsedReportDraft>>());
    final bottomUpDraft = (bottomUpResult as Success<ParsedReportDraft>).value;
    expect(bottomUpDraft.observations, hasLength(2));
    expect(bottomUpDraft.observations[0].canonicalCode, equals('2160-0'));
    expect(bottomUpDraft.observations[0].numericValue, equals(0.85));
    expect(bottomUpDraft.observations[1].canonicalCode, equals('1742-6'));
    expect(bottomUpDraft.observations[1].numericValue, equals(24));
  });

  test('reads status rows with their printed flags', () async {
    final doc = _docFromText(
      fileName: 'urine_serology.pdf',
      text: '''
City Pathology Lab
Report Date: 02 Dec 2026
Test | Result | Unit | Reference Range
Pus Cells | 2-4 | /hpf | 0-5
Sugar | ++ | | Nil
HBsAg | Reactive | H | Non Reactive
''',
    );

    final result = await extractor.extract(doc);
    final rows = {
      for (final obs
          in (result as Success<ParsedReportDraft>).value.observations)
        obs.rawLabel: obs,
    };

    final pus = rows['Pus Cells']!;
    expect(pus.numericValue, isNull);
    expect(pus.textValue, '2-4 /hpf');
    expect(pus.refLow, 0);
    expect(pus.refHigh, 5);
    expect(pus.rawReferenceText, '0-5');

    final sugar = rows['Sugar']!;
    expect(sugar.textValue, '++');
    expect(sugar.rawReferenceText, 'Nil');

    final hbsag = rows['HBsAg']!;
    expect(hbsag.textValue, 'Reactive');
    expect(hbsag.printedFlag, 'H');
    expect(hbsag.rawReferenceText, 'Non Reactive');
  });

  test(
    'skips the patient header and page number printed on every page',
    () async {
      final doc = _docFromText(
        fileName: 'apollo.pdf',
        text: '''
Patient Name   : Mr.RAHUL SEN   Collected   : 20/Jan/2025 09:30AM
Age/Gender   : 34 Y 0 M 0 D /M   Received   : 20/Jan/2025 01:34PM
AGE/SEX   :36 Years   Male
Test Name   Result   Unit   Bio. Ref. Interval   Method
HAEMOGLOBIN   14   g/dL   13-17   Spectrophotometer
Page : 1 of 14
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

      expect(draft.observations.map((o) => o.rawLabel), ['HAEMOGLOBIN']);
    },
  );

  test(
    'skips a status count line whose numbers are followed by words, not units',
    () async {
      final doc = _docFromText(
        fileName: 'thyrocare.pdf',
        text: '''
13 Ready   0 Ready with Cancellation   0 Processing   0 Cancelled in Lab
TEST NAME   VALUE   UNITS
SODIUM   141.24   mmol/L
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

      expect(draft.observations.map((o) => o.rawLabel), ['SODIUM']);
    },
  );

  test(
    'skips interpretation bands and method notes printed under a result',
    () async {
      final doc = _docFromText(
        fileName: 'bands.pdf',
        text: '''
TEST NAME   VALUE   UNITS   REFERENCE
TRIGLYCERIDES   149   mg/dL   < 150
Borderline high: 150 - 199
BORDERLINE HIGH   200-239   HIGH   >60
Insufficiency: 20.0 - < 30.0
Prediabetes   100 mg/dl to 125 mg/dl
Diabetes   126 mg/dl or higher
Method:-   2021 CKD EPI Creatinine Equation
PUS CELLS   1-2   /hpf   0-5
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

      expect(draft.observations.map((o) => o.rawLabel), [
        'TRIGLYCERIDES',
        'PUS CELLS',
      ]);
    },
  );

  test(
    'reads a reference range printed on the lines under the result',
    () async {
      final doc = _docFromText(
        fileName: 'thyrocare.pdf',
        text: '''
TEST NAME   VALUE   UNITS
SODIUM   141.24   mmol/L
Bio. Ref. Interval. :
Adults: 136-145 mmol/l
CHLORIDE   104.26   mmol/L
98 - 107
IRON   73   µg/dL
Bio. Ref. Interval. :
Male : 65 - 175
Female : 50 - 170
TIBC   323   µg/dL
Bio. Ref. Interval. :
Male: 225 - 535 µg/dl Female: 215 - 535 µg/dl
HbA1c   5.5   %
Bio. Ref. Interval. :
As per ADA Guidelines   Guidance For Known Diabetics
Below 5.7%   : Normal   Below 6.5% : Good Control
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;
      final rows = {for (final o in draft.observations) o.rawLabel: o};

      expect(rows.keys, ['SODIUM', 'CHLORIDE', 'IRON', 'TIBC', 'HbA1c']);
      expect((rows['SODIUM']!.refLow, rows['SODIUM']!.refHigh), (136, 145));
      expect(rows['SODIUM']!.rawReferenceText, 'Adults: 136-145 mmol/l');
      expect((rows['CHLORIDE']!.refLow, rows['CHLORIDE']!.refHigh), (98, 107));
      expect((rows['IRON']!.refLow, rows['IRON']!.refHigh), (null, null));
      expect((rows['TIBC']!.refLow, rows['TIBC']!.refHigh), (null, null));
      expect((rows['HbA1c']!.refLow, rows['HbA1c']!.refHigh), (null, null));
    },
  );

  test(
    'reads the test name alone when a method column comes before the value',
    () async {
      final doc = _docFromText(
        fileName: 'thyrocare.pdf',
        text: '''
TEST NAME   TECHNOLOGY   VALUE   UNITS
IRON   PHOTOMETRY   73   µg/dL
Bio. Ref. Interval. :
Male : 65 - 175
Female : 50 - 170
Method :   Ferrozine method without deproteinization
TOTAL IRON BINDING CAPACITY (TIBC)   PHOTOMETRY   323   µg/dL
% TRANSFERRIN SATURATION   CALCULATED   23   %
Bio. Ref. Interval. :
13 - 45
HbA1c   H.P.L.C   5.5   %
Bio. Ref. Interval. :
As per ADA Guidelines   Guidance For Known Diabetics
AVERAGE BLOOD GLUCOSE (ABG)   CALCULATED   111   mg/dL
TEST NAME   TECHNOLOGY   VALUE   UNITS   Bio. Ref. Interval.
UREA (CALCULATED)   CALCULATED   19.54   mg/dL   Adult : 17-43
UREA / SR.CREATININE RATIO   CALCULATED   21.01   Ratio   < 52
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

      expect(
        draft.observations.map((o) => (o.rawLabel, o.numericValue)).toList(),
        [
          ('IRON', 73),
          ('TOTAL IRON BINDING CAPACITY (TIBC)', 323),
          ('% TRANSFERRIN SATURATION', 23),
          ('HbA1c', 5.5),
          ('AVERAGE BLOOD GLUCOSE (ABG)', 111),
          ('UREA (CALCULATED)', 19.54),
          ('UREA / SR.CREATININE RATIO', 21.01),
        ],
      );
    },
  );

  test('preserves full test names extending toward METHODOLOGY column for RDW-SD, RDW-CV, and RDWI', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'rdw_block_layout.pdf',
      sha256: 'hash-rdw-block',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'TEST NAME METHODOLOGY VALUE UNITS Bio. Ref. Interval.',
          isLikelyScanned: false,
          blocks: [
            blk('TEST', 44.7, 206.9, 67.1, 214.2),
            blk('NAME', 70.0, 206.9, 95.0, 214.2),
            blk('METHODOLOGY', 241.3, 206.9, 312.4, 214.2),
            blk('VALUE', 361.6, 206.9, 391.3, 214.2),
            blk('UNITS', 426.7, 206.9, 455.4, 214.2),
            blk('Bio. Ref. Interval.', 490.0, 206.9, 560.0, 214.2),
            blk('Red', 44.2, 299.9, 58.9, 307.1),
            blk('Cell', 62.4, 299.9, 76.8, 307.1),
            blk('Distribution', 80.7, 299.9, 129.1, 307.1),
            blk('Width', 132.5, 299.9, 156.5, 307.1),
            blk('-', 160.0, 299.9, 163.0, 307.1),
            blk('SD', 166.0, 299.9, 177.0, 307.1),
            blk('(RDW-SD)', 180.5, 299.9, 222.6, 307.1),
            blk('Calculated', 242.4, 299.9, 285.1, 307.1),
            blk('46.4', 362.4, 299.9, 380.3, 307.1),
            blk('fL', 427.0, 299.9, 435.0, 307.1),
            blk('39-46', 490.0, 299.9, 515.0, 307.1),
            blk('Red', 44.2, 312.9, 58.9, 320.1),
            blk('Cell', 62.4, 312.9, 76.8, 320.1),
            blk('Distribution', 80.7, 312.9, 129.1, 320.1),
            blk('Width', 132.5, 312.9, 156.5, 320.1),
            blk('(RDW', 160.3, 312.9, 183.9, 320.1),
            blk('-', 186.0, 312.9, 189.0, 320.1),
            blk('CV)', 191.0, 312.9, 206.0, 320.1),
            blk('Calculated', 242.4, 312.9, 285.1, 320.1),
            blk('14.2', 363.0, 312.9, 380.3, 320.1),
            blk('%', 427.0, 312.9, 435.0, 320.1),
            blk('11.6-14', 490.0, 312.9, 520.0, 320.1),
            blk('RED', 44.2, 325.7, 58.7, 333.2),
            blk('CELL', 62.2, 325.7, 80.0, 333.2),
            blk('DISTRIBUTION', 83.3, 325.7, 138.5, 333.2),
            blk('WIDTH', 142.1, 325.7, 167.3, 333.2),
            blk('INDEX', 171.2, 325.7, 194.7, 333.2),
            blk('(RDWI)', 198.2, 325.7, 225.0, 333.2),
            blk('Calculated', 242.4, 325.7, 280.2, 333.2),
            blk('255.5', 362.7, 325.7, 383.3, 333.2),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(
      draft.observations
          .map((o) => (o.rawLabel, o.numericValue, o.unit))
          .toList(),
      [
        ('Red Cell Distribution Width - SD (RDW-SD)', 46.4, 'fL'),
        ('Red Cell Distribution Width (RDW - CV)', 14.2, '%'),
        ('RED CELL DISTRIBUTION WIDTH INDEX (RDWI)', 255.5, null),
      ],
    );
  });

  test('preserves full test names extending toward METHODOLOGY column for RDW-SD, RDW-CV, and RDWI', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'rdw_block_layout.pdf',
      sha256: 'hash-rdw-block',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'TEST NAME METHODOLOGY VALUE UNITS Bio. Ref. Interval.',
          isLikelyScanned: false,
          blocks: [
            blk('TEST', 44.7, 206.9, 67.1, 214.2),
            blk('NAME', 70.0, 206.9, 95.0, 214.2),
            blk('METHODOLOGY', 241.3, 206.9, 312.4, 214.2),
            blk('VALUE', 361.6, 206.9, 391.3, 214.2),
            blk('UNITS', 426.7, 206.9, 455.4, 214.2),
            blk('Bio. Ref. Interval.', 490.0, 206.9, 560.0, 214.2),
            blk('Red', 44.2, 299.9, 58.9, 307.1),
            blk('Cell', 62.4, 299.9, 76.8, 307.1),
            blk('Distribution', 80.7, 299.9, 129.1, 307.1),
            blk('Width', 132.5, 299.9, 156.5, 307.1),
            blk('-', 160.0, 299.9, 163.0, 307.1),
            blk('SD', 166.0, 299.9, 177.0, 307.1),
            blk('(RDW-SD)', 180.5, 299.9, 222.6, 307.1),
            blk('Calculated', 242.4, 299.9, 285.1, 307.1),
            blk('46.4', 362.4, 299.9, 380.3, 307.1),
            blk('fL', 427.0, 299.9, 435.0, 307.1),
            blk('39-46', 490.0, 299.9, 515.0, 307.1),
            blk('Red', 44.2, 312.9, 58.9, 320.1),
            blk('Cell', 62.4, 312.9, 76.8, 320.1),
            blk('Distribution', 80.7, 312.9, 129.1, 320.1),
            blk('Width', 132.5, 312.9, 156.5, 320.1),
            blk('(RDW', 160.3, 312.9, 183.9, 320.1),
            blk('-', 186.0, 312.9, 189.0, 320.1),
            blk('CV)', 191.0, 312.9, 206.0, 320.1),
            blk('Calculated', 242.4, 312.9, 285.1, 320.1),
            blk('14.2', 363.0, 312.9, 380.3, 320.1),
            blk('%', 427.0, 312.9, 435.0, 320.1),
            blk('11.6-14', 490.0, 312.9, 520.0, 320.1),
            blk('RED', 44.2, 325.7, 58.7, 333.2),
            blk('CELL', 62.2, 325.7, 80.0, 333.2),
            blk('DISTRIBUTION', 83.3, 325.7, 138.5, 333.2),
            blk('WIDTH', 142.1, 325.7, 167.3, 333.2),
            blk('INDEX', 171.2, 325.7, 194.7, 333.2),
            blk('(RDWI)', 198.2, 325.7, 225.0, 333.2),
            blk('Calculated', 242.4, 325.7, 280.2, 333.2),
            blk('255.5', 362.7, 325.7, 383.3, 333.2),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(
      draft.observations
          .map((o) => (o.rawLabel, o.numericValue, o.unit))
          .toList(),
      [
        ('Red Cell Distribution Width - SD (RDW-SD)', 46.4, 'fL'),
        ('Red Cell Distribution Width (RDW - CV)', 14.2, '%'),
        ('RED CELL DISTRIBUTION WIDTH INDEX (RDWI)', 255.5, null),
      ],
    );
  });

  test('skips page 12 NCEP ATP III reference table while preserving all 10 lipid rows with inline refs', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final blocks = <PdfTextBlock>[
      // Main table header
      blk('TEST NAME', 44, 210, 100, 220),
      blk('TECHNOLOGY', 262, 210, 326, 220),
      blk('VALUE', 370, 210, 400, 220),
      blk('UNITS', 432, 210, 462, 220),
      blk('Bio. Ref. Interval', 488, 210, 565, 220),
      // 10 lipid rows
      blk('TOTAL CHOLESTEROL', 44, 226, 145, 236),
      blk('PHOTOMETRY', 262, 226, 326, 236),
      blk('148', 370, 226, 388, 236),
      blk('mg/dL', 432, 226, 460, 236),
      blk('< 200', 488, 226, 516, 236),
      blk('HDL CHOLESTEROL - DIRECT', 44, 240, 175, 250),
      blk('PHOTOMETRY', 262, 240, 326, 250),
      blk('39', 370, 240, 383, 250),
      blk('mg/dL', 432, 240, 460, 250),
      blk('40-60', 488, 240, 516, 250),
      blk('LDL CHOLESTEROL - DIRECT', 44, 254, 175, 264),
      blk('PHOTOMETRY', 262, 254, 326, 264),
      blk('87', 370, 254, 383, 264),
      blk('mg/dL', 432, 254, 460, 264),
      blk('< 100', 488, 254, 516, 264),
      blk('TRIGLYCERIDES', 44, 268, 120, 278),
      blk('PHOTOMETRY', 262, 268, 326, 278),
      blk('184', 370, 268, 388, 278),
      blk('mg/dL', 432, 268, 460, 278),
      blk('< 150', 488, 268, 516, 278),
      blk('TC/ HDL CHOLESTEROL RATIO', 44, 282, 185, 292),
      blk('CALCULATED', 262, 282, 324, 292),
      blk('3.8', 370, 282, 385, 292),
      blk('Ratio', 432, 282, 456, 292),
      blk('3 - 5', 488, 282, 512, 292),
      blk('TRIG / HDL RATIO', 44, 296, 130, 306),
      blk('CALCULATED', 262, 296, 324, 306),
      blk('4.74', 370, 296, 391, 306),
      blk('Ratio', 432, 296, 456, 306),
      blk('< 3.12', 488, 296, 520, 306),
      blk('LDL / HDL RATIO', 44, 310, 125, 320),
      blk('CALCULATED', 262, 310, 324, 320),
      blk('2.2', 370, 310, 385, 320),
      blk('Ratio', 432, 310, 456, 320),
      blk('1.5-3.5', 488, 310, 522, 320),
      blk('HDL / LDL RATIO', 44, 324, 125, 334),
      blk('CALCULATED', 262, 324, 324, 334),
      blk('0.45', 370, 324, 391, 334),
      blk('Ratio', 432, 324, 456, 334),
      blk('> 0.40', 488, 324, 520, 334),
      blk('NON-HDL CHOLESTEROL', 44, 338, 165, 348),
      blk('CALCULATED', 262, 338, 324, 348),
      blk('109.66', 370, 338, 400, 348),
      blk('mg/dL', 432, 338, 460, 348),
      blk('< 160', 488, 338, 516, 348),
      blk('VLDL CHOLESTEROL', 44, 352, 145, 362),
      blk('CALCULATED', 262, 352, 324, 362),
      blk('36.75', 370, 352, 396, 362),
      blk('mg/dL', 432, 352, 460, 362),
      blk('5 - 40', 488, 352, 516, 362),
      // Footer notes and Method section
      blk('Please correlate with clinical conditions.', 44, 370, 230, 380),
      blk('Method :', 44, 392, 90, 402),
      blk(
        'CHOL - Cholesterol Oxidase, Esterase, Peroxidase',
        44,
        408,
        255,
        418,
      ),
      // Multi-analyte NCEP ATP III reference range table
      blk(
        '*REFERENCE RANGES AS PER NCEP ATP III GUIDELINES:',
        46,
        516,
        260,
        525,
      ),
      blk('TOTAL CHOLESTEROL', 46, 532, 138, 541),
      blk('(mg/dl)', 164, 532, 198, 541),
      blk('HDL', 208, 532, 228, 541),
      blk('(mg/dl)', 256, 532, 290, 541),
      blk('LDL', 298, 532, 316, 541),
      blk('(mg/dl)', 386, 532, 420, 541),
      blk('TRIGLYCERIDES', 430, 532, 502, 541),
      blk('(mg/dl)', 524, 532, 558, 541),
      blk('DESIRABLE', 46, 548, 95, 557),
      blk('<200', 164, 548, 188, 557),
      blk('LOW', 208, 548, 228, 557),
      blk('<40', 256, 548, 275, 557),
      blk('OPTIMAL', 298, 548, 336, 557),
      blk('<100', 386, 548, 410, 557),
      blk('NORMAL', 430, 548, 468, 557),
      blk('<150', 524, 548, 548, 557),
      blk('BORDERLINE HIGH', 46, 562, 126, 571),
      blk('200-239', 164, 562, 198, 571),
      blk('HIGH', 208, 562, 232, 571),
      blk('>60', 256, 562, 275, 571),
      blk('NEAR OPTIMAL', 298, 562, 366, 571),
      blk('100-129', 386, 562, 420, 571),
      blk('BORDERLINE HIGH', 430, 562, 510, 571),
      blk('150-199', 524, 562, 558, 571),
      blk('HIGH', 46, 576, 70, 585),
      blk('>240', 164, 576, 188, 585),
      blk('BORDERLINE HIGH', 298, 576, 378, 585),
      blk('130-159', 386, 576, 420, 585),
      blk('HIGH', 430, 576, 454, 585),
      blk('200-499', 524, 576, 558, 585),
      blk('HIGH', 298, 590, 322, 599),
      blk('160-189', 386, 590, 420, 599),
      blk('VERY HIGH', 430, 590, 478, 599),
      blk('>500', 524, 590, 548, 599),
      blk('VERY HIGH', 298, 604, 346, 613),
      blk('>190', 386, 604, 410, 613),
      blk(
        'Alert !!! 10-12 hours fasting is mandatory for lipid parameters.',
        46,
        624,
        350,
        633,
      ),
    ];

    final doc = IngestedPdfDocument(
      fileName: 'lipid_page12.pdf',
      sha256: 'hash-lipid-p12',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 12,
          width: 595,
          height: 842,
          fullText: 'LIPID PROFILE TEST NAME TECHNOLOGY VALUE UNITS Bio. Ref. Interval',
          isLikelyScanned: false,
          blocks: blocks,
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(10));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel.keys, [
      'TOTAL CHOLESTEROL',
      'HDL CHOLESTEROL - DIRECT',
      'LDL CHOLESTEROL - DIRECT',
      'TRIGLYCERIDES',
      'TC/ HDL CHOLESTEROL RATIO',
      'TRIG / HDL RATIO',
      'LDL / HDL RATIO',
      'HDL / LDL RATIO',
      'NON-HDL CHOLESTEROL',
      'VLDL CHOLESTEROL',
    ]);
    expect(byLabel['TOTAL CHOLESTEROL']!.numericValue, 148);
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['HDL CHOLESTEROL - DIRECT']!.refLow, 40);
    expect(byLabel['HDL CHOLESTEROL - DIRECT']!.refHigh, 60);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refHigh, 100);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
  });

  test('backfills missing inline refs from a multi-analyte NCEP ATP III reference table without mis-matching derived rows', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final blocks = <PdfTextBlock>[
      blk('TEST NAME', 44, 210, 100, 220),
      blk('TECHNOLOGY', 262, 210, 326, 220),
      blk('VALUE', 370, 210, 400, 220),
      blk('UNITS', 432, 210, 462, 220),
      blk('TOTAL CHOLESTEROL', 44, 226, 145, 236),
      blk('PHOTOMETRY', 262, 226, 326, 236),
      blk('148', 370, 226, 388, 236),
      blk('mg/dL', 432, 226, 460, 236),
      blk('LDL CHOLESTEROL - DIRECT', 44, 240, 175, 250),
      blk('PHOTOMETRY', 262, 240, 326, 250),
      blk('87', 370, 240, 383, 250),
      blk('mg/dL', 432, 240, 460, 250),
      blk('TRIGLYCERIDES', 44, 254, 120, 264),
      blk('PHOTOMETRY', 262, 254, 326, 264),
      blk('184', 370, 254, 388, 264),
      blk('mg/dL', 432, 254, 460, 264),
      blk('TC/ HDL CHOLESTEROL RATIO', 44, 268, 185, 278),
      blk('CALCULATED', 262, 268, 324, 278),
      blk('3.8', 370, 268, 385, 278),
      blk('Ratio', 432, 268, 456, 278),
      blk('NON-HDL CHOLESTEROL', 44, 282, 165, 292),
      blk('CALCULATED', 262, 282, 324, 292),
      blk('109.66', 370, 282, 400, 292),
      blk('mg/dL', 432, 282, 460, 292),
      blk('VLDL CHOLESTEROL', 44, 296, 145, 306),
      blk('CALCULATED', 262, 296, 324, 306),
      blk('36.75', 370, 296, 396, 306),
      blk('mg/dL', 432, 296, 460, 306),
      blk(
        '*REFERENCE RANGES AS PER NCEP ATP III GUIDELINES:',
        46,
        330,
        260,
        339,
      ),
      blk('TOTAL CHOLESTEROL', 46, 346, 138, 355),
      blk('(mg/dl)', 164, 346, 198, 355),
      blk('HDL', 208, 346, 228, 355),
      blk('(mg/dl)', 256, 346, 290, 355),
      blk('LDL', 298, 346, 316, 355),
      blk('(mg/dl)', 386, 346, 420, 355),
      blk('TRIGLYCERIDES', 430, 346, 502, 355),
      blk('(mg/dl)', 524, 346, 558, 355),
      blk('DESIRABLE', 46, 362, 95, 371),
      blk('<200', 164, 362, 188, 371),
      blk('LOW', 208, 362, 228, 371),
      blk('<40', 256, 362, 275, 371),
      blk('OPTIMAL', 298, 362, 336, 371),
      blk('<100', 386, 362, 410, 371),
      blk('NORMAL', 430, 362, 468, 371),
      blk('<150', 524, 362, 548, 371),
      blk('BORDERLINE HIGH', 46, 376, 126, 385),
      blk('200-239', 164, 376, 198, 385),
      blk('HIGH', 208, 376, 232, 385),
      blk('>60', 256, 376, 275, 385),
      blk('NEAR OPTIMAL', 298, 376, 366, 385),
      blk('100-129', 386, 376, 420, 385),
      blk('BORDERLINE HIGH', 430, 376, 510, 385),
      blk('150-199', 524, 376, 558, 385),
      blk('HIGH', 46, 390, 70, 399),
      blk('>240', 164, 390, 188, 399),
      blk('BORDERLINE HIGH', 298, 390, 378, 399),
      blk('130-159', 386, 390, 420, 399),
      blk('HIGH', 430, 390, 454, 399),
      blk('200-499', 524, 390, 558, 399),
      blk('VERY HIGH', 298, 404, 346, 413),
      blk('>190', 386, 404, 410, 413),
      blk('VERY HIGH', 430, 404, 478, 413),
      blk('>500', 524, 404, 548, 413),
    ];

    final doc = IngestedPdfDocument(
      fileName: 'lipid_backfill.pdf',
      sha256: 'hash-lipid-backfill',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 12,
          width: 595,
          height: 842,
          fullText: 'LIPID PROFILE TEST NAME TECHNOLOGY VALUE UNITS',
          isLikelyScanned: false,
          blocks: blocks,
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(6));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refLow, isNull);
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refLow, isNull);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refHigh, 100);
    expect(byLabel['TRIGLYCERIDES']!.refLow, isNull);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['TC/ HDL CHOLESTEROL RATIO']!.rawReferenceText, isNull);
    expect(byLabel['NON-HDL CHOLESTEROL']!.rawReferenceText, isNull);
    expect(byLabel['VLDL CHOLESTEROL']!.rawReferenceText, isNull);
  });

  test('parses page 18 two-column below-row fasting glucose reference table with large vertical gap', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'glucose_page18.pdf',
      sha256: 'hash-glucose-p18',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 18,
          width: 595,
          height: 842,
          fullText: 'TEST NAME TECHNOLOGY VALUE UNITS',
          isLikelyScanned: false,
          blocks: [
            blk('TEST NAME', 44, 210, 100, 220),
            blk('TECHNOLOGY', 298, 210, 362, 220),
            blk('VALUE', 426, 210, 456, 220),
            blk('UNITS', 484, 210, 514, 220),
            blk('FASTING BLOOD SUGAR(GLUCOSE)', 44, 232, 212, 242),
            blk('PHOTOMETRY', 298, 232, 362, 242),
            blk('70', 426, 232, 439, 242),
            blk('mg/dL', 484, 232, 512, 242),
            // Large (~55pt) whitespace before ref cue
            blk('Bio. Ref. Interval. :-', 44, 287, 136, 297),
            blk(
              'As per ADA Guideline: Fasting Plasma Glucose (FPG)',
              50,
              312,
              280,
              322,
            ),
            blk('Normal', 50, 329, 86, 339),
            blk('70 to 100 mg/dl', 142, 329, 216, 339),
            blk('Prediabetes', 50, 346, 104, 356),
            blk('100 mg/dl to 125 mg/dl', 142, 346, 246, 356),
            blk('Diabetes', 50, 363, 92, 373),
            blk('126 mg/dl or higher', 142, 363, 232, 373),
            blk('Note :', 44, 392, 74, 402),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(1));
    final obs = draft.observations.first;
    expect(obs.rawLabel, 'FASTING BLOOD SUGAR(GLUCOSE)');
    expect(obs.numericValue, 70);
    expect(obs.unit, 'mg/dL');
    expect(obs.refLow, 70);
    expect(obs.refHigh, 100);
    expect(obs.needsReview, isFalse);
  });

  test('MultiLineRangeParser.parseSingleRangeExpr handles mid-range units and trailing comparators', () {
    final betweenWithUnit = MultiLineRangeParser.parseSingleRangeExpr(
      '100 mg/dl to 125 mg/dl',
    );
    expect(betweenWithUnit.ok, isTrue);
    expect(betweenWithUnit.low, 100);
    expect(betweenWithUnit.high, 125);

    final orHigher = MultiLineRangeParser.parseSingleRangeExpr(
      '126 mg/dl or higher',
    );
    expect(orHigher.ok, isTrue);
    expect(orHigher.low, 126);
    expect(orHigher.high, isNull);
  });

  test('skips page 12 NCEP ATP III reference table while preserving all 10 lipid rows with inline refs', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final blocks = <PdfTextBlock>[
      // Main table header
      blk('TEST NAME', 44, 210, 100, 220),
      blk('TECHNOLOGY', 262, 210, 326, 220),
      blk('VALUE', 370, 210, 400, 220),
      blk('UNITS', 432, 210, 462, 220),
      blk('Bio. Ref. Interval', 488, 210, 565, 220),
      // 10 lipid rows
      blk('TOTAL CHOLESTEROL', 44, 226, 145, 236),
      blk('PHOTOMETRY', 262, 226, 326, 236),
      blk('148', 370, 226, 388, 236),
      blk('mg/dL', 432, 226, 460, 236),
      blk('< 200', 488, 226, 516, 236),
      blk('HDL CHOLESTEROL - DIRECT', 44, 240, 175, 250),
      blk('PHOTOMETRY', 262, 240, 326, 250),
      blk('39', 370, 240, 383, 250),
      blk('mg/dL', 432, 240, 460, 250),
      blk('40-60', 488, 240, 516, 250),
      blk('LDL CHOLESTEROL - DIRECT', 44, 254, 175, 264),
      blk('PHOTOMETRY', 262, 254, 326, 264),
      blk('87', 370, 254, 383, 264),
      blk('mg/dL', 432, 254, 460, 264),
      blk('< 100', 488, 254, 516, 264),
      blk('TRIGLYCERIDES', 44, 268, 120, 278),
      blk('PHOTOMETRY', 262, 268, 326, 278),
      blk('184', 370, 268, 388, 278),
      blk('mg/dL', 432, 268, 460, 278),
      blk('< 150', 488, 268, 516, 278),
      blk('TC/ HDL CHOLESTEROL RATIO', 44, 282, 185, 292),
      blk('CALCULATED', 262, 282, 324, 292),
      blk('3.8', 370, 282, 385, 292),
      blk('Ratio', 432, 282, 456, 292),
      blk('3 - 5', 488, 282, 512, 292),
      blk('TRIG / HDL RATIO', 44, 296, 130, 306),
      blk('CALCULATED', 262, 296, 324, 306),
      blk('4.74', 370, 296, 391, 306),
      blk('Ratio', 432, 296, 456, 306),
      blk('< 3.12', 488, 296, 520, 306),
      blk('LDL / HDL RATIO', 44, 310, 125, 320),
      blk('CALCULATED', 262, 310, 324, 320),
      blk('2.2', 370, 310, 385, 320),
      blk('Ratio', 432, 310, 456, 320),
      blk('1.5-3.5', 488, 310, 522, 320),
      blk('HDL / LDL RATIO', 44, 324, 125, 334),
      blk('CALCULATED', 262, 324, 324, 334),
      blk('0.45', 370, 324, 391, 334),
      blk('Ratio', 432, 324, 456, 334),
      blk('> 0.40', 488, 324, 520, 334),
      blk('NON-HDL CHOLESTEROL', 44, 338, 165, 348),
      blk('CALCULATED', 262, 338, 324, 348),
      blk('109.66', 370, 338, 400, 348),
      blk('mg/dL', 432, 338, 460, 348),
      blk('< 160', 488, 338, 516, 348),
      blk('VLDL CHOLESTEROL', 44, 352, 145, 362),
      blk('CALCULATED', 262, 352, 324, 362),
      blk('36.75', 370, 352, 396, 362),
      blk('mg/dL', 432, 352, 460, 362),
      blk('5 - 40', 488, 352, 516, 362),
      // Footer notes and Method section
      blk('Please correlate with clinical conditions.', 44, 370, 230, 380),
      blk('Method :', 44, 392, 90, 402),
      blk(
        'CHOL - Cholesterol Oxidase, Esterase, Peroxidase',
        44,
        408,
        255,
        418,
      ),
      // Multi-analyte NCEP ATP III reference range table
      blk(
        '*REFERENCE RANGES AS PER NCEP ATP III GUIDELINES:',
        46,
        516,
        260,
        525,
      ),
      blk('TOTAL CHOLESTEROL', 46, 532, 138, 541),
      blk('(mg/dl)', 164, 532, 198, 541),
      blk('HDL', 208, 532, 228, 541),
      blk('(mg/dl)', 256, 532, 290, 541),
      blk('LDL', 298, 532, 316, 541),
      blk('(mg/dl)', 386, 532, 420, 541),
      blk('TRIGLYCERIDES', 430, 532, 502, 541),
      blk('(mg/dl)', 524, 532, 558, 541),
      blk('DESIRABLE', 46, 548, 95, 557),
      blk('<200', 164, 548, 188, 557),
      blk('LOW', 208, 548, 228, 557),
      blk('<40', 256, 548, 275, 557),
      blk('OPTIMAL', 298, 548, 336, 557),
      blk('<100', 386, 548, 410, 557),
      blk('NORMAL', 430, 548, 468, 557),
      blk('<150', 524, 548, 548, 557),
      blk('BORDERLINE HIGH', 46, 562, 126, 571),
      blk('200-239', 164, 562, 198, 571),
      blk('HIGH', 208, 562, 232, 571),
      blk('>60', 256, 562, 275, 571),
      blk('NEAR OPTIMAL', 298, 562, 366, 571),
      blk('100-129', 386, 562, 420, 571),
      blk('BORDERLINE HIGH', 430, 562, 510, 571),
      blk('150-199', 524, 562, 558, 571),
      blk('HIGH', 46, 576, 70, 585),
      blk('>240', 164, 576, 188, 585),
      blk('BORDERLINE HIGH', 298, 576, 378, 585),
      blk('130-159', 386, 576, 420, 585),
      blk('HIGH', 430, 576, 454, 585),
      blk('200-499', 524, 576, 558, 585),
      blk('HIGH', 298, 590, 322, 599),
      blk('160-189', 386, 590, 420, 599),
      blk('VERY HIGH', 430, 590, 478, 599),
      blk('>500', 524, 590, 548, 599),
      blk('VERY HIGH', 298, 604, 346, 613),
      blk('>190', 386, 604, 410, 613),
      blk(
        'Alert !!! 10-12 hours fasting is mandatory for lipid parameters.',
        46,
        624,
        350,
        633,
      ),
    ];

    final doc = IngestedPdfDocument(
      fileName: 'lipid_page12.pdf',
      sha256: 'hash-lipid-p12',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 12,
          width: 595,
          height: 842,
          fullText: 'LIPID PROFILE TEST NAME TECHNOLOGY VALUE UNITS Bio. Ref. Interval',
          isLikelyScanned: false,
          blocks: blocks,
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(10));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel.keys, [
      'TOTAL CHOLESTEROL',
      'HDL CHOLESTEROL - DIRECT',
      'LDL CHOLESTEROL - DIRECT',
      'TRIGLYCERIDES',
      'TC/ HDL CHOLESTEROL RATIO',
      'TRIG / HDL RATIO',
      'LDL / HDL RATIO',
      'HDL / LDL RATIO',
      'NON-HDL CHOLESTEROL',
      'VLDL CHOLESTEROL',
    ]);
    expect(byLabel['TOTAL CHOLESTEROL']!.numericValue, 148);
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['HDL CHOLESTEROL - DIRECT']!.refLow, 40);
    expect(byLabel['HDL CHOLESTEROL - DIRECT']!.refHigh, 60);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refHigh, 100);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
  });

  test('backfills missing inline refs from a multi-analyte NCEP ATP III reference table without mis-matching derived rows', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final blocks = <PdfTextBlock>[
      blk('TEST NAME', 44, 210, 100, 220),
      blk('TECHNOLOGY', 262, 210, 326, 220),
      blk('VALUE', 370, 210, 400, 220),
      blk('UNITS', 432, 210, 462, 220),
      blk('TOTAL CHOLESTEROL', 44, 226, 145, 236),
      blk('PHOTOMETRY', 262, 226, 326, 236),
      blk('148', 370, 226, 388, 236),
      blk('mg/dL', 432, 226, 460, 236),
      blk('LDL CHOLESTEROL - DIRECT', 44, 240, 175, 250),
      blk('PHOTOMETRY', 262, 240, 326, 250),
      blk('87', 370, 240, 383, 250),
      blk('mg/dL', 432, 240, 460, 250),
      blk('TRIGLYCERIDES', 44, 254, 120, 264),
      blk('PHOTOMETRY', 262, 254, 326, 264),
      blk('184', 370, 254, 388, 264),
      blk('mg/dL', 432, 254, 460, 264),
      blk('TC/ HDL CHOLESTEROL RATIO', 44, 268, 185, 278),
      blk('CALCULATED', 262, 268, 324, 278),
      blk('3.8', 370, 268, 385, 278),
      blk('Ratio', 432, 268, 456, 278),
      blk('NON-HDL CHOLESTEROL', 44, 282, 165, 292),
      blk('CALCULATED', 262, 282, 324, 292),
      blk('109.66', 370, 282, 400, 292),
      blk('mg/dL', 432, 282, 460, 292),
      blk('VLDL CHOLESTEROL', 44, 296, 145, 306),
      blk('CALCULATED', 262, 296, 324, 306),
      blk('36.75', 370, 296, 396, 306),
      blk('mg/dL', 432, 296, 460, 306),
      blk(
        '*REFERENCE RANGES AS PER NCEP ATP III GUIDELINES:',
        46,
        330,
        260,
        339,
      ),
      blk('TOTAL CHOLESTEROL', 46, 346, 138, 355),
      blk('(mg/dl)', 164, 346, 198, 355),
      blk('HDL', 208, 346, 228, 355),
      blk('(mg/dl)', 256, 346, 290, 355),
      blk('LDL', 298, 346, 316, 355),
      blk('(mg/dl)', 386, 346, 420, 355),
      blk('TRIGLYCERIDES', 430, 346, 502, 355),
      blk('(mg/dl)', 524, 346, 558, 355),
      blk('DESIRABLE', 46, 362, 95, 371),
      blk('<200', 164, 362, 188, 371),
      blk('LOW', 208, 362, 228, 371),
      blk('<40', 256, 362, 275, 371),
      blk('OPTIMAL', 298, 362, 336, 371),
      blk('<100', 386, 362, 410, 371),
      blk('NORMAL', 430, 362, 468, 371),
      blk('<150', 524, 362, 548, 371),
      blk('BORDERLINE HIGH', 46, 376, 126, 385),
      blk('200-239', 164, 376, 198, 385),
      blk('HIGH', 208, 376, 232, 385),
      blk('>60', 256, 376, 275, 385),
      blk('NEAR OPTIMAL', 298, 376, 366, 385),
      blk('100-129', 386, 376, 420, 385),
      blk('BORDERLINE HIGH', 430, 376, 510, 385),
      blk('150-199', 524, 376, 558, 385),
      blk('HIGH', 46, 390, 70, 399),
      blk('>240', 164, 390, 188, 399),
      blk('BORDERLINE HIGH', 298, 390, 378, 399),
      blk('130-159', 386, 390, 420, 399),
      blk('HIGH', 430, 390, 454, 399),
      blk('200-499', 524, 390, 558, 399),
      blk('VERY HIGH', 298, 404, 346, 413),
      blk('>190', 386, 404, 410, 413),
      blk('VERY HIGH', 430, 404, 478, 413),
      blk('>500', 524, 404, 548, 413),
    ];

    final doc = IngestedPdfDocument(
      fileName: 'lipid_backfill.pdf',
      sha256: 'hash-lipid-backfill',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 12,
          width: 595,
          height: 842,
          fullText: 'LIPID PROFILE TEST NAME TECHNOLOGY VALUE UNITS',
          isLikelyScanned: false,
          blocks: blocks,
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(6));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refLow, isNull);
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refLow, isNull);
    expect(byLabel['LDL CHOLESTEROL - DIRECT']!.refHigh, 100);
    expect(byLabel['TRIGLYCERIDES']!.refLow, isNull);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['TC/ HDL CHOLESTEROL RATIO']!.rawReferenceText, isNull);
    expect(byLabel['NON-HDL CHOLESTEROL']!.rawReferenceText, isNull);
    expect(byLabel['VLDL CHOLESTEROL']!.rawReferenceText, isNull);
  });

  test('parses page 18 two-column below-row fasting glucose reference table with large vertical gap', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'glucose_page18.pdf',
      sha256: 'hash-glucose-p18',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 18,
          width: 595,
          height: 842,
          fullText: 'TEST NAME TECHNOLOGY VALUE UNITS',
          isLikelyScanned: false,
          blocks: [
            blk('TEST NAME', 44, 210, 100, 220),
            blk('TECHNOLOGY', 298, 210, 362, 220),
            blk('VALUE', 426, 210, 456, 220),
            blk('UNITS', 484, 210, 514, 220),
            blk('FASTING BLOOD SUGAR(GLUCOSE)', 44, 232, 212, 242),
            blk('PHOTOMETRY', 298, 232, 362, 242),
            blk('70', 426, 232, 439, 242),
            blk('mg/dL', 484, 232, 512, 242),
            // Large (~55pt) whitespace before ref cue
            blk('Bio. Ref. Interval. :-', 44, 287, 136, 297),
            blk(
              'As per ADA Guideline: Fasting Plasma Glucose (FPG)',
              50,
              312,
              280,
              322,
            ),
            blk('Normal', 50, 329, 86, 339),
            blk('70 to 100 mg/dl', 142, 329, 216, 339),
            blk('Prediabetes', 50, 346, 104, 356),
            blk('100 mg/dl to 125 mg/dl', 142, 346, 246, 356),
            blk('Diabetes', 50, 363, 92, 373),
            blk('126 mg/dl or higher', 142, 363, 232, 373),
            blk('Note :', 44, 392, 74, 402),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(1));
    final obs = draft.observations.first;
    expect(obs.rawLabel, 'FASTING BLOOD SUGAR(GLUCOSE)');
    expect(obs.numericValue, 70);
    expect(obs.unit, 'mg/dL');
    expect(obs.refLow, 70);
    expect(obs.refHigh, 100);
    expect(obs.needsReview, isFalse);
  });

  test('MultiLineRangeParser.parseSingleRangeExpr handles mid-range units and trailing comparators', () {
    final betweenWithUnit = MultiLineRangeParser.parseSingleRangeExpr(
      '100 mg/dl to 125 mg/dl',
    );
    expect(betweenWithUnit.ok, isTrue);
    expect(betweenWithUnit.low, 100);
    expect(betweenWithUnit.high, 125);

    final orHigher = MultiLineRangeParser.parseSingleRangeExpr(
      '126 mg/dl or higher',
    );
    expect(orHigher.ok, isTrue);
    expect(orHigher.low, 126);
    expect(orHigher.high, isNull);
  });

  test('skips row-oriented multi-analyte reference table while preserving inline lipid rows', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'row_oriented_inline.pdf',
      sha256: 'hash-row-inline',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 4,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Bio. Ref. Interval Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Bio. Ref. Interval', 370, 210, 450, 220),
            blk('Method', 480, 210, 520, 220),
            blk('TOTAL CHOLESTEROL', 40, 228, 150, 238),
            blk('174', 220, 228, 240, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('<200', 370, 228, 396, 238),
            blk('CHO-POD', 480, 228, 528, 238),
            blk('TRIGLYCERIDES', 40, 244, 125, 254),
            blk('225', 220, 244, 240, 254),
            blk('mg/dL', 300, 244, 330, 254),
            blk('<150', 370, 244, 396, 254),
            blk('GPO-POD', 480, 244, 528, 254),
            blk('HDL CHOLESTEROL', 40, 260, 140, 270),
            blk('47', 220, 260, 235, 270),
            blk('mg/dL', 300, 260, 330, 270),
            blk('40-60', 370, 260, 400, 270),
            blk('Enzymatic', 480, 260, 530, 270),
            blk('NON-HDL CHOLESTEROL', 40, 276, 165, 286),
            blk('127', 220, 276, 240, 286),
            blk('mg/dL', 300, 276, 330, 286),
            blk('<130', 370, 276, 396, 286),
            blk('Calculated', 480, 276, 530, 286),
            blk('LDL CHOLESTEROL', 40, 292, 140, 302),
            blk('82.3', 220, 292, 242, 302),
            blk('mg/dL', 300, 292, 330, 302),
            blk('<100', 370, 292, 396, 302),
            blk('Calculated', 480, 292, 530, 302),
            blk('VLDL CHOLESTEROL', 40, 308, 145, 318),
            blk('45', 220, 308, 235, 318),
            blk('mg/dL', 300, 308, 330, 318),
            blk('<30', 370, 308, 390, 318),
            blk('Calculated', 480, 308, 530, 318),
            blk('CHOL / HDL RATIO', 40, 324, 140, 334),
            blk('3.73', 220, 324, 242, 334),
            blk('0-4.97', 370, 324, 405, 334),
            blk('Calculated', 480, 324, 530, 334),
            blk('ATHEROGENIC INDEX (AIP)', 40, 340, 175, 350),
            blk('0.32', 220, 340, 242, 350),
            blk('<0.11', 370, 340, 398, 350),
            blk('Calculated', 480, 340, 530, 350),
            blk('Comment:', 40, 368, 90, 378),
            blk(
              'Reference Interval as per Adult Treatment Panel III.',
              40,
              384,
              300,
              394,
            ),
            blk('Desirable', 190, 408, 240, 418),
            blk('Borderline High', 310, 408, 385, 418),
            blk('High', 410, 408, 435, 418),
            blk('Very High', 480, 408, 530, 418),
            blk('TOTAL CHOLESTEROL', 40, 426, 150, 436),
            blk('< 200', 190, 426, 220, 436),
            blk('200 - 239', 310, 426, 360, 436),
            blk('≥ 240', 410, 426, 440, 436),
            blk('TRIGLYCERIDES', 40, 442, 125, 452),
            blk('<150', 190, 442, 218, 452),
            blk('150 - 199', 310, 442, 360, 452),
            blk('200 - 499', 410, 442, 460, 452),
            blk('≥ 500', 480, 442, 510, 452),
            blk('LDL', 40, 458, 62, 468),
            blk('Optimal < 100', 190, 458, 260, 468),
            blk('130 - 159', 310, 458, 360, 468),
            blk('160 - 189', 410, 458, 460, 468),
            blk('≥ 190', 480, 458, 510, 468),
            blk('Near Optimal 100-129', 190, 470, 290, 480),
            blk('HDL', 40, 486, 62, 496),
            blk('≥ 60', 190, 486, 216, 496),
            blk('NON-HDL CHOLESTEROL', 40, 502, 165, 512),
            blk('Optimal <130;', 190, 502, 260, 512),
            blk('160-189', 310, 502, 355, 512),
            blk('190-219', 410, 502, 455, 512),
            blk('>220', 480, 502, 508, 512),
            blk('Above Optimal 130-159', 190, 514, 295, 524),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(8));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['HDL CHOLESTEROL']!.refLow, 40);
    expect(byLabel['HDL CHOLESTEROL']!.refHigh, 60);
    expect(byLabel['NON-HDL CHOLESTEROL']!.refHigh, 130);
    expect(byLabel['LDL CHOLESTEROL']!.refHigh, 100);
    expect(byLabel['VLDL CHOLESTEROL']!.refHigh, 30);
    expect(byLabel['CHOL / HDL RATIO']!.refHigh, 4.97);
    expect(byLabel['ATHEROGENIC INDEX (AIP)']!.refHigh, 0.11);
  });

  test('backfills missing inline refs from a row-oriented multi-analyte reference table including wrapped sub-tiers', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'row_oriented_backfill.pdf',
      sha256: 'hash-row-backfill',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 4,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Method', 480, 210, 520, 220),
            blk('TOTAL CHOLESTEROL', 40, 228, 150, 238),
            blk('174', 220, 228, 240, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('CHO-POD', 480, 228, 528, 238),
            blk('TRIGLYCERIDES', 40, 244, 125, 254),
            blk('225', 220, 244, 240, 254),
            blk('mg/dL', 300, 244, 330, 254),
            blk('GPO-POD', 480, 244, 528, 254),
            blk('HDL CHOLESTEROL', 40, 260, 140, 270),
            blk('47', 220, 260, 235, 270),
            blk('mg/dL', 300, 260, 330, 270),
            blk('Enzymatic', 480, 260, 530, 270),
            blk('NON-HDL CHOLESTEROL', 40, 276, 165, 286),
            blk('127', 220, 276, 240, 286),
            blk('mg/dL', 300, 276, 330, 286),
            blk('Calculated', 480, 276, 530, 286),
            blk('LDL CHOLESTEROL', 40, 292, 140, 302),
            blk('82.3', 220, 292, 242, 302),
            blk('mg/dL', 300, 292, 330, 302),
            blk('Calculated', 480, 292, 530, 302),
            blk('VLDL CHOLESTEROL', 40, 308, 145, 318),
            blk('45', 220, 308, 235, 318),
            blk('mg/dL', 300, 308, 330, 318),
            blk('Calculated', 480, 308, 530, 318),
            blk('CHOL / HDL RATIO', 40, 324, 140, 334),
            blk('3.73', 220, 324, 242, 334),
            blk('Calculated', 480, 324, 530, 334),
            blk(
              'Reference Interval as per Adult Treatment Panel III.',
              40,
              364,
              300,
              374,
            ),
            blk('Desirable', 190, 384, 240, 394),
            blk('Borderline High', 310, 384, 385, 394),
            blk('High', 410, 384, 435, 394),
            blk('Very High', 480, 384, 530, 394),
            blk('TOTAL CHOLESTEROL', 40, 402, 150, 412),
            blk('< 200', 190, 402, 220, 412),
            blk('200 - 239', 310, 402, 360, 412),
            blk('≥ 240', 410, 402, 440, 412),
            blk('TRIGLYCERIDES', 40, 418, 125, 428),
            blk('<150', 190, 418, 218, 428),
            blk('150 - 199', 310, 418, 360, 428),
            blk('200 - 499', 410, 418, 460, 428),
            blk('≥ 500', 480, 418, 510, 428),
            blk('LDL', 40, 434, 62, 444),
            blk('Optimal < 100', 190, 434, 260, 444),
            blk('130 - 159', 310, 434, 360, 444),
            blk('160 - 189', 410, 434, 460, 444),
            blk('≥ 190', 480, 434, 510, 444),
            blk('Near Optimal 100-129', 190, 446, 290, 456),
            blk('HDL', 40, 462, 62, 472),
            blk('≥ 60', 190, 462, 216, 472),
            blk('NON-HDL CHOLESTEROL', 40, 478, 165, 488),
            blk('Optimal <130;', 190, 478, 260, 488),
            blk('160-189', 310, 478, 355, 488),
            blk('190-219', 410, 478, 455, 488),
            blk('>220', 480, 478, 508, 488),
            blk('Above Optimal 130-159', 190, 490, 295, 500),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(7));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['LDL CHOLESTEROL']!.refHigh, 100);
    expect(byLabel['HDL CHOLESTEROL']!.refLow, 60);
    expect(byLabel['NON-HDL CHOLESTEROL']!.refHigh, 130);
    expect(byLabel['VLDL CHOLESTEROL']!.rawReferenceText, isNull);
    expect(byLabel['CHOL / HDL RATIO']!.rawReferenceText, isNull);
  });

  test('handles reversed two-column [range | label] below-row reference tables with and without inline refs', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    List<PdfTextBlock> tableBlocks() => [
      blk('70-100 mg/dL', 40, 290, 110, 300),
      blk('Normal', 240, 290, 280, 300),
      blk('100-125 mg/dL', 40, 306, 116, 316),
      blk('Prediabetes', 240, 306, 296, 316),
      blk('≥126 mg/dL', 40, 322, 102, 332),
      blk('Diabetes', 240, 322, 286, 332),
      blk('<70 mg/dL', 40, 338, 96, 348),
      blk('Hypoglycemia', 240, 338, 306, 348),
    ];

    final withInline = IngestedPdfDocument(
      fileName: 'reversed_inline.pdf',
      sha256: 'hash-rev-inline',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 3,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Bio. Ref. Interval Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Bio. Ref. Interval', 370, 210, 450, 220),
            blk('Method', 480, 210, 520, 220),
            blk('GLUCOSE, FASTING', 40, 228, 140, 238),
            blk('75', 220, 228, 235, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('70-100', 370, 228, 405, 238),
            blk('HEXOKINASE', 480, 228, 545, 238),
            blk('Comment:', 40, 254, 90, 264),
            blk('Fasting Glucose Values in mg/dL', 40, 272, 195, 282),
            blk('Interpretation', 240, 272, 310, 282),
            ...tableBlocks(),
          ],
        ),
      ],
    );

    final inlineDraft = (await extractor.extract(
      withInline,
    ) as Success<ParsedReportDraft>).value;
    expect(inlineDraft.observations, hasLength(1));
    expect(inlineDraft.observations.first.refLow, 70);
    expect(inlineDraft.observations.first.refHigh, 100);

    final withoutInline = IngestedPdfDocument(
      fileName: 'reversed_below.pdf',
      sha256: 'hash-rev-below',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 3,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('GLUCOSE, FASTING', 40, 228, 140, 238),
            blk('75', 220, 228, 235, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('Bio. Ref. Interval. :-', 40, 272, 132, 282),
            ...tableBlocks(),
          ],
        ),
      ],
    );

    final belowDraft = (await extractor.extract(
      withoutInline,
    ) as Success<ParsedReportDraft>).value;
    expect(belowDraft.observations, hasLength(1));
    expect(belowDraft.observations.first.refLow, 70);
    expect(belowDraft.observations.first.refHigh, 100);
    expect(belowDraft.observations.first.needsReview, isFalse);
  });

  test('parses vertical ref column with Optimal vs Near Optimal and slash-equals comparators', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'vertical_lipid_comparators.pdf',
      sha256: 'hash-vert-lipid',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 9,
          width: 595,
          height: 842,
          fullText: 'Test Name Results Reference Range Units',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 120, 100, 130),
            blk('Results', 230, 120, 270, 130),
            blk('Reference Range', 350, 120, 440, 130),
            blk('Units', 500, 120, 530, 130),
            blk('CHOLESTEROL LDL', 40, 140, 140, 150),
            blk('91', 230, 140, 245, 150),
            blk('Optimal<100', 350, 140, 415, 150),
            blk('mg/dL', 500, 140, 530, 150),
            blk('Near Optimal 100-129', 350, 152, 455, 162),
            blk('Borderline High 130-159', 350, 164, 465, 174),
            blk('High 160-189', 350, 176, 420, 186),
            blk('Very high >190', 350, 188, 425, 198),
            blk('VERY LOW DENSITY LIPOPROTEIN', 40, 212, 200, 222),
            blk('29.8', 230, 212, 252, 222),
            blk('< /= 30', 350, 212, 386, 222),
            blk('mg/dL', 500, 212, 530, 222),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].rawLabel, 'CHOLESTEROL LDL');
    expect(draft.observations[0].refLow, isNull);
    expect(draft.observations[0].refHigh, 100);
    expect(draft.observations[1].rawLabel, 'VERY LOW DENSITY LIPOPROTEIN');
    expect(draft.observations[1].refLow, isNull);
    expect(draft.observations[1].refHigh, 30);

    final lowerSlashEq = MultiLineRangeParser.parseSingleRangeExpr('>/= 60');
    expect(lowerSlashEq.ok, isTrue);
    expect(lowerSlashEq.low, 60);
    expect(lowerSlashEq.high, isNull);
  });

  test('skips row-oriented multi-analyte reference table while preserving inline lipid rows', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'row_oriented_inline.pdf',
      sha256: 'hash-row-inline',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 4,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Bio. Ref. Interval Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Bio. Ref. Interval', 370, 210, 450, 220),
            blk('Method', 480, 210, 520, 220),
            blk('TOTAL CHOLESTEROL', 40, 228, 150, 238),
            blk('174', 220, 228, 240, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('<200', 370, 228, 396, 238),
            blk('CHO-POD', 480, 228, 528, 238),
            blk('TRIGLYCERIDES', 40, 244, 125, 254),
            blk('225', 220, 244, 240, 254),
            blk('mg/dL', 300, 244, 330, 254),
            blk('<150', 370, 244, 396, 254),
            blk('GPO-POD', 480, 244, 528, 254),
            blk('HDL CHOLESTEROL', 40, 260, 140, 270),
            blk('47', 220, 260, 235, 270),
            blk('mg/dL', 300, 260, 330, 270),
            blk('40-60', 370, 260, 400, 270),
            blk('Enzymatic', 480, 260, 530, 270),
            blk('NON-HDL CHOLESTEROL', 40, 276, 165, 286),
            blk('127', 220, 276, 240, 286),
            blk('mg/dL', 300, 276, 330, 286),
            blk('<130', 370, 276, 396, 286),
            blk('Calculated', 480, 276, 530, 286),
            blk('LDL CHOLESTEROL', 40, 292, 140, 302),
            blk('82.3', 220, 292, 242, 302),
            blk('mg/dL', 300, 292, 330, 302),
            blk('<100', 370, 292, 396, 302),
            blk('Calculated', 480, 292, 530, 302),
            blk('VLDL CHOLESTEROL', 40, 308, 145, 318),
            blk('45', 220, 308, 235, 318),
            blk('mg/dL', 300, 308, 330, 318),
            blk('<30', 370, 308, 390, 318),
            blk('Calculated', 480, 308, 530, 318),
            blk('CHOL / HDL RATIO', 40, 324, 140, 334),
            blk('3.73', 220, 324, 242, 334),
            blk('0-4.97', 370, 324, 405, 334),
            blk('Calculated', 480, 324, 530, 334),
            blk('ATHEROGENIC INDEX (AIP)', 40, 340, 175, 350),
            blk('0.32', 220, 340, 242, 350),
            blk('<0.11', 370, 340, 398, 350),
            blk('Calculated', 480, 340, 530, 350),
            blk('Comment:', 40, 368, 90, 378),
            blk(
              'Reference Interval as per Adult Treatment Panel III.',
              40,
              384,
              300,
              394,
            ),
            blk('Desirable', 190, 408, 240, 418),
            blk('Borderline High', 310, 408, 385, 418),
            blk('High', 410, 408, 435, 418),
            blk('Very High', 480, 408, 530, 418),
            blk('TOTAL CHOLESTEROL', 40, 426, 150, 436),
            blk('< 200', 190, 426, 220, 436),
            blk('200 - 239', 310, 426, 360, 436),
            blk('≥ 240', 410, 426, 440, 436),
            blk('TRIGLYCERIDES', 40, 442, 125, 452),
            blk('<150', 190, 442, 218, 452),
            blk('150 - 199', 310, 442, 360, 452),
            blk('200 - 499', 410, 442, 460, 452),
            blk('≥ 500', 480, 442, 510, 452),
            blk('LDL', 40, 458, 62, 468),
            blk('Optimal < 100', 190, 458, 260, 468),
            blk('130 - 159', 310, 458, 360, 468),
            blk('160 - 189', 410, 458, 460, 468),
            blk('≥ 190', 480, 458, 510, 468),
            blk('Near Optimal 100-129', 190, 470, 290, 480),
            blk('HDL', 40, 486, 62, 496),
            blk('≥ 60', 190, 486, 216, 496),
            blk('NON-HDL CHOLESTEROL', 40, 502, 165, 512),
            blk('Optimal <130;', 190, 502, 260, 512),
            blk('160-189', 310, 502, 355, 512),
            blk('190-219', 410, 502, 455, 512),
            blk('>220', 480, 502, 508, 512),
            blk('Above Optimal 130-159', 190, 514, 295, 524),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(8));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['HDL CHOLESTEROL']!.refLow, 40);
    expect(byLabel['HDL CHOLESTEROL']!.refHigh, 60);
    expect(byLabel['NON-HDL CHOLESTEROL']!.refHigh, 130);
    expect(byLabel['LDL CHOLESTEROL']!.refHigh, 100);
    expect(byLabel['VLDL CHOLESTEROL']!.refHigh, 30);
    expect(byLabel['CHOL / HDL RATIO']!.refHigh, 4.97);
    expect(byLabel['ATHEROGENIC INDEX (AIP)']!.refHigh, 0.11);
  });

  test('backfills missing inline refs from a row-oriented multi-analyte reference table including wrapped sub-tiers', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'row_oriented_backfill.pdf',
      sha256: 'hash-row-backfill',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 4,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Method', 480, 210, 520, 220),
            blk('TOTAL CHOLESTEROL', 40, 228, 150, 238),
            blk('174', 220, 228, 240, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('CHO-POD', 480, 228, 528, 238),
            blk('TRIGLYCERIDES', 40, 244, 125, 254),
            blk('225', 220, 244, 240, 254),
            blk('mg/dL', 300, 244, 330, 254),
            blk('GPO-POD', 480, 244, 528, 254),
            blk('HDL CHOLESTEROL', 40, 260, 140, 270),
            blk('47', 220, 260, 235, 270),
            blk('mg/dL', 300, 260, 330, 270),
            blk('Enzymatic', 480, 260, 530, 270),
            blk('NON-HDL CHOLESTEROL', 40, 276, 165, 286),
            blk('127', 220, 276, 240, 286),
            blk('mg/dL', 300, 276, 330, 286),
            blk('Calculated', 480, 276, 530, 286),
            blk('LDL CHOLESTEROL', 40, 292, 140, 302),
            blk('82.3', 220, 292, 242, 302),
            blk('mg/dL', 300, 292, 330, 302),
            blk('Calculated', 480, 292, 530, 302),
            blk('VLDL CHOLESTEROL', 40, 308, 145, 318),
            blk('45', 220, 308, 235, 318),
            blk('mg/dL', 300, 308, 330, 318),
            blk('Calculated', 480, 308, 530, 318),
            blk('CHOL / HDL RATIO', 40, 324, 140, 334),
            blk('3.73', 220, 324, 242, 334),
            blk('Calculated', 480, 324, 530, 334),
            blk(
              'Reference Interval as per Adult Treatment Panel III.',
              40,
              364,
              300,
              374,
            ),
            blk('Desirable', 190, 384, 240, 394),
            blk('Borderline High', 310, 384, 385, 394),
            blk('High', 410, 384, 435, 394),
            blk('Very High', 480, 384, 530, 394),
            blk('TOTAL CHOLESTEROL', 40, 402, 150, 412),
            blk('< 200', 190, 402, 220, 412),
            blk('200 - 239', 310, 402, 360, 412),
            blk('≥ 240', 410, 402, 440, 412),
            blk('TRIGLYCERIDES', 40, 418, 125, 428),
            blk('<150', 190, 418, 218, 428),
            blk('150 - 199', 310, 418, 360, 428),
            blk('200 - 499', 410, 418, 460, 428),
            blk('≥ 500', 480, 418, 510, 428),
            blk('LDL', 40, 434, 62, 444),
            blk('Optimal < 100', 190, 434, 260, 444),
            blk('130 - 159', 310, 434, 360, 444),
            blk('160 - 189', 410, 434, 460, 444),
            blk('≥ 190', 480, 434, 510, 444),
            blk('Near Optimal 100-129', 190, 446, 290, 456),
            blk('HDL', 40, 462, 62, 472),
            blk('≥ 60', 190, 462, 216, 472),
            blk('NON-HDL CHOLESTEROL', 40, 478, 165, 488),
            blk('Optimal <130;', 190, 478, 260, 488),
            blk('160-189', 310, 478, 355, 488),
            blk('190-219', 410, 478, 455, 488),
            blk('>220', 480, 478, 508, 488),
            blk('Above Optimal 130-159', 190, 490, 295, 500),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(7));
    final byLabel = {for (final o in draft.observations) o.rawLabel: o};
    expect(byLabel['TOTAL CHOLESTEROL']!.refHigh, 200);
    expect(byLabel['TRIGLYCERIDES']!.refHigh, 150);
    expect(byLabel['LDL CHOLESTEROL']!.refHigh, 100);
    expect(byLabel['HDL CHOLESTEROL']!.refLow, 60);
    expect(byLabel['NON-HDL CHOLESTEROL']!.refHigh, 130);
    expect(byLabel['VLDL CHOLESTEROL']!.rawReferenceText, isNull);
    expect(byLabel['CHOL / HDL RATIO']!.rawReferenceText, isNull);
  });

  test('handles reversed two-column [range | label] below-row reference tables with and without inline refs', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    List<PdfTextBlock> tableBlocks() => [
      blk('70-100 mg/dL', 40, 290, 110, 300),
      blk('Normal', 240, 290, 280, 300),
      blk('100-125 mg/dL', 40, 306, 116, 316),
      blk('Prediabetes', 240, 306, 296, 316),
      blk('≥126 mg/dL', 40, 322, 102, 332),
      blk('Diabetes', 240, 322, 286, 332),
      blk('<70 mg/dL', 40, 338, 96, 348),
      blk('Hypoglycemia', 240, 338, 306, 348),
    ];

    final withInline = IngestedPdfDocument(
      fileName: 'reversed_inline.pdf',
      sha256: 'hash-rev-inline',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 3,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit Bio. Ref. Interval Method',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('Bio. Ref. Interval', 370, 210, 450, 220),
            blk('Method', 480, 210, 520, 220),
            blk('GLUCOSE, FASTING', 40, 228, 140, 238),
            blk('75', 220, 228, 235, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('70-100', 370, 228, 405, 238),
            blk('HEXOKINASE', 480, 228, 545, 238),
            blk('Comment:', 40, 254, 90, 264),
            blk('Fasting Glucose Values in mg/dL', 40, 272, 195, 282),
            blk('Interpretation', 240, 272, 310, 282),
            ...tableBlocks(),
          ],
        ),
      ],
    );

    final inlineDraft = (await extractor.extract(
      withInline,
    ) as Success<ParsedReportDraft>).value;
    expect(inlineDraft.observations, hasLength(1));
    expect(inlineDraft.observations.first.refLow, 70);
    expect(inlineDraft.observations.first.refHigh, 100);

    final withoutInline = IngestedPdfDocument(
      fileName: 'reversed_below.pdf',
      sha256: 'hash-rev-below',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 3,
          width: 595,
          height: 842,
          fullText: 'Test Name Result Unit',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 210, 100, 220),
            blk('Result', 220, 210, 255, 220),
            blk('Unit', 300, 210, 325, 220),
            blk('GLUCOSE, FASTING', 40, 228, 140, 238),
            blk('75', 220, 228, 235, 238),
            blk('mg/dL', 300, 228, 330, 238),
            blk('Bio. Ref. Interval. :-', 40, 272, 132, 282),
            ...tableBlocks(),
          ],
        ),
      ],
    );

    final belowDraft = (await extractor.extract(
      withoutInline,
    ) as Success<ParsedReportDraft>).value;
    expect(belowDraft.observations, hasLength(1));
    expect(belowDraft.observations.first.refLow, 70);
    expect(belowDraft.observations.first.refHigh, 100);
    expect(belowDraft.observations.first.needsReview, isFalse);
  });

  test('parses vertical ref column with Optimal vs Near Optimal and slash-equals comparators', () async {
    PdfTextBlock blk(String text, double l, double t, double r, double b) =>
        PdfTextBlock(text: text, left: l, top: t, right: r, bottom: b);

    final doc = IngestedPdfDocument(
      fileName: 'vertical_lipid_comparators.pdf',
      sha256: 'hash-vert-lipid',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 9,
          width: 595,
          height: 842,
          fullText: 'Test Name Results Reference Range Units',
          isLikelyScanned: false,
          blocks: [
            blk('Test Name', 40, 120, 100, 130),
            blk('Results', 230, 120, 270, 130),
            blk('Reference Range', 350, 120, 440, 130),
            blk('Units', 500, 120, 530, 130),
            blk('CHOLESTEROL LDL', 40, 140, 140, 150),
            blk('91', 230, 140, 245, 150),
            blk('Optimal<100', 350, 140, 415, 150),
            blk('mg/dL', 500, 140, 530, 150),
            blk('Near Optimal 100-129', 350, 152, 455, 162),
            blk('Borderline High 130-159', 350, 164, 465, 174),
            blk('High 160-189', 350, 176, 420, 186),
            blk('Very high >190', 350, 188, 425, 198),
            blk('VERY LOW DENSITY LIPOPROTEIN', 40, 212, 200, 222),
            blk('29.8', 230, 212, 252, 222),
            blk('< /= 30', 350, 212, 386, 222),
            blk('mg/dL', 500, 212, 530, 222),
          ],
        ),
      ],
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].rawLabel, 'CHOLESTEROL LDL');
    expect(draft.observations[0].refLow, isNull);
    expect(draft.observations[0].refHigh, 100);
    expect(draft.observations[1].rawLabel, 'VERY LOW DENSITY LIPOPROTEIN');
    expect(draft.observations[1].refLow, isNull);
    expect(draft.observations[1].refHigh, 30);

    final lowerSlashEq = MultiLineRangeParser.parseSingleRangeExpr('>/= 60');
    expect(lowerSlashEq.ok, isTrue);
    expect(lowerSlashEq.low, 60);
    expect(lowerSlashEq.high, isNull);
  });

  test(
    'extracts single-spaced multiplication-format and scaled units intact',
    () async {
      final doc = _docFromText(
        fileName: 'pharmeasy_mult_units.pdf',
        text: '''
PharmEasy Labs
Report Date: 06 Feb 2026
Total RBC 5.04 X 10^6/µL 4.5-5.5
TOTAL LEUCOCYTE COUNT (WBC) 8.07 X 10³ / µL 4.0 - 10.0
Neutrophils - Absolute Count 5.21 X 10³ / µL 2.0-7.0
PLATELET COUNT 152 X 10³ / µL 150-410
Glucose 0.1 (X 10^3 mg/dL) 0.07-0.1
PROTEIN - TOTAL 7.51 gm/dL 5.7-8.2
''',
      );

      final draft =
          (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

      expect(draft.observations, hasLength(6));

      expect(draft.observations[0].rawLabel, 'Total RBC');
      expect(draft.observations[0].numericValue, 5.04);
      expect(draft.observations[0].unit, '10*6/uL');
      expect(draft.observations[0].refLow, 4.5);
      expect(draft.observations[0].refHigh, 5.5);

      expect(draft.observations[1].rawLabel, 'TOTAL LEUCOCYTE COUNT (WBC)');
      expect(draft.observations[1].numericValue, 8.07);
      expect(draft.observations[1].unit, '10*3/uL');
      expect(draft.observations[1].refLow, 4.0);
      expect(draft.observations[1].refHigh, 10.0);

      expect(draft.observations[2].rawLabel, 'Neutrophils - Absolute Count');
      expect(draft.observations[2].numericValue, 5.21);
      expect(draft.observations[2].unit, '10*3/uL');
      expect(draft.observations[2].refLow, 2.0);
      expect(draft.observations[2].refHigh, 7.0);

      expect(draft.observations[3].rawLabel, 'PLATELET COUNT');
      expect(draft.observations[3].numericValue, 152);
      expect(draft.observations[3].unit, '10*3/uL');
      expect(draft.observations[3].refLow, 150);
      expect(draft.observations[3].refHigh, 410);

      expect(draft.observations[4].rawLabel, 'Glucose');
      expect(draft.observations[4].numericValue, 0.1);
      expect(draft.observations[4].unit, '10*3.mg/dL');
      expect(draft.observations[4].refLow, 0.07);
      expect(draft.observations[4].refHigh, 0.1);

      expect(draft.observations[5].rawLabel, 'PROTEIN - TOTAL');
      expect(draft.observations[5].numericValue, 7.51);
      expect(draft.observations[5].unit, 'g/dL');
      expect(draft.observations[5].refLow, 5.7);
      expect(draft.observations[5].refHigh, 8.2);
    },
  );

  test('extracts single-spaced multiplication-format and scaled units intact', () async {
    final doc = _docFromText(
      fileName: 'pharmeasy_mult_units.pdf',
      text: '''
PharmEasy Labs
Report Date: 06 Feb 2026
Total RBC 5.04 X 10^6/µL 4.5-5.5
TOTAL LEUCOCYTE COUNT (WBC) 8.07 X 10³ / µL 4.0 - 10.0
Neutrophils - Absolute Count 5.21 X 10³ / µL 2.0-7.0
PLATELET COUNT 152 X 10³ / µL 150-410
Glucose 0.1 (X 10^3 mg/dL) 0.07-0.1
PROTEIN - TOTAL 7.51 gm/dL 5.7-8.2
''',
    );

    final draft =
        (await extractor.extract(doc) as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(6));

    expect(draft.observations[0].rawLabel, 'Total RBC');
    expect(draft.observations[0].numericValue, 5.04);
    expect(draft.observations[0].unit, '10*6/uL');
    expect(draft.observations[0].refLow, 4.5);
    expect(draft.observations[0].refHigh, 5.5);

    expect(draft.observations[1].rawLabel, 'TOTAL LEUCOCYTE COUNT (WBC)');
    expect(draft.observations[1].numericValue, 8.07);
    expect(draft.observations[1].unit, '10*3/uL');
    expect(draft.observations[1].refLow, 4.0);
    expect(draft.observations[1].refHigh, 10.0);

    expect(draft.observations[2].rawLabel, 'Neutrophils - Absolute Count');
    expect(draft.observations[2].numericValue, 5.21);
    expect(draft.observations[2].unit, '10*3/uL');
    expect(draft.observations[2].refLow, 2.0);
    expect(draft.observations[2].refHigh, 7.0);

    expect(draft.observations[3].rawLabel, 'PLATELET COUNT');
    expect(draft.observations[3].numericValue, 152);
    expect(draft.observations[3].unit, '10*3/uL');
    expect(draft.observations[3].refLow, 150);
    expect(draft.observations[3].refHigh, 410);

    expect(draft.observations[4].rawLabel, 'Glucose');
    expect(draft.observations[4].numericValue, 0.1);
    expect(draft.observations[4].unit, '10*3.mg/dL');
    expect(draft.observations[4].refLow, 0.07);
    expect(draft.observations[4].refHigh, 0.1);

    expect(draft.observations[5].rawLabel, 'PROTEIN - TOTAL');
    expect(draft.observations[5].numericValue, 7.51);
    expect(draft.observations[5].unit, 'g/dL');
    expect(draft.observations[5].refLow, 5.7);
    expect(draft.observations[5].refHigh, 8.2);
  });
}

IngestedPdfDocument _docFromText({
  required String fileName,
  required String text,
}) {
  return IngestedPdfDocument(
    fileName: fileName,
    sha256: 'hash-$fileName',
    sizeBytes: text.length,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: text,
        blocks: const [],
        isLikelyScanned: false,
      ),
    ],
  );
}
