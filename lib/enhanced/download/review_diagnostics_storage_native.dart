import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<File> _file() async {
  final root = await getApplicationSupportDirectory();
  await root.create(recursive: true);
  return File(p.join(root.path, 'review-diagnostics-v1.jsonl'));
}
Future<String> readLog() async {
  final file = await _file();
  if (!await file.exists() || await file.length() > 1024 * 1024) return '';
  return file.readAsString();
}
Future<void> writeLog(String value) async {
  final file = await _file();
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(value, flush: true);
  await temp.rename(file.path);
}
