import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/backup/presentation/backup_controller.dart';
import 'package:phr/features/backup/presentation/backup_restore_screen.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _InMemoryBackupFilePort implements BackupFilePort {
  Uint8List? savedBytes;
  String? savedFileName;

  @override
  Future<Result<String?>> saveFile({
    required String suggestedFileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    savedFileName = suggestedFileName;
    savedBytes = bytes;
    return Success('/tmp/$suggestedFileName');
  }

  @override
  Future<Result<PickedBackupFile?>> pickFile({
    required List<String> allowedExtensions,
  }) async {
    if (savedBytes == null) return const Success(null);
    return Success(
      PickedBackupFile(
        fileName: savedFileName ?? 'backup.phrbackup',
        bytes: savedBytes!,
      ),
    );
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late FhirBundleService bundleService;
  late EncryptedBackupService backupService;
  late _InMemoryBackupFilePort filePort;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_backup_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'backup_ui.db')),
        passphrase: 'backup-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    bundleService = FhirBundleService(
      fhirRepository: fhirRepo,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
    );
    backupService = EncryptedBackupService(
      fhirBundleService: bundleService,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
      compressionCodec: codec,
      pbkdf2Iterations: 400,
    );
    filePort = _InMemoryBackupFilePort();

    const patient = FhirPatient(
      id: 'p-ui-1',
      displayName: 'Ananya Rao',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: '${Brand.name} Profile',
      ),
    );
    await profileRepo.createProfile(patient);
    await profileRepo.setActiveProfileId(patient.id);
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-ui-1',
        patientId: patient.id,
        title: 'Vitamin Panel',
        effectiveDateTime: DateTime.utc(2026, 11, 20),
        observationIds: const ['o-ui-1'],
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'Metropolis',
        ),
      ),
      observations: [
        FhirObservation(
          id: 'o-ui-1',
          patientId: patient.id,
          reportId: 'r-ui-1',
          code: const FhirCodeableConcept(text: 'Vitamin D'),
          effectiveDateTime: DateTime.utc(2026, 11, 20),
          valueQuantity: const FhirQuantity(value: 34, unit: 'ng/mL'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'Metropolis',
          ),
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildScreen() {
    return PhrProviderScope(
      overrides: [
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        fhirBundleServicePortProvider.overrideWithValue(bundleService),
        encryptedBackupServicePortProvider.overrideWithValue(backupService),
        backupFilePortProvider.overrideWithValue(filePort),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: const BackupRestoreScreen(activeProfileId: 'p-ui-1'),
      ),
    );
  }

  testWidgets(
    'creates encrypted backup, rejects wrong passphrase, and restores after wipe',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('backup_create_passphrase_field')),
        'strong-secret-99',
      );
      await tester.enterText(
        find.byKey(const ValueKey('backup_confirm_passphrase_field')),
        'strong-secret-99',
      );
      await tester.tap(find.byKey(const ValueKey('backup_create_button')));
      await tester.pumpAndSettle();

      expect(filePort.savedBytes, isNotNull);
      expect(
        find.textContaining('1 profile, 1 report, 1 metric'),
        findsOneWidget,
      );

      // Wipe DB profile completely.
      await profileRepo.deleteProfile('p-ui-1');
      final afterDelete =
          (await profileRepo.listProfiles() as Success<List<dynamic>>).value;
      expect(afterDelete, isEmpty);

      // Attempt restore with wrong passphrase.
      final restoreField = find.byKey(
        const ValueKey('backup_restore_passphrase_field'),
      );
      await tester.ensureVisible(restoreField);
      await tester.pumpAndSettle();
      await tester.enterText(restoreField, 'wrong-secret');
      final restoreBtn = find.byKey(const ValueKey('backup_restore_button'));
      await tester.ensureVisible(restoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();

      // Scroll back to top so ListView builds the status banner, then verify error.
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
      expect(
        (await profileRepo.listProfiles() as Success<List<dynamic>>).value,
        isEmpty,
      );

      // Restore with the real passphrase.
      await tester.ensureVisible(restoreField);
      await tester.pumpAndSettle();
      await tester.enterText(restoreField, 'strong-secret-99');
      await tester.ensureVisible(restoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Restored '), findsOneWidget);
      final restoredProfiles =
          (await profileRepo.listProfiles() as Success<List<dynamic>>).value;
      expect(restoredProfiles, hasLength(1));
      final restoredReports = (await fhirRepo.listReportsForProfile(
        'p-ui-1',
      ) as Success<List<dynamic>>).value;
      expect(restoredReports, hasLength(1));
    },
  );
}
