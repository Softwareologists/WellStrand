import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:phr/features/parsing/domain/onnx_runtime_port.dart';

class FlutterOnnxRuntimeAdapter implements OnnxRuntimePort {
  FlutterOnnxRuntimeAdapter({OnnxRuntime? runtime})
    : _runtime = runtime ?? OnnxRuntime();

  final OnnxRuntime _runtime;

  @override
  Future<OnnxSessionPort> createSessionFromFile(String path) async {
    final session = await _runtime.createSession(path);
    return _FlutterOnnxSessionAdapter(session);
  }

  @override
  Future<OnnxSessionPort> createSessionFromAsset(String assetKey) async {
    final session = await _runtime.createSessionFromAsset(assetKey);
    return _FlutterOnnxSessionAdapter(session);
  }
}

class _FlutterOnnxSessionAdapter implements OnnxSessionPort {
  _FlutterOnnxSessionAdapter(this._session);

  final OrtSession _session;

  @override
  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> inputs) async {
    final ortInputs = <String, OrtValue>{};
    Map<String, OrtValue>? ortOutputs;
    try {
      for (final entry in inputs.entries) {
        final t = entry.value;
        ortInputs[entry.key] = switch (t.type) {
          OnnxTensorType.float32 => await OrtValue.fromList(
            t.float32Data ?? Float32List(0),
            t.shape,
          ),
          OnnxTensorType.int64 => await OrtValue.fromList(
            t.int64Data ?? Int64List(0),
            t.shape,
          ),
          OnnxTensorType.boolType => await OrtValue.fromList(
            t.boolData ?? const <bool>[],
            t.shape,
          ),
        };
      }

      ortOutputs = await _session.run(ortInputs);
      final out = <String, OnnxTensor>{};
      for (final entry in ortOutputs.entries) {
        final val = entry.value;
        final shape = List<int>.from(val.shape);
        final flat = await val.asFlattenedList();
        if (flat.isNotEmpty && flat.first is bool) {
          out[entry.key] = OnnxTensor.boolTensor([
            for (final e in flat) e == true,
          ], shape);
        } else if (flat.isNotEmpty && flat.first is int) {
          out[entry.key] = OnnxTensor.int64(
            Int64List.fromList([for (final e in flat) (e as num).toInt()]),
            shape,
          );
        } else {
          out[entry.key] = OnnxTensor.float32(
            Float32List.fromList([for (final e in flat) (e as num).toDouble()]),
            shape,
          );
        }
      }
      return out;
    } finally {
      for (final v in ortInputs.values) {
        await v.dispose();
      }
      if (ortOutputs != null) {
        for (final v in ortOutputs.values) {
          await v.dispose();
        }
      }
    }
  }

  @override
  Future<void> dispose() => _session.close();
}
