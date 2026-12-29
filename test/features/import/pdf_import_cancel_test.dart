import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/patient_demographics.dart';

class _OnePdfPicker implements PdfFilePicker {
  @override
  Future<Result<PickedPdfFile?>> pickPdf() async => Success(
    PickedPdfFile(fileName: 'report.pdf', bytes: Uint8List.fromList([1, 2, 3])),
  );
}

class _HangingWorkflow extends Fake implements ReportImportWorkflowService {
  final Completer<void> release = Completer<void>();
  final Completer<void> started = Completer<void>();

  @override
  bool get canReadScannedPages => false;

  @override
  Future<Result<({IngestedPdfDocument document, bool defaultRetainPdf})>>
  inspectDocument(PickedPdfFile file) async => const Success((
    document: IngestedPdfDocument(
      fileName: 'report.pdf',
      sha256: 'h',
      sizeBytes: 3,
      pages: [],
    ),
    defaultRetainPdf: false,
  ));

  @override
  Future<Result<({IngestedPdfDocument document, ParsedReportDraft draft})>>
  runExtraction({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
    PatientDemographics? patient,
  }) async {
    started.complete();
    await release.future;
    return const Failure(ParsingFailure('stopped'));
  }
}

void main() {
  for (final leave in ['discard', 'dispose']) {
    test('$leave ignores the result of an in-flight extraction', () async {
      final workflow = _HangingWorkflow();
      final container = ProviderContainer(
        overrides: [
          pdfFilePickerPortProvider.overrideWithValue(_OnePdfPicker()),
          reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(pdfImportControllerProvider, (_, _) {});
      addTearDown(sub.close);

      final extraction = container
          .read(pdfImportControllerProvider.notifier)
          .pickAndExtract();
      await workflow.started.future;

      if (leave == 'discard') {
        container.read(pdfImportControllerProvider.notifier).discard();
      } else {
        container.dispose();
      }

      workflow.release.complete();
      final picked = await extraction;
      expect(picked, isFalse);

      if (leave == 'discard') {
        expect(
          container.read(pdfImportControllerProvider).stage,
          PdfImportStage.idle,
        );
      }
    });
  }
}
