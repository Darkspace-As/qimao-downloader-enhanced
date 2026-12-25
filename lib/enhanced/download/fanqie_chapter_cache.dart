import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../../models/book.dart';
import 'file_digest.dart';

/// Private, per-task chapter journal. A changed book or catalog cannot reuse
/// a prefix. Only validated, authorized body text goes here, never a session.
class FanqieChapterCache {
  FanqieChapterCache._(this.dir, this.scope);
  final Directory dir;
  final String scope;
  static String _hash(String value) =>
      sha256.convert(utf8.encode(value)).toString();
  static Future<FanqieChapterCache> open(
    Directory support,
    String task,
    Book book,
  ) async {
    final dir = Directory(p.join(support.path, 'fanqie-${_hash(task)}'));
    await dir.create(recursive: true);
    final scope = _hash(
      jsonEncode([
        book.bookId,
        for (final c in book.catalog) [c.id, c.title, c.volume, c.contentMd5],
      ]),
    );
    final result = FanqieChapterCache._(dir, scope);
    await result._check();
    return result;
  }

  Future<void> _check() async {
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('章节缓存路径不可用');
    }
  }

  String _key(BookChapter c) => _hash('$scope/${c.id}');
  static List<int> _digest(String key, Uint8List bytes) {
    final sink = DigestSink();
    sha256.startChunkedConversion(sink)
      ..add(ascii.encode(key))
      ..add(bytes)
      ..close();
    return sink.value.bytes;
  }

  Future<void> save(BookChapter c, String body) async {
    await _check();
    final key = _key(c);
    final path = p.join(dir.path, key);
    final bytes = utf8.encode(body);
    if (bytes.isEmpty || bytes.length > 8000000) throw StateError('章节容量异常');
    final digest = _digest(key, bytes);
    final temp = File('$path.tmp');
    for (final file in [temp, File(path)]) {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw StateError('章节文件异常');
      }
    }
    final handle = await temp.open(mode: FileMode.writeOnly);
    try {
      await handle.writeFrom(digest);
      await handle.writeFrom(bytes);
      await handle.flush();
    } finally {
      await handle.close();
    }
    await temp.rename(path);
  }

  Future<String?> read(BookChapter c) async {
    await _check();
    final key = _key(c);
    final f = File(p.join(dir.path, key));
    final saved = await _verified(f, key);
    if (saved != null) return saved;
    // A crash may land between flush and rename. Only a full, scoped and
    // digest-checked chapter can finish that commit. Prefer a valid final.
    final pending = File('${f.path}.tmp');
    final recovered = await _verified(pending, key);
    if (recovered == null) return null;
    await _check();
    await pending.rename(f.path);
    return recovered;
  }

  Future<String?> _verified(File f, String key) async {
    final type = await FileSystemEntity.type(f.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file || await f.length() > 8000032) {
      throw StateError('章节缓存文件异常');
    }
    final raw = await f.readAsBytes();
    if (raw.length <= 32) return null;
    final bytes = Uint8List.sublistView(raw, 32);
    final expected = _digest(key, bytes);
    for (var i = 0; i < 32; i++) {
      if (raw[i] != expected[i]) return null;
    }
    final body = utf8.decode(bytes);
    return body.trim().isEmpty ? null : body;
  }

  static Future<void> remove(Directory support, String task) async {
    final folder = Directory(p.join(support.path, 'fanqie-${_hash(task)}'));
    if (await FileSystemEntity.type(folder.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is File &&
          RegExp(
            r'^[a-f0-9]{64}(?:\.tmp)?$',
          ).hasMatch(p.basename(entry.path))) {
        await entry.delete();
      }
    }
    if (await folder.list().isEmpty) await folder.delete();
  }
}
