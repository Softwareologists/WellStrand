import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:phr/core/normalization/loinc_providers.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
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
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';
import 'package:phr/features/health_sync/data/health_sync_providers.dart';
import 'package:phr/features/health_sync/presentation/health_sync_controller.dart';
import 'package:phr/features/import/data/import_providers.dart';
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
    visitNarrativeStringsPortProvider.overrideWithValue(
      L10nNarrativeStrings.new,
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
    pendingImportStorePortProvider.overrideWith(
      (ref) => ref.watch(pendingImportStoreProvider),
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
        mlBundle: () => ref.read(mlBundleProvider.future),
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
