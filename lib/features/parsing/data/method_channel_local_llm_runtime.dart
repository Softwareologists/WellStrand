import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';
import 'package:phr/core/logging/phr_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';

/// Drives the native llama.cpp runtime. Loads the active model lazily, runs
/// one native call at a time, and unloads after an idle timeout or when asked.
/// Native code can unload on its own under memory pressure, so a NOT_LOADED
/// reply triggers one reload and retry.
class MethodChannelLocalLlmRuntime
    implements LocalLlmRuntime, LocalLlmReadiness {
  MethodChannelLocalLlmRuntime({
    MethodChannel? channel,
    this.idleTimeout = const Duration(minutes: 5),
    this.threads = 4,
  }) : _channel =
           channel ??
           const MethodChannel('tech.softwareologists.phr/local_llm');

  static const _contextTokens = 4096;
  static const _jsonMaxTokens = 2048;

  static int computeJsonMaxTokens(String userPrompt) =>
      (userPrompt.length * 0.6).round().clamp(768, _jsonMaxTokens);

  final MethodChannel _channel;
  final Duration idleTimeout;
  int threads;

  LocalModelSpec? _spec;
  String? _path;
  bool _loaded = false;
  bool? _supported;
  Timer? _idleTimer;
  bool _disposed = false;
  bool _inBackground = false;
  int _pendingGenerations = 0;
  int _backgroundWorkCount = 0;
  Future<void> _queue = Future<void>.value();

  /// Completes when the startup restore of the active model has finished.
  @override
  Future<void> ready = Future<void>.value();

  String? get activeModelId => _spec?.id;

  @override
  bool get isAvailable {
    final path = _path;
    return _spec != null && path != null && File(path).existsSync();
  }

  Future<bool> isSupported() async {
    final cached = _supported;
    if (cached != null) return cached;
    try {
      _supported = await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      _supported = false;
    } on PlatformException {
      _supported = false;
    }
    return _supported!;
  }

  Future<void> setActiveModel(LocalModelSpec? spec, String? path) {
    return _enqueue(() async {
      if (_spec?.id != spec?.id || _path != path) {
        _idleTimer?.cancel();
        await _unloadNow(LlmUnloadReason.switched);
      }
      _spec = spec;
      _path = path;
    });
  }

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) {
    return _generate('generateJson', {
      'systemPrompt': systemPrompt,
      'userPrompt': userPrompt,
      'jsonSchema': jsonSchema,
      'maxTokens': computeJsonMaxTokens(userPrompt),
    });
  }

  /// Tells the runtime the app is visible again, so generations go back to the
  /// idle timeout instead of unloading as soon as the queue drains.
  void enterForeground() => _inBackground = false;

  /// Marks active background work (such as PDF AI refinement) so app pauses
  /// do not unload the model mid-job.
  void beginBackgroundWork() {
    _idleTimer?.cancel();
    final wasInactive = _backgroundWorkCount == 0;
    _backgroundWorkCount++;
    if (wasInactive) {
      unawaited(_setNativeBackgroundWorkActive(true));
    }
  }

  /// Releases a [beginBackgroundWork] lease and unloads if the app is
  /// currently in the background with no remaining work.
  Future<void> endBackgroundWork() async {
    final becameInactive = _backgroundWorkCount == 1;
    if (_backgroundWorkCount > 0) _backgroundWorkCount--;
    if (becameInactive) {
      await _setNativeBackgroundWorkActive(false);
    }
    if (_inBackground &&
        _pendingGenerations == 0 &&
        _backgroundWorkCount == 0) {
      await _enqueue(() => _unloadNow(LlmUnloadReason.background));
    } else if (!_inBackground &&
        _pendingGenerations == 0 &&
        _backgroundWorkCount == 0) {
      _scheduleIdleUnload();
    }
  }

  Future<void> _setNativeBackgroundWorkActive(bool active) async {
    try {
      await _channel.invokeMethod<void>('setBackgroundWorkActive', {
        'active': active,
      });
    } on MissingPluginException {
      // Platform has no native LLM background lease hook.
    } on PlatformException {
      // Best-effort hint to native memory trim handling.
    }
  }

  @override
  Future<void> unload(LlmUnloadReason reason) {
    if (reason == LlmUnloadReason.background) {
      _inBackground = true;
      if (_backgroundWorkCount > 0) return Future<void>.value();
    }
    _idleTimer?.cancel();
    return _enqueue(() => _unloadNow(reason));
  }

  Future<void> _unloadNow(LlmUnloadReason reason) async {
    if (!_loaded) return;
    _loaded = false;
    try {
      await _channel.invokeMethod<void>('unloadModel', {'reason': reason.name});
    } on MissingPluginException {
      // Nothing native to unload.
    } on PlatformException {
      // Native already dropped the model.
    }
    logLocalLlm('unload', {'model': _spec?.id, 'reason': reason.name});
  }

  void dispose() {
    _disposed = true;
    _idleTimer?.cancel();
  }

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final result = _queue.then((_) => task());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<Result<String>> _generate(String method, Map<String, Object?> args) {
    _idleTimer?.cancel();
    _pendingGenerations++;
    final token = LlmCancelToken.current;
    return _enqueue(() async {
      final spec = _spec;
      if (!isAvailable || spec == null) {
        _pendingGenerations--;
        return const Failure(
          PlatformFailure('No local LLM model is currently active.'),
        );
      }
      final stopwatch = Stopwatch()..start();
      void Function()? stopListening;
      try {
        if (token?.isCancelled ?? false) return _cancelled;
        final loadFailure = await _ensureLoaded(spec);
        if (loadFailure != null) return Failure(loadFailure);
        if (token?.isCancelled ?? false) return _cancelled;
        stopListening = token?.addListener(_cancelNative);
        final callArgs = {...args, 'temperature': spec.recommendedTemperature};
        String? response;
        try {
          response = await _channel.invokeMethod<String>(method, callArgs);
        } on PlatformException catch (error) {
          if (error.code != 'NOT_LOADED') rethrow;
          _loaded = false;
          final reloadFailure = await _ensureLoaded(spec);
          if (reloadFailure != null) return Failure(reloadFailure);
          if (token?.isCancelled ?? false) return _cancelled;
          response = await _channel.invokeMethod<String>(method, callArgs);
        }
        if (response == null || response.trim().isEmpty) {
          return const Failure(
            ParsingFailure('Local LLM returned an empty response.'),
          );
        }
        logLocalLlm('generation', {
          'model': spec.id,
          'method': method,
          'outputChars': response.length,
          'durationMs': stopwatch.elapsedMilliseconds,
          'grammar': true,
        });
        return Success(response);
      } on MissingPluginException catch (error) {
        return Failure(
          PlatformFailure(
            'Local LLM runtime channel unavailable.',
            cause: error,
          ),
        );
      } on PlatformException catch (error) {
        if (error.code == 'CANCELLED') {
          logLocalLlm('generation_cancelled', {
            'model': spec.id,
            'method': method,
            'durationMs': stopwatch.elapsedMilliseconds,
          });
          return _cancelled;
        }
        logLocalLlm('generation_failed', {
          'model': spec.id,
          'code': error.code,
          'durationMs': stopwatch.elapsedMilliseconds,
        });
        return Failure(
          PlatformFailure(
            'Local LLM inference failed: ${error.message}',
            cause: error,
          ),
        );
      } finally {
        stopListening?.call();
        _pendingGenerations--;
        if (_inBackground &&
            _pendingGenerations == 0 &&
            _backgroundWorkCount == 0) {
          await _unloadNow(LlmUnloadReason.background);
        } else if (!_inBackground && _backgroundWorkCount == 0) {
          _scheduleIdleUnload();
        }
      }
    });
  }

  static const Failure<String> _cancelled = Failure(
    CancelledFailure('Local LLM generation was cancelled.'),
  );

  Future<void> _cancelNative() async {
    try {
      await _channel.invokeMethod<void>('cancelGeneration');
    } on MissingPluginException {
      // Nothing native to cancel.
    } on PlatformException {
      // Native has no running generation.
    }
  }

  Future<PlatformFailure?> _ensureLoaded(LocalModelSpec spec) async {
    if (_loaded) return null;
    if (!await isSupported()) {
      logLocalLlm('extractor_skipped', {
        'id': 'local_llm',
        'reason': 'unsupported_device',
      });
      return const PlatformFailure(
        'On-device AI is not supported on this device.',
      );
    }
    final path = _path!;
    final stopwatch = Stopwatch()..start();
    try {
      await _channel.invokeMethod<void>('loadModel', {
        'path': path,
        'contextTokens': _contextTokens,
        'threads': threads,
      });
      _loaded = true;
      logLocalLlm('model_load', {
        'model': spec.id,
        'bytes': _fileLength(path),
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      return null;
    } on MissingPluginException catch (error) {
      return PlatformFailure(
        'Local LLM runtime channel unavailable.',
        cause: error,
      );
    } on PlatformException catch (error) {
      logLocalLlm('extractor_skipped', {
        'id': 'local_llm',
        'reason': 'load_failed',
      });
      logLocalLlm('model_load_failed', {
        'model': spec.id,
        'code': error.code,
        'durationMs': stopwatch.elapsedMilliseconds,
      });
      return PlatformFailure(
        'Failed to load local LLM: ${error.message}',
        cause: error,
      );
    }
  }

  static int _fileLength(String path) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  void _scheduleIdleUnload() {
    _idleTimer?.cancel();
    if (_disposed) return;
    _idleTimer = Timer(idleTimeout, () => unload(LlmUnloadReason.idle));
  }
}
