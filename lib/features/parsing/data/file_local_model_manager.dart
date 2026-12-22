import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/domain/device_capability.dart';
import 'package:phr/features/parsing/domain/local_llm_log.dart';
import 'package:phr/features/parsing/domain/local_model_models.dart';
import 'package:phr/features/parsing/domain/model_compatibility_evaluator.dart';
import 'package:path/path.dart' as p;

class FileLocalModelManager implements LocalModelManager {
  FileLocalModelManager({
    required this._modelsDir,
    required this._db,
    List<LocalModelSpec>? catalog,
    this._capabilityService,
    this._compatibilityEvaluator = const ModelCompatibilityEvaluator(),
  }) : _catalog = catalog ?? LocalModelCatalog.builtIn;

  static const String _activeModelKey = 'active_local_model_id';
  static const String _declinedKeyPrefix = 'ai_model_declined:';

  final Directory _modelsDir;
  final AppDatabase _db;
  final List<LocalModelSpec> _catalog;
  final DeviceCapabilityService? _capabilityService;
  final ModelCompatibilityEvaluator _compatibilityEvaluator;

  @override
  List<LocalModelSpec> get catalog => _catalog;

  @override
  Future<Result<String?>> getActiveModelId() async {
    try {
      final row = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_activeModelKey))).getSingleOrNull();
      return Success(row?.value);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read active local model: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> setActiveModelId(String? modelId) async {
    try {
      if (modelId == null) {
        await (_db.delete(
          _db.syncState,
        )..where((s) => s.key.equals(_activeModelKey))).go();
        return const Success(null);
      }

      final spec = _findSpec(modelId);
      if (spec == null) {
        return Failure(ValidationFailure('Unknown model id: $modelId'));
      }

      final capabilityFailure = await _checkCompatibility(
        spec: spec,
        checkStorageWhenNotInstalled: true,
      );
      if (capabilityFailure != null) {
        return Failure(capabilityFailure);
      }

      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: _activeModelKey,
              value: modelId,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to set active local model: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String?>> getInstalledModelPath(String modelId) async {
    final spec = _findSpec(modelId);
    if (spec == null) {
      return Failure(ValidationFailure('Unknown model id: $modelId'));
    }
    final file = File(p.join(_modelsDir.path, spec.fileName));
    if (await file.exists()) {
      return Success(file.path);
    }
    return const Success(null);
  }

  @override
  String partPathFor(LocalModelSpec spec) =>
      '${p.join(_modelsDir.path, spec.fileName)}.part';

  @override
  Future<Result<LocalModelInstallResult>> verifyAndInstall(
    LocalModelSpec spec,
  ) async {
    final partFile = File(partPathFor(spec));
    try {
      final finalFile = File(p.join(_modelsDir.path, spec.fileName));
      if (!await partFile.exists()) {
        if (await finalFile.exists()) {
          return Success(
            LocalModelInstallResult(
              modelId: spec.id,
              filePath: finalFile.path,
              verifiedBytes: await finalFile.length(),
              sha256: spec.sha256.toLowerCase(),
            ),
          );
        }
        logLocalLlm('hash_result', {'model': spec.id, 'result': 'missing'});
        return Failure(
          StorageFailure('Downloaded file for ${spec.id} is missing.'),
        );
      }
      final bytes = await partFile.length();
      final actualSha = await _sha256Of(partFile.path);
      final matches = actualSha == spec.sha256.toLowerCase();
      logLocalLlm('hash_result', {
        'model': spec.id,
        'result': matches ? 'match' : 'mismatch',
        'bytes': bytes,
      });
      if (!matches) {
        await partFile.delete();
        return Failure(
          ValidationFailure(
            'Model SHA-256 mismatch: expected ${spec.sha256}, got $actualSha.',
          ),
        );
      }
      await partFile.rename(finalFile.path);

      final active = await getActiveModelId();
      if (active is Success<String?> && active.value == null) {
        final activation = await setActiveModelId(spec.id);
        if (activation is Failure<void>) {
          logLocalLlm('activation_failed', {
            'model': spec.id,
            'error': activation.error.runtimeType.toString(),
          });
        }
      }
      return Success(
        LocalModelInstallResult(
          modelId: spec.id,
          filePath: finalFile.path,
          verifiedBytes: bytes,
          sha256: actualSha,
        ),
      );
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to verify model ${spec.id}: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> discardPartial(String modelId) async {
    final spec = _findSpec(modelId);
    if (spec == null) {
      return Failure(ValidationFailure('Unknown model id: $modelId'));
    }
    try {
      final partFile = File(partPathFor(spec));
      if (await partFile.exists()) await partFile.delete();
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to remove the partial download: $error',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> recordDeclined(String modelId) async {
    try {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: '$_declinedKeyPrefix$modelId',
              value: 'true',
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to record model decline: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<bool>> isDeclined(String modelId) async {
    try {
      final row =
          await (_db.select(_db.syncState)
                ..where((s) => s.key.equals('$_declinedKeyPrefix$modelId')))
              .getSingleOrNull();
      return Success(row != null);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to read model decline: $error', cause: error),
      );
    }
  }

  @override
  Future<Result<bool>> deleteModel(String modelId) async {
    final spec = _findSpec(modelId);
    if (spec == null) {
      return Failure(ValidationFailure('Unknown model id: $modelId'));
    }

    try {
      var deleted = false;
      final file = File(p.join(_modelsDir.path, spec.fileName));
      if (await file.exists()) {
        await file.delete();
        deleted = true;
      }
      final partFile = File('${file.path}.part');
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final activeResult = await getActiveModelId();
      if (activeResult is Success<String?> && activeResult.value == modelId) {
        await setActiveModelId(null);
      }
      return Success(deleted);
    } catch (error) {
      return Failure(
        StorageFailure('Failed to delete model $modelId: $error', cause: error),
      );
    }
  }

  LocalModelSpec? _findSpec(String modelId) {
    for (final item in _catalog) {
      if (item.id == modelId) return item;
    }
    return null;
  }

  Future<AppFailure?> _checkCompatibility({
    required LocalModelSpec spec,
    required bool checkStorageWhenNotInstalled,
  }) async {
    final capabilityService = _capabilityService;
    if (capabilityService == null) return null;

    final capabilityResult = await capabilityService.getCapabilities();
    if (capabilityResult is Failure<DeviceCapability>) {
      return capabilityResult.error;
    }
    final capability = (capabilityResult as Success<DeviceCapability>).value;
    final isAlreadyInstalled = checkStorageWhenNotInstalled
        ? await File(p.join(_modelsDir.path, spec.fileName)).exists()
        : false;

    final assessment = _compatibilityEvaluator.evaluateModel(
      spec: spec,
      capability: capability,
      catalog: _catalog,
      isAlreadyInstalled: isAlreadyInstalled,
    );
    if (assessment.isUnsupported) {
      return ValidationFailure(
        assessment.reasonMessage ??
            'Model ${spec.id} cannot safely run on this device.',
      );
    }
    return null;
  }
}

Future<String> _sha256Of(String path) => Isolate.run(() async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString().toLowerCase();
});
