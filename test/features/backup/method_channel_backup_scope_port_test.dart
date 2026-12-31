import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/features/backup/data/method_channel_backup_scope_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('tech.softwareologists.phr/backup_scope');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('excludeFromBackup sends the paths to the platform', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return null;
    });

    await MethodChannelBackupScopePort().excludeFromBackup(['/a', '/b']);

    expect(received?.method, 'excludeFromBackup');
    expect(received?.arguments, {
      'paths': ['/a', '/b'],
    });
  });

  test('without a platform handler the port degrades quietly', () async {
    final port = MethodChannelBackupScopePort();

    await port.excludeFromBackup(['/a']);
    expect(await port.openBackupSettings(), isFalse);
  });
}
