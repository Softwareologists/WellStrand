import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_download.dart';

/// Talks to the native background downloaders (Android WorkManager, iOS
/// background URLSession). The download URL goes to native code but never
/// into logs.
class MethodChannelModelDownloadScheduler implements ModelDownloadScheduler {
  MethodChannelModelDownloadScheduler({
    required this._capabilityService,
    MethodChannel? channel,
    EventChannel? events,
  }) : _channel =
           channel ??
           const MethodChannel('tech.softwareologists.phr/model_download'),
       _events =
           events ??
           const EventChannel(
             'tech.softwareologists.phr/model_download/events',
           );

  final DeviceCapabilityService _capabilityService;
  final MethodChannel _channel;
  final EventChannel _events;

  @override
  Future<Result<void>> enqueue(
    LocalModelSpec spec, {
    required String partPath,
    required bool unmeteredOnly,
  }) async {
    final capability = await _capabilityService.getCapabilities();
    if (capability is Failure<DeviceCapability>) {
      return Failure(capability.error);
    }
    final freeMb =
        (capability as Success<DeviceCapability>).value.freeStorageMb;
    if (freeMb < spec.minFreeStorageMb) {
      logLocalLlm('download_skipped', {
        'model': spec.id,
        'reason': 'not_enough_storage',
        'freeMb': freeMb,
        'requiredMb': spec.minFreeStorageMb,
      });
      return const Failure(ValidationFailure('Not enough free storage'));
    }
    try {
      await Directory(p.dirname(partPath)).create(recursive: true);
      final part = File(partPath);
      final resumeOffset = await part.exists() ? await part.length() : 0;
      await _channel.invokeMethod<Object?>('enqueue', {
        'modelId': spec.id,
        'url': spec.downloadUrl,
        'partPath': partPath,
        'unmeteredOnly': unmeteredOnly,
      });
      logLocalLlm('download_enqueued', {
        'model': spec.id,
        'network': unmeteredOnly ? 'unmetered' : 'any',
        'bytes': spec.expectedSizeBytes,
        'resumeOffset': resumeOffset,
      });
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to start model download: ${error.message}',
          cause: error,
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Model download is unavailable.', cause: error),
      );
    } on FileSystemException catch (error) {
      return Failure(
        StorageFailure(
          'Failed to prepare model download: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> cancel(String modelId) async {
    try {
      await _channel.invokeMethod<Object?>('cancel', {'modelId': modelId});
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to cancel model download: ${error.message}',
          cause: error,
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Model download is unavailable.', cause: error),
      );
    }
  }

  @override
  Future<Result<ModelDownloadStatus>> status(String modelId) async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('status', {
        'modelId': modelId,
      });
      if (raw == null) {
        return Success(
          ModelDownloadStatus(modelId: modelId, state: ModelDownloadState.none),
        );
      }
      return Success(_parse(raw, modelId));
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          'Failed to read model download status: ${error.message}',
          cause: error,
        ),
      );
    } on MissingPluginException catch (error) {
      return Failure(
        PlatformFailure('Model download is unavailable.', cause: error),
      );
    }
  }

  /// One platform subscription shared by every listener: Flutter keeps a single
  /// handler per event channel, so a second subscription would replace the
  /// first and cancelling it would silence the others.
  @override
  late final Stream<ModelDownloadStatus> updates = _events
      .receiveBroadcastStream()
      .map((event) => event is Map ? _tryParse(event) : null)
      .where((status) => status != null)
      .cast<ModelDownloadStatus>()
      .asBroadcastStream();

  static ModelDownloadStatus? _tryParse(Map<Object?, Object?> raw) {
    final id = raw['modelId'];
    if (id is! String || id.isEmpty) return null;
    return _parse(raw, id);
  }

  static ModelDownloadStatus _parse(
    Map<Object?, Object?> raw,
    String fallbackId,
  ) {
    final stateName = raw['state'] as String?;
    return ModelDownloadStatus(
      modelId: (raw['modelId'] as String?) ?? fallbackId,
      state: ModelDownloadState.values.firstWhere(
        (s) => s.name == stateName,
        orElse: () => ModelDownloadState.none,
      ),
      receivedBytes: (raw['receivedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (raw['totalBytes'] as num?)?.toInt() ?? 0,
      error: raw['error'] as String?,
    );
  }
}
