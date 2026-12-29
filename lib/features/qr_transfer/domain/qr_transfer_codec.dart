import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/storage/compression_codec.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/qr_transfer/domain/qr_transfer_models.dart';

class QrTransferCodec {
  const QrTransferCodec({required this.compressionCodec});

  static const String protocolPrefix = 'VAQR1';
  static const int defaultMaxChunkBytes = 280;

  final CompressionCodec compressionCodec;

  Future<Result<QrTransferPacket>> encodeBundle({
    required FhirBundle bundle,
    required ExportScope scope,
    String? profileName,
    int maxChunkBytes = defaultMaxChunkBytes,
  }) async {
    if (maxChunkBytes <= 0) {
      return const Failure(
        ValidationFailure(
          'QR chunk size must be positive.',
          code: AppFailureCode.qrChunkSizeInvalid,
        ),
      );
    }

    final rawJson = Uint8List.fromList(
      utf8.encode(jsonEncode(bundle.toJson())),
    );
    final compressedResult = await compressionCodec.compress(rawJson);
    if (compressedResult is Failure<Uint8List>) {
      return Failure(compressedResult.error);
    }
    final compressed = (compressedResult as Success<Uint8List>).value;

    final fullDigest = sha256.convert(compressed).toString();
    final payloadDigest = fullDigest.substring(0, 32);
    final sessionId = fullDigest.substring(0, 8);

    final totalFrames = compressed.isEmpty
        ? 1
        : (compressed.length + maxChunkBytes - 1) ~/ maxChunkBytes;
    final frames = <QrTransferFrame>[];

    for (var i = 0; i < totalFrames; i++) {
      final start = i * maxChunkBytes;
      final end = (start + maxChunkBytes > compressed.length)
          ? compressed.length
          : start + maxChunkBytes;
      final slice = Uint8List.sublistView(compressed, start, end);
      final chunkBase64Url = base64Url.encode(slice);
      final frameIndex = i + 1;
      final checksum = computeFrameChecksum(
        sessionId: sessionId,
        frameIndex: frameIndex,
        totalFrames: totalFrames,
        payloadDigest: payloadDigest,
        chunkBase64Url: chunkBase64Url,
      );
      final rawWireText =
          '$protocolPrefix|$sessionId|$frameIndex/$totalFrames|$payloadDigest|$checksum|$chunkBase64Url';
      frames.add(
        QrTransferFrame(
          sessionId: sessionId,
          frameIndex: frameIndex,
          totalFrames: totalFrames,
          payloadDigest: payloadDigest,
          frameChecksum: checksum,
          chunkBase64Url: chunkBase64Url,
          rawWireText: rawWireText,
        ),
      );
    }

    return Success(
      QrTransferPacket(
        sessionId: sessionId,
        scope: scope,
        payloadDigest: payloadDigest,
        rawJsonBytes: rawJson.length,
        compressedBytes: compressed.length,
        frames: frames,
        profileName: profileName,
      ),
    );
  }

  QrTransferReassembler createReassembler() =>
      QrTransferReassembler(compressionCodec: compressionCodec);

  static String computeFrameChecksum({
    required String sessionId,
    required int frameIndex,
    required int totalFrames,
    required String payloadDigest,
    required String chunkBase64Url,
  }) {
    final canonical =
        '$protocolPrefix|$sessionId|$frameIndex/$totalFrames|$payloadDigest|$chunkBase64Url';
    return sha256.convert(utf8.encode(canonical)).toString().substring(0, 8);
  }
}

class QrTransferReassembler {
  QrTransferReassembler({required this.compressionCodec});

  final CompressionCodec compressionCodec;

  String? _sessionId;
  int _totalFrames = 0;
  String? _payloadDigest;
  final Map<int, Uint8List> _chunks = {};

  String? get sessionId => _sessionId;
  int get totalFrames => _totalFrames;
  int get receivedCount => _chunks.length;
  bool get isComplete => _totalFrames > 0 && _chunks.length == _totalFrames;

  void reset() {
    _sessionId = null;
    _totalFrames = 0;
    _payloadDigest = null;
    _chunks.clear();
  }

  QrReassemblyProgress ingestFrame(String rawWireText) {
    final trimmed = rawWireText.trim();
    final parts = trimmed.split('|');
    if (parts.length != 6 || parts[0] != QrTransferCodec.protocolPrefix) {
      return _progress(
        QrFrameIngestStatus.rejectedInvalidFormat,
        errorMessage: 'Scanned QR code is not a ${Brand.name} transfer frame.',
      );
    }

    final sessionId = parts[1];
    final indexAndTotal = parts[2].split('/');
    final payloadDigest = parts[3];
    final checksum = parts[4];
    final chunkBase64Url = parts[5];

    if (sessionId.isEmpty ||
        indexAndTotal.length != 2 ||
        payloadDigest.length != 32 ||
        checksum.length != 8) {
      return _progress(
        QrFrameIngestStatus.rejectedInvalidFormat,
        errorMessage: 'Transfer frame header is malformed.',
      );
    }

    final frameIndex = int.tryParse(indexAndTotal[0]);
    final totalFrames = int.tryParse(indexAndTotal[1]);
    if (frameIndex == null ||
        totalFrames == null ||
        totalFrames <= 0 ||
        frameIndex < 1 ||
        frameIndex > totalFrames) {
      return _progress(
        QrFrameIngestStatus.rejectedInvalidFormat,
        errorMessage: 'Transfer frame index is out of bounds.',
      );
    }

    final expectedChecksum = QrTransferCodec.computeFrameChecksum(
      sessionId: sessionId,
      frameIndex: frameIndex,
      totalFrames: totalFrames,
      payloadDigest: payloadDigest,
      chunkBase64Url: chunkBase64Url,
    );
    if (checksum != expectedChecksum) {
      return _progress(
        QrFrameIngestStatus.rejectedChecksumMismatch,
        errorMessage:
            'Frame $frameIndex failed checksum verification and was ignored.',
      );
    }

    final Uint8List chunkBytes;
    try {
      chunkBytes = base64Url.decode(chunkBase64Url);
    } on FormatException {
      return _progress(
        QrFrameIngestStatus.rejectedInvalidFormat,
        errorMessage: 'Frame $frameIndex has invalid payload encoding.',
      );
    }

    if (_sessionId == null) {
      _sessionId = sessionId;
      _totalFrames = totalFrames;
      _payloadDigest = payloadDigest;
    } else if (_sessionId != sessionId ||
        _totalFrames != totalFrames ||
        _payloadDigest != payloadDigest) {
      return _progress(
        QrFrameIngestStatus.rejectedSessionMismatch,
        errorMessage: 'Frame belongs to a different transfer session.',
      );
    }

    if (_chunks.containsKey(frameIndex)) {
      return _progress(QrFrameIngestStatus.duplicate);
    }

    _chunks[frameIndex] = chunkBytes;
    return _progress(QrFrameIngestStatus.accepted);
  }

  Future<Result<FhirBundle>> assembleAndDecode() async {
    if (!isComplete) {
      return Failure(
        ValidationFailure(
          'Transfer is incomplete: received ${_chunks.length} of $_totalFrames frames.',
        ),
      );
    }

    final builder = BytesBuilder(copy: false);
    for (var i = 1; i <= _totalFrames; i++) {
      final chunk = _chunks[i];
      if (chunk == null) {
        return Failure(
          ValidationFailure(
            'Missing frame $i during assembly.',
            code: AppFailureCode.qrMissingFrame,
            params: {'frame': i},
          ),
        );
      }
      builder.add(chunk);
    }
    final compressed = builder.takeBytes();

    final actualDigest = sha256.convert(compressed).toString().substring(0, 32);
    if (actualDigest != _payloadDigest) {
      return const Failure(
        ValidationFailure(
          'Reassembled transfer failed integrity verification. Reset and scan again.',
        ),
      );
    }

    final decompressedResult = await compressionCodec.decompress(compressed);
    if (decompressedResult is Failure<Uint8List>) {
      return Failure(decompressedResult.error);
    }
    final jsonBytes = (decompressedResult as Success<Uint8List>).value;

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(jsonBytes));
    } on FormatException catch (error) {
      return Failure(
        ValidationFailure(
          'Decoded transfer payload is not valid JSON: ${error.message}',
          cause: error,
        ),
      );
    }
    if (decoded is! Map<String, Object?>) {
      return const Failure(
        ValidationFailure(
          'Decoded transfer payload is not a FHIR Bundle.',
          code: AppFailureCode.qrPayloadNotBundle,
        ),
      );
    }

    return FhirBundle.fromJson(decoded);
  }

  QrReassemblyProgress _progress(
    QrFrameIngestStatus status, {
    String? errorMessage,
  }) {
    final received = _chunks.keys.toSet();
    final missing = <int>[
      for (var i = 1; i <= _totalFrames; i++)
        if (!received.contains(i)) i,
    ];
    return QrReassemblyProgress(
      status: status,
      receivedCount: received.length,
      totalFrames: _totalFrames,
      receivedIndices: received,
      missingIndices: missing,
      sessionId: _sessionId,
      errorMessage: errorMessage,
    );
  }
}
