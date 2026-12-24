import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/file_local_model_manager.dart';
import 'package:phr/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:phr/features/parsing/data/method_channel_model_download_scheduler.dart';
import 'package:phr/features/parsing/data/model_download_reconcile.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_download.dart';

import '../../support/host_sqlcipher.dart';

const _downloadChannel = 'tech.softwareologists.phr/model_download';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase db;
  late FileLocalModelManager manager;
  late LocalModelSpec spec;
  late List<int> payload;
  late _FakeScheduler scheduler;
  late MethodChannelLocalLlmRuntime runtime;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_reconcile_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'r.db')),
        passphrase: 'reconcile-test-key',
        runInBackground: false,
      ),
    );
    payload = utf8.encode('GGUF_BACKGROUND_WEIGHTS_' * 300);
    spec = LocalModelSpec(
      id: 'bg_model',
      displayName: 'Background model',
      fileName: 'bg.gguf',
      downloadUrl: 'https://example.invalid/bg.gguf',
      expectedSizeBytes: payload.length,
      sha256: sha256.convert(payload).toString(),
      minRamMb: 3072,
      tier: ModelRamTier.lightweight,
    );
    manager = FileLocalModelManager(
      modelsDir: Directory(p.join(tempDir.path, 'models')),
      db: db,
      catalog: [spec],
    );
    scheduler = _FakeScheduler();
    runtime = MethodChannelLocalLlmRuntime();
  });

  tearDown(() async {
    runtime.dispose();
    await scheduler.close();
    await db.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> writePart(List<int> bytes) async {
    final part = File(manager.partPathFor(spec));
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes);
  }

  test('a download completed while the app was closed is verified and activated at startup', () async {
    await writePart(payload);
    scheduler.states[spec.id] = ModelDownloadState.completed;

    await reconcileModelDownloads(manager, scheduler, runtime);

    expect(
      ((await manager.getActiveModelId()) as Success<String?>).value,
      spec.id,
    );
    expect(runtime.isAvailable, isTrue);
    expect(runtime.activeModelId, spec.id);
  });

  test('a completed status that was already handled does nothing on the next launch', () async {
    await writePart(payload);
    scheduler.states[spec.id] = ModelDownloadState.completed;
    await reconcileModelDownloads(manager, scheduler, runtime);

    scheduler.states[spec.id] = ModelDownloadState.completed;
    final statuses = await reconcileModelDownloads(manager, scheduler, runtime);

    expect(
      statuses.where((s) => s.state == ModelDownloadState.failed),
      isEmpty,
    );
    expect(scheduler.states[spec.id], ModelDownloadState.none);
    expect(runtime.isAvailable, isTrue);
  });

  test(
    'a failed hash leaves Download available and records no decline',
    () async {
      await writePart(utf8.encode('CORRUPT'));
      scheduler.states[spec.id] = ModelDownloadState.completed;

      final statuses = await reconcileModelDownloads(
        manager,
        scheduler,
        runtime,
      );

      expect(statuses.single.state, ModelDownloadState.failed);
      expect(statuses.single.modelId, spec.id);
      expect(
        ((await manager.isDeclined(spec.id)) as Success<bool>).value,
        isFalse,
      );
      expect(
        ((await manager.getActiveModelId()) as Success<String?>).value,
        isNull,
      );
      expect(runtime.isAvailable, isFalse);
      expect(File(manager.partPathFor(spec)).existsSync(), isFalse);
    },
  );

  test(
    'a completed update delivered while running triggers verification',
    () async {
      final subscription = watchModelDownloads(
        ModelDownloadReconciler(manager, scheduler, runtime),
        scheduler,
      );
      addTearDown(subscription.cancel);
      await writePart(payload);
      scheduler.emit(
        ModelDownloadStatus(
          modelId: spec.id,
          state: ModelDownloadState.completed,
          receivedBytes: payload.length,
          totalBytes: payload.length,
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(runtime.isAvailable, isTrue);
    },
  );

  test(
    'two reconciles at once verify the download once and keep the file',
    () async {
      await writePart(payload);
      scheduler.states[spec.id] = ModelDownloadState.completed;
      final reconciler = ModelDownloadReconciler(manager, scheduler, runtime);

      final runs = await Future.wait([
        reconciler.reconcile(),
        reconciler.reconcile(),
      ]);

      expect(
        File(p.join(tempDir.path, 'models', 'bg.gguf')).existsSync(),
        isTrue,
      );
      expect(
        runs
            .expand((r) => r)
            .where((s) => s.state == ModelDownloadState.failed),
        isEmpty,
      );
      expect(
        runs
            .expand((r) => r)
            .where((s) => s.state == ModelDownloadState.completed),
        hasLength(1),
      );
      expect(runtime.isAvailable, isTrue);
    },
  );

  group('MethodChannelModelDownloadScheduler', () {
    late List<MethodCall> calls;
    late DeviceCapability capability;

    setUp(() {
      calls = [];
      capability = const DeviceCapability(
        totalRamMb: 8192,
        availableRamMb: 4096,
        freeStorageMb: 500,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel(_downloadChannel), (
            call,
          ) async {
            calls.add(call);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel(_downloadChannel),
            null,
          );
      localLlmLogSink = null;
    });

    test('listeners share one platform subscription', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const events = EventChannel('$_downloadChannel/events');
      MockStreamHandlerEventSink? sink;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(
          onListen: (arguments, eventSink) => sink = eventSink,
          onCancel: (arguments) => sink = null,
        ),
      );
      addTearDown(() => messenger.setMockStreamHandler(events, null));
      final scheduler = MethodChannelModelDownloadScheduler(
        capabilityService: _StaticCapability(capability),
      );
      final first = <ModelDownloadStatus>[];
      final second = <ModelDownloadStatus>[];
      final firstSub = scheduler.updates.listen(first.add);
      final secondSub = scheduler.updates.listen(second.add);
      await Future<void>.delayed(Duration.zero);

      await firstSub.cancel();
      await Future<void>.delayed(Duration.zero);
      sink?.success({'modelId': spec.id, 'state': 'completed'});
      await Future<void>.delayed(Duration.zero);

      expect(second.single.state, ModelDownloadState.completed);
      await secondSub.cancel();
    });

    test('refuses to enqueue without free storage and logs the skip', () async {
      final events = <String>[];
      localLlmLogSink = (event, fields) =>
          events.add('$event ${fields['reason']}');
      final scheduler = MethodChannelModelDownloadScheduler(
        capabilityService: _StaticCapability(capability),
      );

      final result = await scheduler.enqueue(
        spec,
        partPath: manager.partPathFor(spec),
        unmeteredOnly: true,
      );

      expect(
        (result as Failure<void>).error,
        const ValidationFailure('Not enough free storage'),
      );
      expect(calls, isEmpty);
      expect(events, contains('download_skipped not_enough_storage'));
    });

    test(
      'enqueues the part path and network choice when storage allows',
      () async {
        capability = const DeviceCapability(
          totalRamMb: 8192,
          availableRamMb: 4096,
          freeStorageMb: 100000,
        );
        final scheduler = MethodChannelModelDownloadScheduler(
          capabilityService: _StaticCapability(capability),
        );

        final result = await scheduler.enqueue(
          spec,
          partPath: manager.partPathFor(spec),
          unmeteredOnly: true,
        );

        expect(result, isA<Success<void>>());
        expect(calls.single.method, 'enqueue');
        expect(calls.single.arguments, {
          'modelId': spec.id,
          'url': spec.downloadUrl,
          'partPath': manager.partPathFor(spec),
          'unmeteredOnly': true,
        });
      },
    );
  });
}

class _StaticCapability implements DeviceCapabilityService {
  _StaticCapability(this.capability);
  final DeviceCapability capability;

  @override
  Future<Result<DeviceCapability>> getCapabilities() async =>
      Success(capability);
}

class _FakeScheduler implements ModelDownloadScheduler {
  final states = <String, ModelDownloadState>{};
  final _controller = StreamController<ModelDownloadStatus>.broadcast();

  void emit(ModelDownloadStatus status) {
    states[status.modelId] = status.state;
    _controller.add(status);
  }

  Future<void> close() => _controller.close();

  @override
  Stream<ModelDownloadStatus> get updates => _controller.stream;

  @override
  Future<Result<void>> enqueue(
    LocalModelSpec spec, {
    required String partPath,
    required bool unmeteredOnly,
  }) async => const Success(null);

  @override
  Future<Result<void>> cancel(String modelId) async {
    states[modelId] = ModelDownloadState.none;
    return const Success(null);
  }

  @override
  Future<Result<ModelDownloadStatus>> status(String modelId) async => Success(
    ModelDownloadStatus(
      modelId: modelId,
      state: states[modelId] ?? ModelDownloadState.none,
    ),
  );
}
