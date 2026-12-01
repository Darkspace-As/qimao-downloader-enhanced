import 'dart:io';
import 'package:path/path.dart' as p;

String? _directory;
final _memory = <String, String>{};
void configureDirectory(String path) { _directory = path; }
Future<Directory?> _root() async {
  final path = _directory;
  return path == null ? null : Directory(p.join(path, 'review-checkpoints-v1')).create(recursive: true);
}
String _name(String key) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) throw ArgumentError('Invalid checkpoint key');
  return '$key.json';
}
Future<String?> read(String key) async {
  final name = _name(key);
  final root = await _root();
  if (root == null) return _memory[key];
  final file = File(p.join(root.path, name));
  if (!await file.exists() || await file.length() > 8 * 1024 * 1024) return null;
  return file.readAsString();
}
Future<void> write(String key, String value) async {
  final name = _name(key);
  final root = await _root();
  if (root == null) {
    _memory.remove(key);
    _memory[key] = value;
    while (_memory.length > 4) { _memory.remove(_memory.keys.first); }
    return;
  }
  final file = File(p.join(root.path, name));
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(value, flush: true);
  await temp.rename(file.path);
  final entries = await root.list(followLinks: false).where((e) =>
    e is File && RegExp(r'^[a-f0-9]{64}\.json$').hasMatch(p.basename(e.path))).cast<File>().toList();
  final times = <String, DateTime>{};
  for (final entry in entries) { times[entry.path] = await entry.lastModified(); }
  entries.sort((a, b) => times[b.path]!.compareTo(times[a.path]!));
  final others = entries.where((entry) => entry.path != file.path);
  for (final entry in others.skip(3)) { await entry.delete(); }
}
Future<void> clearAll() async {
  _memory.clear();
  final root = await _root();
  if (root == null) return;
  await for (final e in root.list(followLinks: false)) {
    if (e is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(e.path))) await e.delete();
  }
}
