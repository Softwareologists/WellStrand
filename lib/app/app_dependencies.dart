import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:phr/core/feature_flags.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
import 'package:phr/features/parsing/domain/byok_models.dart';
import 'package:phr/features/parsing/domain/llm_page_extraction_runner.dart';
import 'package:phr/core/normalization/drift_unit_preferences_repository.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/security/method_channel_secure_key_store.dart';
import 'package:phr/core/security/security_providers.dart';
import 'package:phr/core/security/vault_key_manager.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/data/backup_providers.dart';
import 'package:phr/features/backup/data/io_auto_backup_file_store.dart';
import 'package:phr/features/backup/data/method_channel_backup_scope_port.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/backup_controller.dart';
import 'package:phr/features/explanations/data/explanations_providers.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';
import 'package:phr/features/health_sync/data/health_sync_providers.dart';
import 'package:phr/features/health_sync/presentation/health_sync_controller.dart';
import 'package:phr/features/import/domain/metric_match_ai.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/data/ingestion_providers.dart';
import 'package:phr/features/parsing/data/parsing_providers.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/pdf_report/data/method_channel_pdf_share_port.dart';
import 'package:phr/features/pdf_report/data/pdf_report_providers.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_service.dart';
import 'package:phr/features/pdf_report/domain/unified_report_aggregator.dart';
import 'package:phr/features/pdf_report/presentation/pdf_report_controller.dart';
import 'package:phr/features/profiles/data/profile_providers.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/qr_transfer/data/qr_transfer_providers.dart';
import 'package:phr/features/qr_transfer/presentation/qr_transfer_controller.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/security/data/security_feature_providers.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/data/drift_ai_model_decision_store.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';
import 'package:phr/features/parsing/presentation/on_device_ai_controller.dart';
import 'package:phr/features/visit_prep/data/visit_prep_providers.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_controller.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<List<Override>> createAppOverrides() async {
  final docsDir = await getApplicationDocumentsDirectory();
  final supportDir = await getApplicationSupportDirectory();
  final keyStore = MethodChannelSecureKeyStore();
  final vaultKeyManager = VaultKeyManager(
    keyStore: keyStore,
    legacyFallbackFile: File(p.join(supportDir.path, '.vault_key')),
    allowLegacyFileFallback: !Platform.isAndroid && !Platform.isIOS,
  );
  final keyResult = await vaultKeyManager.getOrCreateDatabaseKey();
  final passphrase = switch (keyResult) {
    Success<String>(value: final value) => value,
    Failure<String>(error: final error) => throw StateError(error.message),
  };

  final executor = await openEncryptedExecutor(
    file: File(p.join(docsDir.path, 'phr.db')),
    passphrase: passphrase,
  );
  final db = AppDatabase(executor);

  final fileStore = IoAutoBackupFileStore(
    root: Directory(p.join(supportDir.path, 'auto-backup')),
    staging: Directory(p.join(supportDir.path, 'auto-backup-staging')),
  );
  final dbPath = p.join(docsDir.path, 'phr.db');
  final stagingPath = p.join(supportDir.path, 'auto-backup-staging');

  final overrides = <Override>[
    appDatabaseProvider.overrideWithValue(db),
    secureKeyStoreProvider.overrideWithValue(keyStore),
    vaultKeyManagerProvider.overrideWithValue(vaultKeyManager),
    appLockServicePortProvider.overrideWith(
      (ref) => ref.watch(appLockServiceProvider),
    ),
    profileRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(profileRepositoryProvider),
    ),
    fhirRecordRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(fhirRecordRepositoryProvider),
    ),
    layoutTemplateRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(layoutTemplateRepositoryProvider),
    ),
    onDeviceAiRecommendationPortProvider.overrideWith(
      (ref) => () {
        ref.invalidate(deviceProfileRecommendationProvider);
        return ref.read(deviceProfileRecommendationProvider.future);
      },
    ),
    onDeviceAiModelManagerPortProvider.overrideWith(
      (ref) => ref.watch(localModelManagerProvider.future),
    ),
    onDeviceAiSchedulerPortProvider.overrideWith(
      (ref) => ref.watch(modelDownloadSchedulerProvider),
    ),
    onDeviceAiReconcilePortProvider.overrideWith(
      (ref) =>
          () async =>
              (await ref.read(modelDownloadReconcilerServiceProvider.future))
                  .reconcile(),
    ),
    aiModelDecisionStorePortProvider.overrideWith(
      (ref) => DriftAiModelDecisionStore(ref.watch(appDatabaseProvider)),
    ),
    aiModelPromptSupportedPortProvider.overrideWith(
      (ref) => ref.watch(localLlmRuntimeProvider).isSupported,
    ),
    onDeviceAiRuntimePortProvider.overrideWith(
      (ref) => _RuntimeAdapter(ref.watch(localLlmRuntimeProvider)),
    ),
    labTestKnowledgePortProvider.overrideWith(
      (ref) => ref.watch(labTestKnowledgeRepositoryProvider.future),
    ),
    factsDocumentBuilderPortProvider.overrideWith(
      (ref) => ref.watch(factsDocumentBuilderProvider.future),
    ),
    visitPrepRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(visitPrepRepositoryProvider),
    ),
    visitFactsBuilderPortProvider.overrideWith(
      (ref) => ref.watch(factsDocumentBuilderProvider.future),
    ),
    visitPdfSharePortProvider.overrideWith(
      (ref) => ref.watch(pdfSharePortProvider),
    ),
    visitPdfRendererPortProvider.overrideWith(
      (ref) => ref.watch(visitPdfRendererProvider),
    ),
    pdfRetentionRepositoryPortProvider.overrideWith(
      (ref) => ref.watch(pdfRetentionSettingsRepositoryProvider),
    ),
    unitPreferencesRepositoryPortProvider.overrideWith(
      (ref) => DriftUnitPreferencesRepository(
        ref.watch(appDatabaseProvider),
        fallbackSystem: ref.watch(deviceDefaultUnitSystemProvider),
      ),
    ),
    pdfFilePickerPortProvider.overrideWith(
      (ref) => ref.watch(pdfFilePickerProvider),
    ),
    attachmentStorePortProvider.overrideWith(
      (ref) => ref.watch(attachmentBlobStoreProvider),
    ),
    pdfEnginePortProvider.overrideWith((ref) => ref.watch(pdfEngineProvider)),
    reportPlatformCopiesPortProvider.overrideWith(
      (ref) => (
        orchestrator: ref.watch(healthSyncOrchestratorProvider),
        adapter: ref.watch(healthPlatformAdapterProvider),
      ),
    ),
    backupFilePortProvider.overrideWith(
      (ref) => ref.watch(backupFilePortConcreteProvider),
    ),
    fhirBundleServicePortProvider.overrideWith(
      (ref) => FhirBundleService(
        fhirRepository: ref.watch(fhirRecordRepositoryProvider),
        profileRepository: ref.watch(profileRepositoryProvider),
        attachmentStore: ref.watch(attachmentBlobStoreProvider),
      ),
    ),
    encryptedBackupServicePortProvider.overrideWith(
      (ref) => EncryptedBackupService(
        fhirBundleService: ref.watch(fhirBundleServicePortProvider),
        profileRepository: ref.watch(profileRepositoryProvider),
        attachmentStore: ref.watch(attachmentBlobStoreProvider),
        compressionCodec: ref.watch(compressionCodecProvider),
        matchRules: ref.watch(matchRuleServiceProvider),
        visits: ref.watch(visitPrepRepositoryProvider),
        runHeavy: Isolate.run,
        runInTransaction: db.transaction,
      ),
    ),
    autoBackupFileStoreProvider.overrideWithValue(fileStore),
    autoBackupScopePortProvider.overrideWith(
      (ref) => ref.watch(backupScopePortProvider),
    ),
    autoBackupServiceProvider.overrideWith((ref) {
      final profiles = ref.watch(profileRepositoryProvider);
      final service = AutoBackupService(
        backups: ref.watch(encryptedBackupServicePortProvider),
        files: ref.watch(autoBackupFileStoreProvider),
        keyStore: ref.watch(secureKeyStoreProvider),
        hasProfiles: () async {
          final result = await profiles.listProfiles();
          return result is Success<List<ProfileSummary>> &&
              result.value.isNotEmpty;
        },
        changes: db.tableUpdates().map((_) {}),
        enforceAndroidBudget: Platform.isAndroid,
      );
      ref.onDispose(service.dispose);
      return service;
    }),
    healthSyncServicePortProvider.overrideWith(
      (ref) => ref.watch(healthSyncServiceProvider),
    ),
    pdfReportServicePortProvider.overrideWith(
      (ref) => PdfReportService(
        aggregator: UnifiedReportAggregator(
          recordRepository: ref.watch(fhirRecordRepositoryProvider),
          profileRepository: ref.watch(profileRepositoryProvider),
          metricNormalizer: ref.watch(metricNormalizerProvider),
          formatter: ref.watch(metricDisplayFormatterProvider),
          knowledgeBase: ref.watch(loincKnowledgeBaseProvider).value,
        ),
        renderer: ref.watch(pdfReportRendererProvider),
      ),
    ),
    pdfSharePortProvider.overrideWith(
      (ref) => MethodChannelPdfSharePort(
        filePort: ref.watch(backupFilePortConcreteProvider),
      ),
    ),
    qrFhirBundleServicePortProvider.overrideWith(
      (ref) => ref.watch(fhirBundleServicePortProvider),
    ),
    qrTransferCodecPortProvider.overrideWith(
      (ref) => ref.watch(qrTransferCodecProvider),
    ),
    qrScannerPortProvider.overrideWith(
      (ref) => ref.watch(qrScannerConcreteProvider),
    ),
    importBackgroundWorkLeaseProvider.overrideWith(
      (ref) => (
        begin: () => ref.read(localLlmRuntimeProvider).beginBackgroundWork(),
        end: () => ref.read(localLlmRuntimeProvider).endBackgroundWork(),
      ),
    ),
    reportImportWorkflowServicePortProvider.overrideWith(
      (ref) => ReportImportWorkflowService(
        pdfIngestionService: ref.watch(pdfIngestionServiceProvider),
        parsingPipeline: ref.watch(parsingPipelineProvider),
        draftToFhirMapper: ref.watch(draftToFhirMapperProvider),
        layoutTemplateLearner: ref.watch(layoutTemplateLearnerProvider),
        retentionSettingsRepository: ref.watch(
          pdfRetentionSettingsRepositoryProvider,
        ),
        metricNormalizer: ref.watch(metricNormalizerProvider),
        ocrDocumentEnricher: OcrDocumentEnricher(
          pdfEngine: ref.watch(pdfEngineProvider),
          ocrEngine: ref.watch(ocrEngineProvider),
        ),
        knowledgeBase: () => ref.read(loincKnowledgeBaseProvider.future),
        matchAdvisor: MetricMatchAiAdvisor(generator: () => matchModel(ref)),
        hybridLoincService: () async =>
            (await ref.read(mlBundleProvider.future))?.loincService,
      ),
    ),
  ];
  final pendingRestore = await _readPendingRestore(overrides);
  unawaited(_excludeFromBackup(dbPath, stagingPath));
  return [
    ...overrides,
    initialPendingRestoreProvider.overrideWithValue(pendingRestore),
  ];
}

/// Asks the auto-backup service whether a backup should be offered for
/// restore. Any error yields null.
Future<AutoBackupEntry?> _readPendingRestore(List<Override> overrides) async {
  final container = ProviderContainer(overrides: overrides);
  try {
    return await container.read(autoBackupServiceProvider)?.pendingRestore();
  } on Object {
    return null;
  } finally {
    container.dispose();
  }
}

/// Keeps the database and its journal files out of the operating system
/// backup without delaying or failing app start.
Future<void> _excludeFromBackup(String dbPath, String stagingPath) async {
  try {
    await Directory(stagingPath).create(recursive: true);
    await MethodChannelBackupScopePort().excludeFromBackup([
      dbPath,
      '$dbPath-wal',
      '$dbPath-shm',
      '$dbPath-journal',
      stagingPath,
    ]);
  } on Object {
    return;
  }
}

Future<LlmStructuredJsonGenerator?> _byokMatchModel(Ref ref) async {
  final settings = ref.read(byokSettingsRepositoryProvider);
  final config = await settings.loadConfig();
  if (config is Success<ByokConfig> &&
      config.value.isEnabled &&
      config.value.privacyConsentAccepted) {
    final key = await settings.readApiKey(config.value.provider);
    final apiKey = key is Success<String?> ? key.value : null;
    if (apiKey != null && apiKey.isNotEmpty) {
      final client = ref.read(byokLlmClientProvider);
      return ({
        required String systemPrompt,
        required String userPrompt,
        required String jsonSchema,
      }) => client.generateStructuredJson(
        config: config.value,
        apiKey: apiKey,
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        jsonSchema: jsonSchema,
      );
    }
  }
  return null;
}

/// The model for test name suggestions: BYOK whenever cloud AI is on and it is
/// set up and consented to, otherwise the on-device model when it is loaded.
@visibleForTesting
Future<LlmStructuredJsonGenerator?> matchModel(Ref ref) async {
  final byok = kCloudAiEnabled ? await _byokMatchModel(ref) : null;
  if (byok != null) return byok;
  final local = ref.read(localLlmRuntimeProvider);
  await local.ready;
  if (local.isAvailable) return local.generateStructuredJson;
  return null;
}

class _RuntimeAdapter implements OnDeviceAiRuntime {
  _RuntimeAdapter(this._runtime);

  final MethodChannelLocalLlmRuntime _runtime;

  @override
  Future<void> setActiveModel(LocalModelSpec? spec, String? path) =>
      _runtime.setActiveModel(spec, path);

  @override
  Future<void> unload(LlmUnloadReason reason) => _runtime.unload(reason);
}
