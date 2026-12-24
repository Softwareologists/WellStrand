import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/security/pin_crypto.dart';
import 'package:phr/core/security/security_providers.dart';
import 'package:phr/features/security/data/method_channel_screen_security_port.dart';
import 'package:phr/features/security/data/secure_app_lock_repository.dart';
import 'package:phr/features/security/domain/app_lock_repository.dart';
import 'package:phr/features/security/domain/app_lock_service.dart';
import 'package:phr/features/security/domain/screen_security_port.dart';

final pinCryptoProvider = Provider<PinCrypto>((ref) => PinCrypto());

final screenSecurityPortProvider = Provider<ScreenSecurityPort>(
  (ref) => MethodChannelScreenSecurityPort(),
);

final appLockRepositoryProvider = Provider<AppLockRepository>(
  (ref) => SecureAppLockRepository(ref.watch(secureKeyStoreProvider)),
);

final appLockServiceProvider = Provider<AppLockService>(
  (ref) => AppLockService(
    repository: ref.watch(appLockRepositoryProvider),
    vaultKeyManager: ref.watch(vaultKeyManagerProvider),
    biometricAuthClient: ref.watch(biometricAuthClientProvider),
    pinCrypto: ref.watch(pinCryptoProvider),
    screenSecurity: ref.watch(screenSecurityPortProvider),
  ),
);
