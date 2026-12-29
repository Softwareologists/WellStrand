import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/health_sync/health_data_type_registry.dart';
import 'package:phr/core/health_sync/health_platform.dart';

void main() {
  test(
    'manifest requests exactly the Health Connect permissions sync uses',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      final declared = RegExp(
        r'android\.permission\.health\.(READ|WRITE)_(\w+)',
      ).allMatches(manifest).map((m) => '${m.group(1)}_${m.group(2)}').toSet();

      final registry = HealthDataTypeRegistry.standard();
      String permissionName(String key) => key
          .replaceAllMapped(
            RegExp('(?<=[a-z])([A-Z])'),
            (m) => '_${m.group(1)}',
          )
          .toUpperCase();
      final keys = registry.platformKeysFor(HealthPlatform.healthConnect);
      final expected = {
        for (final key in keys) 'READ_${permissionName(key)}',
        for (final key in keys)
          if (registry.keySupportsExport(HealthPlatform.healthConnect, key))
            'WRITE_${permissionName(key)}',
        'READ_HEALTH_DATA_HISTORY',
      };

      expect(declared, expected);
    },
  );

  test(
    'main manifest does not request internet or background LLM permissions',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      for (final permission in [
        'android.permission.INTERNET',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.WAKE_LOCK',
      ]) {
        expect(manifest, isNot(contains(permission)));
      }
      expect(manifest, isNot(contains('networkSecurityConfig')));
      expect(manifest, isNot(contains('ImportProcessingService')));
      expect(manifest, isNot(contains('SystemForegroundService')));
    },
  );
}
