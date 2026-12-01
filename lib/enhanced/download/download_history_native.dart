// SSLA v1.0 or later; non-commercial.
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One private record per task; never read output files through record paths.
/// Records survive app restart; an unfinished record is displayed as interrupted.
class DownloadHistory {
  static Future<Directory> _root() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'download-history-v1')).create(recursive: true);
  }

  static Future<String> begin(Map<String, dynamic> record) async {
    final dir = await (await _root()).createTemp('task-');
    await _write(dir, record);
    return p.basename(dir.path);
  }

  static Future<void> update(String id, Map<String, dynamic> record) async {
    if (!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)) throw ArgumentError('Invalid task ID');
    await _write(Directory(p.join((await _root()).path, id)), record);
  }

  static Future<void> _write(Directory dir, Map<String, dynamic> record) async {
    final target = File(p.join(dir.path, 'record.json'));
    final tmp = File(p.join(dir.path, 'record.tmp'));
    await tmp.writeAsString(jsonEncode(record), flush: true);
    await tmp.rename(target.path);
  }

  static Future<List<Map<String, dynamic>>> list() async {
    final items = <Map<String, dynamic>>[];
    await for (final entry in (await _root()).list(followLinks: false)) {
      if (entry is! Directory) continue;
      final file = File(p.join(entry.path, 'record.json'));
      try {
        if (!await file.exists() || await file.length() > 65536) continue;
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) items.add(raw);
      } catch (_) {
        items.add({'title': '无法读取的历史记录', 'status': '记录损坏'});
      }
    }
    items.sort((a, b) => (b['startedAt']?.toString() ?? '').compareTo(a['startedAt']?.toString() ?? ''));
    return items;
  }

  static Future<int?> outputBytes(String path) async {
    final f = File(path);
    return await f.exists() ? f.length() : null;
  }
}
