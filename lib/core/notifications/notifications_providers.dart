import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/notifications/background_processing_service.dart';
import 'package:phr/core/notifications/method_channel_background_processing_service.dart';

final backgroundProcessingServiceProvider =
    Provider<BackgroundProcessingService>(
      (ref) => const MethodChannelBackgroundProcessingService(),
    );
