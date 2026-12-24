import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
export 'publication_cleanup.dart' show purgeFanqieExportStaging;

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
