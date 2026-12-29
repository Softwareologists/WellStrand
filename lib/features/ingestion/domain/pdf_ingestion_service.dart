import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_engine.dart';
import 'package:phr/features/ingestion/domain/pdf_retention_policy.dart';

class PdfIngestionService {
  const PdfIngestionService({
    required this._engine,
    required this._retentionSettings,
    required this._blobStore,
    required this._recordRepository,
  });

  static const int minDigitalTextCharsPerPage = 25;
  static final List<int> _pdfMagic = ascii.encode('%PDF-');

  final PdfEngine _engine;
  final PdfRetentionSettingsRepository _retentionSettings;
  final AttachmentStore _blobStore;
  final FhirRecordRepository _recordRepository;

  Future<Result<IngestedPdfDocument>> inspectPdf({
    required Uint8List pdfBytes,
    required String fileName,
  }) async {
    if (!_hasPdfHeader(pdfBytes)) {
      return const Failure(
        ValidationFailure(
          'File is empty or does not have a valid PDF header.',
          code: AppFailureCode.pdfInvalidHeader,
        ),
      );
    }

    final hash = sha256.convert(pdfBytes).toString();
    final extracted = await _engine.extractPages(pdfBytes);
    return extracted.when(
      success: (pages) {
        if (pages.isEmpty) {
          return const Failure(
            ParsingFailure(
              'PDF document contains zero pages.',
              code: AppFailureCode.pdfZeroPages,
            ),
          );
        }
        final classified = pages.map((page) {
          final nonWhitespaceChars = page.fullText
              .replaceAll(RegExp(r'\s+'), '')
              .length;
          return page.copyWith(
            isLikelyScanned: nonWhitespaceChars < minDigitalTextCharsPerPage,
          );
        }).toList();

        return Success(
          IngestedPdfDocument(
            fileName: fileName,
            sha256: hash,
            sizeBytes: pdfBytes.length,
            pages: classified,
          ),
        );
      },
      failure: Failure.new,
    );
  }

  Future<Result<RenderedPagePreview>> renderPreview({
    required Uint8List pdfBytes,
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    if (!_hasPdfHeader(pdfBytes)) {
      return const Failure(
        ValidationFailure(
          'File is empty or does not have a valid PDF header.',
          code: AppFailureCode.pdfInvalidHeader,
        ),
      );
    }
    return _engine.renderPage(
      pdfBytes,
      pageNumber: pageNumber,
      targetDpi: targetDpi,
    );
  }

  Future<Result<FhirDiagnosticReport>> commitReportWithRetention({
    required Uint8List pdfBytes,
    required FhirDiagnosticReport report,
    required List<FhirObservation> observations,
    bool? retainPdfOverride,
  }) async {
    if (!_hasPdfHeader(pdfBytes)) {
      return const Failure(
        ValidationFailure(
          'File is empty or does not have a valid PDF header.',
          code: AppFailureCode.pdfInvalidHeader,
        ),
      );
    }

    final globalModeResult = await _retentionSettings.getGlobalMode();
    if (globalModeResult is Failure<PdfRetentionMode>) {
      return Failure(globalModeResult.error);
    }
    final globalMode = (globalModeResult as Success<PdfRetentionMode>).value;
    final retain = PdfRetentionResolver.shouldRetain(
      globalMode: globalMode,
      perImportOverride: retainPdfOverride,
    );

    FhirDiagnosticReport finalReport;
    String? storedSha;
    if (retain) {
      final stored = await _blobStore.put(
        bytes: pdfBytes,
        mimeType: 'application/pdf',
      );
      if (stored is Failure<StoredAttachmentMeta>) {
        return Failure(stored.error);
      }
      storedSha = (stored as Success<StoredAttachmentMeta>).value.sha256;
      finalReport = report.copyWith(attachmentSha256: storedSha);
    } else {
      finalReport = report.copyWith(clearAttachment: true);
    }

    final saved = await _recordRepository.saveDiagnosticReport(
      report: finalReport,
      observations: observations,
    );
    if (saved is Failure<void>) {
      if (storedSha != null) {
        await _blobStore.deleteIfUnreferenced(storedSha);
      }
      return Failure(saved.error);
    }
    return Success(finalReport);
  }

  Future<Result<bool>> discardRetainedPdf(String reportId) async {
    final loaded = await _recordRepository.getReportWithObservations(reportId);
    if (loaded is Failure<ReportWithObservations?>) {
      return Failure(loaded.error);
    }
    final existing = (loaded as Success<ReportWithObservations?>).value;
    if (existing == null) {
      return Failure(
        StorageFailure(
          'Report not found: $reportId',
          code: AppFailureCode.reportNotFound,
        ),
      );
    }

    final oldSha = existing.report.attachmentSha256;
    if (oldSha == null) {
      return const Success(false);
    }

    final updatedReport = existing.report.copyWith(clearAttachment: true);
    final observations = existing.observations
        .map((indexed) => indexed.observation)
        .toList();
    final saved = await _recordRepository.saveDiagnosticReport(
      report: updatedReport,
      observations: observations,
    );
    if (saved is Failure<void>) {
      return Failure(saved.error);
    }

    return _blobStore.deleteIfUnreferenced(oldSha);
  }

  bool _hasPdfHeader(Uint8List bytes) {
    if (bytes.length < _pdfMagic.length) return false;
    for (var i = 0; i < _pdfMagic.length; i++) {
      if (bytes[i] != _pdfMagic[i]) return false;
    }
    return true;
  }
}
