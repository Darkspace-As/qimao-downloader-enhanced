// SSLA v1.0 or later; non-commercial.
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One private record per task; never read output files through record paths.
/// Records survive app restart; an unfinished record is displayed as interrupted.
class DownloadHistory {
  static Future<Directory> _root(Directory? supportDirectory) async {
    final support = supportDirectory ?? await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'download-history-v1')).create(recursive: true);
  }

  static Future<String> begin(Map<String, dynamic> record, {Directory? supportDirectory}) async {
    final dir = await (await _root(supportDirectory)).createTemp('task-');
    await _write(dir, record);
    return p.basename(dir.path);
  }

  static Future<void> update(String id, Map<String, dynamic> record, {Directory? supportDirectory}) async {
    if (!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)) throw ArgumentError('Invalid task ID');
    await _write(Directory(p.join((await _root(supportDirectory)).path, id)), record);
  }

  static Future<void> _write(Directory dir, Map<String, dynamic> record) async {
    final target = File(p.join(dir.path, 'record.json'));
    final tmp = File(p.join(dir.path, 'record.tmp'));
    await tmp.writeAsString(jsonEncode(record), flush: true);
    await tmp.rename(target.path);
  }

  static Future<List<Map<String, dynamic>>> list({Directory? supportDirectory}) async {
    final items = <Map<String, dynamic>>[];
    await for (final entry in (await _root(supportDirectory)).list(followLinks: false)) {
      if (entry is! Directory) continue;
      final file = File(p.join(entry.path, 'record.json'));
      try {
        if (!await file.exists() || await file.length() > 65536) continue;
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) {
          items.add({...raw, 'recordId': p.basename(entry.path)});
        }
      } catch (_) {
        items.add({'recordId': p.basename(entry.path), 'title': '无法读取的历史记录', 'status': '记录损坏'});
      }
    }
    items.sort((a, b) => (b['startedAt']?.toString() ?? '').compareTo(a['startedAt']?.toString() ?? ''));
    return items;
  }

  static Future<Directory> _recordDir(String id, Directory? supportDirectory) async {
    if (!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)) throw ArgumentError('Invalid task ID');
    final dir = Directory(p.join((await _root(supportDirectory)).path, id));
    if (await FileSystemEntity.type(dir.path, followLinks: false) != FileSystemEntityType.directory) {
      throw StateError('历史记录不存在');
    }
    return dir;
  }

  static Future<Map<String, dynamic>> _read(String id, Directory? supportDirectory) async {
    final dir = await _recordDir(id, supportDirectory);
    final file = File(p.join(dir.path, 'record.json'));
    if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
        await file.length() > 65536) {
      throw StateError('历史记录损坏');
    }
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  static Future<void> removeRecord(String id, {Directory? supportDirectory}) async {
    final dir = await _recordDir(id, supportDirectory);
    // Do not recursively delete directories or anything at the output path.
    for (final name in ['record.json', 'record.tmp']) {
      final file = File(p.join(dir.path, name));
      if (await FileSystemEntity.type(file.path, followLinks: false) == FileSystemEntityType.file) {
        await file.delete();
      }
    }
    await dir.delete();
  }

  static Future<File?> _output(String id, Directory? supportDirectory) async {
    final record = await _read(id, supportDirectory);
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
    (await _output(id, supportDirectory))?.path;

  static Future<void> deleteOutput(String id, {Directory? supportDirectory}) async {
    final record = await _read(id, supportDirectory);
    final file = await _output(id, supportDirectory);
    if (file == null) throw StateError('文件不存在或已变化');
    // Old records lack a modification fingerprint. Do not delete such files automatically.
    if (record['outputModified'] == null) throw StateError('旧历史缺少文件身份校验，请在文件 App 中手动删除');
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
