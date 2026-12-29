import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/normalization/match_rule_service.dart';
import 'package:phr/core/normalization/match_rules.dart';
import 'package:phr/core/security/aes_256_gcm.dart';
import 'package:phr/core/security/pbkdf2.dart';
import 'package:phr/core/storage/attachment_store.dart';
import 'package:phr/core/storage/compression_codec.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';

class EncryptedBackupService {
  EncryptedBackupService({
    required this._fhirBundleService,
    required this._profileRepository,
    required this._attachmentStore,
    required this._compressionCodec,
    this._matchRules,
    this._visits,
    this.pbkdf2Iterations = defaultPbkdf2Iterations,
    Random? random,
    DateTime Function()? nowProvider,
    this._runHeavy,
    this._runInTransaction,
  }) : _random = random ?? Random.secure(),
       _nowProvider = nowProvider ?? DateTime.now;

  static const int defaultPbkdf2Iterations = 100000;
  static const List<int> _magicBytes = [0x56, 0x41, 0x42, 0x4b]; // VABK
  static const int _formatVersion = 1;
  static const int _kdfPbkdf2Sha256 = 1;
  static const int _cipherAes256Gcm = 1;
  static const int _compressionZstd = 1;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _tagLength = 16;
  static const int _headerLength = 45;
  static const int _payloadSchemaVersion = 1;

  final FhirBundleService _fhirBundleService;
  final ProfileRepository _profileRepository;
  final AttachmentStore _attachmentStore;
  final CompressionCodec _compressionCodec;
  final MatchRuleService? _matchRules;
  final VisitPrepRepository? _visits;
  final int pbkdf2Iterations;
  final Random _random;
  final DateTime Function() _nowProvider;
  final Future<R> Function<R>(R Function() work)? _runHeavy;
  final Future<T> Function<T>(Future<T> Function() action)? _runInTransaction;

  Future<R> _heavy<R>(R Function() work) =>
      _runHeavy == null ? Future<R>.sync(work) : _runHeavy<R>(work);

  Future<Uint8List> _encodeInBackground(Map<String, Object?> payloadMap) =>
      _heavy(() => _encodePayload(payloadMap));

  Future<Uint8List> _encryptInBackground({
    required String passphrase,
    required Uint8List salt,
    required Uint8List nonce,
    required Uint8List headerBytes,
    required Uint8List compressedPayload,
  }) {
    final iterations = pbkdf2Iterations;
    return _heavy(
      () => _encryptArchive(
        passphrase: passphrase,
        salt: salt,
        nonce: nonce,
        iterations: iterations,
        headerBytes: headerBytes,
        compressedPayload: compressedPayload,
      ),
    );
  }

  Future<Uint8List?> _decryptInBackground({
    required String passphrase,
    required Uint8List salt,
    required Uint8List nonce,
    required int iterations,
    required Uint8List aad,
    required Uint8List ciphertext,
    required Uint8List tag,
  }) {
    return _heavy(
      () => _decryptArchive(
        passphrase: passphrase,
        salt: salt,
        nonce: nonce,
        iterations: iterations,
        aad: aad,
        ciphertext: ciphertext,
        tag: tag,
      ),
    );
  }

  Result<BackupArchiveHeader> inspectHeader(Uint8List archiveBytes) {
    if (archiveBytes.length < _headerLength + _tagLength) {
      return const Failure(
        ValidationFailure(
          'Backup file is incomplete or too small.',
          code: AppFailureCode.backupFileTooSmall,
        ),
      );
    }
    for (var i = 0; i < _magicBytes.length; i++) {
      if (archiveBytes[i] != _magicBytes[i]) {
        return const Failure(
          ValidationFailure(
            'Selected file is not a valid ${Brand.name} backup.',
          ),
        );
      }
    }

    final headerBytes = Uint8List.fromList(
      archiveBytes.sublist(0, _headerLength),
    );
    final view = ByteData.sublistView(headerBytes);
    final formatVersion = view.getUint16(4, Endian.big);
    if (formatVersion != _formatVersion) {
      return Failure(
        ValidationFailure(
          'Unsupported backup format version: $formatVersion.',
          code: AppFailureCode.backupUnsupportedVersion,
          params: {'version': '$formatVersion'},
        ),
      );
    }

    final kdfAlgorithm = headerBytes[6];
    final cipherAlgorithm = headerBytes[7];
    final compressionAlgorithm = headerBytes[8];
    if (kdfAlgorithm != _kdfPbkdf2Sha256 ||
        cipherAlgorithm != _cipherAes256Gcm ||
        compressionAlgorithm != _compressionZstd) {
      return const Failure(
        ValidationFailure(
          'Backup uses unsupported encryption parameters.',
          code: AppFailureCode.backupUnsupportedEncryption,
        ),
      );
    }

    final flags = headerBytes[9];
    final hasAttachments = (flags & 0x01) != 0;
    final iterations = view.getUint32(10, Endian.big);
    final saltLength = headerBytes[14];
    final nonceLength = headerBytes[31];
    final tagLength = headerBytes[44];
    if (iterations <= 0 ||
        saltLength != _saltLength ||
        nonceLength != _nonceLength ||
        tagLength != _tagLength) {
      return const Failure(
        ValidationFailure(
          'Backup header contains invalid key parameters.',
          code: AppFailureCode.backupInvalidKeyParams,
        ),
      );
    }

    return Success(
      BackupArchiveHeader(
        formatVersion: formatVersion,
        kdfAlgorithm: kdfAlgorithm,
        cipherAlgorithm: cipherAlgorithm,
        compressionAlgorithm: compressionAlgorithm,
        hasAttachments: hasAttachments,
        iterations: iterations,
        salt: Uint8List.fromList(headerBytes.sublist(15, 31)),
        nonce: Uint8List.fromList(headerBytes.sublist(32, 44)),
        tagLength: tagLength,
        headerBytes: headerBytes,
      ),
    );
  }

  Future<Result<BackupCreationResult>> createEncryptedBackup({
    required String passphrase,
    bool includeAttachments = true,
    List<String>? profileIds,
  }) async {
    if (passphrase.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Backup passphrase cannot be empty.',
          code: AppFailureCode.backupPassphraseEmpty,
        ),
      );
    }

    final bundleResult = await _fhirBundleService.exportAllProfilesBundle(
      includeDocumentReferences: includeAttachments,
      includeNonTrend: true,
      profileIds: profileIds,
    );
    if (bundleResult is Failure<FhirBundle>) {
      return Failure(bundleResult.error);
    }
    final bundle = (bundleResult as Success<FhirBundle>).value;

    final activeResult = await _profileRepository.getActiveProfileId();
    if (activeResult is Failure<String?>) {
      return Failure(activeResult.error);
    }
    final activeProfileId = (activeResult as Success<String?>).value;

    final attachments = <BackupAttachmentEntry>[];
    if (includeAttachments) {
      final seenShas = <String>{};
      final candidateShas = <String>[];
      for (final resource in bundle.entries) {
        if (resource is FhirDiagnosticReport &&
            resource.attachmentSha256 != null &&
            resource.attachmentSha256!.isNotEmpty) {
          if (seenShas.add(resource.attachmentSha256!)) {
            candidateShas.add(resource.attachmentSha256!);
          }
        } else if (resource is FhirDocumentReference &&
            resource.sha256.isNotEmpty) {
          if (seenShas.add(resource.sha256)) {
            candidateShas.add(resource.sha256);
          }
        }
      }

      for (final sha in candidateShas) {
        final metaResult = await _attachmentStore.getMetadata(sha);
        if (metaResult is Failure<StoredAttachmentMeta?>) {
          return Failure(metaResult.error);
        }
        final meta = (metaResult as Success<StoredAttachmentMeta?>).value;
        if (meta == null) continue;

        final bytesResult = await _attachmentStore.get(sha);
        if (bytesResult is Failure<Uint8List>) {
          return Failure(bytesResult.error);
        }
        final rawBytes = (bytesResult as Success<Uint8List>).value;
        attachments.add(
          BackupAttachmentEntry(
            sha256: sha,
            mimeType: meta.mimeType,
            originalSizeBytes: meta.originalSizeBytes,
            dataBase64: base64Encode(rawBytes),
          ),
        );
      }
    }

    final matchRules = await _matchRules?.listRules();
    if (matchRules is Failure<List<MatchRule>>) {
      return Failure(matchRules.error);
    }
    final rules = matchRules is Success<List<MatchRule>>
        ? matchRules.value
        : const <MatchRule>[];

    final visits = <VisitPrep>[];
    if (_visits != null) {
      for (final patient in bundle.entries.whereType<FhirPatient>()) {
        final listed = await _visits.listForProfile(patient.id);
        if (listed is Failure<List<VisitPrep>>) return Failure(listed.error);
        visits.addAll((listed as Success<List<VisitPrep>>).value);
      }
    }

    final payloadMap = <String, Object?>{
      'schemaVersion': _payloadSchemaVersion,
      'createdAt': _nowProvider().toUtc().toIso8601String(),
      'activeProfileId': ?activeProfileId,
      'bundle': bundle.toJson(),
      'attachments': attachments.map((a) => a.toJson()).toList(),
      if (rules.isNotEmpty) 'matchRules': matchRulesToConceptMap(rules),
      if (visits.isNotEmpty) 'phrVisits': [for (final v in visits) v.toJson()],
    };
    final payloadBytes = await _encodeInBackground(payloadMap);

    final compressedResult = await _compressionCodec.compress(payloadBytes);
    if (compressedResult is Failure<Uint8List>) {
      return Failure(compressedResult.error);
    }
    final compressedPayload = (compressedResult as Success<Uint8List>).value;

    final salt = _randomBytes(_saltLength);
    final nonce = _randomBytes(_nonceLength);
    final headerBytes = _encodeHeader(
      hasAttachments: attachments.isNotEmpty,
      iterations: pbkdf2Iterations,
      salt: salt,
      nonce: nonce,
    );

    final archive = await _encryptInBackground(
      passphrase: passphrase,
      salt: salt,
      nonce: nonce,
      headerBytes: headerBytes,
      compressedPayload: compressedPayload,
    );

    final profileCount = bundle.entries.whereType<FhirPatient>().length;
    final reportCount = bundle.entries.whereType<FhirDiagnosticReport>().length;
    final observationCount = bundle.entries.whereType<FhirObservation>().length;

    return Success(
      BackupCreationResult(
        bytes: archive,
        profileCount: profileCount,
        reportCount: reportCount,
        observationCount: observationCount,
        attachmentCount: attachments.length,
        uncompressedSizeBytes: payloadBytes.length,
      ),
    );
  }

  Future<Result<BackupRestoreSummary>> restoreEncryptedBackup({
    required Uint8List archiveBytes,
    required String passphrase,
    BackupRestoreMode mode = BackupRestoreMode.mergeOverwrite,
  }) async {
    if (passphrase.isEmpty) {
      return const Failure(
        ValidationFailure(
          'Enter the backup passphrase to restore.',
          code: AppFailureCode.backupPassphraseRequiredToRestore,
        ),
      );
    }

    final headerResult = inspectHeader(archiveBytes);
    if (headerResult is Failure<BackupArchiveHeader>) {
      return Failure(headerResult.error);
    }
    final header = (headerResult as Success<BackupArchiveHeader>).value;

    final tagStart = archiveBytes.length - header.tagLength;
    final ciphertext = Uint8List.sublistView(
      archiveBytes,
      _headerLength,
      tagStart,
    );
    final tag = Uint8List.sublistView(archiveBytes, tagStart);

    final salt = Uint8List.fromList(header.salt);
    final nonce = Uint8List.fromList(header.nonce);
    final aad = Uint8List.fromList(header.headerBytes);
    final ciphertextCopy = Uint8List.fromList(ciphertext);
    final tagCopy = Uint8List.fromList(tag);
    final iterations = header.iterations;
    final compressedPayload = await _decryptInBackground(
      passphrase: passphrase,
      salt: salt,
      nonce: nonce,
      iterations: iterations,
      aad: aad,
      ciphertext: ciphertextCopy,
      tag: tagCopy,
    );
    if (compressedPayload == null) {
      return const Failure(
        AuthFailure(
          'Incorrect passphrase or corrupted backup file.',
          code: AppFailureCode.backupWrongPassphraseOrCorrupted,
        ),
      );
    }

    final decompressedResult = await _compressionCodec.decompress(
      compressedPayload,
    );
    if (decompressedResult is Failure<Uint8List>) {
      return Failure(decompressedResult.error);
    }
    final payloadBytes = (decompressedResult as Success<Uint8List>).value;

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(payloadBytes));
    } on FormatException catch (error) {
      return Failure(
        ValidationFailure(
          'Backup payload is corrupted: ${error.message}',
          cause: error,
        ),
      );
    }
    if (decoded is! Map<String, Object?>) {
      return const Failure(
        ValidationFailure(
          'Backup payload has unexpected structure.',
          code: AppFailureCode.backupUnexpectedStructure,
        ),
      );
    }

    final rawBundle = decoded['bundle'];
    if (rawBundle is! Map<String, Object?>) {
      return const Failure(
        ValidationFailure(
          'Backup payload is missing FHIR Bundle.',
          code: AppFailureCode.backupMissingFhirBundle,
        ),
      );
    }
    final bundleResult = FhirBundle.fromJson(rawBundle);
    if (bundleResult is Failure<FhirBundle>) {
      return Failure(bundleResult.error);
    }
    final bundle = (bundleResult as Success<FhirBundle>).value;

    final parsedAttachments = <BackupAttachmentEntry>[];
    final rawAttachments = decoded['attachments'];
    if (rawAttachments is List) {
      try {
        for (final item in rawAttachments) {
          if (item is! Map<String, Object?>) {
            return const Failure(
              ValidationFailure(
                'Backup contains malformed attachment entry.',
                code: AppFailureCode.backupMalformedAttachment,
              ),
            );
          }
          parsedAttachments.add(BackupAttachmentEntry.fromJson(item));
        }
      } on FormatException catch (error) {
        return Failure(ValidationFailure(error.message, cause: error));
      }
    }

    // Verify attachment digests before mutating existing data.
    final decodedAttachments =
        <({BackupAttachmentEntry meta, Uint8List bytes})>[];
    for (final entry in parsedAttachments) {
      final Uint8List bytes;
      try {
        bytes = base64Decode(entry.dataBase64);
      } on FormatException catch (error) {
        return Failure(
          ValidationFailure(
            'Corrupted attachment encoding in backup.',
            cause: error,
          ),
        );
      }
      final digest = sha256.convert(bytes).toString();
      if (digest != entry.sha256) {
        return Failure(
          ValidationFailure(
            'Backup attachment failed integrity verification (${entry.sha256}).',
          ),
        );
      }
      decodedAttachments.add((meta: entry, bytes: bytes));
    }

    final payload = decoded;
    var attachmentsRestored = 0;
    var attachmentsSkipped = 0;
    late final BackupRestoreSummary summary;
    Future<void> mutate() async {
      if (mode == BackupRestoreMode.replaceAll) {
        final existingProfilesResult = await _profileRepository.listProfiles();
        if (existingProfilesResult is Failure<List<ProfileSummary>>) {
          throw _RestoreAborted(existingProfilesResult.error);
        }
        final existingProfiles =
            (existingProfilesResult as Success<List<ProfileSummary>>).value;
        for (final profile in existingProfiles) {
          final deleteResult = await _profileRepository.deleteProfile(
            profile.id,
          );
          if (deleteResult is Failure<void>) {
            throw _RestoreAborted(deleteResult.error);
          }
        }
      }

      // Store attachments before reports so SQLite FK constraints on reports.attachment_sha256 hold.
      for (final item in decodedAttachments) {
        final putResult = await _attachmentStore.put(
          bytes: item.bytes,
          mimeType: item.meta.mimeType,
        );
        if (putResult is Failure<StoredAttachmentMeta>) {
          throw _RestoreAborted(putResult.error);
        }
        final stored = (putResult as Success<StoredAttachmentMeta>).value;
        if (stored.deduplicated) {
          attachmentsSkipped += 1;
        } else {
          attachmentsRestored += 1;
        }
      }

      final importResult = await _fhirBundleService.importBundle(
        bundle,
        mode: mode,
      );
      if (importResult is Failure<BackupRestoreSummary>) {
        throw _RestoreAborted(importResult.error);
      }
      summary = (importResult as Success<BackupRestoreSummary>).value;

      final rawMatchRules = payload['matchRules'];
      if (_matchRules != null && rawMatchRules is Map<String, Object?>) {
        final merged = await _matchRules.mergeRules(
          matchRulesFromConceptMap(rawMatchRules),
        );
        if (merged is Failure<int>) {
          throw _RestoreAborted(merged.error);
        }
      }

      final restoredVisits = await _restoreVisits(
        payload['phrVisits'],
        bundle: bundle,
        mode: mode,
      );
      if (restoredVisits is Failure<void>) {
        throw _RestoreAborted(restoredVisits.error);
      }

      final restoredActiveId = payload['activeProfileId'];
      if (restoredActiveId is String && restoredActiveId.isNotEmpty) {
        final patientIdsInBundle = {
          for (final entry in bundle.entries.whereType<FhirPatient>()) entry.id,
        };
        if (patientIdsInBundle.contains(restoredActiveId)) {
          final existingActive = await _profileRepository.getActiveProfileId();
          if (mode == BackupRestoreMode.replaceAll ||
              (existingActive is Success<String?> &&
                  existingActive.value == null)) {
            final activeResult = await _profileRepository.setActiveProfileId(
              restoredActiveId,
            );
            if (activeResult is Failure<void>) {
              throw _RestoreAborted(activeResult.error);
            }
          }
        }
      }
    }

    try {
      final runner = _runInTransaction;
      await (runner == null ? mutate() : runner<void>(mutate));
    } on _RestoreAborted catch (aborted) {
      await _discardUnsavedRules(payload['matchRules']);
      return Failure(aborted.error);
    } on Object catch (error) {
      await _discardUnsavedRules(payload['matchRules']);
      return Failure(
        StorageFailure(
          'Restoring the backup failed: $error',
          cause: error,
          code: AppFailureCode.backupRestoreFailed,
          params: {'error': '$error'},
        ),
      );
    }

    return Success(
      BackupRestoreSummary(
        profilesImported: summary.profilesImported,
        profilesSkipped: summary.profilesSkipped,
        reportsImported: summary.reportsImported,
        reportsSkipped: summary.reportsSkipped,
        observationsImported: summary.observationsImported,
        observationsSkipped: summary.observationsSkipped,
        attachmentsRestored: attachmentsRestored,
        attachmentsSkipped: attachmentsSkipped,
      ),
    );
  }

  /// Removes rules from a rolled-back restore out of the in-memory rule book.
  Future<void> _discardUnsavedRules(Object? rawMatchRules) async {
    final service = _matchRules;
    if (service == null || rawMatchRules is! Map<String, Object?>) return;
    try {
      await service.discardUnsaved(matchRulesFromConceptMap(rawMatchRules));
    } on Object {
      return;
    }
  }

  /// Backups from before visits existed have no section and restore none.
  Future<Result<void>> _restoreVisits(
    Object? raw, {
    required FhirBundle bundle,
    required BackupRestoreMode mode,
  }) async {
    final repository = _visits;
    if (repository == null || raw is! List) return const Success(null);
    final profileIds = {
      for (final entry in bundle.entries.whereType<FhirPatient>()) entry.id,
    };
    final keptIds = <String>{};
    if (mode == BackupRestoreMode.mergeKeepExisting) {
      for (final profileId in profileIds) {
        final existing = await repository.listForProfile(profileId);
        if (existing is Failure<List<VisitPrep>>) {
          return Failure(existing.error);
        }
        keptIds.addAll(
          (existing as Success<List<VisitPrep>>).value.map((v) => v.id),
        );
      }
    }
    for (final item in raw) {
      final visit = VisitPrep.fromJson(item);
      if (visit == null ||
          !profileIds.contains(visit.profileId) ||
          keptIds.contains(visit.id)) {
        continue;
      }
      final saved = await repository.save(visit);
      if (saved is Failure<void>) return Failure(saved.error);
    }
    return const Success(null);
  }

  Uint8List _randomBytes(int length) => Uint8List.fromList(
    List<int>.generate(length, (_) => _random.nextInt(256)),
  );

  Uint8List _encodeHeader({
    required bool hasAttachments,
    required int iterations,
    required Uint8List salt,
    required Uint8List nonce,
  }) {
    final header = Uint8List(_headerLength);
    header.setRange(0, _magicBytes.length, _magicBytes);
    final view = ByteData.sublistView(header);
    view.setUint16(4, _formatVersion, Endian.big);
    header[6] = _kdfPbkdf2Sha256;
    header[7] = _cipherAes256Gcm;
    header[8] = _compressionZstd;
    header[9] = hasAttachments ? 0x01 : 0x00;
    view.setUint32(10, iterations, Endian.big);
    header[14] = _saltLength;
    header.setRange(15, 31, salt);
    header[31] = _nonceLength;
    header.setRange(32, 44, nonce);
    header[44] = _tagLength;
    return header;
  }
}

Uint8List _encodePayload(Map<String, Object?> payloadMap) =>
    Uint8List.fromList(utf8.encode(jsonEncode(payloadMap)));

Uint8List _encryptArchive({
  required String passphrase,
  required Uint8List salt,
  required Uint8List nonce,
  required int iterations,
  required Uint8List headerBytes,
  required Uint8List compressedPayload,
}) {
  final key = pbkdf2HmacSha256(
    password: utf8.encode(passphrase),
    salt: salt,
    iterations: iterations,
    derivedKeyLength: Aes256Gcm.keyLengthBytes,
  );
  final encrypted = const Aes256Gcm().encrypt(
    key: key,
    nonce: nonce,
    plaintext: compressedPayload,
    aad: headerBytes,
  );
  final archive = Uint8List(
    headerBytes.length + encrypted.ciphertext.length + encrypted.tag.length,
  );
  archive.setRange(0, headerBytes.length, headerBytes);
  archive.setRange(
    headerBytes.length,
    headerBytes.length + encrypted.ciphertext.length,
    encrypted.ciphertext,
  );
  archive.setRange(
    headerBytes.length + encrypted.ciphertext.length,
    archive.length,
    encrypted.tag,
  );
  return archive;
}

Uint8List? _decryptArchive({
  required String passphrase,
  required Uint8List salt,
  required Uint8List nonce,
  required int iterations,
  required Uint8List aad,
  required Uint8List ciphertext,
  required Uint8List tag,
}) {
  final key = pbkdf2HmacSha256(
    password: utf8.encode(passphrase),
    salt: salt,
    iterations: iterations,
    derivedKeyLength: Aes256Gcm.keyLengthBytes,
  );
  return const Aes256Gcm().decrypt(
    key: key,
    nonce: nonce,
    ciphertext: ciphertext,
    tag: tag,
    aad: aad,
  );
}

/// Aborts the restore transaction so every write made so far rolls back.
class _RestoreAborted implements Exception {
  const _RestoreAborted(this.error);

  final AppFailure error;
}
