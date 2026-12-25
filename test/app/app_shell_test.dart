import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/app.dart';
import 'package:phr/app/app_version.dart';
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
import 'package:phr/features/ingestion/data/drift_pdf_retention_settings_repository.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/features/backup/data/io_auto_backup_file_store.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/parsing/domain/ai_model_prompt_policy.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/presentation/ai_model_prompt_controller.dart';

import '../support/fake_auto_backup_service.dart';
import '../support/host_sqlcipher.dart';
import '../support/host_zstd_codec.dart';

class _MemoryKeyStore implements SecureKeyStore {
  final values = <String, String>{};

  @override
  Future<Result<String?>> read(String key) async => Success(values[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    values[key] = value;
    return const Success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    values.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(values.containsKey(key));
}

class _MemoryDecisionStore implements AiModelDecisionStore {
  @override
  Future<Result<AiModelOnboardingDecision?>> load() async =>
      const Success(null);

  @override
  Future<Result<void>> save(AiModelOnboardingDecision decision) async =>
      const Success(null);
}

const _modelSpec = LocalModelSpec(
  id: 'test-model',
  displayName: 'Test model',
  fileName: 'test.gguf',
  downloadUrl: 'https://example.invalid/test.gguf',
  expectedSizeBytes: 1000,
  sha256: 'abc',
  minRamMb: 1,
  tier: ModelRamTier.lightweight,
);

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftPdfRetentionSettingsRepository retentionRepo;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_shell_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'shell_ui.db')),
        passphrase: 'shell-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: AttachmentBlobStore(db, codec),
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    retentionRepo = DriftPdfRetentionSettingsRepository(db);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp({List<Override> extra = const []}) {
    return PhrProviderScope(
      overrides: [
        ...extra,
        profileRepositoryPortProvider.overrideWithValue(profileRepo),
        fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
        layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
        pdfRetentionRepositoryPortProvider.overrideWithValue(retentionRepo),
      ],
      child: const PhrApp(),
    );
  }

  testWidgets(
    'routes empty launch to onboarding, creates profile, switches profiles with full isolation, and edits/deletes via Manage Profiles',
    (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      // Empty launch routes to 1-step onboarding with zero technical jargon.
      expect(find.text('Create Your Profile'), findsOneWidget);
      expect(find.textContaining('SQLCipher'), findsNothing);
      expect(find.textContaining('AES-256'), findsNothing);
      expect(find.textContaining('Zstd'), findsNothing);

      await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
      await tester.tap(find.text('Female'));
      await tester.pumpAndSettle();
      final createButton = find.widgetWithText(FilledButton, 'Create Profile');
      await tester.ensureVisible(createButton);
      await tester.pumpAndSettle();
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      // Lands on Overview with Export button, clickable Active Profile Card, and Import PDF FAB.
      expect(find.text('Overview'), findsWidgets);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Import PDF'), findsOneWidget);
      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('SQLCipher'), findsNothing);
      expect(find.text('AES-256'), findsNothing);
      expect(find.text('Encrypted on this device'), findsNothing);
      expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);

      // Seed a second family profile + distinct reports/observations per profile.
      final service = ProfileService(repository: profileRepo);
      final snapshot =
          (await service.loadSnapshot() as Success<ProfilesSnapshot>).value;
      final priyaId = snapshot.profiles.single.id;
      final rameshSnapshot = (await service.createProfile(
        const ProfileInput(
          displayName: 'Ramesh Sharma',
          relationship: ProfileRelationship.parent,
        ),
        makeActive: false,
      ) as Success<ProfilesSnapshot>).value;
      final rameshId = rameshSnapshot.profiles
          .firstWhere((p) => p.displayName == 'Ramesh Sharma')
          .id;

      const apollo = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Apollo Diagnostics',
      );
      const quest = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Quest Diagnostics',
      );

      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-priya',
          patientId: priyaId,
          title: 'Priya Thyroid Panel',
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          observationIds: const ['obs-priya-ldl'],
          provenance: apollo,
        ),
        observations: [
          FhirObservation(
            id: 'obs-priya-ldl',
            patientId: priyaId,
            code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
            effectiveDateTime: DateTime.utc(2026, 11, 14),
            valueQuantity: const FhirQuantity(value: 142, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(high: FhirQuantity(value: 100, unit: 'mg/dL')),
            ],
            provenance: apollo,
          ),
        ],
      );

      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-ramesh',
          patientId: rameshId,
          title: 'Ramesh Metabolic Panel',
          effectiveDateTime: DateTime.utc(2026, 10, 5),
          observationIds: const ['obs-ramesh-glu'],
          provenance: quest,
        ),
        observations: [
          FhirObservation(
            id: 'obs-ramesh-glu',
            patientId: rameshId,
            code: const FhirCodeableConcept(text: 'Fasting Glucose'),
            effectiveDateTime: DateTime.utc(2026, 10, 5),
            valueQuantity: const FhirQuantity(value: 89, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(
                low: FhirQuantity(value: 70, unit: 'mg/dL'),
                high: FhirQuantity(value: 99, unit: 'mg/dL'),
              ),
            ],
            provenance: quest,
          ),
        ],
      );

      // Re-open app with seeded profiles and verify Priya's isolated data.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsNothing);
      expect(find.text('LDL Cholesterol'), findsOneWidget);

      // Check Records and Trends tabs show only Priya's records/metrics.
      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsNothing);

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('LDL Cholesterol'), findsOneWidget);
      expect(find.text('Fasting Glucose'), findsNothing);

      // Return to Overview and open Export sheet.
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(find.text('Export & Share'), findsOneWidget);
      expect(find.text('Share via Dynamic QR'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Tap Active Profile Card to open Switch Profile sheet and switch to Ramesh.
      await tester.tap(find.text('Priya Sharma'));
      await tester.pumpAndSettle();
      expect(find.text('Switch Profile'), findsOneWidget);
      await tester.tap(find.text('Ramesh Sharma'));
      await tester.pumpAndSettle();

      expect(find.text('Ramesh Sharma'), findsOneWidget);
      expect(find.text('Ramesh Metabolic Panel'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('Ramesh Metabolic Panel'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('Fasting Glucose'), findsOneWidget);
      expect(find.text('LDL Cholesterol'), findsNothing);

      // Navigate Settings -> Learned Lab Formats -> Back -> Manage Profiles.
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Keep Original PDFs'), findsOneWidget);
      expect(find.text('SQLCipher'), findsNothing);

      await tester.tap(find.text('Learned Lab Formats'));
      await tester.pumpAndSettle();
      expect(find.text('Learned Lab Templates'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Manage Profiles'));
      await tester.pumpAndSettle();
      expect(find.text('Manage Profiles'), findsOneWidget);

      // Edit Ramesh's name.
      final editRameshBtn = find.widgetWithText(OutlinedButton, 'Edit').last;
      await tester.ensureVisible(editRameshBtn);
      await tester.pumpAndSettle();
      await tester.tap(editRameshBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Ramesh K. Sharma',
      );
      final saveChangesBtn = find.widgetWithText(FilledButton, 'Save Changes');
      await tester.ensureVisible(saveChangesBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveChangesBtn);
      await tester.pumpAndSettle();
      expect(find.text('Ramesh K. Sharma'), findsOneWidget);

      // Delete Ramesh K. Sharma with exact count confirmation.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Delete').last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Permanently delete Ramesh K. Sharma, 1 report'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Ramesh K. Sharma'), findsNothing);
      expect(find.text('Priya Sharma'), findsOneWidget);

      // Deleting the final profile redirects back to onboarding.
      await tester.tap(find.widgetWithText(OutlinedButton, 'Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Create Your Profile'), findsOneWidget);
    },
  );

  testWidgets('renders NavigationRail on wide tablet layout', (tester) async {
    tester.view.physicalSize = const Size(840, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('the app root starts the auto-backup service at launch', (
    tester,
  ) async {
    final fake = FakeAutoBackupService();
    await tester.pumpWidget(
      buildApp(extra: [autoBackupServiceProvider.overrideWithValue(fake)]),
    );
    await tester.pumpAndSettle();

    expect(fake.startCount, 1);
  });

  testWidgets('settings shows the LOINC notice', (tester) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Priya Sharma');
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    final createButton = find.widgetWithText(FilledButton, 'Create Profile');
    await tester.ensureVisible(createButton);
    await tester.pumpAndSettle();
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final loincRow = find.byKey(const ValueKey('settings_loinc_row'));
    await tester.scrollUntilVisible(
      loincRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(loincRow);
    await tester.pumpAndSettle();
    await tester.tap(loincRow);
    await tester.pumpAndSettle();

    expect(find.textContaining('Regenstrief Institute'), findsOneWidget);
  });

  testWidgets('settings shows cloud backup "Not set up" then "On"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );
    await tester.pumpWidget(
      buildApp(
        extra: [
          autoBackupServiceProvider.overrideWithValue(FakeAutoBackupService()),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('settings_cloud_backup_row'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(of: row, matching: find.text('Not set up')),
      findsOneWidget,
    );

    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_passphrase')),
      'correct horse',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_confirm')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('auto_backup_save')));
    await tester.pumpAndSettle();
    final back = find.byTooltip('Back');
    await tester.tap(back);
    await tester.pumpAndSettle();

    expect(find.descendant(of: row, matching: find.text('On')), findsOneWidget);
  });

  group('new phone with an auto-backup file and no profiles', () {
    late IoAutoBackupFileStore files;
    late AutoBackupService autoBackup;
    late AutoBackupEntry entry;

    setUp(() async {
      final codec = HostZstdCompressionCodec();
      final backups = EncryptedBackupService(
        fhirBundleService: FhirBundleService(
          fhirRepository: fhirRepo,
          profileRepository: profileRepo,
          attachmentStore: AttachmentBlobStore(db, codec),
        ),
        profileRepository: profileRepo,
        attachmentStore: AttachmentBlobStore(db, codec),
        compressionCodec: codec,
        pbkdf2Iterations: 400,
      );
      files = IoAutoBackupFileStore(
        root: Directory(p.join(tempDir.path, 'auto-backup')),
        staging: Directory(p.join(tempDir.path, 'auto-backup-staging')),
      );
      autoBackup = AutoBackupService(
        backups: backups,
        files: files,
        keyStore: _MemoryKeyStore(),
        hasProfiles: () async => false,
        changes: const Stream<void>.empty(),
        enforceAndroidBudget: false,
      );

      final created = await ProfileService(repository: profileRepo)
          .createProfile(const ProfileInput(displayName: 'Priya Sharma'));
      final profileId =
          (created as Success<ProfilesSnapshot>).value.profiles.single.id;
      final backup = (await backups.createEncryptedBackup(
        passphrase: 'old-pass-123',
        includeAttachments: false,
      ) as Success<BackupCreationResult>).value;
      await files.writeCurrent(backup.bytes, DateTime(2026, 12, 18, 9));
      await profileRepo.deleteProfile(profileId);
      entry = (await files.current())!;
    });

    tearDown(() => autoBackup.dispose());

    Future<void> pumpRealIoUntil(WidgetTester tester, Finder target) async {
      for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> unmountAndDrainRealIo(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
    }

    Widget buildNewPhoneApp() => buildApp(
      extra: [
        autoBackupServiceProvider.overrideWithValue(autoBackup),
        initialPendingRestoreProvider.overrideWithValue(entry),
        aiModelDecisionStorePortProvider.overrideWithValue(
          _MemoryDecisionStore(),
        ),
        aiModelPromptSpecProvider.overrideWith(
          (ref) async =>
              ref.read(aiModelPromptDecidedProvider).value ? null : _modelSpec,
        ),
      ],
    );

    testWidgets('restores with the passphrase', (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildNewPhoneApp());
      await tester.pumpAndSettle();
      expect(
        find.text('Restore your records from 18 Dec 2026?'),
        findsOneWidget,
      );

      final field = find.byKey(const ValueKey('restore_backup_passphrase'));
      final restore = find.byKey(const ValueKey('restore_backup_restore'));
      await tester.enterText(field, 'wrong-pass-999');
      await tester.tap(restore);
      await pumpRealIoUntil(
        tester,
        find.text("That passphrase doesn't open this backup"),
      );
      expect(
        find.text("That passphrase doesn't open this backup"),
        findsOneWidget,
      );
      expect(
        find.text('Restore your records from 18 Dec 2026?'),
        findsOneWidget,
      );

      await tester.enterText(field, 'old-pass-123');
      await tester.tap(restore);
      await pumpRealIoUntil(tester, find.text('Continue without AI'));
      expect(find.text('Continue without AI'), findsOneWidget);

      await tester.tap(find.text('Continue without AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage Profiles'));
      await tester.pumpAndSettle();
      expect(find.text('Priya Sharma'), findsWidgets);
      await unmountAndDrainRealIo(tester);
    });

    testWidgets('Start fresh keeps the backup aside', (tester) async {
      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildNewPhoneApp());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('restore_backup_start_fresh')),
      );
      await pumpRealIoUntil(tester, find.text('Create Your Profile'));
      expect(find.text('Create Your Profile'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'Ravi Kumar');
      final createButton = find.widgetWithText(FilledButton, 'Create Profile');
      await tester.ensureVisible(createButton);
      await tester.pumpAndSettle();
      await tester.tap(createButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue without AI'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('settings_cloud_backup_row'));
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Backup from 18 Dec 2026'), findsOneWidget);
      await unmountAndDrainRealIo(tester);
    });
  });

  testWidgets('settings opens the open source licenses page', (tester) async {
    tester.view.physicalSize = const Size(384, 832);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = ProfileService(repository: profileRepo);
    await service.createProfile(
      const ProfileInput(displayName: 'Priya Sharma'),
    );
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final licencesRow = find.byKey(const ValueKey('settings_licenses_row'));
    await tester.scrollUntilVisible(
      licencesRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(licencesRow);
    await tester.pumpAndSettle();
    await tester.tap(licencesRow);
    await pumpUntilFound(tester, find.text('SQLCipher'));

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text(appVersion), findsOneWidget);
    for (final package in [
      'Android libraries',
      'LOINC',
      'OpenSSL',
      'PDFium',
      'SQLCipher',
    ]) {
      await tester.scrollUntilVisible(
        find.text(package),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(package), findsOneWidget, reason: package);
    }
    final packages = await tester.runAsync(
      () => LicenseRegistry.licenses.expand((e) => e.packages).toSet(),
    );
    expect(
      packages!.contains('Google ML Kit'),
      File('assets/licenses/mlkit.json.gz').existsSync(),
    );

    await tester.tap(find.text('SQLCipher'));
    await pumpUntilFound(tester, find.textContaining('ZETETIC'));
    expect(find.textContaining('ZETETIC'), findsWidgets);
  });

  testWidgets(
    'RecordsTab and TrendsTab preserve state and clear selection on back or delete in two-pane foldable mode',
    (tester) async {
      const hinge = DisplayFeature(
        bounds: Rect.fromLTWH(390, 0, 20, 900),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureHalfOpened,
      );
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 900);
      tester.view.displayFeatures = const [hinge];
      addTearDown(() {
        tester.view.resetDisplayFeatures();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final service = ProfileService(repository: profileRepo);
      final snapshot = (await service.createProfile(
        const ProfileInput(displayName: 'Priya Sharma'),
      ) as Success<ProfilesSnapshot>).value;
      final priyaId = snapshot.profiles.single.id;
      const lab = SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'Apollo Diagnostics',
      );
      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-fold',
          patientId: priyaId,
          title: 'Priya Thyroid Panel',
          effectiveDateTime: DateTime.utc(2026, 11, 14),
          observationIds: const ['obs-fold-ldl'],
          provenance: lab,
        ),
        observations: [
          FhirObservation(
            id: 'obs-fold-ldl',
            patientId: priyaId,
            code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
            effectiveDateTime: DateTime.utc(2026, 11, 14),
            valueQuantity: const FhirQuantity(value: 142, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(high: FhirQuantity(value: 100, unit: 'mg/dL')),
            ],
            provenance: lab,
          ),
        ],
      );
      await fhirRepo.saveDiagnosticReport(
        report: FhirDiagnosticReport(
          id: 'rep-fold-2',
          patientId: priyaId,
          title: 'Followup Lipid Panel',
          effectiveDateTime: DateTime.utc(2026, 11, 20),
          observationIds: const ['obs-fold-ldl-2'],
          provenance: lab,
        ),
        observations: [
          FhirObservation(
            id: 'obs-fold-ldl-2',
            patientId: priyaId,
            code: const FhirCodeableConcept(text: 'LDL Cholesterol'),
            effectiveDateTime: DateTime.utc(2026, 11, 20),
            valueQuantity: const FhirQuantity(value: 130, unit: 'mg/dL'),
            referenceRange: const [
              FhirReferenceRange(high: FhirQuantity(value: 100, unit: 'mg/dL')),
            ],
            provenance: lab,
          ),
        ],
      );

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Records').last);
      await tester.pumpAndSettle();
      expect(find.text('Select a report to view results'), findsOneWidget);

      final searchField = find.byKey(const ValueKey('records_search_field'));
      await tester.enterText(searchField, 'Thyroid');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Priya Thyroid Panel'));
      await tester.pumpAndSettle();
      expect(find.text('Report Detail'), findsOneWidget);
      expect(
        tester.getRect(find.text('Report Detail')).left,
        greaterThanOrEqualTo(410.0),
      );
      expect(tester.getRect(searchField).right, lessThanOrEqualTo(390.0));

      tester.view.displayFeatures = const [];
      tester.view.physicalSize = const Size(400, 900);
      await tester.pumpAndSettle();
      expect(tester.widget<SearchBar>(searchField).controller?.text, 'Thyroid');
      tester.view.physicalSize = const Size(800, 900);
      tester.view.displayFeatures = const [hinge];
      await tester.pumpAndSettle();
      expect(tester.widget<SearchBar>(searchField).controller?.text, 'Thyroid');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Select a report to view results'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsOneWidget);

      await tester.tap(find.text('Priya Thyroid Panel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report_detail_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report_detail_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Select a report to view results'), findsOneWidget);
      expect(find.text('Priya Thyroid Panel'), findsNothing);

      await tester.tap(find.text('Trends').last);
      await tester.pumpAndSettle();
      expect(find.text('Select a metric to inspect its trend'), findsOneWidget);

      await tester.tap(find.text('LDL Cholesterol'));
      await tester.pumpAndSettle();
      expect(find.text('Select a metric to inspect its trend'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Select a metric to inspect its trend'), findsOneWidget);
    },
  );
}

/// Pumps frames, letting real asset reads finish between them, until [finder]
/// matches. The licences page loads one entry per frame.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 3000 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}
