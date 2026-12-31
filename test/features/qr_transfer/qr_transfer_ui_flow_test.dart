import 'dart:async';
import 'dart:io';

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
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/qr_transfer/domain/qr_scanner_port.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_codec.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_models.dart';
import 'package:phr/features/qr_transfer/presentation/qr_matrix_view.dart';
import 'package:phr/features/qr_transfer/presentation/qr_receive_screen.dart';
import 'package:phr/features/qr_transfer/presentation/qr_send_screen.dart';
import 'package:phr/features/qr_transfer/presentation/qr_transfer_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _FakeQrScannerPort implements QrScannerPort {
  final StreamController<String> _controller =
      StreamController<String>.broadcast();
  bool stopped = false;

  void emitFrame(String raw) => _controller.add(raw);

  @override
  Future<Result<bool>> isCameraAvailable() async => const Success(true);

  @override
  Stream<String> scanFrames() => _controller.stream;

  @override
  Future<void> stopScanning() async {
    stopped = true;
    await _controller.close();
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late FhirBundleService bundleService;
  late QrTransferCodec qrCodec;
  late ProfileSummary senderProfile;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_qr_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'qr_ui.db')),
        passphrase: 'qr-ui-test-key',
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
    qrCodec = QrTransferCodec(compressionCodec: codec);

    const patient = FhirPatient(
      id: 'p-qr-send',
      displayName: 'Vikram Mehta',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: '${Brand.name} Profile',
      ),
    );
    await profileRepo.createProfile(patient);
    await profileRepo.setActiveProfileId(patient.id);

    final observations = [
      for (var i = 0; i < 8; i++)
        FhirObservation(
          id: 'obs-ui-qr-$i',
          patientId: patient.id,
          reportId: 'rep-ui-qr-1',
          code: FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-$i')],
            text: 'Metabolic Analyte $i',
          ),
          effectiveDateTime: DateTime.utc(2026, 12, 1, 8, i),
          valueQuantity: FhirQuantity(value: 90.0 + i, unit: 'mg/dL'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'SRL Diagnostics',
          ),
        ),
    ];
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'rep-ui-qr-1',
        patientId: patient.id,
        title: 'Metabolic Panel',
        effectiveDateTime: DateTime.utc(2026, 12, 1, 8, 0),
        observationIds: observations.map((o) => o.id).toList(),
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'SRL Diagnostics',
        ),
      ),
      observations: observations,
    );

    senderProfile = (await profileRepo.getProfileSummary(
      patient.id,
    ) as Success<ProfileSummary?>).value!;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'QrSendScreen renders high-contrast white QR card in dark mode and supports play/pause/step/scope controls',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        PhrProviderScope(
          overrides: [
            profileRepositoryPortProvider.overrideWithValue(profileRepo),
            fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
            qrFhirBundleServicePortProvider.overrideWithValue(bundleService),
            qrTransferCodecPortProvider.overrideWithValue(qrCodec),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.dark(),
            home: QrSendScreen(
              profile: senderProfile,
              initialScope: ExportScope.allRecords,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final cardContainer = tester.widget<Container>(
        find.byKey(const ValueKey('qr_high_contrast_card')),
      );
      final decoration = cardContainer.decoration! as BoxDecoration;
      expect(decoration.color, QrMatrixView.highContrastBackground);
      expect(decoration.color, const Color(0xFFFFFFFF));

      final counterFinder = find.byKey(const ValueKey('qr_send_frame_counter'));
      expect(counterFinder, findsOneWidget);
      final initialCounter = tester.widget<Text>(counterFinder).data!;
      expect(initialCounter, startsWith('Frame 1 of '));

      // Pause auto-play if multi-frame, step next manually.
      final totalFrames = int.parse(initialCounter.split(' of ').last);
      if (totalFrames > 1) {
        final nextBtn = find.byKey(const ValueKey('qr_send_next_button'));
        await tester.ensureVisible(nextBtn);
        await tester.pump();
        await tester.tap(nextBtn);
        await tester.pump();
        expect(
          tester.widget<Text>(counterFinder).data,
          startsWith('Frame 2 of '),
        );

        final prevBtn = find.byKey(const ValueKey('qr_send_prev_button'));
        await tester.ensureVisible(prevBtn);
        await tester.pump();
        await tester.tap(prevBtn);
        await tester.pump();
        expect(
          tester.widget<Text>(counterFinder).data,
          startsWith('Frame 1 of '),
        );

        final speedBtn = find.text('Slow');
        await tester.ensureVisible(speedBtn);
        await tester.pump();
        await tester.tap(speedBtn);
        await tester.pump();
      }

      // Switch scope to Latest Summary.
      await tester.ensureVisible(find.text('Latest Summary'));
      await tester.tap(find.text('Latest Summary'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(counterFinder, findsOneWidget);
    },
  );

  testWidgets(
    'QrReceiveScreen ignores corrupted frame, reassembles out-of-order stream, and imports into DB',
    (tester) async {
      // Encode a packet for a different patient to receive into a fresh DB state.
      final exportedBundle = (await bundleService.exportProfileBundle(
        profileId: 'p-qr-send',
        scope: ExportScope.allRecords,
      ) as Success<FhirBundle>).value;
      final packet = (await qrCodec.encodeBundle(
        bundle: exportedBundle,
        scope: ExportScope.allRecords,
        maxChunkBytes: 180,
      ) as Success<QrTransferPacket>).value;
      expect(packet.frames.length, greaterThan(1));

      // Wipe sender profile so receiver starts empty.
      await profileRepo.deleteProfile('p-qr-send');
      expect(
        (await profileRepo.listProfiles() as Success<List<dynamic>>).value,
        isEmpty,
      );

      final fakeScanner = _FakeQrScannerPort();

      await tester.pumpWidget(
        PhrProviderScope(
          overrides: [
            profileRepositoryPortProvider.overrideWithValue(profileRepo),
            fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
            qrFhirBundleServicePortProvider.overrideWithValue(bundleService),
            qrTransferCodecPortProvider.overrideWithValue(qrCodec),
            qrScannerPortProvider.overrideWithValue(fakeScanner),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: const QrReceiveScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Emit corrupted frame first and verify warning banner appears.
      final badParts = packet.frames.first.rawWireText.split('|');
      badParts[5] = 'corrupted${badParts[5].substring(1)}';
      fakeScanner.emitFrame(badParts.join('|'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('qr_receive_warning_banner')),
        findsOneWidget,
      );

      // Emit valid frames in reverse order.
      for (final frame in packet.frames.reversed) {
        fakeScanner.emitFrame(frame.rawWireText);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('qr_receive_review_card')),
        findsOneWidget,
      );
      expect(find.textContaining('Vikram Mehta'), findsOneWidget);

      final importBtn = find.byKey(const ValueKey('qr_receive_import_button'));
      await tester.ensureVisible(importBtn);
      await tester.tap(importBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('qr_receive_import_success')),
        findsOneWidget,
      );
      final restoredProfiles =
          (await profileRepo.listProfiles() as Success<List<dynamic>>).value;
      expect(restoredProfiles, hasLength(1));
      final restoredObs = (await fhirRepo.listObservationsForProfile(
        'p-qr-send',
      ) as Success<List<dynamic>>).value;
      expect(restoredObs, hasLength(8));
    },
  );

  test('QrTransferCodec rejects corrupted frame checksum and session mismatch without poisoning active transfer', () async {
    final codec = QrTransferCodec(compressionCodec: HostZstdCompressionCodec());
    const patient = FhirPatient(
      id: 'p-codec',
      displayName: 'Rohan',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: Brand.name,
      ),
    );
    final obs = [
      for (var i = 0; i < 18; i++)
        FhirObservation(
          id: 'obs-c-$i',
          patientId: patient.id,
          code: FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-$i')],
            text: 'Biomarker Test Panel Item $i',
          ),
          effectiveDateTime: DateTime.utc(2026, 12, 1, 9, i),
          valueQuantity: FhirQuantity(value: 80.0 + i, unit: 'mg/dL'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'Lab',
          ),
        ),
    ];
    final bundle = FhirBundle(
      id: 'bundle-codec',
      timestamp: DateTime.utc(2026, 12, 1),
      entries: [patient, ...obs],
    );
    final packet = (await codec.encodeBundle(
      bundle: bundle,
      scope: ExportScope.latestSummary,
      maxChunkBytes: 220,
    ) as Success<QrTransferPacket>).value;
    final reassembler = codec.createReassembler();
    expect(
      reassembler.ingestFrame(packet.frames[0].rawWireText).status,
      QrFrameIngestStatus.accepted,
    );

    final parts = packet.frames[1].rawWireText.split('|');
    parts[5] = (parts[5][0] == 'A' ? 'B' : 'A') + parts[5].substring(1);
    final corrupted = reassembler.ingestFrame(parts.join('|'));
    expect(corrupted.status, QrFrameIngestStatus.rejectedChecksumMismatch);
    expect(corrupted.receivedCount, 1);

    final otherPacket = (await codec.encodeBundle(
      bundle: FhirBundle(
        id: 'other-bundle',
        timestamp: DateTime.utc(2026, 12, 2),
        entries: const [
          FhirPatient(
            id: 'other-p',
            displayName: 'Other',
            provenance: SourceProvenance(
              sourceType: RecordSourceType.manual,
              sourceName: Brand.name,
            ),
          ),
        ],
      ),
      scope: ExportScope.allRecords,
    ) as Success<QrTransferPacket>).value;
    final mismatch = reassembler.ingestFrame(
      otherPacket.frames.first.rawWireText,
    );
    expect(mismatch.status, QrFrameIngestStatus.rejectedSessionMismatch);
    expect(mismatch.receivedCount, 1);

    for (var i = 1; i < packet.frames.length; i++) {
      expect(
        reassembler.ingestFrame(packet.frames[i].rawWireText).status,
        QrFrameIngestStatus.accepted,
      );
    }
    final assembled = await reassembler.assembleAndDecode();
    expect((assembled as Success<FhirBundle>).value, equals(bundle));
  });

  test('QrTransferCodec rejects corrupted frame checksum and session mismatch without poisoning active transfer', () async {
    final codec = QrTransferCodec(compressionCodec: HostZstdCompressionCodec());
    const patient = FhirPatient(
      id: 'p-codec',
      displayName: 'Rohan',
      provenance: SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: Brand.name,
      ),
    );
    final obs = [
      for (var i = 0; i < 18; i++)
        FhirObservation(
          id: 'obs-c-$i',
          patientId: patient.id,
          code: FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2345-$i')],
            text: 'Biomarker Test Panel Item $i',
          ),
          effectiveDateTime: DateTime.utc(2026, 12, 1, 9, i),
          valueQuantity: FhirQuantity(value: 80.0 + i, unit: 'mg/dL'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'Lab',
          ),
        ),
    ];
    final bundle = FhirBundle(
      id: 'bundle-codec',
      timestamp: DateTime.utc(2026, 12, 1),
      entries: [patient, ...obs],
    );
    final packet = (await codec.encodeBundle(
      bundle: bundle,
      scope: ExportScope.latestSummary,
      maxChunkBytes: 220,
    ) as Success<QrTransferPacket>).value;
    final reassembler = codec.createReassembler();
    expect(
      reassembler.ingestFrame(packet.frames[0].rawWireText).status,
      QrFrameIngestStatus.accepted,
    );

    final parts = packet.frames[1].rawWireText.split('|');
    parts[5] = (parts[5][0] == 'A' ? 'B' : 'A') + parts[5].substring(1);
    final corrupted = reassembler.ingestFrame(parts.join('|'));
    expect(corrupted.status, QrFrameIngestStatus.rejectedChecksumMismatch);
    expect(corrupted.receivedCount, 1);

    final otherPacket = (await codec.encodeBundle(
      bundle: FhirBundle(
        id: 'other-bundle',
        timestamp: DateTime.utc(2026, 12, 2),
        entries: const [
          FhirPatient(
            id: 'other-p',
            displayName: 'Other',
            provenance: SourceProvenance(
              sourceType: RecordSourceType.manual,
              sourceName: Brand.name,
            ),
          ),
        ],
      ),
      scope: ExportScope.allRecords,
    ) as Success<QrTransferPacket>).value;
    final mismatch = reassembler.ingestFrame(
      otherPacket.frames.first.rawWireText,
    );
    expect(mismatch.status, QrFrameIngestStatus.rejectedSessionMismatch);
    expect(mismatch.receivedCount, 1);

    for (var i = 1; i < packet.frames.length; i++) {
      expect(
        reassembler.ingestFrame(packet.frames[i].rawWireText).status,
        QrFrameIngestStatus.accepted,
      );
    }
    final assembled = await reassembler.assembleAndDecode();
    expect((assembled as Success<FhirBundle>).value, equals(bundle));
  });
}
