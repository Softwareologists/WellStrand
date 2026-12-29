import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/ocr_engine.dart';

class MlKitOcrEngine implements OcrEngine {
  @override
  bool get isAvailable => Platform.isAndroid || Platform.isIOS;

  @override
  Future<Result<String>> recognizeText(RenderedPagePreview pageImage) async {
    if (!isAvailable) {
      return const Failure(
        PlatformFailure(
          'ML Kit OCR is only supported on Android and iOS.',
          code: AppFailureCode.ocrUnsupportedPlatform,
        ),
      );
    }

    final bmpBytes = _encodeTopDownBmp(
      rgbaBytes: pageImage.rgbaBytes,
      width: pageImage.width,
      height: pageImage.height,
    );

    final tempFile = File(
      '${Directory.systemTemp.path}/oh_ocr_${pageImage.pageNumber}_${DateTime.now().microsecondsSinceEpoch}.bmp',
    );
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      await tempFile.writeAsBytes(bmpBytes, flush: true);
      final inputImage = InputImage.fromFilePath(tempFile.path);
      final recognized = await recognizer.processImage(inputImage);
      return Success(recognized.text);
    } catch (error) {
      return Failure(
        ParsingFailure('On-device OCR failed: $error', cause: error),
      );
    } finally {
      try {
        await recognizer.close();
      } catch (_) {}
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  Uint8List _encodeTopDownBmp({
    required List<int> rgbaBytes,
    required int width,
    required int height,
  }) {
    final rowStride = ((width * 3 + 3) ~/ 4) * 4;
    final pixelDataSize = rowStride * height;
    const headerSize = 54;
    final fileSize = headerSize + pixelDataSize;

    final bytes = Uint8List(fileSize);
    final header = ByteData.sublistView(bytes, 0, headerSize);

    bytes[0] = 0x42;
    bytes[1] = 0x4D;
    header.setUint32(2, fileSize, Endian.little);
    header.setUint32(10, headerSize, Endian.little);
    header.setUint32(14, 40, Endian.little);
    header.setInt32(18, width, Endian.little);
    // Negative height encodes top-down pixel rows so no vertical flip is required.
    header.setInt32(22, -height, Endian.little);
    header.setUint16(26, 1, Endian.little);
    header.setUint16(28, 24, Endian.little);
    header.setUint32(34, pixelDataSize, Endian.little);

    for (var y = 0; y < height; y++) {
      final dstRowOffset = headerSize + y * rowStride;
      final srcRowOffset = y * width * 4;
      for (var x = 0; x < width; x++) {
        final src = srcRowOffset + x * 4;
        final dst = dstRowOffset + x * 3;
        if (src + 2 < rgbaBytes.length) {
          bytes[dst] = rgbaBytes[src + 2];
          bytes[dst + 1] = rgbaBytes[src + 1];
          bytes[dst + 2] = rgbaBytes[src];
        }
      }
    }

    return bytes;
  }
}
