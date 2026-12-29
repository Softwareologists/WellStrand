import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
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

  test(
    'preserves full test names extending toward METHODOLOGY column for RDW-SD, RDW-CV, and RDWI',
    () async {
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
