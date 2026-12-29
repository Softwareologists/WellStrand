import 'package:flutter/services.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_file_port.dart';

class MethodChannelBackupFilePort implements BackupFilePort {
  MethodChannelBackupFilePort({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.phr/backup_files');

  final MethodChannel _channel;

  @override
  Future<Result<String?>> saveFile({
    required String suggestedFileName,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    try {
      final path = await _channel.invokeMethod<String>('saveFile', {
        'suggestedFileName': suggestedFileName,
        'mimeType': mimeType,
        'bytes': bytes,
      });
      return Success(path);
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'File saving is unavailable on this platform.',
          cause: error,
          code: AppFailureCode.fileSaveFailed,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to save file.',
          cause: error,
          code: error.message == null ? AppFailureCode.fileSaveFailed : null,
        ),
      );
    }
  }

  @override
  Future<Result<PickedBackupFile?>> pickFile({
    required List<String> allowedExtensions,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickFile',
        {'allowedExtensions': allowedExtensions},
      );
      if (raw == null) {
        return const Success(null);
      }
      final rawBytes = raw['bytes'];
      if (rawBytes is! Uint8List) {
        return const Failure(
          PlatformFailure(
            'Selected file did not return readable bytes.',
            code: AppFailureCode.fileUnreadableBytes,
          ),
        );
      }
      final rawName = raw['fileName'];
      final fileName = rawName is String && rawName.trim().isNotEmpty
          ? rawName.trim()
          : 'backup.phrbackup';
      return Success(PickedBackupFile(fileName: fileName, bytes: rawBytes));
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure(
          'File picking is unavailable on this platform.',
          cause: error,
          code: AppFailureCode.fileOpenFailed,
        ),
      );
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Failed to open file.',
          cause: error,
          code: error.message == null ? AppFailureCode.fileOpenFailed : null,
        ),
      );
    }
  }
}
