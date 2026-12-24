import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';

class MethodChannelScreenSecurityPort implements ScreenSecurityPort {
  MethodChannelScreenSecurityPort({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('tech.softwareologists.phr/screen_security');

  final MethodChannel _channel;

  @override
  Future<Result<void>> setBlockScreenshots(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Success(null);
    }
    try {
      await _channel.invokeMethod<void>('setSecureFlag', {'enabled': enabled});
      return const Success(null);
    } on PlatformException catch (error) {
      return Failure(
        PlatformFailure(
          error.message ?? 'Unable to update screenshot protection.',
          cause: error,
        ),
      );
    } on MissingPluginException {
      return const Success(null);
    }
  }
}
