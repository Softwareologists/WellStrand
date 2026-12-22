import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/file_local_model_manager.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';

void main() {
  late Directory tempDir;
  late Directory modelsDir;
  late AppDatabase db;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_model_mgr_');
    modelsDir = Directory(p.join(tempDir.path, 'models'));
    final dbFile = File(p.join(tempDir.path, 'models.db'));
    db = AppDatabase(
      await openEncryptedExecutor(
        file: dbFile,
        passphrase: 'model-manager-test-key',
        runInBackground: false,
      ),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  LocalModelSpec specFor(
    List<int> payload, {
    String id = 'test_qwen_1_5b',
    String? sha,
  }) => LocalModelSpec(
    id: id,
    displayName: 'Test Qwen 1.5B',
    fileName: 'test-qwen.gguf',
    downloadUrl: 'https://example.invalid/model.gguf',
    expectedSizeBytes: payload.length,
    sha256: sha ?? sha256.convert(payload).toString(),
    minRamMb: 3072,
    tier: ModelRamTier.lightweight,
  );

  Future<void> writePart(
    FileLocalModelManager m,
    LocalModelSpec s,
    List<int> b,
  ) async {
    final part = File(m.partPathFor(s));
    await part.parent.create(recursive: true);
    await part.writeAsBytes(b);
  }

  test(
    'verifies a completed part file, activates it and deletes cleanly',
    () async {
      final payload = utf8.encode('GGUF_SYNTHETIC_WEIGHTS_' * 500);
      final spec = specFor(payload);
      final manager = FileLocalModelManager(
        modelsDir: modelsDir,
        db: db,
        catalog: [spec],
      );
      await writePart(manager, spec, payload);

      final result = await manager.verifyAndInstall(spec);

      final installed = (result as Success<LocalModelInstallResult>).value;
      expect(installed.verifiedBytes, equals(payload.length));
      expect(await File(installed.filePath).readAsBytes(), equals(payload));
      expect(await File(manager.partPathFor(spec)).exists(), isFalse);
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        equals(spec.id),
      );

      expect(
        ((await manager.deleteModel(spec.id)) as Success<bool>).value,
        isTrue,
      );
      expect(await File(installed.filePath).exists(), isFalse);
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        isNull,
      );
    },
  );

  test('a second installed model does not replace the active one', () async {
    final payload = utf8.encode('GGUF_SECOND_' * 100);
    final first = specFor(payload, id: 'first');
    final second = LocalModelSpec(
      id: 'second',
      displayName: 'Second',
      fileName: 'second.gguf',
      downloadUrl: 'https://example.invalid/second.gguf',
      expectedSizeBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
      minRamMb: 3072,
      tier: ModelRamTier.lightweight,
    );
    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [first, second],
    );
    await writePart(manager, first, payload);
    await manager.verifyAndInstall(first);
    await writePart(manager, second, payload);
    await manager.verifyAndInstall(second);

    expect(
      ((await manager.getActiveModelId()) as Success<String?>).value,
      equals('first'),
    );
  });

  test(
    'a hash mismatch deletes the part file and leaves no active model',
    () async {
      final payload = utf8.encode('TAMPERED_OR_CORRUPT_WEIGHTS');
      final spec = specFor(payload, sha: '0' * 64);
      final manager = FileLocalModelManager(
        modelsDir: modelsDir,
        db: db,
        catalog: [spec],
      );
      await writePart(manager, spec, payload);

      final result = await manager.verifyAndInstall(spec);

      expect(
        (result as Failure<LocalModelInstallResult>).error,
        isA<ValidationFailure>(),
      );
      expect(await modelsDir.list().toList(), isEmpty);
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        isNull,
      );
    },
  );

  test('records a decline per model id', () async {
    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [
        specFor([1]),
      ],
    );
    expect(((await manager.isDeclined('a')) as Success<bool>).value, isFalse);
    await manager.recordDeclined('a');
    expect(((await manager.isDeclined('a')) as Success<bool>).value, isTrue);
    expect(((await manager.isDeclined('b')) as Success<bool>).value, isFalse);
  });

  test(
    'a verified install activates even when free RAM is momentarily low',
    () async {
      final payload = utf8.encode('GGUF_LOW_FREE_RAM_' * 100);
      final spec = LocalModelSpec(
        id: 'ram_test',
        displayName: 'Ram test',
        fileName: 'ram.gguf',
        downloadUrl: 'https://example.invalid/ram.gguf',
        expectedSizeBytes: payload.length,
        sha256: sha256.convert(payload).toString(),
        minRamMb: 4096,
        minAvailableRamMb: 2800,
        minFreeStorageMb: 100,
        tier: ModelRamTier.lightweight,
      );
      final manager = FileLocalModelManager(
        modelsDir: modelsDir,
        db: db,
        catalog: [spec],
        capabilityService: _MutableCapabilityService(
          const DeviceCapability(
            totalRamMb: 8192,
            availableRamMb: 1000,
            freeStorageMb: 4096,
            platform: 'android',
          ),
        ),
      );
      await writePart(manager, spec, payload);

      await manager.verifyAndInstall(spec);

      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        spec.id,
      );
      expect(await manager.setActiveModelId(spec.id), isA<Success<void>>());
    },
  );

  test('discarding a cancelled download removes its part file', () async {
    final payload = utf8.encode('GGUF_PARTIAL_' * 100);
    final spec = specFor(payload);
    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [spec],
    );
    await writePart(manager, spec, payload);

    await manager.discardPartial(spec.id);

    expect(File(manager.partPathFor(spec)).existsSync(), isFalse);
  });

  test('activation is refused for models the device cannot run', () async {
    final payload = utf8.encode('GGUF_LIGHTWEIGHT_WEIGHTS_' * 100);
    final lightSpec = LocalModelSpec(
      id: 'qwen_light_test',
      displayName: 'Qwen 1.5B',
      fileName: 'qwen_1_5b.gguf',
      downloadUrl: 'https://example.invalid/qwen_1_5b.gguf',
      expectedSizeBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
      minRamMb: 4096,
      minAvailableRamMb: 1600,
      minFreeStorageMb: 2048,
      tier: ModelRamTier.lightweight,
      qualityRank: 20,
    );
    final capabilityService = _MutableCapabilityService(
      const DeviceCapability(
        totalRamMb: 2048,
        availableRamMb: 900,
        freeStorageMb: 4096,
        isLowRamDevice: true,
        platform: 'android',
      ),
    );
    final manager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [lightSpec],
      capabilityService: capabilityService,
    );

    final rejected = await manager.setActiveModelId(lightSpec.id);
    expect((rejected as Failure<void>).error, isA<ValidationFailure>());

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 2000,
      freeStorageMb: 3072,
      platform: 'android',
    );
    await writePart(manager, lightSpec, payload);
    expect(
      await manager.verifyAndInstall(lightSpec),
      isA<Success<LocalModelInstallResult>>(),
    );

    capabilityService.current = const DeviceCapability(
      totalRamMb: 4096,
      availableRamMb: 1000,
      freeStorageMb: 512,
      platform: 'android',
    );
    expect(await manager.setActiveModelId(lightSpec.id), isA<Success<void>>());

    final largeSpec = LocalModelSpec(
      id: 'qwen_large_test',
      displayName: 'Qwen 3B',
      fileName: 'qwen_3b.gguf',
      downloadUrl: 'https://example.invalid/qwen_3b.gguf',
      expectedSizeBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
      minRamMb: 6144,
      minAvailableRamMb: 2800,
      minFreeStorageMb: 3584,
      tier: ModelRamTier.balanced,
      qualityRank: 40,
    );
    final storageManager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [lightSpec, largeSpec],
      capabilityService: capabilityService,
    );
    expect(
      await storageManager.setActiveModelId(largeSpec.id),
      isA<Failure<void>>(),
    );

    final uninstalledLight = LocalModelSpec(
      id: 'qwen_uninstalled_test',
      displayName: 'Qwen Uninstalled',
      fileName: 'qwen_uninstalled.gguf',
      downloadUrl: 'https://example.invalid/qwen_uninstalled.gguf',
      expectedSizeBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
      minRamMb: 4096,
      minAvailableRamMb: 1600,
      minFreeStorageMb: 2048,
      tier: ModelRamTier.lightweight,
    );
    final lowStorageManager = FileLocalModelManager(
      modelsDir: modelsDir,
      db: db,
      catalog: [uninstalledLight],
      capabilityService: capabilityService,
    );
    expect(
      await lowStorageManager.setActiveModelId(uninstalledLight.id),
      isA<Failure<void>>(),
    );
  });

  test('DeviceRamAdvisor selects appropriate model tier by RAM budget', () {
    expect(DeviceRamAdvisor.recommendModel(1024), isNull);
    expect(DeviceRamAdvisor.recommendModel(2048), isNull);
    expect(DeviceRamAdvisor.recommendModel(3072), isNull);
    expect(
      DeviceRamAdvisor.recommendModel(4096)?.id,
      equals('qwen2_5_1_5b_q4'),
    );
    expect(DeviceRamAdvisor.recommendModel(6144)?.id, equals('qwen2_5_3b_q4'));
    expect(
      DeviceRamAdvisor.recommendModel(8192)?.id,
      equals('gemma_3n_e4b_q4'),
    );
  });
}

class _MutableCapabilityService implements DeviceCapabilityService {
  _MutableCapabilityService(this.current);

  DeviceCapability current;

  @override
  Future<Result<DeviceCapability>> getCapabilities() async => Success(current);
}
