import 'package:flutter/services.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';
import 'package:phr/features/pdf_report/domain/pdf_share_port.dart';

class MethodChannelPdfSharePort implements PdfSharePort {
  MethodChannelPdfSharePort({
    required this._filePort,
    MethodChannel? shareChannel,
  }) : _shareChannel =
           shareChannel ??
           const MethodChannel('tech.softwareologists.phr/share');

  final BackupFilePort _filePort;
  final MethodChannel _shareChannel;

  @override
  Future<Result<String?>> savePdf({
    required String suggestedFileName,
    required Uint8List bytes,
  }) {
    return _filePort.saveFile(
      suggestedFileName: suggestedFileName,
      mimeType: 'application/pdf',
      bytes: bytes,
    );
  }

  @override
  Future<Result<bool>> sharePdf({
    required String fileName,
    required Uint8List bytes,
    String? subject,
  }) async {
    try {
      final shared = await _shareChannel.invokeMethod<bool>('shareFile', {
        'fileName': fileName,
        'mimeType': 'application/pdf',
        'bytes': bytes,
        'subject': ?subject,
      });
      return Success(shared ?? true);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'Native PDF sharing is unavailable on this platform.',
          cause: error,
          code: AppFailureCode.pdfShareFailed,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to share PDF.',
          cause: error,
          code: error.message == null ? AppFailureCode.pdfShareFailed : null,
        ),
      );
    }
  }
}
