import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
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
      id: 'local_llm',
      strategy: ExtractionStrategy.localLlm,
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

  test(
    'a cancelled extractor stops the pipeline before the next one runs',
    () async {
      final cancelled = _FakeExtractor(
        id: 'local_llm',
        strategy: ExtractionStrategy.localLlm,
        isAvailable: true,
        outcome: const Failure(CancelledFailure('cancelled')),
      );
      final next = _FakeExtractor(
        id: 'byok',
        strategy: ExtractionStrategy.byokLlm,
        isAvailable: true,
        outcome: const Failure(ParsingFailure('must not run')),
      );

      final result = await ParsingPipeline(extractors: [cancelled, next])
          .extract(sampleDoc);

      expect(
        (result as Failure<ParsedReportDraft>).error,
        isA<CancelledFailure>(),
      );
      expect(next.callCount, 0);
    },
  );

  test('falls back through unavailable, failing, and low-confidence extractors to baseline heuristic', () async {
    final unavailable = _FakeExtractor(
      id: 'byok',
      strategy: ExtractionStrategy.byokLlm,
      isAvailable: false,
      outcome: const Failure(NetworkFailure('disabled')),
    );
    final crashing = _ThrowingExtractor();
    final lowConfidence = _FakeExtractor(
      id: 'local_llm',
      strategy: ExtractionStrategy.localLlm,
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
          strategyUsed: ExtractionStrategy.localLlm,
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
  test('skip logs name the local model only, never other extractors', () async {
    final events = <Map<String, Object?>>[];
    localLlmLogSink = (event, fields) {
      if (event == 'extractor_skipped') events.add(fields);
    };
    addTearDown(() => localLlmLogSink = null);
    final local = LocalLlmExtractor(
      runtime: _JsonRuntime('{}', available: false),
      jsonParser: LlmExtractionJsonParser(MetricNormalizer()),
    );
    final other = _FakeExtractor(
      id: 'learned_template',
      strategy: ExtractionStrategy.learnedTemplate,
      isAvailable: false,
      outcome: const Failure(ParsingFailure('unused')),
    );
    await ParsingPipeline(extractors: [other, local]).extract(sampleDoc);
    expect(events, [
      {'id': 'local_llm', 'reason': 'no_active_model'},
    ]);
  });

  test('an available local model extracts the report', () async {
    final extractor = LocalLlmExtractor(
      runtime: _JsonRuntime(
        '{"vendorName":"Quest","reportTitle":"CBC","observations":['
        '{"label":"Hemoglobin","numericValue":14.1,"unit":"g/dL",'
        '"refLow":12.0,"refHigh":17.5,"sourcePage":1,"confidence":0.95}]}',
      ),
      jsonParser: LlmExtractionJsonParser(MetricNormalizer()),
    );
    final result = await ParsingPipeline(extractors: [extractor])
        .extract(sampleDoc);
    final draft = (result as Success<ParsedReportDraft>).value;
    expect(draft.strategyUsed, ExtractionStrategy.localLlm);
  });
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
    IngestedPdfDocument document,
  ) async {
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
    IngestedPdfDocument document,
  ) async {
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
    IngestedPdfDocument document,
  ) async {
    return const Failure(ParsingFailure('No matching pages'));
  }

  @override
  Future<Result<PartialExtractionResult>> extractPartial(
    IngestedPdfDocument document,
  ) async {
    return const Success(
      PartialExtractionResult(matchedDraft: null, remainingPageNumbers: [1]),
    );
  }
}

class _JsonRuntime implements LocalLlmRuntime {
  _JsonRuntime(this.json, {this.available = true});

  final String json;
  final bool available;

  @override
  bool get isAvailable => available;

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) async => Success(json);

  @override
  Future<void> unload(LlmUnloadReason reason) async {}
}
