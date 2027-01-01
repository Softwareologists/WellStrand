import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/parsing/domain/draft_to_fhir_mapper.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/multi_line_range_parser.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';
import 'package:phr/features/parsing/domain/spatial_page_text_formatter.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

PdfTextBlock _block(
  String text,
  double left,
  double top,
  double right,
  double bottom,
) => PdfTextBlock(
  text: text,
  left: left,
  top: top,
  right: right,
  bottom: bottom,
);

IngestedPdfPage _tieredPage() {
  var top = 60.0;
  final blocks = <PdfTextBlock>[
    _block('Northside Diagnostics', 40, 20, 180, 30),
    _block('Test Report Status', 40, 40, 130, 50),
    _block('Results', 250, 40, 290, 50),
    _block('Units', 505, 40, 530, 50),
  ];
  void row(String name, String value, String unit, List<String> tiers) {
    blocks.addAll([
      _block(name, 40, top, 160, top + 8),
      _block(value, 250, top, 275, top + 8),
      if (unit.isNotEmpty) _block(unit, 505, top, 530, top + 8),
    ]);
    for (final tier in tiers) {
      blocks.add(_block(tier, 360, top, 360 + tier.length * 4.5, top + 8));
      top += 10;
    }
    top += 6;
  }

  row('25 - HYDROXYVITAMIN D', '37.5', 'ng/mL', [
    'Deficiency: < 18.0',
    'Insufficiency: 18.0 - < 28.0',
    'Sufficiency: 28.0 -90.0',
    'Toxicity > 90.0',
  ]);
  row('HDL CHOLESTEROL', '47', 'mg/dL', ['Low: <42', 'High >/=65']);
  row('CHOLESTEROL, TOTAL', '171', 'mg/dL', [
    'Acceptable <180 Borderline 180-',
    '210 Abnormal >/=211',
  ]);
  row('CHOL/HDL RATIO', '4.1', '', [
    'Optimal < 3.8',
    'Desirable 3.8 - 5.2',
    'High Risk > 5.2',
  ]);
  row('CHOLESTEROL LDL', '118', 'mg/dL', [
    'Optimal<110',
    'Near Optimal 110-135',
    'Borderline High 136-160',
  ]);
  row('BASOPHILS', '0', '%', ['<1-2']);
  row('FOLATE', '9.2', 'ng/mL', ['Deficiency: < 4.0']);
  return IngestedPdfPage(
    pageNumber: 1,
    width: 595,
    height: 842,
    fullText: '',
    blocks: blocks,
    isLikelyScanned: false,
  );
}

void main() {
  final asOf = DateTime.utc(2026, 12, 28);
  final normalizer = MetricNormalizer();

  group('PatientDemographics', () {
    test('computes ageDaysAt and ageYearsAt from birthDate', () {
      final p = PatientDemographics(
        sex: PatientSex.female,
        birthDate: DateTime.utc(2026, 12, 18),
      );
      expect(p.hasAny, isTrue);
      expect(p.ageDaysAt(asOf), 10.0);
      expect(p.ageYearsAt(asOf), closeTo(10.0 / 365.25, 1e-6));
      expect(p.ageDaysAt(DateTime.utc(2026, 12, 10)), isNull);
    });

    test('falls back to ageYears when birthDate is absent', () {
      const p = PatientDemographics(sex: PatientSex.male, ageYears: 30);
      expect(p.ageDaysAt(asOf), closeTo(30 * 365.25, 1e-6));
      expect(p.ageYearsAt(asOf), closeTo(30, 1e-6));
      expect(const PatientDemographics().hasAny, isFalse);
    });
  });

  group('MultiLineRangeParser demographic selection', () {
    final maleAdult = PatientDemographics(
      sex: PatientSex.male,
      birthDate: DateTime.utc(1994, 1, 1),
    );
    final femaleAdult = PatientDemographics(
      sex: PatientSex.female,
      birthDate: DateTime.utc(1994, 1, 1),
    );
    final child = PatientDemographics(
      sex: PatientSex.female,
      birthDate: DateTime.utc(2018, 6, 1),
    );
    final infant = PatientDemographics(
      sex: PatientSex.male,
      birthDate: DateTime.utc(2026, 6, 1),
    );
    final newborn = PatientDemographics(
      sex: PatientSex.female,
      birthDate: DateTime.utc(2026, 12, 14),
    );

    test('resolves Male/Female without substring tie bug', () {
      final malePick = MultiLineRangeParser.parseInlineReference(
        'Male: 13.0-17.0 / Female: 12.0-15.5',
        patient: maleAdult,
        asOf: asOf,
      );
      expect(malePick.low, 13.0);
      expect(malePick.high, 17.0);
      expect(malePick.isAmbiguous, isFalse);
      expect(malePick.rawText, contains('Male'));

      final femalePick = MultiLineRangeParser.parseInlineReference(
        'Male: 13.0-17.0 / Female: 12.0-15.5',
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(femalePick.low, 12.0);
      expect(femalePick.high, 15.5);
      expect(femalePick.isAmbiguous, isFalse);
      expect(femalePick.rawText, contains('Female'));

      final menWomen = MultiLineRangeParser.parseInlineReference(
        'Men: 65-175 Women: 50-170',
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(menWomen.low, 50.0);
      expect(menWomen.high, 170.0);
      expect(menWomen.isAmbiguous, isFalse);
    });

    test('resolves shorthand M:/F: and leaves unisex unflagged', () {
      final shortPick = MultiLineRangeParser.parseInlineReference(
        'M: 13.0-17.0 / F: 12.0-15.5',
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(shortPick.low, 12.0);
      expect(shortPick.high, 15.5);
      expect(shortPick.isAmbiguous, isFalse);

      final unisex = MultiLineRangeParser.parseInlineReference(
        'M/F: 10.0-20.0',
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(unisex.low, 10.0);
      expect(unisex.high, 20.0);
      expect(unisex.isAmbiguous, isFalse);
    });

    test('flags missing sex as ambiguous when ranges differ', () {
      final picked = MultiLineRangeParser.parseInlineReference(
        'Male: 13.0-17.0 Female: 12.0-15.5',
      );
      expect(picked.isAmbiguous, isTrue);
    });

    test('strips bounded age prefixes before parsing lab ranges and preserves lab units', () {
      final ageOnly = MultiLineRangeParser.parseSingleRangeExpr(
        '18-60 yrs: 13.0 - 17.0',
      );
      expect(ageOnly.ok, isTrue);
      expect(ageOnly.low, 13.0);
      expect(ageOnly.high, 17.0);

      final labUnit = MultiLineRangeParser.parseSingleRangeExpr('18-60 U/L');
      expect(labUnit.ok, isTrue);
      expect(labUnit.low, 18.0);
      expect(labUnit.high, 60.0);

      final clauses = [
        const RefClause(text: '0-28 days: 14.0-24.0'),
        const RefClause(text: '1-12 months: 10.0-14.0'),
        const RefClause(text: '1-12 yrs: 11.5-15.5'),
        const RefClause(text: '18-60 yrs: 13.0-17.0'),
      ];

      final pickNewborn = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: newborn,
        asOf: asOf,
      );
      expect(pickNewborn.low, 14.0);
      expect(pickNewborn.high, 24.0);
      expect(pickNewborn.isAmbiguous, isFalse);

      final pickInfant = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: infant,
        asOf: asOf,
      );
      expect(pickInfant.low, 10.0);
      expect(pickInfant.high, 14.0);
      expect(pickInfant.isAmbiguous, isFalse);

      final pickChild = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: child,
        asOf: asOf,
      );
      expect(pickChild.low, 11.5);
      expect(pickChild.high, 15.5);
      expect(pickChild.isAmbiguous, isFalse);

      final pickAdult = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: maleAdult,
        asOf: asOf,
      );
      expect(pickAdult.low, 13.0);
      expect(pickAdult.high, 17.0);
      expect(pickAdult.isAmbiguous, isFalse);

      final pickNoAge = MultiLineRangeParser.parseReferenceClauses(
        clauses,
        patient: const PatientDemographics(sex: PatientSex.male),
        asOf: asOf,
      );
      expect(pickNoAge.isAmbiguous, isTrue);
    });

    test('splits inline age-prefixed pairs and handles life stages', () {
      final inlineAge = MultiLineRangeParser.parseInlineReference(
        '<50 yrs: 10-20 / >=50 yrs: 15-30',
        patient: maleAdult,
        asOf: asOf,
      );
      expect(inlineAge.low, 10.0);
      expect(inlineAge.high, 20.0);
      expect(inlineAge.isAmbiguous, isFalse);

      final lifeStages = [
        const RefClause(text: 'Newborn: 14-24'),
        const RefClause(text: 'Infant: 10-14'),
        const RefClause(text: 'Child: 11-15'),
        const RefClause(text: 'Adult: 13-17'),
        const RefClause(text: 'Elderly: 12-16'),
      ];
      final elder = PatientDemographics(
        sex: PatientSex.male,
        birthDate: DateTime.utc(1950, 1, 1),
      );
      expect(
        MultiLineRangeParser.parseReferenceClauses(
          lifeStages,
          patient: elder,
          asOf: asOf,
        ).low,
        12.0,
      );
      expect(
        MultiLineRangeParser.parseReferenceClauses(
          lifeStages,
          patient: maleAdult,
          asOf: asOf,
        ).low,
        13.0,
      );
    });

    test('handles nested sex + age subheader tables', () {
      final visualLines = [
        [
          const NormalizedPdfBlock(
            text: 'Hemoglobin',
            left: 40,
            top: 100,
            right: 120,
            bottom: 110,
          ),
          const NormalizedPdfBlock(
            text: '12.2',
            left: 220,
            top: 100,
            right: 250,
            bottom: 110,
          ),
          const NormalizedPdfBlock(
            text: 'g/dL',
            left: 300,
            top: 100,
            right: 330,
            bottom: 110,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: 'Male',
            left: 40,
            top: 116,
            right: 70,
            bottom: 126,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: '18-40 yrs: 13.0-17.0',
            left: 40,
            top: 130,
            right: 180,
            bottom: 140,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: '>40 yrs: 12.5-16.5',
            left: 40,
            top: 144,
            right: 180,
            bottom: 154,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: 'Female',
            left: 40,
            top: 158,
            right: 80,
            bottom: 168,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: '18-40 yrs: 12.0-15.5',
            left: 40,
            top: 172,
            right: 180,
            bottom: 182,
          ),
        ],
        [
          const NormalizedPdfBlock(
            text: '>40 yrs: 11.5-15.0',
            left: 40,
            top: 186,
            right: 180,
            bottom: 196,
          ),
        ],
      ];
      final block = MultiLineRangeParser.collectBelowRowRefBlock(
        visualLines,
        0,
        lineHeight: 12,
      );
      final olderFemale = PatientDemographics(
        sex: PatientSex.female,
        birthDate: DateTime.utc(1975, 1, 1),
      );
      final picked = MultiLineRangeParser.parseReferenceClauses(
        block.clauses,
        patient: olderFemale,
        asOf: asOf,
      );
      expect(picked.low, 11.5);
      expect(picked.high, 15.0);
      expect(picked.isAmbiguous, isFalse);
    });

    test('flags pregnancy and menstrual cycle phases for review on female profiles', () {
      final pregClauses = [
        const RefClause(text: 'Male: 10.0-20.0'),
        const RefClause(text: 'Non-pregnant: 10.0-20.0'),
        const RefClause(text: '1st Trimester: 15.0-30.0'),
        const RefClause(text: '2nd Trimester: 20.0-40.0'),
      ];
      final femalePick = MultiLineRangeParser.parseReferenceClauses(
        pregClauses,
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(femalePick.low, 10.0);
      expect(femalePick.high, 20.0);
      expect(femalePick.isAmbiguous, isTrue);

      final malePick = MultiLineRangeParser.parseReferenceClauses(
        pregClauses,
        patient: maleAdult,
        asOf: asOf,
      );
      expect(malePick.low, 10.0);
      expect(malePick.high, 20.0);
      expect(malePick.isAmbiguous, isFalse);

      final cycleClauses = [
        const RefClause(text: 'Follicular: 2.0-12.0'),
        const RefClause(text: 'Luteal: 1.0-11.0'),
        const RefClause(text: 'Postmenopausal: 20.0-100.0'),
      ];
      expect(
        MultiLineRangeParser.parseReferenceClauses(
          cycleClauses,
          patient: femaleAdult,
          asOf: asOf,
        ).isAmbiguous,
        isTrue,
      );
    });

    test('flags single incompatible clause and all-incompatible fallback as ambiguous', () {
      final singleMismatch = MultiLineRangeParser.parseInlineReference(
        'Male: 13.0-17.0',
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(singleMismatch.isAmbiguous, isTrue);

      final allMismatch = MultiLineRangeParser.parseReferenceClauses(
        const [RefClause(text: 'Newborn: 14.0-24.0')],
        patient: maleAdult,
        asOf: asOf,
      );
      expect(allMismatch.isAmbiguous, isTrue);
    });

    test('preserves guideline tier selection (HbA1c and Vitamin D)', () {
      final hba1c = [
        const RefClause(
          text: 'Below 5.7% : Normal',
          context: 'As per ADA Guidelines',
        ),
        const RefClause(
          text: '5.7% - 6.4% : Prediabetic',
          context: 'As per ADA Guidelines',
        ),
        const RefClause(
          text: 'Below 6.5% : Good Control',
          context: 'Guidance For Known Diabetics',
        ),
      ];
      final picked = MultiLineRangeParser.parseReferenceClauses(
        hba1c,
        patient: femaleAdult,
        asOf: asOf,
      );
      expect(picked.low, isNull);
      expect(picked.high, 5.7);
      expect(picked.isAmbiguous, isFalse);
    });
  });

  group('Tiered reference ranges on a page without a reference header', () {
    final page = _tieredPage();
    final textPage = IngestedPdfPage(
      pageNumber: 1,
      width: 595,
      height: 842,
      fullText: SpatialPageTextFormatter.formatPageText(page),
      blocks: const [],
      isLikelyScanned: false,
    );
    IngestedPdfDocument documentOf(IngestedPdfPage page) => IngestedPdfDocument(
      fileName: 'tiers.pdf',
      sha256: 'tiers',
      sizeBytes: 1,
      pages: [page],
    );
    Map<String, (double?, double?, ObservationInterpretation?)> readingsOf(
      ParsedReportDraft draft,
    ) => {
      for (final o in draft.observations)
        o.rawLabel: (
          o.refLow,
          o.refHigh,
          DraftToFhirMapper(normalizer).interpretDraft(o),
        ),
    };
    const normal = ObservationInterpretation.normal;
    const expected = {
      '25 - HYDROXYVITAMIN D': (28.0, 90.0, normal),
      'HDL CHOLESTEROL': (42.0, 65.0, normal),
      'CHOLESTEROL, TOTAL': (null, 180.0, normal),
      'CHOL/HDL RATIO': (null, 5.2, normal),
      'CHOLESTEROL LDL': (null, 110.0, ObservationInterpretation.high),
      'BASOPHILS': (null, 2.0, normal),
      'FOLATE': (4.0, null, normal),
    };

    for (final (source, tieredPage) in [
      ('positioned blocks', page),
      ('plain text', textPage),
    ]) {
      test('every row gets its normal range from $source', () async {
        final draft = (await HeuristicReportExtractor(
          normalizer,
        ).extract(documentOf(tieredPage)) as Success<ParsedReportDraft>).value;
        expect(readingsOf(draft), expected);
      });
    }

    test('a flag printed before a range is not a tier', () {
      final picked = MultiLineRangeParser.parseInlineReference(
        'High 3.5 - 5.1',
      );
      expect((picked.low, picked.high), (3.5, 5.1));
    });

    test('a learned layout reads tiers printed in brackets', () async {
      final repository = _InMemoryTemplateRepo(null);
      const fingerprinter = LayoutFingerprinter();
      final document = documentOf(
        const IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText:
              'Harbour Labs\n'
              'Report Date: 2026-03-04\n'
              'Hemoglobin: 14.4 g/dL (13.0 - 17.0)\n'
              'HDL Cholesterol: 45 mg/dL (Low: <40 High: >60)\n',
          blocks: [],
          isLikelyScanned: false,
        ),
      );
      final confirmed = (await HeuristicReportExtractor(
        normalizer,
      ).extract(document) as Success<ParsedReportDraft>).value;
      await LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: repository,
      ).learnFromConfirmedDraft(document: document, confirmedDraft: confirmed);
      final draft = (await LearnedTemplateExtractor(
        fingerprinter: fingerprinter,
        repository: repository,
        normalizer: normalizer,
      ).extract(document) as Success<ParsedReportDraft>).value;
      expect(readingsOf(draft)['HDL Cholesterol'], (40.0, 60.0, normal));
      expect(readingsOf(draft), readingsOf(confirmed));
    });

    test('a learned layout reads the same ranges on the next import', () async {
      final repository = _InMemoryTemplateRepo(null);
      const fingerprinter = LayoutFingerprinter();
      final document = documentOf(page);
      final confirmed = (await HeuristicReportExtractor(
        normalizer,
      ).extract(document) as Success<ParsedReportDraft>).value;
      final learned = await LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: repository,
      ).learnFromConfirmedDraft(document: document, confirmedDraft: confirmed);
      expect(learned, isA<Success<VendorLayoutTemplates>>());

      final draft = (await LearnedTemplateExtractor(
        fingerprinter: fingerprinter,
        repository: repository,
        normalizer: normalizer,
      ).extract(document) as Success<ParsedReportDraft>).value;
      expect(readingsOf(draft), expected);
    });
  });

  group('End-to-end demographic extraction wiring', () {
    test('HeuristicReportExtractor uses reportDate for age and resolves inline cells', () async {
      final extractor = HeuristicReportExtractor(normalizer, clock: () => asOf);
      // Patient born 2005-01-01: age 15 on 2020-06-01 (child), age 21 on 2026-12-28 (adult).
      final patient = PatientDemographics(
        sex: PatientSex.female,
        birthDate: DateTime.utc(2005, 1, 1),
      );
      final doc = IngestedPdfDocument(
        fileName: 'old_report.pdf',
        sha256: 'abc',
        sizeBytes: 10,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Report Date: 2020-06-01',
            isLikelyScanned: false,
            blocks: [
              _block('Report Date: 2020-06-01', 40, 40, 220, 50),
              _block('Test Name', 40, 100, 120, 110),
              _block('Result', 200, 100, 240, 110),
              _block('Unit', 280, 100, 310, 110),
              _block('Reference', 350, 100, 520, 110),
              _block('Hemoglobin', 40, 120, 120, 130),
              _block('12.5', 200, 120, 235, 130),
              _block('g/dL', 280, 120, 310, 130),
              _block('Male: 13.0-17.0 / Female: 12.0-15.5', 350, 120, 540, 130),
              _block('Alkaline Phosphatase', 40, 140, 160, 150),
              _block('210', 200, 140, 235, 150),
              _block('U/L', 280, 140, 310, 150),
              _block(
                '12-17 yrs: 100-390 / 18+ yrs: 44-147',
                350,
                140,
                550,
                150,
              ),
            ],
          ),
        ],
      );

      final result = await extractor.extract(doc, patient: patient);
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.observations, hasLength(2));
      expect(draft.observations[0].refLow, 12.0);
      expect(draft.observations[0].refHigh, 15.5);
      expect(draft.observations[0].refAmbiguous, isFalse);
      expect(draft.observations[1].refLow, 100.0);
      expect(draft.observations[1].refHigh, 390.0);
      expect(draft.observations[1].refAmbiguous, isFalse);
    });

    test('HeuristicReportExtractor resolves text-only rangeBelowRow only when patient has demographics', () async {
      final extractor = HeuristicReportExtractor(normalizer, clock: () => asOf);
      const doc = IngestedPdfDocument(
        fileName: 'iron_text_only.pdf',
        sha256: 'txt1',
        sizeBytes: 10,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            isLikelyScanned: false,
            blocks: [],
            fullText:
                'TEST NAME   VALUE   UNITS\n'
                'IRON   73   ug/dL\n'
                'Bio. Ref. Interval. :\n'
                'Male : 65 - 175\n'
                'Female : 50 - 170',
          ),
        ],
      );

      final femaleObs = (await extractor.extract(
        doc,
        patient: const PatientDemographics(sex: PatientSex.female),
      ) as Success<ParsedReportDraft>).value.observations.single;
      expect((femaleObs.refLow, femaleObs.refHigh), (50.0, 170.0));
      expect(femaleObs.refAmbiguous, isFalse);

      final maleObs = (await extractor.extract(
        doc,
        patient: const PatientDemographics(sex: PatientSex.male),
      ) as Success<ParsedReportDraft>).value.observations.single;
      expect((maleObs.refLow, maleObs.refHigh), (65.0, 175.0));
      expect(maleObs.refAmbiguous, isFalse);

      final noPatientObs = (await extractor.extract(
        doc,
      ) as Success<ParsedReportDraft>).value.observations.single;
      expect((noPatientObs.refLow, noPatientObs.refHigh), (null, null));
    });

    test('LearnedTemplateExtractor resolves inline demographic column and flags missing sex', () async {
      const fingerprinter = LayoutFingerprinter();
      final page = IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        isLikelyScanned: false,
        blocks: const [],
        fullText: [
          'ACME LABS',
          'Test Name\tResult\tUnit\tReference',
          'Hemoglobin\t12.4\tg/dL\tMale: 13.0-17.0 / Female: 12.0-15.5',
        ].join('\n'),
      );
      final doc = IngestedPdfDocument(
        fileName: 'acme.pdf',
        sha256: 'def',
        sizeBytes: 10,
        pages: [page],
      );
      final fp = fingerprinter.fingerprintPage(
        page: page,
        vendorSignature: 'acme labs',
      )!;
      final pageTemplate = LearnedPageTemplate(
        pageLayoutHash: fp.layoutHash,
        delimiter: fp.delimiter,
        expectedColumnCount: fp.columnCount,
        headerColumns: fp.headerColumns,
        columnBuckets: fp.columnBuckets,
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          unitColumn: 2,
          referenceColumn: 3,
        ),
        confirmedCount: 1,
        updatedAt: asOf,
      );
      final repo = _InMemoryTemplateRepo(
        VendorLayoutTemplates(
          id: 'tpl-1',
          vendorSignature: fp.vendorSignature,
          vendorName: 'ACME LABS',
          vendorKey: 'acme_labs',
          pageTemplates: {fp.layoutHash: pageTemplate},
          labelRules: const {},
          confirmedCount: 1,
          updatedAt: asOf,
        ),
      );
      final extractor = LearnedTemplateExtractor(
        fingerprinter: fingerprinter,
        repository: repo,
        normalizer: normalizer,
      );

      final withFemale = await extractor.extract(
        doc,
        patient: const PatientDemographics(sex: PatientSex.female),
      );
      final femaleObs =
          (withFemale as Success<ParsedReportDraft>).value.observations.single;
      expect(femaleObs.refLow, 12.0);
      expect(femaleObs.refHigh, 15.5);
      expect(femaleObs.refAmbiguous, isFalse);

      final withNoPatient = await extractor.extract(doc);
      final noPatientObs = (withNoPatient as Success<ParsedReportDraft>)
          .value
          .observations
          .single;
      expect(noPatientObs.refAmbiguous, isTrue);
      expect(noPatientObs.needsReview, isTrue);
      expect(
        noPatientObs.reviewReasons,
        contains(MultiLineRangeParser.confirmRangeReason),
      );
    });

    test('ParsingPipeline forwards patient to fallback extractor after partial match', () async {
      final spy = _RecordingExtractor();
      final pipeline = ParsingPipeline(extractors: [_UnmatchedPartial(), spy]);
      const patient = PatientDemographics(sex: PatientSex.female, ageYears: 29);
      final doc = const IngestedPdfDocument(
        fileName: 'p.pdf',
        sha256: 'x',
        sizeBytes: 1,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Hemoglobin 12.5 g/dL',
            isLikelyScanned: false,
            blocks: [],
          ),
        ],
      );

      final result = await pipeline.extract(doc, patient: patient);
      expect(result, isA<Success<ParsedReportDraft>>());
      expect(spy.receivedPatient, patient);
    });

    test(
      'PdfImportController maps targetProfile to PatientDemographics',
      () async {
        final workflow = _RecordingWorkflow();
        final container = ProviderContainer(
          overrides: [
            pdfFilePickerPortProvider.overrideWithValue(_SinglePicker()),
            reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
          ],
        );
        addTearDown(container.dispose);

        const profile = ProfileSummary(
          patient: FhirPatient(
            id: 'p1',
            displayName: 'Ada',
            gender: 'female',
            birthDate: '1992-04-15',
            provenance: SourceProvenance(
              sourceType: RecordSourceType.manual,
              sourceName: 'Test',
            ),
          ),
          reportCount: 0,
          observationCount: 0,
        );

        await container
            .read(pdfImportControllerProvider.notifier)
            .pickAndExtract(targetProfile: profile);

        expect(workflow.receivedPatient?.sex, PatientSex.female);
        expect(workflow.receivedPatient?.birthDate, DateTime(1992, 4, 15));
      },
    );
  });
}

class _InMemoryTemplateRepo implements LayoutTemplateRepository {
  _InMemoryTemplateRepo(this.templates);
  VendorLayoutTemplates? templates;

  @override
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  ) async =>
      Success(templates?.vendorSignature == vendorSignature ? templates : null);

  @override
  Future<Result<List<VendorLayoutTemplates>>> listAllVendors() async =>
      Success([?templates]);

  @override
  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required String vendorName,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  }) async => Success(
    templates = VendorLayoutTemplates(
      id: 'vendor',
      vendorKey: vendorSignature,
      vendorSignature: vendorSignature,
      vendorName: vendorName,
      pageTemplates: {for (final t in pageTemplates) t.pageLayoutHash: t},
      labelRules: labelRules,
      confirmedCount: 1,
      updatedAt: DateTime(2026),
    ),
  );

  @override
  Future<Result<void>> deletePageTemplate({
    required String vendorId,
    required String pageLayoutHash,
  }) async => const Success(null);

  @override
  Future<Result<void>> deleteVendor(String vendorId) async =>
      const Success(null);

  @override
  Future<Result<void>> deleteAll() async => const Success(null);
}

class _UnmatchedPartial implements PartialPageExtractor {
  @override
  String get extractorId => 'partial_miss';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async => const Failure(ParsingFailure('unused'));

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async => const Success(
    PartialExtractionResult(matchedDraft: null, remainingPageNumbers: [1]),
  );
}

class _RecordingExtractor implements ReportExtractor {
  PatientDemographics? receivedPatient;

  @override
  String get extractorId => 'spy';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.heuristic;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    receivedPatient = patient;
    return const Success(
      ParsedReportDraft(
        reportTitle: 'T',
        vendorName: 'V',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: [
          ExtractedObservationDraft(
            id: '1',
            rawLabel: 'Hb',
            numericValue: 12.5,
            unit: 'g/dL',
            confidence: 0.9,
            sourcePage: 1,
          ),
        ],
      ),
    );
  }
}

class _SinglePicker implements PdfFilePicker {
  @override
  Future<Result<PickedPdfFile?>> pickPdf() async =>
      Success(PickedPdfFile(fileName: 'r.pdf', bytes: Uint8List.fromList([1])));
}

class _RecordingWorkflow extends Fake implements ReportImportWorkflowService {
  PatientDemographics? receivedPatient;

  @override
  bool get canReadScannedPages => false;

  @override
  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async => const Success((
    document: IngestedPdfDocument(
      fileName: 'r.pdf',
      sha256: 'h',
      sizeBytes: 1,
      pages: [],
    ),
    defaultRetainPdf: false,
  ));

  @override
  Future<Result<({IngestedPdfDocument document, ParsedReportDraft draft})>>
  runExtraction({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
    PatientDemographics? patient,
  }) async {
    receivedPatient = patient;
    return const Success((
      document: IngestedPdfDocument(
        fileName: 'r.pdf',
        sha256: 'h',
        sizeBytes: 1,
        pages: [],
      ),
      draft: ParsedReportDraft(
        reportTitle: 'R',
        vendorName: 'V',
        strategyUsed: ExtractionStrategy.heuristic,
        overallConfidence: 0.9,
        observations: [],
      ),
    ));
  }
}
