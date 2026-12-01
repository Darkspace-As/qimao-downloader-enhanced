import 'dart:io';
import 'package:path/path.dart' as p;

String? _directory;
String _memory = '';
void configureDirectory(String path) { _directory = path; }

Future<File?> _file() async {
  final path = _directory;
  if (path == null) return null;
  final root = await Directory(path).create(recursive: true);
  return File(p.join(root.path, 'review-diagnostics-v1.jsonl'));
}
Future<String> readLog() async {
  final file = await _file();
  if (file == null) return _memory;
  if (!await file.exists() || await file.length() > 1024 * 1024) return '';
  return file.readAsString();
}
Future<void> writeLog(String value) async {
  final file = await _file();
  if (file == null) { _memory = value; return; }
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(value, flush: true);
  await temp.rename(file.path);
}
