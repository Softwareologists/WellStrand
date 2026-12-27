import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/method_channel_local_llm_runtime.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';

const _channelName = 'tech.softwareologists.phr/local_llm';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final spec = LocalModelCatalog.builtIn.first;
  late Directory dir;
  late String modelPath;
  late List<({String method, Object? args, DateTime start, DateTime end})>
  calls;
  late Future<Object?> Function(MethodCall call) handler;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('llm_runtime_test');
    modelPath = '${dir.path}/model.gguf';
    File(modelPath).writeAsBytesSync([1, 2, 3]);
    calls = [];
    handler = (call) async {
      switch (call.method) {
        case 'isSupported':
          return true;
        case 'generateJson':
          return '{"ok":true}';
        default:
          return null;
      }
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), (
          call,
        ) async {
          final start = DateTime.now();
          try {
            return await handler(call);
          } finally {
            calls.add((
              method: call.method,
              args: call.arguments,
              start: start,
              end: DateTime.now(),
            ));
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), null);
    dir.deleteSync(recursive: true);
  });

  Future<MethodChannelLocalLlmRuntime> ready({
    Duration idle = const Duration(minutes: 5),
  }) async {
    final runtime = MethodChannelLocalLlmRuntime(idleTimeout: idle);
    await runtime.setActiveModel(spec, modelPath);
    return runtime;
  }

  Future<Result<String>> json(MethodChannelLocalLlmRuntime r) =>
      r.generateStructuredJson(
        systemPrompt: 's',
        userPrompt: 'u',
        jsonSchema: '{}',
      );

  test('loads lazily on the first generate call', () async {
    final runtime = await ready();
    expect(calls.where((c) => c.method == 'loadModel'), isEmpty);
    await json(runtime);
    final loads = calls.where((c) => c.method == 'loadModel').toList();
    expect(loads, hasLength(1));
    expect((loads.single.args as Map)['contextTokens'], 4096);
    runtime.dispose();
  });

  test('unloads after the idle timeout', () async {
    final runtime = await ready(idle: const Duration(milliseconds: 50));
    await json(runtime);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final unload = calls.singleWhere((c) => c.method == 'unloadModel');
    expect((unload.args as Map)['reason'], 'idle');
  });

  test('background unload waits for an in-flight generation', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return '{"ok":true}';
      }
      return call.method == 'isSupported' ? true : null;
    };
    final pending = json(runtime);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final unloaded = runtime.unload(LlmUnloadReason.background);
    final result = await pending;
    await unloaded;
    expect(result, isA<Success<String>>());
    final gen = calls.firstWhere((c) => c.method == 'generateJson');
    final unload = calls.firstWhere((c) => c.method == 'unloadModel');
    expect((unload.args as Map)['reason'], 'background');
    expect(unload.start.isBefore(gen.end), isFalse);
    runtime.dispose();
  });

  test(
    'a generation that reloads in the background unloads right after it',
    () async {
      final runtime = await ready();
      await json(runtime);
      await runtime.unload(LlmUnloadReason.background);
      calls.clear();

      await json(runtime);

      expect(calls.map((c) => c.method), [
        'loadModel',
        'generateJson',
        'unloadModel',
      ]);
      expect((calls.last.args as Map)['reason'], 'background');

      runtime.enterForeground();
      calls.clear();
      await json(runtime);
      expect(calls.map((c) => c.method), ['loadModel', 'generateJson']);
      runtime.dispose();
    },
  );

  test('a generation that fails with no usable model does not block the later background unload', () async {
    final runtime = await ready();
    File(modelPath).deleteSync();
    expect(await json(runtime), isA<Failure<String>>());
    File(modelPath).writeAsBytesSync([1, 2, 3]);
    await runtime.unload(LlmUnloadReason.background);
    calls.clear();

    await json(runtime);

    expect(calls.map((c) => c.method).where((m) => m != 'isSupported'), [
      'loadModel',
      'generateJson',
      'unloadModel',
    ]);
    runtime.dispose();
  });

  test('a cancelled generation releases the pending count so the background unload follows the next one', () async {
    final runtime = await ready();
    final running = Completer<String?>();
    handler = (call) async {
      switch (call.method) {
        case 'isSupported':
          return true;
        case 'generateJson':
          return running.isCompleted ? 'text' : running.future;
        case 'cancelGeneration':
          running.completeError(PlatformException(code: 'CANCELLED'));
          return null;
        default:
          return null;
      }
    };
    final token = LlmCancelToken();
    final pending = token.run(() => json(runtime));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final unloaded = runtime.unload(LlmUnloadReason.background);
    token.cancel();

    expect(await pending, isA<Failure<String>>());
    await unloaded;
    expect(calls.where((c) => c.method == 'cancelGeneration'), hasLength(1));
    calls.clear();

    final next = await json(runtime);

    expect(next, isA<Success<String>>());
    expect(calls.map((c) => c.method), [
      'loadModel',
      'generateJson',
      'unloadModel',
    ]);
    runtime.dispose();
  });

  test(
    'a cancel that lands during the NOT_LOADED reload skips the retry',
    () async {
      final runtime = await ready();
      final token = LlmCancelToken();
      var loads = 0;
      handler = (call) async {
        switch (call.method) {
          case 'isSupported':
            return true;
          case 'loadModel':
            if (++loads == 2) token.cancel();
            return null;
          case 'generateJson':
            throw PlatformException(code: 'NOT_LOADED');
          default:
            return null;
        }
      };

      final result = await token.run(() => json(runtime));

      expect(result, isA<Failure<String>>());
      expect(calls.where((c) => c.method == 'generateJson'), hasLength(1));
      runtime.dispose();
    },
  );

  test('overlapping generations reach the channel one at a time', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return 'text';
      }
      return call.method == 'isSupported' ? true : null;
    };
    await Future.wait([json(runtime), json(runtime)]);
    final gens = calls.where((c) => c.method == 'generateJson').toList();
    expect(gens, hasLength(2));
    expect(gens[1].start.isBefore(gens[0].end), isFalse);
    runtime.dispose();
  });

  {
    const method = 'generateJson';
    test('reloads once when native reports NOT_LOADED', () async {
      final runtime = await ready();
      var failed = false;
      handler = (call) async {
        if (call.method == method && !failed) {
          failed = true;
          throw PlatformException(code: 'NOT_LOADED');
        }
        if (call.method == 'isSupported') return true;
        if (call.method == method) return 'out';
        return null;
      };
      final result = await json(runtime);
      expect(result, isA<Success<String>>());
      expect(calls.where((c) => c.method == 'loadModel'), hasLength(2));
      runtime.dispose();
    });
  }

  test('a missing active model file makes the runtime unavailable', () async {
    final runtime = MethodChannelLocalLlmRuntime();
    await runtime.setActiveModel(spec, '/nonexistent');
    expect(runtime.isAvailable, isFalse);
    expect(runtime.activeModelId, spec.id);
  });

  test(
    'no active model returns a failure without touching the channel',
    () async {
      final runtime = MethodChannelLocalLlmRuntime();
      final result = await json(runtime);
      expect(result, isA<Failure<String>>());
      expect(calls, isEmpty);
    },
  );

  test('a second NOT_LOADED fails instead of looping', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        throw PlatformException(code: 'NOT_LOADED');
      }
      return call.method == 'isSupported' ? true : null;
    };
    final result = await json(runtime);
    expect(result, isA<Failure<String>>());
    expect(calls.where((c) => c.method == 'loadModel'), hasLength(2));
    expect(calls.where((c) => c.method == 'generateJson'), hasLength(2));
    runtime.dispose();
  });

  test('another native error returns a failure without reloading', () async {
    final runtime = await ready();
    handler = (call) async {
      if (call.method == 'generateJson') {
        throw PlatformException(code: 'GENERATE_FAILED');
      }
      return call.method == 'isSupported' ? true : null;
    };
    final result = await json(runtime);
    expect(result, isA<Failure<String>>());
    expect(calls.where((c) => c.method == 'loadModel'), hasLength(1));
    runtime.dispose();
  });

  test(
    'switching models unloads the old one before the next generation',
    () async {
      final runtime = await ready();
      await json(runtime);
      final pending = runtime.setActiveModel(null, null);
      final after = json(runtime);
      await pending;
      expect(await after, isA<Failure<String>>());
      final unload = calls.singleWhere((c) => c.method == 'unloadModel');
      expect((unload.args as Map)['reason'], 'switched');
      expect(calls.where((c) => c.method == 'generateJson'), hasLength(1));
      runtime.dispose();
    },
  );

  test('re-activating the loaded model keeps the idle unload armed', () async {
    final runtime = await ready(idle: const Duration(milliseconds: 100));
    await json(runtime);
    await runtime.setActiveModel(spec, modelPath);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(calls.where((c) => c.method == 'unloadModel'), hasLength(1));
    expect(
      (calls.singleWhere((c) => c.method == 'unloadModel').args
          as Map)['reason'],
      'idle',
    );
    runtime.dispose();
  });

  test('beginBackgroundWork keeps model loaded across background pause and notifies native bridge', () async {
    final runtime = await ready();
    await json(runtime);
    runtime.beginBackgroundWork();
    await runtime.unload(LlmUnloadReason.background);
    expect(calls.where((c) => c.method == 'unloadModel'), isEmpty);

    await json(runtime);
    expect(calls.where((c) => c.method == 'unloadModel'), isEmpty);

    await runtime.endBackgroundWork();
    final leaseCalls = calls
        .where((c) => c.method == 'setBackgroundWorkActive')
        .toList();
    expect(leaseCalls.map((c) => (c.args as Map)['active']), [true, false]);
    expect(calls.where((c) => c.method == 'unloadModel'), hasLength(1));
    expect(
      (calls.singleWhere((c) => c.method == 'unloadModel').args
          as Map)['reason'],
      'background',
    );
    runtime.dispose();
  });

  test('scales maxTokens with prompt length and clamps to 768..2048', () async {
    expect(MethodChannelLocalLlmRuntime.computeJsonMaxTokens('short'), 768);
    expect(MethodChannelLocalLlmRuntime.computeJsonMaxTokens('a' * 2000), 1200);
    expect(
      MethodChannelLocalLlmRuntime.computeJsonMaxTokens('a' * 10000),
      2048,
    );

    final runtime = await ready();
    await runtime.generateStructuredJson(
      systemPrompt: 's',
      userPrompt: 'a' * 2000,
      jsonSchema: '{}',
    );
    final gen = calls.singleWhere((c) => c.method == 'generateJson');
    expect((gen.args as Map)['maxTokens'], 1200);
    runtime.dispose();
  });
}
