enum AppNotificationCategory {
  modelDownloads('model_download'),
  reportProcessing('report_processing'),
  reportReady('report_ready');

  const AppNotificationCategory(this.channelId);

  final String channelId;
}

abstract interface class BackgroundProcessingService {
  Future<bool> requestNotificationPermission();

  Future<void> startImportForeground({
    required String title,
    required String body,
    required int current,
    required int total,
  });

  Future<void> updateImportProgress({
    required String title,
    required String body,
    required int current,
    required int total,
  });

  Future<void> stopImportForeground();

  Future<void> showImportReadyNotification({
    required String title,
    required String body,
  });

  Future<void> cancelImportNotifications();
}

class NoopBackgroundProcessingService implements BackgroundProcessingService {
  const NoopBackgroundProcessingService();

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<void> startImportForeground({
    required String title,
    required String body,
    required int current,
    required int total,
  }) async {}

  @override
  Future<void> updateImportProgress({
    required String title,
    required String body,
    required int current,
    required int total,
  }) async {}

  @override
  Future<void> stopImportForeground() async {}

  @override
  Future<void> showImportReadyNotification({
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> cancelImportNotifications() async {}
}
