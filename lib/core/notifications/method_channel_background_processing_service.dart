import 'package:flutter/services.dart';
import 'package:phr/core/notifications/background_processing_service.dart';

class MethodChannelBackgroundProcessingService
    implements BackgroundProcessingService {
  const MethodChannelBackgroundProcessingService({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(
            'tech.softwareologists.phr/background_processing',
          );

  final MethodChannel _channel;

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> startImportForeground({
    required String title,
    required String body,
    required int current,
    required int total,
  }) => _invoke('startImportForeground', {
    'title': title,
    'body': body,
    'current': current,
    'total': total,
  });

  @override
  Future<void> updateImportProgress({
    required String title,
    required String body,
    required int current,
    required int total,
  }) => _invoke('updateImportProgress', {
    'title': title,
    'body': body,
    'current': current,
    'total': total,
  });

  @override
  Future<void> stopImportForeground() => _invoke('stopImportForeground');

  @override
  Future<void> showImportReadyNotification({
    required String title,
    required String body,
  }) => _invoke('showImportReadyNotification', {'title': title, 'body': body});

  @override
  Future<void> cancelImportNotifications() =>
      _invoke('cancelImportNotifications');

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Platform has no background notification channel.
    } on PlatformException {
      // Best-effort notification/foreground service update.
    }
  }
}
