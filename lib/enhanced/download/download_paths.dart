import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App Documents is exposed by the existing iOS file-sharing plist keys.
/// Private configuration and history stay in Application Support.
Future<Directory> bookDownloadDirectory({required bool epub, Directory? documents}) async {
  final root = documents ?? await getApplicationDocumentsDirectory();
  return Directory(p.join(root.path, '下载书籍', epub ? 'EPUB' : 'TXT')).create(recursive: true);
}

String safeBookFileName(String title, String id) {
  final sanitized = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  final value = String.fromCharCodes(sanitized.runes.take(55)).replaceAll(RegExp(r'^\.+|[. ]+$'), '');
  return value.isEmpty ? 'book-${id.replaceAll(RegExp(r'[^0-9a-zA-Z_-]'), '_')}' : value;
}

Future<String> unusedBookPath(String path) async {
  final extension = p.extension(path);
  final base = extension.isEmpty ? path : p.withoutExtension(path);
  for (var i = 0; i < 10000; i++) {
    final candidate = i == 0 ? path : '$base ($i)$extension';
    if (await FileSystemEntity.type(candidate, followLinks: false) == FileSystemEntityType.notFound) return candidate;
  }
  throw StateError('同名文件过多');
}

/// Reclaim only our own expired staging directories, never finished books or
/// unknown contents. A crash can leave a pending file in Documents.
Future<int> purgeFanqieExportStaging(Directory parent, {DateTime? now}) async {
  if (await FileSystemEntity.type(parent.path, followLinks: false) != FileSystemEntityType.directory) return 0;
  final cutoff = (now ?? DateTime.now()).subtract(const Duration(hours: 24));
  var removed = 0;
  await for (final entry in parent.list(followLinks: false)) {
    if (entry is! Directory || !RegExp(r'^\.fanqie-export-[A-Za-z0-9_-]+$').hasMatch(p.basename(entry.path))) continue;
    if (!(await entry.stat()).modified.isBefore(cutoff)) continue;
    final children = await entry.list(followLinks: false).toList();
    if (children.any((child) => child is! File ||
        !const {'output.epub', 'output.txt'}.contains(p.basename(child.path)))) {
      continue;
    }
    // Never recursively remove a directory, even after it was inspected.
    for (final child in children) {
      if (await FileSystemEntity.type(child.path, followLinks: false) != FileSystemEntityType.file) continue;
      await child.delete();
    }
    await entry.delete();
    removed++;
  }
  return removed;
}
