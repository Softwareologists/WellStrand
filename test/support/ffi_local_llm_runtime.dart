import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/llm_cancel_token.dart';
import 'package:phr/features/parsing/domain/local_llm_extractor.dart';

final class _VlStats extends Struct {
  @Int32()
  external int promptTokens;

  @Int32()
  external int outputTokens;

  @Int64()
  external int durationMs;

  @Int32()
  external int cachedPromptTokens;
}

typedef _VlIsSupportedNative = Int32 Function();
typedef _VlIsSupportedDart = int Function();

typedef _VlLoadNative = Pointer<Void> Function(
  Pointer<Utf8> path,
  Int32 nCtx,
  Int32 nThreads,
  Pointer<Utf8> err,
  Size errLen,
);
typedef _VlLoadDart = Pointer<Void> Function(
  Pointer<Utf8> path,
  int nCtx,
  int nThreads,
  Pointer<Utf8> err,
  int errLen,
);

typedef _VlGenerateNative = Pointer<Utf8> Function(
  Pointer<Void> model,
  Pointer<Utf8> systemPrompt,
  Pointer<Utf8> userPrompt,
  Pointer<Utf8> jsonSchema,
  Int32 maxTokens,
  Float temperature,
  Pointer<_VlStats> stats,
  Pointer<Utf8> err,
  Size errLen,
);
typedef _VlGenerateDart = Pointer<Utf8> Function(
  Pointer<Void> model,
  Pointer<Utf8> systemPrompt,
  Pointer<Utf8> userPrompt,
  Pointer<Utf8> jsonSchema,
  int maxTokens,
  double temperature,
  Pointer<_VlStats> stats,
  Pointer<Utf8> err,
  int errLen,
);

typedef _VlBackendInfoNative = Size Function(
  Pointer<Void> model,
  Pointer<Utf8> buf,
  Size bufLen,
);
typedef _VlBackendInfoDart = int Function(
  Pointer<Void> model,
  Pointer<Utf8> buf,
  int bufLen,
);

typedef _VlModelVoidNative = Void Function(Pointer<Void> model);
typedef _VlModelVoidDart = void Function(Pointer<Void> model);

typedef _VlFreeStringNative = Void Function(Pointer<Utf8> s);
typedef _VlFreeStringDart = void Function(Pointer<Utf8> s);

class FfiLlmCallRecord {
  const FfiLlmCallRecord({
    required this.promptTokens,
    required this.cachedPromptTokens,
    required this.outputTokens,
    required this.durationMs,
    required this.cancelled,
    required this.error,
    required this.outputChars,
  });

  final int promptTokens;
  final int cachedPromptTokens;
  final int outputTokens;
  final int durationMs;
  final bool cancelled;
  final String? error;
  final int outputChars;
}

class _NativeGenerateReply {
  const _NativeGenerateReply({
    required this.output,
    required this.error,
    required this.promptTokens,
    required this.cachedPromptTokens,
    required this.outputTokens,
    required this.durationMs,
  });

  final String? output;
  final String? error;
  final int promptTokens;
  final int cachedPromptTokens;
  final int outputTokens;
  final int durationMs;
}

Future<_NativeGenerateReply> _spawnGenerate({
  required String libraryPath,
  required int handleAddress,
  required String systemPrompt,
  required String userPrompt,
  required String jsonSchema,
  required int maxTokens,
  required double temperature,
}) => Isolate.run(
  () => _runNativeGenerate(
    libraryPath: libraryPath,
    handleAddress: handleAddress,
    systemPrompt: systemPrompt,
    userPrompt: userPrompt,
    jsonSchema: jsonSchema,
    maxTokens: maxTokens,
    temperature: temperature,
  ),
);

_NativeGenerateReply _runNativeGenerate({
  required String libraryPath,
  required int handleAddress,
  required String systemPrompt,
  required String userPrompt,
  required String jsonSchema,
  required int maxTokens,
  required double temperature,
}) {
  final lib = DynamicLibrary.open(libraryPath);
  final generate = lib.lookupFunction<_VlGenerateNative, _VlGenerateDart>(
    'vl_generate',
  );
  final freeString = lib.lookupFunction<_VlFreeStringNative, _VlFreeStringDart>(
    'vl_free_string',
  );

  const errLen = 512;
  final sysPtr = systemPrompt.toNativeUtf8();
  final usrPtr = userPrompt.toNativeUtf8();
  final schemaPtr = jsonSchema.isEmpty ? nullptr : jsonSchema.toNativeUtf8();
  final statsPtr = calloc<_VlStats>();
  final errPtr = calloc<Uint8>(errLen).cast<Utf8>();

  try {
    final outPtr = generate(
      Pointer<Void>.fromAddress(handleAddress),
      sysPtr,
      usrPtr,
      schemaPtr,
      maxTokens,
      temperature,
      statsPtr,
      errPtr,
      errLen,
    );
    final stats = statsPtr.ref;
    if (outPtr == nullptr) {
      final errMsg = errPtr.toDartString();
      return _NativeGenerateReply(
        output: null,
        error: errMsg.isEmpty ? 'unknown native error' : errMsg,
        promptTokens: stats.promptTokens,
        cachedPromptTokens: stats.cachedPromptTokens,
        outputTokens: stats.outputTokens,
        durationMs: stats.durationMs,
      );
    }
    try {
      return _NativeGenerateReply(
        output: outPtr.toDartString(),
        error: null,
        promptTokens: stats.promptTokens,
        cachedPromptTokens: stats.cachedPromptTokens,
        outputTokens: stats.outputTokens,
        durationMs: stats.durationMs,
      );
    } finally {
      freeString(outPtr);
    }
  } finally {
    calloc.free(sysPtr);
    calloc.free(usrPtr);
    if (schemaPtr != nullptr) calloc.free(schemaPtr);
    calloc.free(statsPtr);
    calloc.free(errPtr);
  }
}

/// Test-only [LocalLlmRuntime] that binds directly to the host-built
/// `libphr_llm` shared library over `dart:ffi`, running decode on a worker
/// isolate so timeouts and [LlmCancelToken] stay responsive without an emulator.
class FfiLocalLlmRuntime implements LocalLlmRuntime {
  FfiLocalLlmRuntime({
    required this.libraryPath,
    required this.modelPath,
    this.contextTokens = 4096,
    this.maxTokens = 2048,
    this.threads = 4,
    this.temperature = 0.0,
  });

  final String libraryPath;
  final String modelPath;
  final int contextTokens;
  final int maxTokens;
  final int threads;
  final double temperature;

  final List<FfiLlmCallRecord> calls = [];

  DynamicLibrary? _lib;
  int _handleAddress = 0;
  String _backendInfo = '';
  Future<void> _queue = Future<void>.value();

  String get backendInfo => _backendInfo;

  Future<void> get idle => _queue;

  @override
  bool get isAvailable =>
      File(libraryPath).existsSync() && File(modelPath).existsSync();

  DynamicLibrary _openLib() => _lib ??= DynamicLibrary.open(libraryPath);

  Future<Result<void>> ensureLoaded() => _enqueue(_ensureLoadedLocked);

  Result<void> _ensureLoadedLocked() {
    if (_handleAddress != 0) return const Success(null);
    if (!isAvailable) {
      return Failure(
        PlatformFailure(
          'Missing native library ($libraryPath) or model ($modelPath).',
        ),
      );
    }
    final lib = _openLib();
    final isSupported = lib
        .lookupFunction<_VlIsSupportedNative, _VlIsSupportedDart>(
          'vl_is_supported',
        );
    if (isSupported() == 0) {
      return const Failure(
        PlatformFailure('Native library reports no LLM support.'),
      );
    }
    final load = lib.lookupFunction<_VlLoadNative, _VlLoadDart>('vl_load');
    final backendInfoFn = lib
        .lookupFunction<_VlBackendInfoNative, _VlBackendInfoDart>(
          'vl_backend_info',
        );

    const errLen = 512;
    const infoLen = 256;
    final pathPtr = modelPath.toNativeUtf8();
    final errPtr = calloc<Uint8>(errLen).cast<Utf8>();
    final infoPtr = calloc<Uint8>(infoLen).cast<Utf8>();
    try {
      final model = load(pathPtr, contextTokens, threads, errPtr, errLen);
      if (model == nullptr) {
        final msg = errPtr.toDartString();
        return Failure(PlatformFailure('Failed to load native LLM: $msg'));
      }
      _handleAddress = model.address;
      backendInfoFn(model, infoPtr, infoLen);
      _backendInfo = infoPtr.toDartString();
      return const Success(null);
    } finally {
      calloc.free(pathPtr);
      calloc.free(errPtr);
      calloc.free(infoPtr);
    }
  }

  @override
  Future<Result<String>> generateStructuredJson({
    required String systemPrompt,
    required String userPrompt,
    required String jsonSchema,
  }) {
    final token = LlmCancelToken.current;
    return _enqueue(() async {
      if (token?.isCancelled ?? false) {
        return const Failure(
          CancelledFailure('Local LLM generation was cancelled.'),
        );
      }
      final loaded = _ensureLoadedLocked();
      if (loaded is Failure<void>) return Failure(loaded.error);
      if (token?.isCancelled ?? false) {
        return const Failure(
          CancelledFailure('Local LLM generation was cancelled.'),
        );
      }

      final lib = _openLib();
      final resetCancel = lib
          .lookupFunction<_VlModelVoidNative, _VlModelVoidDart>(
            'vl_reset_cancel',
          );
      final cancel = lib.lookupFunction<_VlModelVoidNative, _VlModelVoidDart>(
        'vl_cancel',
      );
      final handlePtr = Pointer<Void>.fromAddress(_handleAddress);
      resetCancel(handlePtr);
      final removeListener = token?.addListener(() => cancel(handlePtr));
      final libPath = libraryPath;
      final handleAddr = _handleAddress;
      final nMaxTokens = maxTokens;
      final temp = temperature;

      try {
        final reply = await _spawnGenerate(
          libraryPath: libPath,
          handleAddress: handleAddr,
          systemPrompt: systemPrompt,
          userPrompt: userPrompt,
          jsonSchema: jsonSchema,
          maxTokens: nMaxTokens,
          temperature: temp,
        );
        final cancelled = reply.error == 'cancelled';
        calls.add(
          FfiLlmCallRecord(
            promptTokens: reply.promptTokens,
            cachedPromptTokens: reply.cachedPromptTokens,
            outputTokens: reply.outputTokens,
            durationMs: reply.durationMs,
            cancelled: cancelled,
            error: reply.error,
            outputChars: reply.output?.length ?? 0,
          ),
        );
        if (reply.error != null) {
          if (cancelled) {
            return const Failure(
              CancelledFailure('Local LLM generation was cancelled.'),
            );
          }
          return Failure(
            PlatformFailure('Local LLM inference failed: ${reply.error}'),
          );
        }
        return Success(reply.output ?? '');
      } finally {
        removeListener?.call();
      }
    });
  }

  @override
  Future<void> unload(LlmUnloadReason reason) {
    return _enqueue(() async {
      if (_handleAddress == 0) return;
      final lib = _openLib();
      final unloadFn = lib.lookupFunction<_VlModelVoidNative, _VlModelVoidDart>(
        'vl_unload',
      );
      unloadFn(Pointer<Void>.fromAddress(_handleAddress));
      _handleAddress = 0;
      _backendInfo = '';
    });
  }

  Future<T> _enqueue<T>(FutureOr<T> Function() task) {
    final result = _queue.then((_) => task());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
