import 'package:flutter/services.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/ingestion/domain/pdf_file_picker.dart';

class MethodChannelPdfFilePicker implements PdfFilePicker {
  MethodChannelPdfFilePicker({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.phr/pdf_picker');

  final MethodChannel _channel;

  @override
  Future<Result<PickedPdfFile?>> pickPdf() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('pickPdf');
      if (raw == null) {
        return const Success(null);
      }

      final rawBytes = raw['bytes'];
      if (rawBytes is! Uint8List) {
        return const Failure(
          PlatformFailure(
            'Selected file did not return readable PDF bytes.',
            code: AppFailureCode.fileUnreadableBytes,
          ),
        );
      }

      final rawName = raw['fileName'];
      final fileName = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : 'report.pdf';

      return Success(PickedPdfFile(fileName: fileName, bytes: rawBytes));
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'PDF file picker is unavailable on this platform.',
          cause: error,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to pick PDF file.',
          cause: error,
        ),
      );
    }
  }
}
