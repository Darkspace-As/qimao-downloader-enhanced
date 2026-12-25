// SSLA v1.0 or later; non-commercial.
import 'dart:convert';
import 'dart:io';
import 'fanqie_chapter_cache.dart';
import 'file_digest.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One private record per task; never read output files through record paths.
/// Records survive app restart; an unfinished record is displayed as interrupted.
class DownloadHistory {
  // Long-book diagnostic metadata can exceed the old 64 KiB read limit.
  // Keep one bounded read/write limit; never store book content here.
  static const maxRecordBytes = 4 * 1024 * 1024;
  static final _taskId = RegExp(r'^task-[a-zA-Z0-9_-]+$');
  static Future<Directory> _root(Directory? supportDirectory) async {
    final support = supportDirectory ?? await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'download-history-v1')).create(recursive: true);
  }

  static Future<String> begin(Map<String, dynamic> record, {Directory? supportDirectory}) async {
    final dir = await (await _root(supportDirectory)).createTemp('task-');
    try {
      await _write(dir, record);
      return p.basename(dir.path);
    } catch (_) {
      try { await dir.delete(); } catch (_) {}
      rethrow;
    }
  }

  static Future<void> update(String id, Map<String, dynamic> record, {Directory? supportDirectory}) async {
    await _write(await _recordDir(id, supportDirectory), record);
  }

  static Future<void> _write(Directory dir, Map<String, dynamic> record) async {
    final target = File(p.join(dir.path, 'record.json'));
    final tmp = File(p.join(dir.path, 'record.tmp'));
    final bytes = utf8.encode(jsonEncode(record));
    if (bytes.length > maxRecordBytes) throw StateError('历史元数据超过安全容量，原记录保留');
    for (final file in [target, tmp]) {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound && type != FileSystemEntityType.file) {
        throw StateError('历史记录路径异常');
      }
    }
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target.path);
    } finally {
      // Only remove the private temporary file; never touch an EPUB.
      try {
        if (await FileSystemEntity.type(tmp.path, followLinks: false) == FileSystemEntityType.file) {
          await tmp.delete();
        }
      } catch (_) {}
    }
  }

  static Future<List<Map<String, dynamic>>> list({Directory? supportDirectory, bool includeOutput = false}) async {
    final items = <Map<String, dynamic>>[];
    await for (final entry in (await _root(supportDirectory)).list(followLinks: false)) {
      if (entry is! Directory || !_taskId.hasMatch(p.basename(entry.path))) continue;
      final id = p.basename(entry.path);
      try {
        final raw = await _readFile(File(p.join(entry.path, 'record.json')));
        // Reuse the parsed record. Probe one file at a time and reserve
        // content hashing for explicit verification or destructive actions.
        String? path;
        if (includeOutput) {
          try { path = (await _output(raw))?.path; } catch (_) {}
        }
        items.add({...raw, 'recordId': id, if (includeOutput) 'existingPath': path});
      } catch (_) {
        // Missing, malformed and oversized records remain visible.
        items.add({'recordId': id, 'title': '无法读取的历史记录', 'status': '记录损坏'});
      }
    }
    items.sort((a, b) => (b['startedAt']?.toString() ?? '').compareTo(a['startedAt']?.toString() ?? ''));
    return items;
  }

  static Future<Directory> _recordDir(String id, Directory? supportDirectory) async {
    if (!_taskId.hasMatch(id)) throw ArgumentError('Invalid task ID');
    final dir = Directory(p.join((await _root(supportDirectory)).path, id));
    if (await FileSystemEntity.type(dir.path, followLinks: false) != FileSystemEntityType.directory) {
      throw StateError('历史记录不存在');
    }
    return dir;
  }

  /// Look up one bounded private receipt, never the entire library.
  static Future<Map<String, dynamic>> readRecord(String id, {Directory? supportDirectory}) =>
      _read(id,supportDirectory);

  static Future<Map<String, dynamic>> _read(String id, Directory? supportDirectory) async {
    final dir = await _recordDir(id, supportDirectory);
    return _readFile(File(p.join(dir.path, 'record.json')));
  }

  static Future<Map<String, dynamic>> _readFile(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
        await file.length() > maxRecordBytes) {
      throw StateError('历史记录损坏或超过安全容量');
    }
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic>) throw const FormatException('历史记录格式无效');
    return value;
  }

  static Future<void> removeRecord(String id, {Directory? supportDirectory}) async {
    final dir = await _recordDir(id, supportDirectory);
    await FanqieChapterCache.remove(supportDirectory ?? await getApplicationSupportDirectory(), id);
    // Do not recursively delete directories or anything at the output path.
    for (final name in ['record.json', 'record.tmp']) {
      final file = File(p.join(dir.path, name));
      if (await FileSystemEntity.type(file.path, followLinks: false) == FileSystemEntityType.file) {
        await file.delete();
      }
    }
    await dir.delete();
  }

  static Future<File?> _output(Map<String, dynamic> record) async {
    final path = record['path'];
    if (path is! String || !p.isAbsolute(path) ||
        !['epub', 'singleTxt'].contains(record['format']) ||
        !['完成', '部分完成'].contains(record['status'])) {
      return null;
    }
    final ext = record['format'] == 'epub' ? '.epub' : '.txt';
    if (p.extension(path).toLowerCase() != ext) return null;
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) return null;
    final file = File(path);
    final stat = await file.stat();
    if (record['bytes'] is! int || stat.size != record['bytes']) return null;
    if (record['outputModified'] != null && stat.modified.toUtc().toIso8601String() != record['outputModified']) return null;
    return file;
  }

  static Future<String?> existingPath(String id, {Directory? supportDirectory}) async =>
    (await _output(await _read(id, supportDirectory)))?.path;

  /// Deliberately not used by the history list: hashing every book on each
  /// refresh would be expensive. Require this check before destructive actions
  /// and before discarding a resumable workspace.
  static Future<String?> verifiedPath(String id, {Directory? supportDirectory}) async {
    final record = await _read(id, supportDirectory);
    final file = await _output(record);
    if (file == null) return null;
    final metrics = record['metrics'];
    final embedded = metrics is Map ? metrics['outputEpubSha256'] : null;
    final digest = record['outputSha256'] ?? embedded;
    if (embedded != null && embedded != digest) return null;
    if (record['outputCommitVersion'] != null && !_hasValidCommit(record)) return null;
    if (digest != null) {
      if (digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) return null;
      if (await fileDigest(file.path) != digest) return null;
      // Detect changes during the streamed read too.
      final latest = await _read(id, supportDirectory);
      if (jsonEncode(latest) != jsonEncode(record) || await _output(latest) == null) return null;
    }
    return file.path;
  }

  static bool _hasValidCommit(Map<String, dynamic> record) {
    final version = record['outputCommitVersion'];
    if (version is! int || record['outputSha256'] is! String) return false;
    if (version == 1) return record['source'] == 'fanqie';
    final metrics = record['metrics'];
    if (version == 3) {
      return record['rc17Incremental'] == true && record['format'] == 'epub' &&
          record['rc19Continuous'] != true && ['local','qimao','fanqie'].contains(record['source']) &&
          metrics is Map && metrics['outputEpubSha256'] == record['outputSha256'];
    }
    return version == 2 && record['source'] == 'qimao' && record['format'] == 'epub' &&
        record['rc19Continuous'] != true && metrics is Map &&
        metrics['outputEpubSha256'] == record['outputSha256'];
  }

  /// Single-pass and incremental exports write a bounded commit intent before
  /// moving its verified staging file. Recover only an already present final
  /// file. Never promote staging, overwrite, delete or fetch a new book here.
  static Future<bool> recoverPreparedOutput(String id, {Directory? supportDirectory}) async {
    final record = await _read(id, supportDirectory);
    if (!_hasValidCommit(record)) return false;
    if (['完成', '部分完成'].contains(record['status'])) {
      return await verifiedPath(id, supportDirectory: supportDirectory) != null;
    }
    final path = record['path'], kind = record['format'];
    final digest = record['outputSha256'], size = record['bytes'];
    final metrics = record['metrics'];
    if (metrics is Map && metrics['outputEpubSha256'] != null && metrics['outputEpubSha256'] != digest) {
      return false;
    }
    final status = record['preparedStatus'];
    if (record['status'] != '待确认文件' ||
        path is! String || !p.isAbsolute(path) ||
        !['epub', 'singleTxt'].contains(kind) ||
        p.extension(path).toLowerCase() != (kind == 'epub' ? '.epub' : '.txt') ||
        !['完成', '部分完成'].contains(status) ||
        digest is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        size is! int || size <= 0) {
      return false;
    }
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) return false;
    final file = File(path);
    final before = await file.stat();
    if (before.size != size || await fileDigest(file.path) != digest) return false;
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) return false;
    final after = await file.stat();
    if (after.size != size || after.modified != before.modified) return false;
    // Do not replace a record which changed while verification was running.
    final latest = await _read(id, supportDirectory);
    if (jsonEncode(latest) != jsonEncode(record)) {
      if (latest['outputSha256'] == digest && latest['source'] == record['source'] &&
          latest['outputCommitVersion'] == record['outputCommitVersion'] &&
          ['完成', '部分完成'].contains(latest['status'])) {
        return await verifiedPath(id, supportDirectory: supportDirectory) == path;
      }
      return false;
    }
    final completed = <String, dynamic>{...record,
      'status': status, 'progress': 1.0,
      'outputModified': after.modified.toUtc().toIso8601String(),
      'finishedAt': DateTime.now().toUtc().toIso8601String(),
    }..remove('preparedStatus');
    await update(id, completed, supportDirectory: supportDirectory);
    return true;
  }

  static Future<void> deleteOutput(String id, {Directory? supportDirectory}) async {
    final record = await _read(id, supportDirectory);
    final file = await _output(record);
    if (file == null) throw StateError('文件不存在或已变化');
    // Old records lack a modification fingerprint. Do not delete such files automatically.
    if (record['outputModified'] == null) throw StateError('旧历史缺少文件身份校验，请在文件 App 中手动删除');
    if (await verifiedPath(id, supportDirectory: supportDirectory) != file.path) {
      throw StateError('文件内容已变化，拒绝删除');
    }
    await file.delete();
  }

  static Future<void> deleteOutputAndRecord(String id, {Directory? supportDirectory}) async {
    // If validation or file deletion fails, never remove the record.
    await deleteOutput(id, supportDirectory: supportDirectory);
    await removeRecord(id, supportDirectory: supportDirectory);
  }

  static Future<String?> outputModified(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file) return null;
    return (await File(path).stat()).modified.toUtc().toIso8601String();
  }

  static Future<int?> outputBytes(String path) async {
    final f = File(path);
    return await f.exists() ? f.length() : null;
  }
}
