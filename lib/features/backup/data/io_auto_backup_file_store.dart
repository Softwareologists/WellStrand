import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:phr/core/brand.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';

/// [AutoBackupFileStore] backed by a folder on disk.
///
/// The current backup is `<Brand.fileSlug>.phrbackup` with the date sidecar
/// `<Brand.fileSlug>.phrbackup.json`. Earlier backups are
/// `<Brand.fileSlug>-earlier-<yyyyMMddTHHmmssZ>.phrbackup`, with `-2`, `-3` and so on
/// added when a name is taken.
class IoAutoBackupFileStore implements AutoBackupFileStore {
  IoAutoBackupFileStore({required this.root, required this.staging});

  final Directory root;
  final Directory staging;

  static const _currentName = '${Brand.fileSlug}.phrbackup';
  static const _sidecarSuffix = '.json';
  static final _earlierName = RegExp(
    '^${Brand.fileSlug}-earlier-\\d{8}T\\d{6}Z(-\\d+)?\\.phrbackup\$',
  );

  String _path(String name) => '${root.path}/$name';

  @override
  Future<AutoBackupEntry?> current() async {
    final file = File(_path(_currentName));
    if (!await file.exists()) return null;
    return _entry(file);
  }

  @override
  Future<List<AutoBackupEntry>> earlier() async {
    if (!await root.exists()) return const [];
    final entries = <(AutoBackupEntry, DateTime)>[];
    await for (final item in root.list()) {
      if (item is! File || !_earlierName.hasMatch(_basename(item.path))) {
        continue;
      }
      final entry = await _entry(item);
      entries.add((entry, entry.createdAt ?? await item.lastModified()));
    }
    entries.sort((a, b) {
      final byDate = b.$2.compareTo(a.$2);
      return byDate != 0
          ? byDate
          : _suffix(b.$1.path).compareTo(_suffix(a.$1.path));
    });
    return [for (final e in entries) e.$1];
  }

  @override
  Future<Uint8List> read(AutoBackupEntry entry) =>
      File(entry.path).readAsBytes();

  @override
  Future<void> writeCurrent(Uint8List bytes, DateTime createdAt) async {
    await staging.create(recursive: true);
    await root.create(recursive: true);
    final stagedBackup = File('${staging.path}/$_currentName');
    final stagedSidecar = File('${staging.path}/$_currentName$_sidecarSuffix');
    await stagedBackup.writeAsBytes(bytes, flush: true);
    await stagedSidecar.writeAsString(
      jsonEncode({'createdAt': createdAt.toUtc().toIso8601String()}),
      flush: true,
    );
    final sidecar = File(_path('$_currentName$_sidecarSuffix'));
    await _move(stagedBackup, _path(_currentName));
    await _move(stagedSidecar, sidecar.path);
  }

  @override
  Future<void> setCurrentAside() async {
    final backup = File(_path(_currentName));
    if (!await backup.exists()) return;
    final entry = await _entry(backup);
    final stamp = _stamp(entry.createdAt ?? await backup.lastModified());
    var name = '${Brand.fileSlug}-earlier-$stamp.phrbackup';
    for (var n = 2; await File(_path(name)).exists(); n++) {
      name = '${Brand.fileSlug}-earlier-$stamp-$n.phrbackup';
    }
    final sidecar = File(_sidecarPath(backup.path));
    final hasSidecar = await sidecar.exists();
    await backup.rename(_path(name));
    if (hasSidecar) await sidecar.rename(_sidecarPath(_path(name)));
  }

  @override
  Future<void> delete(AutoBackupEntry entry) async {
    final sidecar = File(_sidecarPath(entry.path));
    if (await sidecar.exists()) await sidecar.delete();
    final file = File(entry.path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<int> totalBytes() async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final item in root.list()) {
      if (item is File) total += await item.length();
    }
    return total;
  }

  @override
  Future<void> pruneEarlierTo(int maxBytes) async {
    final oldestFirst = (await earlier()).reversed;
    for (final entry in oldestFirst) {
      if (await totalBytes() <= maxBytes) return;
      await delete(entry);
    }
  }

  Future<AutoBackupEntry> _entry(File file) async => AutoBackupEntry(
    path: file.path,
    createdAt: await _readCreatedAt(File(_sidecarPath(file.path))),
    sizeBytes: await file.length(),
  );

  String _sidecarPath(String backupPath) => '$backupPath$_sidecarSuffix';

  Future<DateTime?> _readCreatedAt(File sidecar) async {
    try {
      final json = jsonDecode(await sidecar.readAsString());
      return DateTime.parse((json as Map)['createdAt'] as String);
    } catch (_) {
      return null;
    }
  }

  int _suffix(String path) {
    final match = RegExp(r'-(\d+)\.phrbackup$').firstMatch(path);
    return match == null ? 1 : int.parse(match.group(1)!);
  }

  String _basename(String path) => path.substring(path.lastIndexOf('/') + 1);

  String _stamp(DateTime time) {
    final t = time.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
        'T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
  }

  Future<void> _move(File from, String to) async {
    await from.rename(to);
  }
}
