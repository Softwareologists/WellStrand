import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/security/secure_key_store.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/data/io_auto_backup_file_store.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/domain/encrypted_backup_service.dart';
import 'package:phr/features/backup/domain/fhir_bundle_service.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

class _MemoryKeyStore implements SecureKeyStore {
  final values = <String, String>{};

  @override
  Future<Result<String?>> read(String key) async => Success(values[key]);

  @override
  Future<Result<void>> write(String key, String value) async {
    values[key] = value;
    return const Success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    values.remove(key);
    return const Success(null);
  }

  @override
  Future<Result<bool>> containsKey(String key) async =>
      Success(values.containsKey(key));
}

/// Delegates to a real store but can hold reads and fail the next write.
class _ControlledStore implements AutoBackupFileStore {
  _ControlledStore(this.inner);

  final AutoBackupFileStore inner;
  Completer<void>? readGate;
  Completer<void>? writeGate;
  bool failNextWrite = false;
  int writeCount = 0;

  @override
  Future<Uint8List> read(AutoBackupEntry entry) async {
    await readGate?.future;
    return inner.read(entry);
  }

  @override
  Future<void> writeCurrent(Uint8List bytes, DateTime createdAt) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw const FileSystemException('disk full');
    }
    await writeGate?.future;
    writeCount++;
    return inner.writeCurrent(bytes, createdAt);
  }

  @override
  Future<AutoBackupEntry?> current() => inner.current();
  @override
  Future<List<AutoBackupEntry>> earlier() => inner.earlier();
  @override
  Future<void> setCurrentAside() => inner.setCurrentAside();
  @override
  Future<void> delete(AutoBackupEntry entry) => inner.delete(entry);
  @override
  Future<int> totalBytes() => inner.totalBytes();
  @override
  Future<void> pruneEarlierTo(int maxBytes) => inner.pruneEarlierTo(maxBytes);
}

const _debounce = Duration(milliseconds: 300);
const _provenance = SourceProvenance(
  sourceType: RecordSourceType.labPdf,
  sourceName: 'Metropolis',
);

void main() {
  late Directory tmp;
  late AppDatabase db;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late AttachmentBlobStore attachmentStore;
  late FhirBundleService bundleService;
  late HostZstdCompressionCodec codec;
  late EncryptedBackupService backups;
  late IoAutoBackupFileStore realStore;
  late _ControlledStore store;
  late _MemoryKeyStore keys;
  late StreamController<void> changes;
  late bool hasProfiles;
  late AutoBackupService service;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifyHostSqlCipher();
  });

  EncryptedBackupService buildBackups({
    Future<R> Function<R>(R Function() work)? runHeavy,
  }) => EncryptedBackupService(
    fhirBundleService: bundleService,
    profileRepository: profileRepo,
    attachmentStore: attachmentStore,
    compressionCodec: codec,
    pbkdf2Iterations: 400,
    runHeavy: runHeavy,
  );

  AutoBackupService buildService({bool enforceAndroidBudget = false}) =>
      AutoBackupService(
        backups: backups,
        files: store,
        keyStore: keys,
        hasProfiles: () async => hasProfiles,
        changes: changes.stream,
        enforceAndroidBudget: enforceAndroidBudget,
        debounce: _debounce,
      );

  Future<void> seedProfile(String id, {bool withPdf = false}) async {
    await profileRepo.createProfile(
      FhirPatient(
        id: id,
        displayName: 'Person $id',
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: '${Brand.name} Profile',
        ),
      ),
    );
    String? sha;
    if (withPdf) {
      final put = await attachmentStore.put(
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 sample')),
        mimeType: 'application/pdf',
      ) as Success<StoredAttachmentMeta>;
      sha = put.value.sha256;
    }
    await fhirRepo.saveDiagnosticReport(
      report: FhirDiagnosticReport(
        id: 'r-$id',
        patientId: id,
        title: 'Panel $id',
        effectiveDateTime: DateTime.utc(2026, 11, 20),
        observationIds: ['o-$id'],
        attachmentSha256: sha,
        provenance: _provenance,
      ),
      observations: [
        FhirObservation(
          id: 'o-$id',
          patientId: id,
          reportId: 'r-$id',
          code: const FhirCodeableConcept(text: 'Vitamin D'),
          effectiveDateTime: DateTime.utc(2026, 11, 20),
          valueQuantity: const FhirQuantity(value: 34, unit: 'ng/mL'),
          provenance: _provenance,
        ),
      ],
    );
  }

  Future<void> eventually(Future<bool> Function() check) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!await check()) {
      if (DateTime.now().isAfter(deadline)) fail('condition not met in 5 s');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<Uint8List?> currentBytes() async {
    final entry = await realStore.current();
    return entry == null ? null : realStore.read(entry);
  }

  Future<void> pause(Duration d) => Future<void>.delayed(d);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('auto_backup_service');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tmp.path, 'vault.db')),
        passphrase: 'auto-backup-test-key',
        runInBackground: false,
      ),
    );
    codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    attachmentStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: attachmentStore,
    );
    bundleService = FhirBundleService(
      fhirRepository: fhirRepo,
      profileRepository: profileRepo,
      attachmentStore: attachmentStore,
    );
    backups = buildBackups();
    realStore = IoAutoBackupFileStore(
      root: Directory('${tmp.path}/auto-backup'),
      staging: Directory('${tmp.path}/staging'),
    );
    store = _ControlledStore(realStore);
    keys = _MemoryKeyStore();
    changes = StreamController<void>.broadcast();
    hasProfiles = true;
    service = buildService();
    service.start();
    await pause(const Duration(milliseconds: 50));
  });

  tearDown(() async {
    await service.dispose();
    await changes.close();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test(
    'writes the encrypted backup after the debounce, without PDFs',
    () async {
      await seedProfile('a', withPdf: true);
      keys.values[AutoBackupService.passphraseKey] = 'old-pass-123';

      changes.add(null);
      await pause(_debounce ~/ 2);
      expect(await realStore.current(), isNull);

      await eventually(() async => await realStore.current() != null);
      final restored = await backups.restoreEncryptedBackup(
        archiveBytes: (await currentBytes())!,
        passphrase: 'old-pass-123',
      );
      final summary = (restored as Success<BackupRestoreSummary>).value;
      expect(summary.observationsImported + summary.observationsSkipped, 1);
      expect(summary.attachmentsRestored + summary.attachmentsSkipped, 0);
    },
  );

  test('no passphrase writes no file', () async {
    await seedProfile('a');
    changes.add(null);
    await pause(_debounce * 3);
    expect(await realStore.current(), isNull);
  });

  test('no profiles keeps the existing file untouched', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');
    final before = await currentBytes();
    expect(before, isNotNull);

    hasProfiles = false;
    changes.add(null);
    await pause(_debounce * 3);
    expect(await currentBytes(), before);
  });

  test('a failed write is retried on the next change', () async {
    await seedProfile('a');
    keys.values[AutoBackupService.passphraseKey] = 'old-pass-123';
    store.failNextWrite = true;

    changes.add(null);
    await pause(_debounce * 3);
    expect(await realStore.current(), isNull);

    changes.add(null);
    await eventually(() async => await realStore.current() != null);
  });

  test('a change during a restore writes once after it ends', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');
    final before = await currentBytes();
    final beforeAt = (await realStore.current())!.createdAt;
    final writesBefore = store.writeCount;

    store.readGate = Completer<void>();
    final restore = service.restoreCurrent('old-pass-123');
    await pause(const Duration(milliseconds: 50));
    changes.add(null);
    await pause(_debounce * 3);
    expect(await currentBytes(), before);

    store.readGate!.complete();
    expect(await restore, isA<Success<BackupRestoreSummary>>());
    await eventually(() async {
      final at = (await realStore.current())!.createdAt;
      return at!.isAfter(beforeAt!);
    });
    await pause(_debounce * 3);
    expect(store.writeCount, writesBefore + 1);
  });

  test('a failed restore never lets a change replace the backup', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');
    final before = await currentBytes();

    store.readGate = Completer<void>();
    final restore = service.restoreCurrent('wrong-pass-999');
    await pause(const Duration(milliseconds: 50));
    changes.add(null);
    store.readGate!.complete();

    expect(await restore, isA<Failure<BackupRestoreSummary>>());
    await pause(_debounce * 3);
    expect(await currentBytes(), before);
  });

  test(
    'restoring an entry that vanished fails with a StorageFailure',
    () async {
      await seedProfile('a');
      await service.setPassphrase('old-pass-123');
      await service.startFresh();
      final entry = (await service.status()).earlier.single;
      await realStore.delete(entry);

      final result = await service.restoreEarlier(
        entry,
        'old-pass-123',
        BackupRestoreMode.mergeOverwrite,
      );
      expect(
        (result as Failure<BackupRestoreSummary>).error,
        isA<StorageFailure>(),
      );
    },
  );

  test('passphrase change reopens the current file only with the new one, '
      'earlier backup keeps the old one', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');
    await service.startFresh();

    expect(await service.setPassphrase('short'), isA<Failure<void>>());
    store.writeGate = Completer<void>();
    final running = service.writeNow();
    await pause(const Duration(milliseconds: 100));
    final changed = service.setPassphrase('new-pass-123');
    await pause(const Duration(milliseconds: 100));
    store.writeGate!.complete();
    await Future.wait([running, changed]);

    final current = (await currentBytes())!;
    expect(
      await backups.restoreEncryptedBackup(
        archiveBytes: current,
        passphrase: 'new-pass-123',
      ),
      isA<Success<BackupRestoreSummary>>(),
    );
    final earlier = (await service.status()).earlier.single;
    expect(
      await backups.restoreEncryptedBackup(
        archiveBytes: await realStore.read(earlier),
        passphrase: 'old-pass-123',
      ),
      isA<Success<BackupRestoreSummary>>(),
    );
  });

  test('restoreEarlier merges both backups and removes the entry', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');
    await service.startFresh();
    await profileRepo.deleteProfile('a');
    await seedProfile('b');

    final entry = (await service.status()).earlier.single;
    final result = await service.restoreEarlier(
      entry,
      'old-pass-123',
      BackupRestoreMode.mergeOverwrite,
    );
    expect(result, isA<Success<BackupRestoreSummary>>());

    final profiles =
        (await profileRepo.listProfiles() as Success<List<ProfileSummary>>)
            .value;
    expect(profiles.map((e) => e.id), containsAll(['a', 'b']));
    expect((await service.status()).earlier, isEmpty);
  });

  test(
    'restoreEarlier keeps the earlier file when no passphrase is stored',
    () async {
      await seedProfile('a');
      await service.setPassphrase('old-pass-123');
      await service.startFresh();
      keys.values.remove(AutoBackupService.passphraseKey);

      final entry = (await service.status()).earlier.single;
      final result = await service.restoreEarlier(
        entry,
        'old-pass-123',
        BackupRestoreMode.mergeOverwrite,
      );
      expect(result, isA<Success<BackupRestoreSummary>>());
      expect((await service.status()).earlier, hasLength(1));
    },
  );

  test('pendingRestore offers only a readable backup on a launch without '
      'profiles', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');

    hasProfiles = true;
    expect(await service.pendingRestore(), isNull);

    hasProfiles = false;
    expect(await service.pendingRestore(), isNotNull);

    await realStore.writeCurrent(
      Uint8List.fromList(utf8.encode('not a backup, just junk bytes')),
      DateTime.utc(2026, 12, 18),
    );
    expect(await service.pendingRestore(), isNull);
    expect(await realStore.current(), isNotNull);
  });

  test('restoreCurrent with a wrong passphrase fails with AuthFailure and '
      'keeps the stored passphrase', () async {
    await seedProfile('a');
    await service.setPassphrase('old-pass-123');

    final result = await service.restoreCurrent('wrong-pass-999');
    expect((result as Failure<BackupRestoreSummary>).error, isA<AuthFailure>());
    expect(keys.values[AutoBackupService.passphraseKey], 'old-pass-123');
  });

  test(
    'restoreCurrent replaces the records and stores the passphrase',
    () async {
      await seedProfile('a');
      await service.setPassphrase('old-pass-123');
      await profileRepo.deleteProfile('a');
      await seedProfile('b');
      keys.values.clear();

      final result = await service.restoreCurrent('old-pass-123');
      expect(result, isA<Success<BackupRestoreSummary>>());
      final profiles =
          (await profileRepo.listProfiles() as Success<List<ProfileSummary>>)
              .value;
      expect(profiles.map((e) => e.id), ['a']);
      expect(keys.values[AutoBackupService.passphraseKey], 'old-pass-123');
    },
  );

  test('Android budget deletes the oldest earlier backups first and keeps the '
      'current one', () async {
    await service.dispose();
    service = buildService(enforceAndroidBudget: true);
    await seedProfile('a');
    keys.values[AutoBackupService.passphraseKey] = 'old-pass-123';

    final base = DateTime.utc(2026, 1, 1);
    for (var i = 1; i <= 3; i++) {
      await realStore.writeCurrent(
        Uint8List.fromList([i]),
        base.add(Duration(days: i)),
      );
      await realStore.setCurrentAside();
    }
    for (final entry in await realStore.earlier()) {
      final file = File(entry.path).openSync(mode: FileMode.append);
      file.truncateSync(10 * 1024 * 1024);
      file.closeSync();
    }

    await service.writeNow();

    final earlier = await realStore.earlier();
    expect(earlier.map((e) => e.createdAt), [
      base.add(const Duration(days: 3)),
      base.add(const Duration(days: 2)),
    ]);
    expect(await realStore.current(), isNotNull);
    expect(await realStore.totalBytes(), lessThanOrEqualTo(24 * 1024 * 1024));
  });

  test('status flags a current backup over 25 MB only on Android', () async {
    await seedProfile('a');
    keys.values[AutoBackupService.passphraseKey] = 'old-pass-123';
    await service.writeNow();
    final file = File((await realStore.current())!.path)
        .openSync(mode: FileMode.append);
    file.truncateSync(26 * 1024 * 1024);
    file.closeSync();

    expect((await service.status()).overAndroidLimit, isFalse);
    final android = buildService(enforceAndroidBudget: true);
    expect((await android.status()).overAndroidLimit, isTrue);
  });

  test('creating and restoring works through a background isolate', () async {
    backups = buildBackups(runHeavy: Isolate.run);
    await seedProfile('a');

    final created = await backups.createEncryptedBackup(
      passphrase: 'old-pass-123',
      includeAttachments: false,
    );
    final bytes = (created as Success<BackupCreationResult>).value.bytes;
    expect(
      await backups.restoreEncryptedBackup(
        archiveBytes: bytes,
        passphrase: 'old-pass-123',
      ),
      isA<Success<BackupRestoreSummary>>(),
    );
  });

  test('IoAutoBackupFileStore handles missing sidecar, duplicate timestamps, pruning, and concurrent overwrites', () async {
    final storeTmp = Directory.systemTemp.createTempSync('auto_backup_store_');
    addTearDown(() => storeTmp.deleteSync(recursive: true));
    final root = Directory('${storeTmp.path}/auto-backup');
    final fileStore = IoAutoBackupFileStore(
      root: root,
      staging: Directory('${storeTmp.path}/staging'),
    );
    Uint8List bytes(int n) => Uint8List.fromList(List.filled(n, 7));

    final at = DateTime.utc(2026, 12, 18, 9, 30);
    await fileStore.writeCurrent(bytes(5), at);
    File('${root.path}/${Brand.fileSlug}.phrbackup.json').deleteSync();
    expect((await fileStore.current())!.createdAt, isNull);

    await fileStore.writeCurrent(bytes(1), at);
    await fileStore.setCurrentAside();
    await fileStore.writeCurrent(bytes(2), at);
    await fileStore.setCurrentAside();
    final earlier = await fileStore.earlier();
    expect(earlier.length, 2);
    expect(earlier.first.path, endsWith('-2.phrbackup'));
    expect((await fileStore.read(earlier.first)).length, 2);
    expect(await fileStore.current(), isNull);

    for (var day = 1; day <= 3; day++) {
      await fileStore.writeCurrent(bytes(100), DateTime.utc(2026, 12, day));
      await fileStore.setCurrentAside();
    }
    await fileStore.writeCurrent(bytes(100), DateTime.utc(2026, 12, 4));
    final total = await fileStore.totalBytes();
    await fileStore.pruneEarlierTo(total - 1);
    expect(await fileStore.current(), isNotNull);
    await fileStore.pruneEarlierTo(0);
    expect(await fileStore.earlier(), isEmpty);
    expect(await fileStore.current(), isNotNull);

    await fileStore.writeCurrent(bytes(10), DateTime.utc(2026, 12, 18, 9, 0));
    var writing = true;
    final writer = () async {
      for (var i = 1; i <= 30; i++) {
        await fileStore.writeCurrent(
          bytes(10 + i),
          DateTime.utc(2026, 12, 18, 9, 0, i),
        );
      }
      writing = false;
    }();
    while (writing) {
      final current = await fileStore.current();
      expect(current, isNotNull);
      expect(current!.createdAt, isNotNull);
    }
    await writer;
    expect(
      (await fileStore.current())!.createdAt,
      DateTime.utc(2026, 12, 18, 9, 0, 30),
    );
  });
}
