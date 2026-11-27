import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Native adapter: isolated immutable snapshots, never writes chapter caches.
/// Pass only schema-validated documents. No cookies/tokens are persisted here.
class ReviewStore {
  final Directory root;
  ReviewStore(this.root);
  Directory _directory(String bookId) {
    if (bookId.trim().isEmpty) throw ArgumentError('书籍ID不能为空');
    return Directory(p.join(root.path, 'reviews', sha256.convert(utf8.encode(bookId)).toString()));
  }

  Future<File> save(String bookId, Map<String, dynamic> document) async {
    final bytes = utf8.encode(jsonEncode(document));
    if (bytes.length > 20 * 1024 * 1024) throw ArgumentError('评论快照超过20MB');
    final dir = _directory(bookId);
    await dir.create(recursive:true);
    final pending = await dir.createTemp('snapshot-');
    final staging = File(p.join(pending.path, 'pending.json'));
    try {
      await staging.writeAsBytes(bytes, flush:true);
      return await staging.rename(p.join(pending.path, 'reviews.json'));
    } catch (_) {
      await pending.delete(recursive:true);
      rethrow;
    }
  }

  Future<List<File>> list(String bookId) async {
    final dir = _directory(bookId);
    if (!await dir.exists()) return [];
    final result = <File>[];
    await for (final item in dir.list(followLinks:false)) {
      if (item is! Directory) continue;
      final file = File(p.join(item.path, 'reviews.json'));
      if (await file.exists()) result.add(file);
    }
    // Deterministic order; snapshot random suffix is not a timestamp.
    result.sort((a,b) => a.path.compareTo(b.path));
    return result;
  }

  Future<Map<String,dynamic>> read(String bookId, File snapshot) async {
    final dir = _directory(bookId);
    final base = await dir.resolveSymbolicLinks();
    final actual = await snapshot.resolveSymbolicLinks();
    if (!p.isWithin(base,actual) || p.basename(actual) != 'reviews.json') {
      throw ArgumentError('不能读取其他书籍或外部文件');
    }
    final file = File(actual);
    if (await file.length() > 20 * 1024 * 1024) throw const FormatException('评论快照超过20MB');
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String,dynamic>) throw const FormatException('评论快照格式错误');
    return data;
  }
}
