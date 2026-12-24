import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/byok_config_service.dart';
import 'package:phr/features/parsing/domain/byok_models.dart';
import 'package:phr/features/parsing/domain/extraction_hybrid_auditor.dart';
import 'package:phr/features/parsing/domain/llm_extraction_json_parser.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/report_extractor.dart';

class ByokLlmExtractor implements ReportExtractor {
  const ByokLlmExtractor({
    required this.client,
    required this.settingsRepository,
    required this.jsonParser,
    this.hybridAuditor,
  });

  final ByokLlmClient client;
  final ByokSettingsRepository settingsRepository;
  final LlmExtractionJsonParser jsonParser;
  final ExtractionHybridAuditor? hybridAuditor;

  @override
  String get extractorId => 'byok_llm';

  @override
  ExtractionStrategy get strategy => ExtractionStrategy.byokLlm;

  @override
  bool get isAvailable => settingsRepository.isReadyForExtraction;

  Future<bool> ensureReady() async {
    if (!settingsRepository.hasLoadedConfig) {
      await settingsRepository.loadConfig();
    }
    return settingsRepository.isReadyForExtraction;
  }

  Future<Result<LlmPageExtractionOutput>> extractPage(
    IngestedPdfDocument document,
    IngestedPdfPage page, {
    int observationIdOffset = 0,
  }) async {
    final configResult = await settingsRepository.loadConfig();
    if (configResult is Failure<ByokConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<ByokConfig>).value;
    if (!config.isEnabled || !config.privacyConsentAccepted) {
      return const Failure(
        ValidationFailure(
          'BYOK extraction is disabled or missing privacy opt-in consent.',
        ),
      );
    }
    final apiKeyResult = await settingsRepository.readApiKey(config.provider);
    if (apiKeyResult is Failure<String?>) {
      return Failure(apiKeyResult.error);
    }
    final apiKey = (apiKeyResult as Success<String?>).value;
    final validationError = ByokConfigService.validateConfig(
      config,
      apiKey: apiKey,
      requireEnabled: true,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
    }
    return LlmPageExtractionRunner.runPage(
      document: document,
      page: page,
      strategy: ExtractionStrategy.byokLlm,
      jsonParser: jsonParser,
      hybridAuditor: hybridAuditor,
      observationIdOffset: observationIdOffset,
      generate:
          ({required systemPrompt, required userPrompt, required jsonSchema}) =>
              client.generateStructuredJson(
                config: config,
                apiKey: apiKey!,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                jsonSchema: jsonSchema,
              ),
      isFatalFailure: _isFatalTransportOrAuthFailure,
      allowHeuristicRecoveryOnFailure: false,
    );
  }

  @override
  Future<Result<ParsedReportDraft>> extract(
    IngestedPdfDocument document,
  ) async {
    if (document.pages.isEmpty) {
      return const Failure(
        ParsingFailure('Cannot extract report from empty PDF document.'),
      );
    }

    final configResult = await settingsRepository.loadConfig();
    if (configResult is Failure<ByokConfig>) {
      return Failure(configResult.error);
    }
    final config = (configResult as Success<ByokConfig>).value;

    if (!config.isEnabled || !config.privacyConsentAccepted) {
      return const Failure(
        ValidationFailure(
          'BYOK extraction is disabled or missing privacy opt-in consent.',
        ),
      );
    }

    final apiKeyResult = await settingsRepository.readApiKey(config.provider);
    if (apiKeyResult is Failure<String?>) {
      return Failure(apiKeyResult.error);
    }
    final apiKey = (apiKeyResult as Success<String?>).value;

    final validationError = ByokConfigService.validateConfig(
      config,
      apiKey: apiKey,
      requireEnabled: true,
      requirePrivacyConsent: true,
    );
    if (validationError != null) {
      return Failure(validationError);
    }

    return LlmPageExtractionRunner.run(
      document: document,
      strategy: ExtractionStrategy.byokLlm,
      jsonParser: jsonParser,
      hybridAuditor: hybridAuditor,
      generate:
          ({required systemPrompt, required userPrompt, required jsonSchema}) =>
              client.generateStructuredJson(
                config: config,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                jsonSchema: jsonSchema,
              ),
      isFatalFailure: _isFatalTransportOrAuthFailure,
      zeroObservationsMessage:
          'BYOK LLM extracted zero valid observations across all pages.',
    );
  }

  static bool _isFatalTransportOrAuthFailure(AppFailure failure) =>
      failure is AuthFailure ||
      failure is NetworkFailure ||
      failure is ValidationFailure;
}
