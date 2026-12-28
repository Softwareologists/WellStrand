import 'dart:typed_data';

enum OnnxTensorType { float32, int64, boolType }

/// Pure-Dart tensor carrier decoupling domain inference code from any native
/// ONNX Runtime plugin.
class OnnxTensor {
  const OnnxTensor._({
    required this.type,
    required this.shape,
    this.float32Data,
    this.int64Data,
    this.boolData,
  });

  factory OnnxTensor.float32(Float32List data, List<int> shape) => OnnxTensor._(
    type: OnnxTensorType.float32,
    shape: List.unmodifiable(shape),
    float32Data: data,
  );

  factory OnnxTensor.int64(Int64List data, List<int> shape) => OnnxTensor._(
    type: OnnxTensorType.int64,
    shape: List.unmodifiable(shape),
    int64Data: data,
  );

  factory OnnxTensor.boolTensor(List<bool> data, List<int> shape) =>
      OnnxTensor._(
        type: OnnxTensorType.boolType,
        shape: List.unmodifiable(shape),
        boolData: data,
      );

  final OnnxTensorType type;
  final List<int> shape;
  final Float32List? float32Data;
  final Int64List? int64Data;
  final List<bool>? boolData;
}

abstract interface class OnnxSessionPort {
  Future<Map<String, OnnxTensor>> run(Map<String, OnnxTensor> inputs);

  Future<void> dispose();
}

abstract interface class OnnxRuntimePort {
  Future<OnnxSessionPort> createSessionFromFile(String path);

  Future<OnnxSessionPort> createSessionFromAsset(String assetKey);
}
