import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/data/parsing_providers.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/numeric_date_order.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';

void main() {
  const sampleDoc = IngestedPdfDocument(
    fileName: 'lab.pdf',
    sha256: 'abc',
    sizeBytes: 200,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: 'Quest Diagnostics\nHemoglobin   14.1   g/dL   12.0 - 17.5',
        blocks: [],
        isLikelyScanned: false,
      ),
    ],
  );

  test('short-circuits on first available high-confidence extractor without running fallbacks', () async {
    final primary = _FakeExtractor(
      id: 'template_cache',
      strategy: ExtractionStrategy.learnedTemplate,
      isAvailable: true,
      outcome: const Success(
        ParsedReportDraft(
          reportTitle: 'CBC',
          vendorName: 'Quest Diagnostics',
          observations: [
            ExtractedObservationDraft(
              id: 'o1',
              rawLabel: 'Hemoglobin',
              numericValue: 14.1,
              unit: 'g/dL',
              confidence: 0.96,
              sourcePage: 1,
            ),
          ],
          strategyUsed: ExtractionStrategy.learnedTemplate,
          overallConfidence: 0.96,
        ),
      ),
    );
    final fallback = _FakeExtractor(
      id: 'heuristic_fallback',
      strategy: ExtractionStrategy.heuristic,
      isAvailable: true,
      outcome: const Failure(ParsingFailure('should not be called')),
    );

    final pipeline = ParsingPipeline(extractors: [primary, fallback]);
    final result = await pipeline.extract(sampleDoc);

    expect(result, isA<Success<ParsedReportDraft>>());
    expect(
      (result as Success<ParsedReportDraft>).value.strategyUsed,
      equals(ExtractionStrategy.learnedTemplate),
    );
    expect(primary.callCount, equals(1));
    expect(fallback.callCount, equals(0));
  });

  test('falls back through unavailable, failing, and low-confidence extractors to baseline heuristic', () async {
    final unavailable = _FakeExtractor(
      id: 'unavailable_template',
      strategy: ExtractionStrategy.learnedTemplate,
      isAvailable: false,
      outcome: const Failure(ParsingFailure('disabled')),
    );
    final crashing = _ThrowingExtractor();
    final lowConfidence = _FakeExtractor(
      id: 'low_conf_template',
      strategy: ExtractionStrategy.learnedTemplate,
      isAvailable: true,
      outcome: const Success(
        ParsedReportDraft(
          reportTitle: 'Partial',
          vendorName: 'Quest',
          observations: [
            ExtractedObservationDraft(
              id: 'o-low',
              rawLabel: 'Hemoglobin',
              numericValue: 14.0,
              confidence: 0.40,
              sourcePage: 1,
            ),
          ],
          strategyUsed: ExtractionStrategy.learnedTemplate,
          overallConfidence: 0.40,
        ),
      ),
    );
    final heuristic = HeuristicReportExtractor(MetricNormalizer());

    final pipeline = ParsingPipeline(
      extractors: [unavailable, crashing, lowConfidence, heuristic],
      minConfidenceThreshold: 0.70,
    );

    final result = await pipeline.extract(sampleDoc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(unavailable.callCount, equals(0));
    expect(lowConfidence.callCount, equals(1));
    expect(draft.strategyUsed, equals(ExtractionStrategy.heuristic));
    expect(draft.observations.first.canonicalCode, equals('718-7'));
    expect(draft.warnings, isNotEmpty);
  });

  test('an inconclusive verdict is not read as the expected result', () async {
    const doc = IngestedPdfDocument(
      fileName: 'serology.pdf',
      sha256: 'serology',
      sizeBytes: 10,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'HBsAg   1.0   Equivocal\nVDRL   Reactive   Non-reactive',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final result = await ParsingPipeline(
      extractors: [HeuristicReportExtractor(MetricNormalizer())],
    ).extract(doc);
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(
      {for (final o in draft.observations) o.rawLabel: o.rawReferenceText},
      {'HBsAg': null, 'VDRL': 'Non-reactive'},
    );
  });

  test('a summary page does not import its results a second time', () async {
    final result =
        await ParsingPipeline(
          extractors: [HeuristicReportExtractor(MetricNormalizer())],
        ).extract(
          _textDocument([
            'Smart Report\nHemoglobin   14.1   g/dL\nGlucose   92   mg/dL',
            'Hemoglobin   14.1   g/dL   12.0 - 17.5\n'
                'Glucose   92   mg/dL   70 - 99',
          ]),
        );
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(
      [for (final o in draft.observations) (o.canonicalCode, o.sourcePage)],
      [('718-7', 2), ('2345-7', 2)],
    );
  });

  test(
    'a page whose rows no longer fit the learned layout goes to the fallback',
    () async {
      final templates = _InMemoryTemplates();
      const fingerprinter = LayoutFingerprinter();
      const header = 'Zenith Clinical Labs\nTest | Result | Unit | Reference\n';
      await _learnHemoglobinLayout(templates, header);

      final result =
          await LearnedTemplateExtractor(
            fingerprinter: fingerprinter,
            repository: templates,
            normalizer: MetricNormalizer(),
          ).extractPartial(
            _textDocument([
              '${header}Hemoglobin | 14.2 | g/dL | 12.0 - 15.5',
              '${header}Glucose | 92 | mg/dL | 70 - 99\n'
                  'Total Cholesterol | mg/dL | 188 | < 200\n'
                  'Triglycerides | mg/dL | 135 | < 150',
            ]),
          );
      final partial = (result as Success<PartialExtractionResult>).value;
      expect(partial.remainingPageNumbers, [2]);
      expect(
        [for (final o in partial.matchedDraft!.observations) o.rawLabel],
        ['Hemoglobin'],
      );
    },
  );

  test('both extractors read an ambiguous date by the document, then the country, then today', () async {
    const header = 'Zenith Clinical Labs\nTest | Result | Unit | Reference\n';
    const row = 'Hemoglobin | 14.2 | g/dL | 12.0 - 15.5';
    final templates = _InMemoryTemplates();
    await _learnHemoglobinLayout(templates, header);

    Future<List<DateTime?>> datesOf(
      String dateLine, {
      String? country,
      DateTime? today,
      String lastPage = '',
    }) async {
      final document = _textDocument([
        'Zenith Clinical Labs\n$dateLine\n'
            'Test | Result | Unit | Reference\n$row\n$row',
        if (lastPage.isNotEmpty) lastPage,
      ]);
      final container = ProviderContainer(
        overrides: [
          layoutTemplateRepositoryProvider.overrideWithValue(templates),
          deviceNumericDateOrderProvider.overrideWithValue(
            NumericDateOrder.forCountryCode(country),
          ),
          parsingClockProvider.overrideWithValue(
            () => today ?? DateTime(2026, 12, 31),
          ),
        ],
      );
      addTearDown(container.dispose);
      final learned =
          (await container
                      .read(learnedTemplateExtractorProvider)
                      .extractPartial(document)
                  as Success<PartialExtractionResult>)
              .value;
      final heuristic =
          (await container
                      .read(heuristicReportExtractorProvider)
                      .extract(document)
                  as Success<ParsedReportDraft>)
              .value;
      return [learned.matchedDraft!.reportDate, heuristic.reportDate];
    }

    final eleventhDecember = DateTime.utc(2026, 12, 11);
    final twelfthNovember = DateTime.utc(2026, 11, 12);
    const ambiguous = 'Reported: 11/12/2026';

    expect(await datesOf(ambiguous), everyElement(eleventhDecember));
    expect(
      await datesOf(ambiguous, country: 'US'),
      everyElement(twelfthNovember),
    );
    expect(
      await datesOf(
        ambiguous,
        country: 'US',
        lastPage: 'Printed on 25/12/2026',
      ),
      everyElement(eleventhDecember),
    );
    expect(
      await datesOf(ambiguous, lastPage: 'Printed on 12/25/2026'),
      everyElement(twelfthNovember),
    );
    expect(
      await datesOf(ambiguous, today: DateTime(2026, 11, 20)),
      everyElement(twelfthNovember),
    );
    expect(
      await datesOf(ambiguous, today: DateTime(2026, 12, 11, 9)),
      everyElement(eleventhDecember),
    );
  });

  test('a Test Report Status header keeps wrapped names, units and section headings apart', () async {
    PdfTextBlock cell(String text, double left, double top, double right) =>
        PdfTextBlock(
          text: text,
          left: left,
          top: top,
          right: right,
          bottom: top + 8,
        );
    IngestedPdfPage page(int number, List<PdfTextBlock> blocks) =>
        IngestedPdfPage(
          pageNumber: number,
          width: 595,
          height: 842,
          fullText: '',
          blocks: blocks,
          isLikelyScanned: false,
        );
    final document = IngestedPdfDocument(
      fileName: 'wrapped.pdf',
      sha256: 'wrapped',
      sizeBytes: 1,
      pages: [
        page(1, [
          cell('Test Report Status', 40, 40, 130),
          cell('Results', 250, 40, 290),
          cell('Biological Reference Interval', 340, 40, 460),
          cell('Units', 505, 40, 530),
          cell('MEAN CORPUSCULAR HEMOGLOBIN', 40, 60, 200),
          cell('33.4', 250, 60, 270),
          cell('31.0 - 35.0', 360, 60, 410),
          cell('g/dL', 505, 60, 530),
          cell('CONCENTRATION (MCHC)', 40, 70, 160),
          cell('MEAN PLATELET VOLUME (MPV)', 40, 90, 200),
          cell('8.4', 250, 90, 265),
          cell('6.9 - 11.0', 360, 90, 405),
          cell('fL', 440, 90, 450),
          cell('TOTAL LEUCOCYTE COUNT (WBC)', 40, 110, 200),
          cell('7.1', 250, 110, 265),
          cell('4.0 - 10.0', 360, 110, 405),
          cell('10^3/uL', 505, 110, 535),
          cell('DIFFERENTIAL LEUCOCYTE COUNT', 40, 120, 200),
          cell('SMUDGE CELLS', 40, 140, 120),
          cell('2', 250, 140, 256),
          cell('0 - 4', 360, 140, 385),
          cell('%', 505, 140, 512),
          cell('ABSOLUTE LEUCOCYTE COUNT', 40, 150, 180),
          cell('GALACTIN BINDING', 40, 170, 130),
          cell('12', 250, 170, 262),
          cell('5 - 20', 360, 170, 390),
          cell('ng/mL', 505, 170, 530),
          cell('CAPACITY', 40, 180, 90),
          cell('GLUCOSE', 40, 200, 90),
          cell('150', 250, 200, 266),
          cell('70 - 140', 360, 200, 400),
          cell('mg/dL', 505, 200, 530),
          cell('POST PRANDIAL', 40, 210, 110),
        ]),
        page(2, [
          cell('Test Report Status', 40, 40, 130),
          cell('Results', 250, 40, 290),
          cell('Units', 505, 40, 530),
          cell('MEAN CORPUSCULAR HEMOGLOBIN', 40, 60, 200),
          cell('33.9', 250, 60, 270),
          cell('31.0 - 35.0', 360, 60, 410),
          cell('g/dL', 505, 60, 530),
          cell('CONCENTRATION (MCHC)', 40, 70, 160),
          cell('MEAN PLATELET VOLUME (MPV)', 40, 80, 200),
          cell('8.9', 250, 80, 265),
          cell('6.9 - 11.0 fL', 360, 80, 420),
          cell('As per Global Diabetes Guidelines,', 40, 95, 200),
          cell('2019', 250, 95, 270),
          cell('URINE ROUTINE EXAMINATION', 40, 110, 200),
          cell('SP. GRAVITY', 40, 130, 100),
          cell('1.015', 250, 130, 275),
          cell('1.002 - 1.030', 360, 130, 420),
          cell('BIOCHEMICAL EXAMINATION', 40, 140, 180),
          cell('Test Name', 40, 180, 90),
          cell('Results', 200, 180, 240),
          cell('Method', 290, 180, 320),
          cell('Units', 420, 180, 450),
          cell('UREA', 40, 200, 70),
          cell('25', 200, 200, 212),
          cell('GLDH/UV', 290, 200, 330),
          cell('mg/dL', 420, 200, 448),
          cell('SODIUM', 40, 240, 80),
          cell('142', 200, 240, 215),
          cell('ISE', 290, 240, 305),
          cell('mmol/L', 420, 240, 450),
          cell('135 - 145', 490, 240, 535),
          cell('Collected 02-11-2026', 480, 252, 570),
        ]),
      ],
    );

    final draft = (await HeuristicReportExtractor(
      MetricNormalizer(),
    ).extract(document) as Success<ParsedReportDraft>).value;

    expect(
      [
        for (final o in draft.observations)
          (o.rawLabel, o.numericValue, o.unit, o.refHigh),
      ],
      [
        (
          'MEAN CORPUSCULAR HEMOGLOBIN CONCENTRATION (MCHC)',
          33.4,
          'g/dL',
          35.0,
        ),
        ('MEAN PLATELET VOLUME (MPV)', 8.4, 'fL', 11.0),
        ('TOTAL LEUCOCYTE COUNT (WBC)', 7.1, '10*3/uL', 10.0),
        ('SMUDGE CELLS', 2.0, '%', 4.0),
        ('GALACTIN BINDING CAPACITY', 12.0, 'ng/mL', 20.0),
        ('GLUCOSE POST PRANDIAL', 150.0, 'mg/dL', 140.0),
        (
          'MEAN CORPUSCULAR HEMOGLOBIN CONCENTRATION (MCHC)',
          33.9,
          'g/dL',
          35.0,
        ),
        ('MEAN PLATELET VOLUME (MPV)', 8.9, 'fL', 11.0),
        ('SP. GRAVITY', 1.015, null, 1.030),
        ('UREA', 25.0, 'mg/dL', null),
        ('SODIUM', 142.0, 'mmol/L', 145.0),
      ],
    );
    expect(draft.observations.where((o) => o.needsReview), isEmpty);
  });

  test(
    'returns ParsingFailure when no extractor yields any observations',
    () async {
      final emptyDoc = const IngestedPdfDocument(
        fileName: 'blank.pdf',
        sha256: 'empty',
        sizeBytes: 10,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: '   ',
            blocks: [],
            isLikelyScanned: true,
          ),
        ],
      );

      final pipeline = ParsingPipeline(
        extractors: [HeuristicReportExtractor(MetricNormalizer())],
      );
      final result = await pipeline.extract(emptyDoc);
      expect(result, isA<Failure<ParsedReportDraft>>());
      expect(
        (result as Failure<ParsedReportDraft>).error,
        isA<ParsingFailure>(),
      );
    },
  );

  test(
    'omits unmatched partial extractor diagnostics when fallback succeeds',
    () async {
      final pipeline = ParsingPipeline(
        extractors: [
          _UnmatchedPartialExtractor(),
          HeuristicReportExtractor(MetricNormalizer()),
        ],
      );

      final result = await pipeline.extract(sampleDoc);
      expect(result, isA<Success<ParsedReportDraft>>());
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.strategyUsed, equals(ExtractionStrategy.heuristic));
      expect(draft.observations, isNotEmpty);
      expect(draft.warnings, isEmpty);
    },
  );
}

Future<void> _learnHemoglobinLayout(
  LayoutTemplateRepository templates,
  String header,
) async {
  await LayoutTemplateLearner(
    fingerprinter: const LayoutFingerprinter(),
    repository: templates,
  ).learnFromConfirmedDraft(
    document: _textDocument([
      '${header}Hemoglobin | 14.6 | g/dL | 12.0 - 15.5',
    ]),
    confirmedDraft: const ParsedReportDraft(
      reportTitle: 'CBC',
      vendorName: 'Zenith Clinical Labs',
      strategyUsed: ExtractionStrategy.heuristic,
      overallConfidence: 0.94,
      observations: [
        ExtractedObservationDraft(
          id: 'z1',
          rawLabel: 'Hemoglobin',
          canonicalCode: '718-7',
          numericValue: 14,
          unit: 'g/dL',
          refLow: 12,
          refHigh: 15.5,
          confidence: 0.94,
          sourcePage: 1,
        ),
      ],
    ),
  );
}

IngestedPdfDocument _textDocument(List<String> pages) => IngestedPdfDocument(
  fileName: 'report.pdf',
  sha256: 'report',
  sizeBytes: 100,
  pages: [
    for (final (index, text) in pages.indexed)
      IngestedPdfPage(
        pageNumber: index + 1,
        width: 595,
        height: 842,
        fullText: text,
        blocks: const [],
        isLikelyScanned: false,
      ),
  ],
);

class _InMemoryTemplates extends Fake implements LayoutTemplateRepository {
  VendorLayoutTemplates? _stored;

  @override
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  ) async => Success(_stored);

  @override
  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required String vendorName,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  }) async => Success(
    _stored = VendorLayoutTemplates(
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
}

class _FakeExtractor implements ReportExtractor {
  _FakeExtractor({
    required String id,
    required this.strategy,
    required this.isAvailable,
    required this._outcome,
  }) : extractorId = id;

  @override
  final String extractorId;

  @override
  final ExtractionStrategy strategy;

  @override
  final bool isAvailable;

  final Result<ParsedReportDraft> _outcome;
  int callCount = 0;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    callCount++;
    return _outcome;
  }
}

class _ThrowingExtractor implements ReportExtractor {
  @override
  String get extractorId => 'throwing_extractor';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    throw StateError('Simulated extractor crash');
  }
}

class _UnmatchedPartialExtractor implements PartialPageExtractor {
  @override
  String get extractorId => 'learned_template';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.learnedTemplate;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return const Failure(ParsingFailure('No matching pages'));
  }

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document, {
    PatientDemographics? patient,
  }) async {
    return const Success(
      PartialExtractionResult(matchedDraft: null, remainingPageNumbers: [1]),
    );
  }
}
