import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/features/backup/data/io_auto_backup_file_store.dart';

void main() {
  late Directory tmp;
  late Directory root;
  late IoAutoBackupFileStore store;

  Uint8List bytes(int n) => Uint8List.fromList(List.filled(n, 7));

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('auto_backup_store');
    root = Directory('${tmp.path}/auto-backup');
    store = IoAutoBackupFileStore(
      root: root,
      staging: Directory('${tmp.path}/staging'),
    );
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('writeCurrent is read back with its size and date', () async {
    final at = DateTime.utc(2026, 12, 18, 9, 30);
    await store.writeCurrent(bytes(10), at);

    final current = await store.current();
    expect(current!.sizeBytes, 10);
    expect(current.createdAt, at);
    expect((await store.read(current)).length, 10);
  });

  test('a missing sidecar leaves the backup with a null date', () async {
    await store.writeCurrent(bytes(5), DateTime.utc(2026, 12, 18));
    File('${root.path}/${Brand.fileSlug}.phrbackup.json').deleteSync();

    final current = await store.current();
    expect(current, isNotNull);
    expect(current!.createdAt, isNull);
  });

  test('setting aside twice at the same date keeps both backups', () async {
    final at = DateTime.utc(2026, 12, 18, 9, 30);
    await store.writeCurrent(bytes(1), at);
    await store.setCurrentAside();
    await store.writeCurrent(bytes(2), at);
    await store.setCurrentAside();

    final earlier = await store.earlier();
    expect(earlier.length, 2);
    expect(earlier.map((e) => e.path).toSet().length, 2);
    expect(earlier.every((e) => e.createdAt == at), isTrue);
    expect(earlier.first.path, endsWith('-2.phrbackup'));
    expect((await store.read(earlier.first)).length, 2);
    expect(await store.current(), isNull);
  });

  test('prune removes the oldest earlier backups and keeps current', () async {
    for (var day = 1; day <= 3; day++) {
      await store.writeCurrent(bytes(100), DateTime.utc(2026, 12, day));
      await store.setCurrentAside();
    }
    await store.writeCurrent(bytes(100), DateTime.utc(2026, 12, 4));
    File('${root.path}/stray.tmp').writeAsBytesSync(bytes(3));

    final withAll = await store.totalBytes();
    await store.pruneEarlierTo(withAll - 1);

    final earlier = await store.earlier();
    expect(earlier.map((e) => e.createdAt), [
      DateTime.utc(2026, 12, 3),
      DateTime.utc(2026, 12, 2),
    ]);
    expect(await store.current(), isNotNull);

    await store.pruneEarlierTo(0);
    expect(await store.earlier(), isEmpty);
    expect(await store.current(), isNotNull);
  });

  test('delete removes the backup and its sidecar', () async {
    await store.writeCurrent(bytes(5), DateTime.utc(2026, 12, 1));
    await store.setCurrentAside();
    final entry = (await store.earlier()).single;

    await store.delete(entry);

    expect(await store.earlier(), isEmpty);
    expect(root.listSync(), isEmpty);
  });

  test(
    'concurrent reads during writeCurrent overwrites never observe a null date',
    () async {
      await store.writeCurrent(bytes(10), DateTime.utc(2026, 12, 18, 9, 0));

      var writing = true;
      final writer = () async {
        for (var i = 1; i <= 50; i++) {
          await store.writeCurrent(
            bytes(10 + i),
            DateTime.utc(2026, 12, 18, 9, 0, i),
          );
        }
        writing = false;
      }();

      while (writing) {
        final current = await store.current();
        expect(current, isNotNull);
        expect(current!.createdAt, isNotNull);
      }
      await writer;
      final finalEntry = await store.current();
      expect(finalEntry, isNotNull);
      expect(finalEntry!.createdAt, DateTime.utc(2026, 12, 18, 9, 0, 50));
    },
  );
}
