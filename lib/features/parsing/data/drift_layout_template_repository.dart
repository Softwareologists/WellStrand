import 'package:drift/drift.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';

class DriftLayoutTemplateRepository implements LayoutTemplateRepository {
  const DriftLayoutTemplateRepository({
    required this._db,
    required this._payloadCodec,
  });

  final AppDatabase _db;
  final CompressedPayloadCodec _payloadCodec;

  @override
  Future<Result<VendorLayoutTemplates?>> findByVendorSignature(
    String vendorSignature,
  ) async {
    try {
      final vendorKey = LayoutFingerprinter.computeVendorKey(vendorSignature);
      final row = await (_db.select(
        _db.layoutTemplates,
      )..where((t) => t.layoutHash.equals(vendorKey))).getSingleOrNull();
      if (row == null) return const Success(null);
      return await _decodeRow(row);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to query vendor layout templates: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<VendorLayoutTemplates>>> listAllVendors() async {
    try {
      final rows = await (_db.select(
        _db.layoutTemplates,
      )..orderBy([(t) => OrderingTerm.asc(t.rowId)])).get();
      final vendors = <VendorLayoutTemplates>[];
      for (final row in rows) {
        final decoded = await _decodeRow(row);
        if (decoded is Failure<VendorLayoutTemplates>) {
          return Failure(decoded.error);
        }
        vendors.add((decoded as Success<VendorLayoutTemplates>).value);
      }
      return Success(vendors);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to list vendor layout templates: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<VendorLayoutTemplates>> upsertVendorPageTemplates({
    required String vendorSignature,
    required List<LearnedPageTemplate> pageTemplates,
    Map<String, LearnedLabelRule> labelRules = const {},
    DateTime? updatedAt,
  }) async {
    if (pageTemplates.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Cannot save vendor mapping with zero page templates.',
        ),
      );
    }

    try {
      return await _db.transaction(() async {
        final existingResult = await findByVendorSignature(vendorSignature);
        if (existingResult is Failure<VendorLayoutTemplates?>) {
          return Failure(existingResult.error);
        }
        final existing =
            (existingResult as Success<VendorLayoutTemplates?>).value;
        final vendorKey = LayoutFingerprinter.computeVendorKey(vendorSignature);
        final now = (updatedAt ?? DateTime.now()).toUtc();

        final Map<String, LearnedPageTemplate> mergedPages;
        if (existing == null) {
          mergedPages = {
            for (final pt in pageTemplates)
              pt.pageLayoutHash: pt.copyWith(updatedAt: now),
          };
        } else {
          mergedPages = Map<String, LearnedPageTemplate>.from(
            existing.pageTemplates,
          );
          for (final pt in pageTemplates) {
            final prev = mergedPages[pt.pageLayoutHash];
            mergedPages[pt.pageLayoutHash] = prev == null
                ? pt.copyWith(updatedAt: now)
                : pt.copyWith(
                    confirmedCount: prev.confirmedCount + 1,
                    updatedAt: now,
                  );
          }
        }

        final mergedVendor = VendorLayoutTemplates(
          id: existing?.id ?? 'vnd-${vendorKey.substring(0, 16)}',
          vendorSignature: vendorSignature,
          vendorKey: vendorKey,
          pageTemplates: mergedPages,
          labelRules: existing == null
              ? Map<String, LearnedLabelRule>.from(labelRules)
              : {...existing.labelRules, ...labelRules},
          confirmedCount: existing == null ? 1 : existing.confirmedCount + 1,
          updatedAt: now,
        );

        final saveResult = await _persistVendor(mergedVendor);
        if (saveResult is Failure<void>) {
          return Failure(saveResult.error);
        }
        return Success(mergedVendor);
      });
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save vendor layout templates: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deletePageTemplate({
    required String vendorId,
    required String pageLayoutHash,
  }) async {
    try {
      return await _db.transaction(() async {
        final row = await (_db.select(
          _db.layoutTemplates,
        )..where((t) => t.id.equals(vendorId))).getSingleOrNull();
        if (row == null) return const Success(null);

        final decoded = await _decodeRow(row);
        if (decoded is Failure<VendorLayoutTemplates>) {
          return Failure(decoded.error);
        }
        final vendor = (decoded as Success<VendorLayoutTemplates>).value;
        final remainingPages = Map<String, LearnedPageTemplate>.from(
          vendor.pageTemplates,
        )..remove(pageLayoutHash);

        if (remainingPages.isEmpty) {
          return await deleteVendor(vendorId);
        }

        final updatedVendor = vendor.copyWith(
          pageTemplates: remainingPages,
          updatedAt: DateTime.now().toUtc(),
        );
        return await _persistVendor(updatedVendor);
      });
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete page template: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<void>> deleteVendor(String vendorId) async {
    try {
      await (_db.delete(
        _db.layoutTemplates,
      )..where((t) => t.id.equals(vendorId))).go();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to delete vendor templates: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteAll() async {
    try {
      await _db.delete(_db.layoutTemplates).go();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to reset layout templates: $error',
          cause: error,
        ),
      );
    }
  }

  Future<Result<void>> _persistVendor(VendorLayoutTemplates vendor) async {
    final encoded = await _payloadCodec.encodeJson(vendor.payloadToJson());
    if (encoded is Failure<Uint8List>) {
      return Failure(encoded.error);
    }
    final compressedBytes = (encoded as Success<Uint8List>).value;

    await _db
        .into(_db.layoutTemplates)
        .insertOnConflictUpdate(
          LayoutTemplatesCompanion.insert(
            id: vendor.id,
            layoutHash: vendor.vendorKey,
            templatePayload: compressedBytes,
            confirmedCount: Value(vendor.confirmedCount),
            updatedAt: vendor.updatedAt.millisecondsSinceEpoch,
          ),
        );
    return const Success(null);
  }

  Future<Result<VendorLayoutTemplates>> _decodeRow(LayoutTemplate row) async {
    final decoded = await _payloadCodec.decodeJson(row.templatePayload);
    return decoded.when(
      success: (payload) => Success(
        VendorLayoutTemplates.fromStorageRow(
          id: row.id,
          vendorKey: row.layoutHash,
          confirmedCount: row.confirmedCount,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(
            row.updatedAt,
            isUtc: true,
          ),
          payload: payload,
        ),
      ),
      failure: Failure.new,
    );
  }
}
