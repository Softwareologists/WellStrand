import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_port_providers.dart';
import 'package:phr/core/fhir/fhir_providers.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/match_rule_providers.dart';
import 'package:phr/core/normalization/match_rule_repository.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/records/presentation/records_controller.dart';
import 'package:phr/features/records/presentation/report_detail_screen.dart';
import 'package:phr/l10n/app_localizations.dart';

import '../../support/explanation_overrides.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late MetricNormalizer normalizer;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late MatchRuleService matchRuleService;
  late String profileId;
  const reportId = 'rep-flow-edit';
  late String attachmentSha;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_report_edit_flow_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'report_edit_flow.db')),
        passphrase: 'report-edit-flow-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    normalizer = MetricNormalizer();
    blobStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    matchRuleService = MatchRuleService(
      repository: MatchRuleRepository(db),
      normalizer: normalizer,
      reindex: ({normalizedLabel}) => fhirRepo.reindexObservationsFromFhirBlobs(
        normalizedLabel: normalizedLabel,
      ),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );

    final profileService = ProfileService(
      repository: profileRepo,
      nowProvider: () => DateTime.utc(2026, 12, 15),
    );
    final snapshot = (await profileService.createProfile(
      const ProfileInput(displayName: 'Maya Patel'),
    ) as Success<ProfilesSnapshot>).value;
    profileId = snapshot.profiles.single.id;

    const provenance = SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'City Lab',
    );
    final reportDate = DateTime.utc(2026, 11, 20);
    final attachment = await blobStore.put(
      bytes: Uint8List.fromList('%PDF-1.4'.codeUnits),
      mimeType: 'application/pdf',
    );
    attachmentSha = (attachment as Success<StoredAttachmentMeta>).value.sha256;
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: reportId,
        patientId: profileId,
        title: 'Initial Blood Panel',
        effectiveDateTime: reportDate,
        observationIds: const ['obs-1'],
        attachmentSha256: attachmentSha,
        provenance: provenance,
      ),
      observations: [
        FhirObservation(
          id: 'obs-1',
          patientId: profileId,
          code: const FhirCodeableConcept(text: 'TSH'),
          effectiveDateTime: reportDate,
          valueQuantity: const FhirQuantity(value: 2.0, unit: 'uIU/mL'),
          referenceRange: const [
            FhirReferenceRange(
              low: FhirQuantity(value: 0.4, unit: 'uIU/mL'),
              high: FhirQuantity(value: 3.0, unit: 'uIU/mL'),
            ),
          ],
          provenance: provenance,
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'edits report title, value, unit, and code match from ReportDetailScreen',
    (tester) async {
      var updatedCallbackCount = 0;

      await tester.pumpWidget(
        PhrProviderScope(
          overrides: [
            ...explanationOverrides(recordRepository: fhirRepo),
            metricNormalizerProvider.overrideWithValue(normalizer),
            fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
            attachmentStorePortProvider.overrideWithValue(blobStore),
            matchRuleServiceProvider.overrideWithValue(matchRuleService),
            effectiveUnitPreferencesProvider.overrideWithValue(
              const UnitPreferences(defaultSystem: UnitSystem.conventional),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ReportDetailScreen(
              profileId: profileId,
              reportId: reportId,
              profileDisplayName: 'Maya Patel',
              onReportUpdated: () async {
                updatedCallbackCount += 1;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Initial Blood Panel'), findsOneWidget);
      expect(find.text('2.00 uIU/mL'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('report_detail_edit')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('report_edit_title_field')),
        'Corrected Thyroid Panel',
      );
      expect(find.byType(TextFormField), findsOneWidget);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('edit_obs_obs-1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('report_obs_value_field')),
        '3.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('report_obs_unit_field')),
        'µU/mL',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('report_obs_unit_warning')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('report_obs_code_change')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('code_picker_search')),
        'Free T4',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('code_picker_3024-7')));
      await tester.pumpAndSettle();

      expect(find.text('Free T4 (3024-7)'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('report_obs_apply')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('report_obs_apply')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('report_edit_save')));
      await tester.pumpAndSettle();

      expect(updatedCallbackCount, 1);
      expect(find.text('Corrected Thyroid Panel'), findsOneWidget);
      expect(find.text('Free T4'), findsOneWidget);

      final saved = (await fhirRepo.getReportWithObservations(
        reportId,
        profileId: profileId,
      ) as Success<ReportWithObservations?>).value!;
      final edited = saved.observations.single;
      expect(edited.observation.valueQuantity!.value, 3.5);
      expect(edited.interpretation, ObservationInterpretation.high);
      expect(saved.report.attachmentSha256, attachmentSha);
    },
  );
}
