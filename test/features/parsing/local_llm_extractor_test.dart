import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';
import 'package:phr/features/parsing/domain/report_text_utils.dart';

void main() {
  late MetricNormalizer normalizer;
  late LlmExtractionJsonParser jsonParser;

  const sampleDoc = IngestedPdfDocument(
    fileName: 'metabolic_report.pdf',
    sha256: 'hash-123',
    sizeBytes: 512,
    pages: [
      IngestedPdfPage(
        pageNumber: 1,
        width: 595,
        height: 842,
        fullText: 'Quest Diagnostics\nFBS   105   mg/dL   70 - 99',
        blocks: [],
        isLikelyScanned: false,
      ),
    ],
  );

  setUp(() {
    normalizer = MetricNormalizer();
    jsonParser = LlmExtractionJsonParser(normalizer);
  });

  test(
    'maps clean structured LLM JSON into normalized ParsedReportDraft',
    () async {
      const runtime = _StubLocalLlmRuntime(
        isAvailable: true,
        output: Success('''
{
  "vendorName": "Quest Diagnostics",
  "reportTitle": "Comprehensive Metabolic Panel",
  "reportDate": "2026-10-14",
  "observations": [
    {
      "label": "FBS",
      "numericValue": 105,
      "unit": "mg/dl",
      "refLow": 70,
      "refHigh": 99,
      "sourcePage": 1,
      "confidence": 0.94
    }
  ]
}
'''),
      );

      final extractor = LocalLlmExtractor(
        runtime: runtime,
        jsonParser: jsonParser,
      );
      final result = await extractor.extract(sampleDoc);

      expect(result, isA<Success<ParsedReportDraft>>());
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.strategyUsed, equals(ExtractionStrategy.localLlm));
      expect(draft.vendorName, equals('Quest Diagnostics'));
      expect(draft.reportDate, equals(DateTime.utc(2026, 10, 14)));
      expect(draft.observations, hasLength(1));

      final obs = draft.observations.first;
      expect(obs.canonicalCode, equals('2345-7'));
      expect(obs.unit, equals('mg/dL'));
      expect(obs.numericValue, equals(105));
    },
  );

  test('recovers markdown-fenced JSON with prose, string numbers, and malformed rows', () async {
    const runtime = _StubLocalLlmRuntime(
      isAvailable: true,
      output: Success('''
Here is the extracted lab report:
```json
{
  "vendorName": "LabCorp",
  "reportTitle": "CBC & Thyroid",
  "observations": [
    {
      "label": "Hemoglobin",
      "numericValue": "14.2",
      "unit": "g/dl",
      "refLow": "12.0",
      "refHigh": 17.5
    },
    "corrupt-row-should-be-skipped",
    {
      "label": "Urine Ketones",
      "textValue": "Negative"
    },
  ]
}
```
Let me know if you need anything else.
'''),
    );

    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    );
    final result = await extractor.extract(sampleDoc);

    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].canonicalCode, equals('718-7'));
    expect(draft.observations[0].numericValue, equals(14.2));
    expect(draft.observations[0].unit, equals('g/dL'));
    expect(draft.observations[1].textValue, equals('Negative'));
    expect(draft.warnings, isNotEmpty);
  });

  test('reads a number followed by the row unit in textValue as the numeric result', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Ferritin", "numericValue": null, "textValue": "22 ng/mL", "unit": "ng/mL"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.numericValue, equals(22));
    expect(observation.unit, equals('ng/mL'));
    expect(observation.textValue, isNull);
  });

  test('reads a value with its unit and a trailing printed range as the numeric result and range', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Liver panel scores", "numericValue": null, "textValue": "14 U (5-40)", "unit": "U"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.numericValue, equals(14));
    expect(observation.unit, equals('U'));
    expect(observation.textValue, isNull);
    expect(observation.refLow, equals(5));
    expect(observation.refHigh, equals(40));
    expect(observation.rawReferenceText, equals('5-40'));
  });

  test('reduces a range text that repeats the value and unit to the bracketed range', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Ferritin", "numericValue": 25, "unit": "ng/mL", "rawReferenceText": "25 ng/mL (15-150)"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.rawReferenceText, equals('15-150'));
    expect(observation.refLow, equals(15));
    expect(observation.refHigh, equals(150));
  });

  test('keeps a reference text whose bracket is not preceded by the value', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Ferritin", "numericValue": 25, "unit": "ng/mL", "rawReferenceText": "Adult (15-150)"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.rawReferenceText, equals('Adult (15-150)'));
  });

  test('drops patient details, methods and interpretation bands the model returns as results', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Age/Gender", "numericValue": 34, "textValue": null, "unit": null},
  {"label": "Method", "numericValue": 2021, "textValue": null, "unit": null},
  {"label": "Borderline high", "numericValue": null, "textValue": "150 - 199", "unit": null},
  {"label": "Hemoglobin", "numericValue": 14.2, "unit": "g/dL"},
  {"label": "Pus cells", "numericValue": null, "textValue": "1-2", "unit": "/hpf"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.observations.map((o) => o.rawLabel), [
      'Hemoglobin',
      'Pus cells',
    ]);
  });

  test('keeps a value with its unit and a parenthesised note that is not a range as text', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "Liver panel scores", "numericValue": null, "textValue": "14 U (see note)", "unit": "U"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.numericValue, isNull);
    expect(observation.textValue, equals('14 U (see note)'));
  });

  test('keeps a range with a unit that is not a number as text', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "RBC casts", "numericValue": null, "textValue": "2-4 /hpf", "unit": "/hpf"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.numericValue, isNull);
    expect(observation.textValue, equals('2-4 /hpf'));
  });

  test('keeps a printed comparator with its unit as text', () {
    final result = jsonParser.parseResponse(
      rawOutput: '''
{"observations": [
  {"label": "CRP", "numericValue": null, "textValue": "< 0.5 mg/L", "unit": "mg/L"}
]}
''',
      strategy: ExtractionStrategy.localLlm,
      fallbackFileName: 'report.pdf',
    );

    final observation =
        (result as Success<ParsedReportDraft>).value.observations.single;
    expect(observation.numericValue, isNull);
    expect(observation.textValue, equals('< 0.5 mg/L'));
  });

  test('returns ParsingFailure on unrecoverable garbage and falls back in pipeline when no model is installed', () async {
    final brokenExtractor = LocalLlmExtractor(
      runtime: const _StubLocalLlmRuntime(
        isAvailable: true,
        output: Success('Sorry, I cannot parse that PDF.'),
      ),
      jsonParser: jsonParser,
    );
    final failed = await brokenExtractor.extract(sampleDoc);
    expect(failed, isA<Failure<ParsedReportDraft>>());
    expect((failed as Failure<ParsedReportDraft>).error, isA<ParsingFailure>());

    final unloadedExtractor = LocalLlmExtractor(
      runtime: const _StubLocalLlmRuntime(
        isAvailable: false,
        output: Failure(PlatformFailure('not loaded')),
      ),
      jsonParser: jsonParser,
    );
    final pipeline = ParsingPipeline(
      extractors: [unloadedExtractor, HeuristicReportExtractor(normalizer)],
    );

    final fallbackResult = await pipeline.extract(sampleDoc);
    expect(fallbackResult, isA<Success<ParsedReportDraft>>());
    final draft = (fallbackResult as Success<ParsedReportDraft>).value;
    expect(draft.strategyUsed, equals(ExtractionStrategy.heuristic));
    expect(draft.observations.first.canonicalCode, equals('2345-7'));
  });

  test('a cancelled generation stops the page loop', () async {
    const doc = IngestedPdfDocument(
      fileName: 'two_pages.pdf',
      sha256: 'h',
      sizeBytes: 1,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Hemoglobin 13.5 g/dL 12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose 92 mg/dL 70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );
    final runtime = _RecordingLocalLlmRuntime([
      const Failure(CancelledFailure('cancelled')),
      const Failure(CancelledFailure('cancelled')),
    ]);

    final result = await LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    ).extract(doc);

    expect(result, isA<Failure<ParsedReportDraft>>());
    expect(
      (result as Failure<ParsedReportDraft>).error,
      isA<CancelledFailure>(),
    );
    expect(runtime.recordedPrompts, hasLength(1));
  });

  test('extracts multi-page reports one page at a time and merges observations with sourcePage', () async {
    const multiPageDoc = IngestedPdfDocument(
      fileName: 'multipage_panel.pdf',
      sha256: 'hash-multi',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'LabCorp\nHemoglobin 13.5 g/dL 12.0 - 15.5',
          blocks: [],
          isLikelyScanned: false,
        ),
        IngestedPdfPage(
          pageNumber: 2,
          width: 595,
          height: 842,
          fullText: 'Glucose 92 mg/dL 70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    final runtime = _RecordingLocalLlmRuntime([
      const Success('''
{
  "vendorName": "LabCorp",
  "reportTitle": "CBC & Metabolic Panel",
  "reportDate": "2026-10-14",
  "observations": [
    {
      "label": "Hemoglobin",
      "numericValue": 13.5,
      "unit": "g/dL",
      "refLow": 12.0,
      "refHigh": 15.5,
      "sourcePage": 1,
      "confidence": 0.90
    }
  ]
}
'''),
      const Success('''
{
  "vendorName": "Unknown Lab",
  "reportTitle": "multipage panel",
  "observations": [
    {
      "label": "Fasting Glucose",
      "numericValue": 92,
      "unit": "mg/dL",
      "refLow": 70,
      "refHigh": 99,
      "sourcePage": 1,
      "confidence": 0.80
    }
  ]
}
'''),
    ]);

    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    );
    final result = await extractor.extract(multiPageDoc);

    expect(runtime.recordedPrompts, hasLength(2));
    expect(runtime.recordedPrompts[0], contains('--- PAGE 1 ---'));
    expect(runtime.recordedPrompts[0], contains('Hemoglobin'));
    expect(runtime.recordedPrompts[0], isNot(contains('--- PAGE 2 ---')));
    expect(runtime.recordedPrompts[1], contains('--- PAGE 2 ---'));
    expect(runtime.recordedPrompts[1], contains('Glucose'));
    expect(runtime.recordedPrompts[1], isNot(contains('--- PAGE 1 ---')));

    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.vendorName, equals('LabCorp'));
    expect(draft.reportTitle, equals('CBC & Metabolic Panel'));
    expect(draft.reportDate, equals(DateTime.utc(2026, 10, 14)));
    expect(draft.observations, hasLength(2));
    expect(draft.observations[0].sourcePage, equals(1));
    expect(draft.observations[1].sourcePage, equals(2));
    expect(draft.observations[0].id, isNot(equals(draft.observations[1].id)));
    expect(draft.overallConfidence, closeTo(0.85, 0.001));
  });

  test(
    'continues past cover/blank pages and rejects empty documents cleanly',
    () async {
      const coverAndResultsDoc = IngestedPdfDocument(
        fileName: 'cover_plus_results.pdf',
        sha256: 'hash-cover',
        sizeBytes: 1024,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: 'Patient Cover Letter: Welcome to our clinic.',
            blocks: [],
            isLikelyScanned: false,
          ),
          IngestedPdfPage(
            pageNumber: 2,
            width: 595,
            height: 842,
            fullText: '   ',
            blocks: [],
            isLikelyScanned: false,
          ),
          IngestedPdfPage(
            pageNumber: 3,
            width: 595,
            height: 842,
            fullText: 'TSH 2.4 mIU/L 0.4 - 4.0',
            blocks: [],
            isLikelyScanned: false,
          ),
        ],
      );

      final runtime = _RecordingLocalLlmRuntime([
        const Success(
          '{"vendorName":"Clinic","reportTitle":"Cover","observations":[]}',
        ),
        const Success('''
{
  "vendorName": "City Clinic",
  "reportTitle": "Thyroid Panel",
  "observations": [
    {
      "label": "TSH",
      "numericValue": 2.4,
      "unit": "mIU/L",
      "refLow": 0.4,
      "refHigh": 4.0
    }
  ]
}
'''),
      ]);

      final extractor = LocalLlmExtractor(
        runtime: runtime,
        jsonParser: jsonParser,
      );
      final result = await extractor.extract(coverAndResultsDoc);

      expect(runtime.recordedPrompts, hasLength(2));
      expect(result, isA<Success<ParsedReportDraft>>());
      final draft = (result as Success<ParsedReportDraft>).value;
      expect(draft.observations, hasLength(1));
      expect(draft.observations.first.sourcePage, equals(3));
      expect(draft.warnings, hasLength(2));

      const emptyDoc = IngestedPdfDocument(
        fileName: 'empty.pdf',
        sha256: 'hash-empty',
        sizeBytes: 0,
        pages: [],
      );
      final emptyResult = await extractor.extract(emptyDoc);
      expect(emptyResult, isA<Failure<ParsedReportDraft>>());
      expect(
        (emptyResult as Failure<ParsedReportDraft>).error,
        isA<ParsingFailure>(),
      );
    },
  );

  test('strips control characters, spatially orders blocks, and parses causal rawReferenceText fallbacks', () async {
    const dirtyDoc = IngestedPdfDocument(
      fileName: 'labcorp_controls.pdf',
      sha256: 'hash-ctrl',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '\u0001\u0002scrambled\u0003',
          blocks: [
            PdfTextBlock(
              text: 'mg/dL',
              left: 260,
              top: 80,
              right: 300,
              bottom: 92,
            ),
            PdfTextBlock(
              text: 'LDL Cholesterol',
              left: 40,
              top: 80,
              right: 140,
              bottom: 92,
            ),
            PdfTextBlock(
              text: '\u0001128',
              left: 190,
              top: 80,
              right: 220,
              bottom: 92,
            ),
            PdfTextBlock(
              text: '>59',
              left: 350,
              top: 100,
              right: 380,
              bottom: 112,
            ),
            PdfTextBlock(
              text: 'eGFR',
              left: 40,
              top: 100,
              right: 80,
              bottom: 112,
            ),
            PdfTextBlock(
              text: '92',
              left: 190,
              top: 100,
              right: 210,
              bottom: 112,
            ),
          ],
          isLikelyScanned: false,
        ),
      ],
    );

    final prompt = LlmExtractionJsonParser.buildPagePrompt(
      dirtyDoc,
      dirtyDoc.pages.first,
    );
    expect(prompt, isNot(contains('\u0001')));
    expect(prompt, isNot(contains('\u0002')));
    expect(prompt, contains('LDL Cholesterol   128   mg/dL'));
    expect(prompt, contains('eGFR   92   >59'));

    expect(
      LlmExtractionJsonParser.parseReferenceRange('3.4 - 10.8'),
      equals((low: 3.4, high: 10.8)),
    );
    expect(
      LlmExtractionJsonParser.parseReferenceRange('< 100'),
      equals((low: null, high: 100.0)),
    );
    expect(
      LlmExtractionJsonParser.parseReferenceRange('>59'),
      equals((low: 59.0, high: null)),
    );
    expect(
      LlmExtractionJsonParser.parseReferenceRange('≥5.0 <5.0'),
      equals((low: null, high: 5.0)),
    );
    expect(
      ReportTextUtils.parseReferenceRange('up to 10'),
      equals((low: null, high: 10.0)),
    );
    expect(
      ReportTextUtils.parseReferenceRange('below 140'),
      equals((low: null, high: 140.0)),
    );
    expect(
      ReportTextUtils.parseReferenceRange('above 40'),
      equals((low: 40.0, high: null)),
    );
    expect(ReportTextUtils.safeUtcDate(2024, 2, 31), isNull);
    expect(ReportTextUtils.safeUtcDate(2024, 2, 29), DateTime.utc(2024, 2, 29));
    expect(ReportTextUtils.safeUtcDate(2025, 2, 29), isNull);

    const runtime = _StubLocalLlmRuntime(
      isAvailable: true,
      output: Success('''
{
  "vendorName": "LabCorp",
  "reportTitle": "Lipids & Renal",
  "observations": [
    {
      "label": "LDL Cholesterol",
      "numericValue": "<100",
      "unit": "mg/dL",
      "rawReferenceText": "< 100",
      "refLow": null,
      "refHigh": null
    },
    {
      "label": "eGFR",
      "numericValue": 92,
      "unit": "mL/min/1.73m2",
      "rawReferenceText": ">59",
      "refLow": null,
      "refHigh": null
    }
  ]
}
'''),
    );

    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
    );
    final parsed = await extractor.extract(dirtyDoc);
    expect(parsed, isA<Success<ParsedReportDraft>>());
    final draft = (parsed as Success<ParsedReportDraft>).value;
    expect(draft.observations[0].numericValue, equals(100));
    expect(draft.observations[0].refLow, isNull);
    expect(draft.observations[0].refHigh, equals(100));
    expect(draft.observations[1].refLow, equals(59));
    expect(draft.observations[1].refHigh, isNull);
  });

  test(
    'falls back to sticky-header chunks only when dense page single-pass fails',
    () async {
      final rows = List<String>.generate(
        24,
        (i) => 'Metric${i + 1}   ${50 + i}   mg/dL   40 - 100',
      );
      final densePageText = [
        'Metro Reference Lab',
        'Test   Result   Units   Reference Range',
        ...rows,
      ].join('\n');

      final denseDoc = IngestedPdfDocument(
        fileName: 'dense_panel.pdf',
        sha256: 'hash-dense',
        sizeBytes: 2048,
        pages: [
          IngestedPdfPage(
            pageNumber: 1,
            width: 595,
            height: 842,
            fullText: densePageText,
            blocks: const [],
            isLikelyScanned: false,
          ),
        ],
      );

      // 1. Single-pass failure triggers 2 sticky-header chunk calls
      final chunkedRuntime = _RecordingLocalLlmRuntime([
        const Success(
          '{"vendorName":"Metro","reportTitle":"CBC","observations":[',
        ),
        const Success(
          '{"vendorName":"Metro","reportTitle":"CBC","observations":['
          '{"label":"Hemoglobin","numericValue":14.0,"unit":"g/dL","refLow":12,"refHigh":16},'
          '{"label":"Glucose","numericValue":95,"unit":null}'
          ']}',
        ),
        const Success(
          '{"vendorName":"Metro","reportTitle":"CBC","observations":['
          '{"label":"Glucose","numericValue":95,"unit":"mg/dL","refLow":70,"refHigh":99},'
          '{"label":"Creatinine","numericValue":0.9,"unit":"mg/dL","refLow":0.6,"refHigh":1.2}'
          ']}',
        ),
      ]);

      final extractor = LocalLlmExtractor(
        runtime: chunkedRuntime,
        jsonParser: jsonParser,
      );
      final chunkResult = await extractor.extract(denseDoc);
      expect(chunkedRuntime.recordedPrompts, hasLength(3));
      expect(chunkedRuntime.recordedPrompts[1], contains('CHUNK 1/2'));
      expect(
        chunkedRuntime.recordedPrompts[1],
        contains('Test   Result   Units   Reference Range'),
      );
      expect(chunkedRuntime.recordedPrompts[2], contains('CHUNK 2/2'));
      expect(
        chunkedRuntime.recordedPrompts[2],
        contains('Test   Result   Units   Reference Range'),
      );

      expect(chunkResult, isA<Success<ParsedReportDraft>>());
      final chunkDraft = (chunkResult as Success<ParsedReportDraft>).value;
      expect(chunkDraft.observations, hasLength(3));
      final glucose = chunkDraft.observations.firstWhere(
        (o) => o.canonicalCode == '2345-7',
      );
      expect(glucose.unit, equals('mg/dL'));
      expect(glucose.refLow, equals(70));
      expect(glucose.refHigh, equals(99));

      // 2. When single-pass succeeds with normal row count, chunking is NOT triggered
      final singlePassRuntime = _RecordingLocalLlmRuntime([
        const Success(
          '{"vendorName":"Metro","reportTitle":"CBC","observations":['
          '{"label":"Hemoglobin","numericValue":14.0,"unit":"g/dL","refLow":12,"refHigh":16}'
          ']}',
        ),
      ]);
      final singleExtractor = LocalLlmExtractor(
        runtime: singlePassRuntime,
        jsonParser: jsonParser,
      );
      final singleResult = await singleExtractor.extract(denseDoc);
      expect(singleResult, isA<Success<ParsedReportDraft>>());
      expect(singlePassRuntime.recordedPrompts, hasLength(1));
    },
  );

  test('hybrid auditor backfills metadata, recovers missed canonical rows, and flags value disagreements for review', () async {
    const pageDoc = IngestedPdfDocument(
      fileName: 'hybrid_audit.pdf',
      sha256: 'hash-hyb',
      sizeBytes: 1024,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: '''
Quest Diagnostics
Test   Result   Units   Reference
Hemoglobin   14.2   g/dL   12.0 - 15.5
Fasting Glucose   118   mg/dL   70 - 99
Creatinine   0.92   mg/dL   0.6 - 1.3
Unknown Marker   5.0
''',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    // LLM misses Potassium completely, omits Glucose unit/range, and disagrees on Hemoglobin value (14.8 vs 14.2).
    const runtime = _StubLocalLlmRuntime(
      isAvailable: true,
      output: Success('''
{
  "vendorName": "Quest Diagnostics",
  "reportTitle": "Metabolic Panel",
  "observations": [
    {
      "label": "Hemoglobin",
      "numericValue": 14.8,
      "unit": "g/dL",
      "refLow": 12.0,
      "refHigh": 15.5,
      "confidence": 0.92
    },
    {
      "label": "Fasting Glucose",
      "numericValue": 118
    },
    {
      "label": "Unknown Marker",
      "numericValue": 5.0
    }
  ]
}
'''),
    );

    final auditor = ExtractionHybridAuditor(
      normalizer: normalizer,
      heuristicExtractor: HeuristicReportExtractor(normalizer),
    );
    final extractor = LocalLlmExtractor(
      runtime: runtime,
      jsonParser: jsonParser,
      hybridAuditor: auditor,
    );

    final result = await extractor.extract(pageDoc);
    expect(result, isA<Success<ParsedReportDraft>>());
    final draft = (result as Success<ParsedReportDraft>).value;

    expect(draft.observations, hasLength(4));

    final hb = draft.observations.firstWhere((o) => o.canonicalCode == '718-7');
    expect(hb.needsReview, isTrue);
    expect(hb.confidence, lessThanOrEqualTo(0.65));
    expect(hb.reviewReasons.join(' '), contains('differs'));

    final glucose = draft.observations.firstWhere(
      (o) => o.canonicalCode == '2345-7',
    );
    expect(glucose.unit, equals('mg/dL'));
    expect(glucose.refLow, equals(70));
    expect(glucose.refHigh, equals(99));
    expect(glucose.needsReview, isFalse);

    final creatinine = draft.observations.firstWhere(
      (o) => o.canonicalCode == '2160-0',
    );
    expect(creatinine.numericValue, equals(0.92));
    expect(creatinine.needsReview, isTrue);
    expect(creatinine.reviewReasons.join(' '), contains('heuristic'));

    final unknown = draft.observations.firstWhere(
      (o) => o.rawLabel == 'Unknown Marker',
    );
    expect(unknown.needsReview, isTrue);
    expect(unknown.reviewReasons.join(' '), contains('Missing unit'));
  });
  group('report date fallback', () {
    const dateDoc = IngestedPdfDocument(
      fileName: 'report_a.pdf',
      sha256: 'hash-date',
      sizeBytes: 512,
      pages: [
        IngestedPdfPage(
          pageNumber: 1,
          width: 595,
          height: 842,
          fullText: 'Quest Diagnostics\nDate: 2026-12-02\nFBS   105   mg/dL   70 - 99',
          blocks: [],
          isLikelyScanned: false,
        ),
      ],
    );

    String replyWithDate(String dateJson) =>
        '''
{"vendorName": "Quest Diagnostics", "reportTitle": "Panel", "reportDate": $dateJson,
 "observations": [{"label": "FBS", "numericValue": 105, "unit": "mg/dl",
 "refLow": 70, "refHigh": 99, "sourcePage": 1, "confidence": 0.9}]}
''';

    Future<DateTime?> extractDate(String dateJson) async {
      final extractor = LocalLlmExtractor(
        runtime: _StubLocalLlmRuntime(
          isAvailable: true,
          output: Success(replyWithDate(dateJson)),
        ),
        jsonParser: jsonParser,
      );
      final result = await extractor.extract(dateDoc);
      return (result as Success<ParsedReportDraft>).value.reportDate;
    }

    test('fills a null model date from the printed header date', () async {
      expect(await extractDate('null'), equals(DateTime.utc(2026, 12, 2)));
    });

    test('keeps the model date over the printed header date', () async {
      expect(
        await extractDate('"2026-11-30"'),
        equals(DateTime.utc(2026, 11, 30)),
      );
    });
  });

  group('prompt compaction and compact schema', () {
    test('strips narrative prose and footers while preserving interleaved measurement rows', () {
      const text = '''
TEST NAME   VALUE   UNITS   Bio. Ref. Interval.
Sodium   140   mmol/L   136 - 145
Potassium   4.2   mmol/L   3.5 - 5.1
Clinical Significance:
An abnormal increase in potassium may affect the nervous system.
This explanation spans multiple sentences and should be omitted.
Method: Ion selective electrode indirect
Chloride   104   mmol/L   98 - 107
Clinical Significance:
Increased chloride may indicate dehydration.
Kit Validation Reference:
Some Textbook 2020;10:12-20.
Please correlate with clinical conditions.
Scan QR to verify(valid for 30 days)
Page : 1 of 4
~~ End of report ~~
''';
      final compacted = LlmExtractionJsonParser.compactPageTextForPrompt(text);
      expect(compacted, contains('Sodium   140   mmol/L   136 - 145'));
      expect(compacted, contains('Potassium   4.2   mmol/L   3.5 - 5.1'));
      expect(compacted, contains('Chloride   104   mmol/L   98 - 107'));
      expect(compacted, isNot(contains('nervous system')));
      expect(compacted, isNot(contains('dehydration')));
      expect(compacted, isNot(contains('Kit Validation Reference')));
      expect(compacted, isNot(contains('Scan QR')));
      expect(compacted, isNot(contains('Page : 1 of 4')));
      expect(compacted, isNot(contains('End of report')));
    });

    test('compact schema omits null unions and parser accepts both compact and legacy JSON', () {
      expect(
        LlmExtractionJsonParser.extractionJsonSchema,
        isNot(contains('"null"')),
      );
      expect(
        LlmExtractionJsonParser.extractionJsonSchema,
        isNot(contains('"sourcePage"')),
      );
      expect(
        LlmExtractionJsonParser.extractionJsonSchema,
        isNot(contains('"confidence"')),
      );
      expect(
        LlmExtractionJsonParser.extractionJsonSchema,
        isNot(contains('"refLow"')),
      );
      expect(
        LlmExtractionJsonParser.extractionJsonSchema,
        isNot(contains('"refHigh"')),
      );

      final compact = jsonParser.parseResponse(
        rawOutput: '{"observations":[{"label":"Hemoglobin","numericValue":14.2,"unit":"g/dL","refLow":13,"refHigh":17}]}',
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: 'sample.pdf',
      );
      expect(compact, isA<Success<ParsedReportDraft>>());
      final compactObs =
          (compact as Success<ParsedReportDraft>).value.observations.single;
      expect(compactObs.canonicalCode, '718-7');
      expect(compactObs.numericValue, 14.2);

      final legacy = jsonParser.parseResponse(
        rawOutput:
            '{"vendorName":"Acme","reportTitle":"CBC","reportDate":null,'
            '"observations":[{"label":"Hemoglobin","numericValue":14.2,"textValue":null,'
            '"unit":"g/dL","rawReferenceText":null,"refLow":13,"refHigh":17,'
            '"sourcePage":2,"section":null,"flag":null,"confidence":0.91}]}',
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: 'sample.pdf',
      );
      expect(legacy, isA<Success<ParsedReportDraft>>());
      final legacyObs =
          (legacy as Success<ParsedReportDraft>).value.observations.single;
      expect(legacyObs.sourcePage, 2);
      expect(legacyObs.confidence, 0.91);

      final derived = jsonParser.parseResponse(
        rawOutput:
            '{"observations":['
            '{"label":"Hemoglobin","numericValue":13.8,"unit":"g/dL","rawReferenceText":"13.0 - 17.0"},'
            '{"label":"Total Cholesterol","numericValue":218,"unit":"mg/dL","rawReferenceText":"< 200"}'
            ']}',
        strategy: ExtractionStrategy.localLlm,
        fallbackFileName: 'sample.pdf',
      );
      expect(derived, isA<Success<ParsedReportDraft>>());
      final derivedObs =
          (derived as Success<ParsedReportDraft>).value.observations;
      expect(derivedObs[0].refLow, 13.0);
      expect(derivedObs[0].refHigh, 17.0);
      expect(derivedObs[1].refLow, isNull);
      expect(derivedObs[1].refHigh, 200);
    });
  });
}

class _StubLocalLlmRuntime implements LocalLlmRuntime {
  const _StubLocalLlmRuntime({required this.isAvailable, required this.output});

  @override
  final bool isAvailable;
  final Result<String> output;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    return output;
  }

  @override
  Future<void> unload(LlmUnloadReason reason) async {}
}

class _RecordingLocalLlmRuntime implements LocalLlmRuntime {
  _RecordingLocalLlmRuntime(this._responses);

  final List<Result<String>> _responses;
  final List<String> recordedPrompts = [];
  var _index = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async {
    recordedPrompts.add(userPrompt);
    final response = _responses[_index];
    _index++;
    return response;
  }

  @override
  Future<void> unload(LlmUnloadReason reason) async {}
}
