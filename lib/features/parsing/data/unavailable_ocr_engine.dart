import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';

class UnavailableOcrEngine implements OcrEngine {
  const UnavailableOcrEngine();

  @override
  bool get isAvailable => false;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    return const Failure(
      PlatformFailure(
        'This build does not include text recognition.',
        code: AppFailureCode.ocrUnavailableBuild,
      ),
    );
  }
}
