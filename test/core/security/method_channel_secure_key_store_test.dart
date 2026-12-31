import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/security/method_channel_secure_key_store.dart';
import 'package:phr/core/utils/result.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    'tech.softwareologists.phr/secure_storage_test',
  );
  late Map<String, String> backingStore;
  late MethodChannelSecureKeyStore keyStore;

  setUp(() {
    backingStore = <String, String>{};
    keyStore = MethodChannelSecureKeyStore(channel: channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map<Object?, Object?>?;
          final key = args?['key'] as String?;
          switch (call.method) {
            case 'write':
              backingStore[key!] = args!['value']! as String;
              return null;
            case 'read':
              return backingStore[key];
            case 'containsKey':
              return backingStore.containsKey(key);
            case 'delete':
              backingStore.remove(key);
              return null;
            default:
              throw MissingPluginException('Unknown method ${call.method}');
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('writes, queries, reads, and deletes keys over MethodChannel', () async {
    expect((await keyStore.containsKey('k1') as Success<bool>).value, isFalse);
    expect((await keyStore.read('k1') as Success<String?>).value, isNull);

    final writeResult = await keyStore.write('k1', 'secret-token');
    expect(writeResult, isA<Success<void>>());
    expect((await keyStore.containsKey('k1') as Success<bool>).value, isTrue);
    expect(
      (await keyStore.read('k1') as Success<String?>).value,
      equals('secret-token'),
    );

    final deleteResult = await keyStore.delete('k1');
    expect(deleteResult, isA<Success<void>>());
    expect((await keyStore.containsKey('k1') as Success<bool>).value, isFalse);
    expect((await keyStore.read('k1') as Success<String?>).value, isNull);
  });

  test(
    'maps MissingPluginException and PlatformException to PlatformFailure',
    () async {
      const missingChannel = MethodChannel(
        'tech.softwareologists.phr/secure_storage_missing',
      );
      final missingStore = MethodChannelSecureKeyStore(channel: missingChannel);

      final missingRead = await missingStore.read('k1');
      expect(missingRead, isA<Failure<String?>>());
      expect((missingRead as Failure<String?>).error, isA<PlatformFailure>());

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(code: 'KEYSTORE_LOCKED', message: 'locked');
          });

      final lockedWrite = await keyStore.write('k1', 'secret');
      expect(lockedWrite, isA<Failure<void>>());
      expect((lockedWrite as Failure<void>).error, isA<PlatformFailure>());
    },
  );
}
