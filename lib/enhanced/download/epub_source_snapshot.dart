import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../../models/book.dart';
import 'download_epub.dart';

class EpubSourceSnapshot {
  EpubSourceSnapshot(this.book, this.chapters, this.options, this.cover);
  final Book book;
  final Map<String, String> chapters;
  final DownloadEpubOptions options;
  final List<int>? cover;
  static String? _directory;
  static const maxBytes = 24 * 1024 * 1024;
  static void configureDirectory(String path) { _directory = path; }
  static Future<Directory?> _root() async {
    final path = _directory;
    return path == null ? null : Directory(p.join(path, 'epub-source-v1')).create(recursive: true);
  }
  static String _digest(List<int> bytes) => sha256.convert(bytes).toString();
  static Future<void> save(List<int> epub, EpubSourceSnapshot snapshot) async {
    final root = await _root();
    if (root == null) throw StateError('本地正文快照目录不可用');
    final b = snapshot.book;
    final digest = _digest(epub);
    final json = jsonEncode({'version': 1, 'epubHash': digest,
      'book': {'id': b.bookId, 'title': b.title, 'author': b.author, 'intro': b.intro,
        'words': b.wordsNum, 'tags': b.tags, 'category': b.category, 'published': b.publishedDate,
        'status': b.publicationStatus, 'catalog': [for (final c in b.catalog)
          {'id': c.id, 'title': c.title, 'sort': c.sort, 'volume': c.volume, 'md5': c.contentMd5}]},
      'chapters': {for (final c in b.catalog) c.id: snapshot.chapters[c.id]},
      'options': snapshot.options.toJson(), 'cover': snapshot.cover == null ? null : base64Encode(snapshot.cover!)});
    final bytes = utf8.encode(json);
    if (bytes.length > maxBytes) throw StateError('正文快照超出 24 MiB');
    final target = File(p.join(root.path, '$digest.json'));
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
    final files = await root.list(followLinks: false).where((e) => e is File &&
      RegExp(r'^[a-f0-9]{64}\.json$').hasMatch(p.basename(e.path))).cast<File>().toList();
    final times = <String, DateTime>{};
    for (final file in files) { times[file.path] = await file.lastModified(); }
    files.sort((a, b) => times[b.path]!.compareTo(times[a.path]!));
    for (final file in files.where((f) => f.path != target.path).skip(7)) { await file.delete(); }
  }
  static Future<EpubSourceSnapshot> load(String epubPath) async {
    final source = File(epubPath);
    if (await FileSystemEntity.type(epubPath, followLinks: false) != FileSystemEntityType.file ||
      await source.length() > 100 * 1024 * 1024) {
      throw StateError('原 EPUB 不可用或超出大小限制');
    }
    final digest = _digest(await source.readAsBytes());
    final root = await _root();
    if (root == null) throw StateError('本地正文快照目录不可用');
    final file = File(p.join(root.path, '$digest.json'));
    if (!await file.exists() || await file.length() > maxBytes) {
      throw StateError('没有对应的原始章节快照。旧版 EPUB 或已修改文件不支持安全自动补评，请先使用新版下载有权使用的书籍。');
    }
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    if (data['version'] != 1 || data['epubHash'] != digest) throw StateError('快照校验失败');
    final raw = data['book'] as Map<String, dynamic>;
    final catalog = (raw['catalog'] as List).map((v) => BookChapter(id: v['id'] as String,
      title: v['title'] as String, sort: v['sort'] as int, volume: v['volume'] as String?, contentMd5: v['md5'] as String?)).toList();
    final chapters = Map<String, String>.from(data['chapters'] as Map);
    if (catalog.isEmpty || catalog.map((c) => c.id).toSet().length != catalog.length ||
        catalog.any((c) => chapters[c.id]?.trim().isNotEmpty != true)) {
      throw StateError('快照正文不完整');
    }
    final book = Book(bookId: raw['id'] as String, title: raw['title'] as String, author: raw['author'] as String,
      intro: raw['intro'] as String, wordsNum: raw['words'] as int, tags: raw['tags'] as String, imgUrl: '',
      category: raw['category'] as String?, publishedDate: raw['published'] as String?, publicationStatus: raw['status'] as String?, catalog: catalog);
    return EpubSourceSnapshot(book, chapters, DownloadEpubOptions.fromJson(data['options'] as Map<String, dynamic>),
      data['cover'] == null ? null : base64Decode(data['cover'] as String));
  }
  static Future<void> clearAll() async {
    final root = await _root();
    if (root == null) return;
    await for (final entry in root.list(followLinks: false)) {
      if (entry is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(entry.path))) await entry.delete();
    }
  }
}
