import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:path/path.dart' as p;
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_display_formatter.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/pdf_report/data/pw_pdf_report_renderer.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_models.dart';
import 'package:phr/features/pdf_report/domain/pdf_report_service.dart';
import 'package:phr/features/pdf_report/domain/pdf_share_port.dart';
import 'package:phr/features/pdf_report/domain/unified_report_aggregator.dart';
import 'package:phr/features/pdf_report/presentation/pdf_report_controller.dart';
import 'package:phr/features/pdf_report/presentation/pdf_report_screen.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _StubPdfSharePort implements PdfSharePort {
  String? savedFileName;
  Uint8List? savedBytes;
  String? sharedFileName;
  Uint8List? sharedBytes;

  @override
  Future<Result<String?>> savePdf({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    savedFileName = suggestedFileName;
    savedBytes = bytes;
    return Success('/tmp/$suggestedFileName');
  }

  @override
  Future<Result<bool>> sharePdf({
    required String fileName,
    required Uint8List bytes,
    String? subject,
  }) async {
    sharedFileName = fileName;
    sharedBytes = bytes;
    return const Success(true);
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late PdfReportService pdfService;
  late _StubPdfSharePort sharePort;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_pdf_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'pdf_ui.db')),
        passphrase: 'pdf-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    final attachmentStore = AttachmentBlobStore(db, codec);
    final normalizer = MetricNormalizer();
    final fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: normalizer,
    );
    final profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    pdfService = PdfReportService(
      aggregator: UnifiedReportAggregator(
        recordRepository: fhirRepo,
        profileRepository: profileRepo,
        metricNormalizer: normalizer,
        formatter: MetricDisplayFormatter(normalizer),
      ),
      renderer: const PwPdfReportRenderer(),
    );
    sharePort = _StubPdfSharePort();

    await profileRepo.createProfile(
      const FhirPatient(
        id: 'p1',
        displayName: 'Maya Lin',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: '${Brand.name} Profile',
        ),
      ),
    );
    await fhirRepo.saveStandaloneObservations([
      FhirObservation(
        id: 'o1',
        patientId: 'p1',
        code: const FhirCodeableConcept(
          coding: [FhirCoding(system: 'http://loinc.org', code: '2345-7')],
          text: 'Fasting Glucose',
        ),
        effectiveDateTime: DateTime.now().subtract(const Duration(days: 10)),
        valueQuantity: const FhirQuantity(value: 94, unit: 'mg/dL'),
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'Quest Diagnostics',
        ),
      ),
      FhirObservation(
        id: 'o2',
        patientId: 'p1',
        code: const FhirCodeableConcept(
          coding: [FhirCoding(system: 'http://loinc.org', code: '8867-4')],
          text: 'Heart Rate',
        ),
        effectiveDateTime: DateTime.now().subtract(const Duration(days: 5)),
        valueQuantity: const FhirQuantity(value: 67, unit: '/min'),
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.healthConnect,
          sourceName: 'Health Connect',
        ),
      ),
    ]);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'switches mode, toggles source filter, generates PDF, and triggers save & share',
    (tester) async {
      await tester.pumpWidget(
        PhrProviderScope(
          overrides: [
            pdfReportServicePortProvider.overrideWithValue(pdfService),
            pdfSharePortProvider.overrideWithValue(sharePort),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: const PdfReportScreen(
              profileId: 'p1',
              profileDisplayName: 'Maya Lin',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Trend Summary mode.
      await tester.tap(find.text('Trend Summary'));
      await tester.pumpAndSettle();

      // Toggle Lab PDFs source chip (excludes labPdf, leaving Health Connect).
      await tester.tap(find.byKey(const ValueKey('pdf_source_chip_lab_pdf')));
      await tester.pumpAndSettle();

      // Generate PDF.
      await tester.drag(find.byType(ListView), const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pdf_generate_button')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('pdf_generated_summary_card')),
        findsOneWidget,
      );
      expect(find.textContaining('1 metric'), findsOneWidget);
      expect(find.textContaining('1 page'), findsOneWidget);
      expect(find.textContaining('1 source'), findsOneWidget);

      // Trigger Save PDF and Share PDF.
      await tester.tap(find.byKey(const ValueKey('pdf_save_button')));
      await tester.pumpAndSettle();
      expect(sharePort.savedFileName, contains('maya-lin-trends'));
      expect(sharePort.savedBytes, isNotEmpty);

      await tester.tap(find.byKey(const ValueKey('pdf_share_button')));
      await tester.pumpAndSettle();
      expect(sharePort.sharedFileName, contains('maya-lin-trends'));
      expect(sharePort.sharedBytes, isNotEmpty);
    },
  );

  testWidgets(
    'initializes initialMode & initialDateRange synchronously and filters metrics with toggleCanonicalCode',
    (tester) async {
      await tester.pumpWidget(
        PhrProviderScope(
          overrides: [
            pdfReportServicePortProvider.overrideWithValue(pdfService),
            pdfSharePortProvider.overrideWithValue(sharePort),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: const PdfReportScreen(
              profileId: 'p1',
              profileDisplayName: 'Maya Lin',
              initialMode: PdfReportMode.trendSummary,
              initialDateRange: PdfReportDateRange.allTime,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tapping Fasting Glucose excludes it, leaving only Heart Rate.
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pdf_metric_chip_2345-7')));
      await tester.pumpAndSettle();
      expect(find.text('METRICS (1 SELECTED)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pdf_generate_button')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 metric'), findsOneWidget);
      expect(find.textContaining('maya-lin-trends'), findsOneWidget);
    },
  );
}
