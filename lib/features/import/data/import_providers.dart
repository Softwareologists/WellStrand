import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phr/core/storage/storage_providers.dart';
import 'package:phr/features/import/data/drift_pending_import_store.dart';
import 'package:phr/features/import/domain/pending_import_store.dart';

final pendingImportStoreProvider = Provider<PendingImportStore>(
  (ref) => DriftPendingImportStore(
    db: ref.watch(appDatabaseProvider),
    compressionCodec: ref.watch(compressionCodecProvider),
    payloadCodec: ref.watch(compressedPayloadCodecProvider),
  ),
);
