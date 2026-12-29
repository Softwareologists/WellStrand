import 'package:drift/drift.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/compression_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/pending_import_codec.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';

class DriftPendingImportStore implements PendingImportStore {
  DriftPendingImportStore({
    required this._db,
    required this._compressionCodec,
    required this._payloadCodec,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String _activeRowId = 'active';

  final AppDatabase _db;
  final CompressionCodec _compressionCodec;
  final CompressedPayloadCodec _payloadCodec;
  final DateTime Function() _now;

  @override
  Future<Result<PendingImportSession?>> load() async {
    try {
      final row = await (_db.select(
        _db.pendingImports,
      )..where((t) => t.id.equals(_activeRowId))).getSingleOrNull();
      if (row == null) return const Success(null);

      final pdfResult = await _compressionCodec.decompress(row.compressedPdf);
      if (pdfResult is Failure<Uint8List>) return Failure(pdfResult.error);

      final docResult = await _payloadCodec.decodeJson(row.compressedDocument);
      if (docResult is Failure<Map<String, Object?>>) {
        return Failure(docResult.error);
      }

      final draftResult = await _payloadCodec.decodeJson(row.compressedDraft);
      if (draftResult is Failure<Map<String, Object?>>) {
        return Failure(draftResult.error);
      }

      final document = decodeIngestedPdfDocument(
        (docResult as Success<Map<String, Object?>>).value,
      );
      final draftState = decodePendingImportDraftState(
        (draftResult as Success<Map<String, Object?>>).value,
      );
      return Success(
        PendingImportSession(
          profileId: row.profileId,
          fileName: row.fileName,
          pdfBytes: (pdfResult as Success<Uint8List>).value,
          document: document,
          draftState: draftState,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row.updatedAt,
            isUtc: true,
          ),
        ),
      );
    } on Object catch (error) {
      return Failure(
        StorageFailure('Failed to load pending import: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> save(PendingImportSession session) async {
    try {
      final pdfResult = await _compressionCodec.compress(session.pdfBytes);
      if (pdfResult is Failure<Uint8List>) return Failure(pdfResult.error);

      final docResult = await _payloadCodec.encodeJson(
        encodeIngestedPdfDocument(session.document),
      );
      if (docResult is Failure<Uint8List>) return Failure(docResult.error);

      final draftResult = await _payloadCodec.encodeJson(
        encodePendingImportDraftState(session.draftState),
      );
      if (draftResult is Failure<Uint8List>) return Failure(draftResult.error);

      await _db
          .into(_db.pendingImports)
          .insertOnConflictUpdate(
            PendingImportsCompanion.insert(
              id: _activeRowId,
              profileId: session.profileId,
              fileName: session.fileName,
              pdfSha256: session.document.sha256,
              compressedPdf: (pdfResult as Success<Uint8List>).value,
              compressedDocument: (docResult as Success<Uint8List>).value,
              compressedDraft: (draftResult as Success<Uint8List>).value,
              updatedAt: session.updatedAt.toUtc().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } on Object catch (error) {
      return Failure(
        StorageFailure('Failed to save pending import: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> updateDraft(PendingImportDraftState draftState) async {
    try {
      final draftResult = await _payloadCodec.encodeJson(
        encodePendingImportDraftState(draftState),
      );
      if (draftResult is Failure<Uint8List>) return Failure(draftResult.error);

      final updatedAt = _now().toUtc().millisecondsSinceEpoch;
      await (_db.update(
        _db.pendingImports,
      )..where((t) => t.id.equals(_activeRowId))).write(
        PendingImportsCompanion(
          compressedDraft: Value((draftResult as Success<Uint8List>).value),
          updatedAt: Value(updatedAt),
        ),
      );
      return const Success(null);
    } on Object catch (error) {
      return Failure(
        StorageFailure('Failed to update pending import: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> clear() async {
    try {
      await _db.delete(_db.pendingImports).go();
      return const Success(null);
    } on Object catch (error) {
      return Failure(
        StorageFailure('Failed to clear pending import: $error', cause: error),
      );
    }
  }
}
