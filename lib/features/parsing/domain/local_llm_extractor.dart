import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';

enum LlmUnloadReason { idle, background, deleted, switched }

abstract class LocalLlmRuntime {
  bool get isAvailable;

  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  });

  Future<void> unload(LlmUnloadReason reason);
}

/// Implemented by runtimes that restore their active model asynchronously.
abstract interface class LocalLlmReadiness {
  Future<void> get ready;
}

class LocalLlmExtractor implements ReportExtractor {
  const LocalLlmExtractor({
    required this.runtime,
    required this.jsonParser,
    this.hybridAuditor,
  });

  final LocalLlmRuntime runtime;
  final LlmExtractionJsonParser jsonParser;
  final ExtractionHybridAuditor? hybridAuditor;

  @override
  String get extractorId => 'local_llm';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.localLlm;

  @override
  bool get isAvailable => runtime.isAvailable;

  Future<void> ensureReady() async {
    final r = runtime;
    if (r is LocalLlmReadiness) await (r as LocalLlmReadiness).ready;
  }

  Future<Result<LlmPageExtractionOutput>> extractPage(
    IngestedPdfDocument document,
    IngestedPdfPage page, {
    int observationIdOffset = 0,
  }) {
    return LlmPageExtractionRunner.runPage(
      document: document,
      page: page,
      strategy: ExtractionStrategy.localLlm,
      jsonParser: jsonParser,
      hybridAuditor: hybridAuditor,
      observationIdOffset: observationIdOffset,
      generate:
          ({required systemPrompt, required userPrompt, required jsonSchema}) =>
              runtime.generateStructuredJson(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                jsonSchema: jsonSchema,
              ),
      isFatalFailure: _isFatalFailure,
      allowHeuristicRecoveryOnFailure: false,
      preChunkHeuristicRowThreshold: 18,
    );
  }

  @override
  Future<Result<ParsedReportDraft>> extract(IngestedPdfDocument document) {
    return LlmPageExtractionRunner.run(
      document: document,
      strategy: ExtractionStrategy.localLlm,
      jsonParser: jsonParser,
      hybridAuditor: hybridAuditor,
      generate:
          ({required systemPrompt, required userPrompt, required jsonSchema}) =>
              runtime.generateStructuredJson(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                jsonSchema: jsonSchema,
              ),
      zeroObservationsMessage:
          'Local LLM extracted zero valid observations across all pages.',
      isFatalFailure: _isFatalFailure,
    );
  }

  static bool _isFatalFailure(AppFailure failure) {
    if (failure is CancelledFailure) return true;
    if (failure is PlatformFailure) {
      return !failure.message.startsWith('Local LLM inference failed:');
    }
    return false;
  }
}
