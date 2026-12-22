import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/notifications/background_processing_service.dart';
import 'package:phr/core/notifications/notifications_providers.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/import_review_models.dart';
import 'package:phr/features/import/domain/report_import_workflow_service.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';

class _OnePdfPicker implements PdfFilePicker {
  @override
  Future<Result<PickedPdfFile?>> pickPdf() async => Success(
    PickedPdfFile(fileName: 'report.pdf', bytes: Uint8List.fromList([1, 2, 3])),
  );
}

class _HangingWorkflow extends Fake implements ReportImportWorkflowService {
  final Completer<void> release = Completer<void>();
  final Completer<LlmCancelToken?> seen = Completer<LlmCancelToken?>();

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
  Future<Result<FastPassResult>> runFastPass({
    required IngestedPdfDocument document,
    required Uint8List pdfBytes,
  }) async {
    seen.complete(LlmCancelToken.current);
    await release.future;
    return const Failure(ParsingFailure('stopped'));
  }
}

void main() {
  for (final leave in ['discard', 'dispose']) {
    test(
      '$leave stops the generation the running extraction started',
      () async {
        final workflow = _HangingWorkflow();
        final container = ProviderContainer(
          overrides: [
            pdfFilePickerPortProvider.overrideWithValue(_OnePdfPicker()),
            reportImportWorkflowServicePortProvider.overrideWithValue(workflow),
            backgroundProcessingServiceProvider.overrideWithValue(
              const NoopBackgroundProcessingService(),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(pdfImportControllerProvider, (_, _) {});

        final extraction = container
            .read(pdfImportControllerProvider.notifier)
            .pickAndExtract();
        final token = await workflow.seen.future;
        expect(token, isNotNull);
        expect(token!.isCancelled, isFalse);

        if (leave == 'discard') {
          container.read(pdfImportControllerProvider.notifier).discard();
        } else {
          container.dispose();
        }

        expect(token.isCancelled, isTrue);
        workflow.release.complete();
        await extraction;
      },
    );
  }
}
