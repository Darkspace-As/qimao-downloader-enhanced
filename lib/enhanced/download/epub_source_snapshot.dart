import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../../models/book.dart';
import 'download_epub.dart';
import 'epub_review_recovery.dart';

/// An inventory entry describes the manifest, not verified EPUB availability.
class EpubSnapshotInfo {
  const EpubSnapshotInfo({required this.digest, required this.bytes, required this.legacy,
    required this.title, required this.chapters, required this.manifestValid});
  final String digest, title;
  final int bytes, chapters;
  final bool legacy, manifestValid;
}

class EpubSnapshotReader {
  EpubSnapshotReader(this.book,this.options,this.cover,this._root,this._hashes,this._legacy,this._sourcePath,this._digest);
  final Book book;
  final DownloadEpubOptions options;
  final List<int>? cover;
  final Directory? _root;
  final List<String> _hashes;
  final Map<String,String>? _legacy;
  final String _sourcePath, _digest;
  Future<EpubReviewRecovery> readReviews() async {
    final file = File(_sourcePath);
    if (await file.length() > EpubReviewRecovery.maxFileBytes) throw StateError('原 EPUB 超过补评读取上限');
    final bytes = await file.readAsBytes();
    if (sha256.convert(bytes).toString() != _digest) throw StateError('原 EPUB 已变化');
    return EpubReviewRecovery.read(bytes, book);
  }
  Future<EpubSourceSnapshot> readRange(int first,int last) async {
    if (first<1 || last<first || last>book.catalog.length) throw RangeError('Invalid chapter range');
    final catalog = book.catalog.sublist(first-1,last);
    final chapters = <String,String>{};
    var bytes = 0;
    for (var i=first-1;i<last;i++) {
      final chapter = book.catalog[i];
      String text;
      if (_legacy != null) {
        text = _legacy[chapter.id] ?? '';
      } else {
        final file = File(p.join(_root!.path,'chapter-$i.txt'));
        if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
            await file.length()>EpubSourceSnapshot.maxChapterBytes) {
          throw StateError('章节快照缺失或超限');
        }
        final content = await file.readAsBytes();
        if (sha256.convert(content).toString()!=_hashes[i]) throw StateError('章节快照校验失败');
        text = utf8.decode(content);
      }
      bytes += utf8.encode(text).length;
      if (bytes>EpubSourceSnapshot.maxReadBytes) throw StateError('所选正文超过 64 MiB，请缩小章节范围');
      if (text.trim().isEmpty) throw StateError('快照正文不完整');
      chapters[chapter.id]=text;
    }
    return EpubSourceSnapshot(book.copyWith(catalog:catalog),chapters,options,cover);
  }
}

class EpubSourceSnapshot {
  EpubSourceSnapshot(this.book,this.chapters,this.options,this.cover);
  final Book book;
  final Map<String,String> chapters;
  final DownloadEpubOptions options;
  final List<int>? cover;
  static String? _directory;
  static const maxBytes = 24*1024*1024; // legacy manifest
  static const maxChapterBytes = 8*1024*1024;
  static const maxSnapshotBytes = 512*1024*1024;
  static const maxReadBytes = 64*1024*1024;
  static const maxStoredSnapshots = 32;
  static const maxStoredBytes = 4*1024*1024*1024;

  /// Count both modern directories and legacy JSON files; no automatic eviction.
  static Future<List<EpubSnapshotInfo>> inventory() async {
    final root = await _root();
    if (root == null) return [];
    final result = <EpubSnapshotInfo>[];
    await for (final entry in root.list(followLinks:false)) {
      final match = RegExp(r'^([a-f0-9]{64})\.(parts|json)
  static void configureDirectory(String path) { _directory=path; }
  static Future<Directory?> _root() async {
    final path = _directory;
    return path==null?null:Directory(p.join(path,'epub-source-v1')).create(recursive:true);
  }
  static String _digest(List<int> bytes)=>sha256.convert(bytes).toString();
  static Map<String,dynamic> _metadata(Book b)=>{'id':b.bookId,'title':b.title,'author':b.author,'intro':b.intro,
    'words':b.wordsNum,'tags':b.tags,'category':b.category,'published':b.publishedDate,'status':b.publicationStatus,
    'catalog':[for(final c in b.catalog) {'id':c.id,'title':c.title,'sort':c.sort,'volume':c.volume,'md5':c.contentMd5}]};
  static Book _book(Map<String,dynamic> raw) {
    final catalog=(raw['catalog'] as List).map((v)=>BookChapter(id:v['id'] as String,title:v['title'] as String,
      sort:v['sort'] as int,volume:v['volume'] as String?,contentMd5:v['md5'] as String?)).toList();
    if(catalog.isEmpty || catalog.length>50000 || catalog.map((c)=>c.id).toSet().length!=catalog.length) {
      throw StateError('快照目录无效');
    }
    return Book(bookId:raw['id'] as String,title:raw['title'] as String,author:raw['author'] as String,
      intro:raw['intro'] as String,wordsNum:raw['words'] as int,tags:raw['tags'] as String,imgUrl:'',
      category:raw['category'] as String?,publishedDate:raw['published'] as String?,publicationStatus:raw['status'] as String?,catalog:catalog);
  }
  static Future<void> save(List<int> epub,EpubSourceSnapshot snapshot) async {
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final digest=_digest(epub);
    final target=Directory(p.join(root.path,'$digest.parts'));
    final temp=await root.createTemp('.snapshot-');
    try {
      final hashes=<String>[];
      var total=0;
      for(var i=0;i<snapshot.book.catalog.length;i++) {
        final text=snapshot.chapters[snapshot.book.catalog[i].id];
        if(text==null || text.trim().isEmpty) throw StateError('正文快照不完整');
        final bytes=utf8.encode(text);
        total+=bytes.length;
        if(bytes.length>maxChapterBytes || total>maxSnapshotBytes) throw StateError('正文快照容量超限');
        hashes.add(_digest(bytes));
        await File(p.join(temp.path,'chapter-$i.txt')).writeAsBytes(bytes,flush:true);
      }
      final meta=utf8.encode(jsonEncode({'version':2,'epubHash':digest,'book':_metadata(snapshot.book),
        'hashes':hashes,'options':snapshot.options.toJson(),'cover':snapshot.cover==null?null:base64Encode(snapshot.cover!)}));
      if(meta.length>maxBytes) throw StateError('快照元数据超限');
      await File(p.join(temp.path,'manifest.json')).writeAsBytes(meta,flush:true);
      // Same EPUB digest is immutable; never remove an existing valid snapshot.
      if(!await target.exists()) {
        // Keep explicit count and disk capacity instead of silently evicting books.
        final entries = await inventory();
        final stored = total + meta.length + entries.fold<int>(0,(sum,e)=>sum+e.bytes);
        if(entries.length>=maxStoredSnapshots || stored>maxStoredBytes) {
          throw StateError('正文快照达到 32 份或 4 GiB，请在任务管理清理不再需要的快照');
        }
        await temp.rename(target.path);
      }
    } finally { if(await temp.exists()) await temp.delete(recursive:true); }
  }
  static Future<EpubSnapshotReader> open(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file ||
        await source.length()>2*1024*1024*1024) {
      throw StateError('原 EPUB 不可用或超出 2 GiB 安全限制');
    }
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final modern=await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory;
    final file=modern?File(p.join(parts.path,'manifest.json')):File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file || await file.length()>maxBytes) {
      throw StateError('没有对应的原始章节快照。旧版或已修改文件不支持自动补评。');
    }
    final data=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    if(data['version']!=(modern?2:1) || data['epubHash']!=digest) throw StateError('快照校验失败');
    final book=_book(data['book'] as Map<String,dynamic>);
    final hashes=modern?List<String>.from(data['hashes'] as List):<String>[];
    if(modern && (hashes.length!=book.catalog.length || hashes.any((h)=>!RegExp(r'^[a-f0-9]{64}$').hasMatch(h)))) throw StateError('章节校验清单无效');
    final legacy=modern?null:Map<String,String>.from(data['chapters'] as Map);
    return EpubSnapshotReader(book,DownloadEpubOptions.fromJson(data['options'] as Map<String,dynamic>),
      data['cover']==null?null:base64Decode(data['cover'] as String),modern?parts:null,hashes,legacy,epubPath,digest);
  }
  static Future<EpubSourceSnapshot> load(String epubPath) async {
    final reader=await open(epubPath);
    return reader.readRange(1,reader.book.catalog.length);
  }
  /// Drop a matching temporary snapshot, never the user's exported EPUB.
  static Future<void> discardForFile(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file) throw StateError('原文件不可用');
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null)return;
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final legacy=File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory) await parts.delete(recursive:true);
    if(await FileSystemEntity.type(legacy.path,followLinks:false)==FileSystemEntityType.file) await legacy.delete();
  }
  static Future<void> clearAll() async {
    final root=await _root();
    if(root==null) return;
    await for(final entry in root.list(followLinks:false)) {
      if(entry is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(entry.path))) await entry.delete();
      if(entry is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(entry.path))) await entry.delete(recursive:true);
    }
  }
}
).firstMatch(p.basename(entry.path));
      if (match == null) continue;
      final legacy = match[2] == 'json';
      if (legacy ? entry is! File : entry is! Directory) continue;
      final digest = match[1]!;
      final manifest = legacy ? File(entry.path) : File(p.join(entry.path,'manifest.json'));
      var bytes = 0;
      if (legacy) {
        bytes = await File(entry.path).length();
      } else {
        await for (final child in Directory(entry.path).list(followLinks:false)) {
          if (child is File) bytes += await child.length();
        }
      }
      var title = '无法识别的快照', chapters = 0, valid = false;
      try {
        if (await FileSystemEntity.type(manifest.path,followLinks:false) != FileSystemEntityType.file ||
            await manifest.length() > maxBytes) {
          throw StateError('快照清单缺失或超限');
        }
        final data = jsonDecode(await manifest.readAsString()) as Map<String,dynamic>;
        if (data['version'] != (legacy ? 1 : 2) || data['epubHash'] != digest) {
          throw StateError('快照清单身份无效');
        }
        final book = _book(data['book'] as Map<String,dynamic>);
        title = book.title;
        chapters = book.catalog.length;
        if (legacy) {
          final texts = data['chapters'] as Map;
          valid = book.catalog.every((c) => texts[c.id] is String &&
            (texts[c.id] as String).trim().isNotEmpty);
        } else {
          final hashes = List<String>.from(data['hashes'] as List);
          valid = hashes.length == chapters && hashes.every((h) => RegExp(r'^[a-f0-9]{64}
  static void configureDirectory(String path) { _directory=path; }
  static Future<Directory?> _root() async {
    final path = _directory;
    return path==null?null:Directory(p.join(path,'epub-source-v1')).create(recursive:true);
  }
  static String _digest(List<int> bytes)=>sha256.convert(bytes).toString();
  static Map<String,dynamic> _metadata(Book b)=>{'id':b.bookId,'title':b.title,'author':b.author,'intro':b.intro,
    'words':b.wordsNum,'tags':b.tags,'category':b.category,'published':b.publishedDate,'status':b.publicationStatus,
    'catalog':[for(final c in b.catalog) {'id':c.id,'title':c.title,'sort':c.sort,'volume':c.volume,'md5':c.contentMd5}]};
  static Book _book(Map<String,dynamic> raw) {
    final catalog=(raw['catalog'] as List).map((v)=>BookChapter(id:v['id'] as String,title:v['title'] as String,
      sort:v['sort'] as int,volume:v['volume'] as String?,contentMd5:v['md5'] as String?)).toList();
    if(catalog.isEmpty || catalog.length>50000 || catalog.map((c)=>c.id).toSet().length!=catalog.length) {
      throw StateError('快照目录无效');
    }
    return Book(bookId:raw['id'] as String,title:raw['title'] as String,author:raw['author'] as String,
      intro:raw['intro'] as String,wordsNum:raw['words'] as int,tags:raw['tags'] as String,imgUrl:'',
      category:raw['category'] as String?,publishedDate:raw['published'] as String?,publicationStatus:raw['status'] as String?,catalog:catalog);
  }
  static Future<void> save(List<int> epub,EpubSourceSnapshot snapshot) async {
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final digest=_digest(epub);
    final target=Directory(p.join(root.path,'$digest.parts'));
    final temp=await root.createTemp('.snapshot-');
    try {
      final hashes=<String>[];
      var total=0;
      for(var i=0;i<snapshot.book.catalog.length;i++) {
        final text=snapshot.chapters[snapshot.book.catalog[i].id];
        if(text==null || text.trim().isEmpty) throw StateError('正文快照不完整');
        final bytes=utf8.encode(text);
        total+=bytes.length;
        if(bytes.length>maxChapterBytes || total>maxSnapshotBytes) throw StateError('正文快照容量超限');
        hashes.add(_digest(bytes));
        await File(p.join(temp.path,'chapter-$i.txt')).writeAsBytes(bytes,flush:true);
      }
      final meta=utf8.encode(jsonEncode({'version':2,'epubHash':digest,'book':_metadata(snapshot.book),
        'hashes':hashes,'options':snapshot.options.toJson(),'cover':snapshot.cover==null?null:base64Encode(snapshot.cover!)}));
      if(meta.length>maxBytes) throw StateError('快照元数据超限');
      await File(p.join(temp.path,'manifest.json')).writeAsBytes(meta,flush:true);
      // Same EPUB digest is immutable; never remove an existing valid snapshot.
      if(!await target.exists()) {
        // Keep explicit count and disk capacity instead of silently evicting books.
        final dirs=await root.list(followLinks:false).where((e)=>e is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(e.path))).cast<Directory>().toList();
        var stored=total+meta.length;
        for(final dir in dirs) {
          await for(final entry in dir.list(followLinks:false)) { if(entry is File) stored+=await entry.length(); }
        }
        if(dirs.length>=32 || stored>4*1024*1024*1024) throw StateError('正文快照达到 32 份或 4 GiB，请清理不再需要的快照');
        await temp.rename(target.path);
      }
    } finally { if(await temp.exists()) await temp.delete(recursive:true); }
  }
  static Future<EpubSnapshotReader> open(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file ||
        await source.length()>2*1024*1024*1024) {
      throw StateError('原 EPUB 不可用或超出 2 GiB 安全限制');
    }
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final modern=await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory;
    final file=modern?File(p.join(parts.path,'manifest.json')):File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file || await file.length()>maxBytes) {
      throw StateError('没有对应的原始章节快照。旧版或已修改文件不支持自动补评。');
    }
    final data=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    if(data['version']!=(modern?2:1) || data['epubHash']!=digest) throw StateError('快照校验失败');
    final book=_book(data['book'] as Map<String,dynamic>);
    final hashes=modern?List<String>.from(data['hashes'] as List):<String>[];
    if(modern && (hashes.length!=book.catalog.length || hashes.any((h)=>!RegExp(r'^[a-f0-9]{64}$').hasMatch(h)))) throw StateError('章节校验清单无效');
    final legacy=modern?null:Map<String,String>.from(data['chapters'] as Map);
    return EpubSnapshotReader(book,DownloadEpubOptions.fromJson(data['options'] as Map<String,dynamic>),
      data['cover']==null?null:base64Decode(data['cover'] as String),modern?parts:null,hashes,legacy,epubPath,digest);
  }
  static Future<EpubSourceSnapshot> load(String epubPath) async {
    final reader=await open(epubPath);
    return reader.readRange(1,reader.book.catalog.length);
  }
  /// Drop a matching temporary snapshot, never the user's exported EPUB.
  static Future<void> discardForFile(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file) throw StateError('原文件不可用');
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null)return;
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final legacy=File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory) await parts.delete(recursive:true);
    if(await FileSystemEntity.type(legacy.path,followLinks:false)==FileSystemEntityType.file) await legacy.delete();
  }
  static Future<void> clearAll() async {
    final root=await _root();
    if(root==null) return;
    await for(final entry in root.list(followLinks:false)) {
      if(entry is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(entry.path))) await entry.delete();
      if(entry is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(entry.path))) await entry.delete(recursive:true);
    }
  }
}
).hasMatch(h));
        }
      } catch (_) { /* Damaged manifests remain visible and manually removable. */ }
      result.add(EpubSnapshotInfo(digest:digest,bytes:bytes,legacy:legacy,title:title,
        chapters:chapters,manifestValid:valid));
    }
    result.sort((a,b) => a.title.compareTo(b.title));
    return List.unmodifiable(result);
  }

  /// Remove only a specific internal snapshot, including one whose EPUB is missing.
  static Future<void> discardSnapshot(String digest, {required bool legacy}) async {
    if (!RegExp(r'^[a-f0-9]{64}
  static void configureDirectory(String path) { _directory=path; }
  static Future<Directory?> _root() async {
    final path = _directory;
    return path==null?null:Directory(p.join(path,'epub-source-v1')).create(recursive:true);
  }
  static String _digest(List<int> bytes)=>sha256.convert(bytes).toString();
  static Map<String,dynamic> _metadata(Book b)=>{'id':b.bookId,'title':b.title,'author':b.author,'intro':b.intro,
    'words':b.wordsNum,'tags':b.tags,'category':b.category,'published':b.publishedDate,'status':b.publicationStatus,
    'catalog':[for(final c in b.catalog) {'id':c.id,'title':c.title,'sort':c.sort,'volume':c.volume,'md5':c.contentMd5}]};
  static Book _book(Map<String,dynamic> raw) {
    final catalog=(raw['catalog'] as List).map((v)=>BookChapter(id:v['id'] as String,title:v['title'] as String,
      sort:v['sort'] as int,volume:v['volume'] as String?,contentMd5:v['md5'] as String?)).toList();
    if(catalog.isEmpty || catalog.length>50000 || catalog.map((c)=>c.id).toSet().length!=catalog.length) {
      throw StateError('快照目录无效');
    }
    return Book(bookId:raw['id'] as String,title:raw['title'] as String,author:raw['author'] as String,
      intro:raw['intro'] as String,wordsNum:raw['words'] as int,tags:raw['tags'] as String,imgUrl:'',
      category:raw['category'] as String?,publishedDate:raw['published'] as String?,publicationStatus:raw['status'] as String?,catalog:catalog);
  }
  static Future<void> save(List<int> epub,EpubSourceSnapshot snapshot) async {
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final digest=_digest(epub);
    final target=Directory(p.join(root.path,'$digest.parts'));
    final temp=await root.createTemp('.snapshot-');
    try {
      final hashes=<String>[];
      var total=0;
      for(var i=0;i<snapshot.book.catalog.length;i++) {
        final text=snapshot.chapters[snapshot.book.catalog[i].id];
        if(text==null || text.trim().isEmpty) throw StateError('正文快照不完整');
        final bytes=utf8.encode(text);
        total+=bytes.length;
        if(bytes.length>maxChapterBytes || total>maxSnapshotBytes) throw StateError('正文快照容量超限');
        hashes.add(_digest(bytes));
        await File(p.join(temp.path,'chapter-$i.txt')).writeAsBytes(bytes,flush:true);
      }
      final meta=utf8.encode(jsonEncode({'version':2,'epubHash':digest,'book':_metadata(snapshot.book),
        'hashes':hashes,'options':snapshot.options.toJson(),'cover':snapshot.cover==null?null:base64Encode(snapshot.cover!)}));
      if(meta.length>maxBytes) throw StateError('快照元数据超限');
      await File(p.join(temp.path,'manifest.json')).writeAsBytes(meta,flush:true);
      // Same EPUB digest is immutable; never remove an existing valid snapshot.
      if(!await target.exists()) {
        // Keep explicit count and disk capacity instead of silently evicting books.
        final dirs=await root.list(followLinks:false).where((e)=>e is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(e.path))).cast<Directory>().toList();
        var stored=total+meta.length;
        for(final dir in dirs) {
          await for(final entry in dir.list(followLinks:false)) { if(entry is File) stored+=await entry.length(); }
        }
        if(dirs.length>=32 || stored>4*1024*1024*1024) throw StateError('正文快照达到 32 份或 4 GiB，请清理不再需要的快照');
        await temp.rename(target.path);
      }
    } finally { if(await temp.exists()) await temp.delete(recursive:true); }
  }
  static Future<EpubSnapshotReader> open(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file ||
        await source.length()>2*1024*1024*1024) {
      throw StateError('原 EPUB 不可用或超出 2 GiB 安全限制');
    }
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final modern=await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory;
    final file=modern?File(p.join(parts.path,'manifest.json')):File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file || await file.length()>maxBytes) {
      throw StateError('没有对应的原始章节快照。旧版或已修改文件不支持自动补评。');
    }
    final data=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    if(data['version']!=(modern?2:1) || data['epubHash']!=digest) throw StateError('快照校验失败');
    final book=_book(data['book'] as Map<String,dynamic>);
    final hashes=modern?List<String>.from(data['hashes'] as List):<String>[];
    if(modern && (hashes.length!=book.catalog.length || hashes.any((h)=>!RegExp(r'^[a-f0-9]{64}$').hasMatch(h)))) throw StateError('章节校验清单无效');
    final legacy=modern?null:Map<String,String>.from(data['chapters'] as Map);
    return EpubSnapshotReader(book,DownloadEpubOptions.fromJson(data['options'] as Map<String,dynamic>),
      data['cover']==null?null:base64Decode(data['cover'] as String),modern?parts:null,hashes,legacy,epubPath,digest);
  }
  static Future<EpubSourceSnapshot> load(String epubPath) async {
    final reader=await open(epubPath);
    return reader.readRange(1,reader.book.catalog.length);
  }
  /// Drop a matching temporary snapshot, never the user's exported EPUB.
  static Future<void> discardForFile(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file) throw StateError('原文件不可用');
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null)return;
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final legacy=File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory) await parts.delete(recursive:true);
    if(await FileSystemEntity.type(legacy.path,followLinks:false)==FileSystemEntityType.file) await legacy.delete();
  }
  static Future<void> clearAll() async {
    final root=await _root();
    if(root==null) return;
    await for(final entry in root.list(followLinks:false)) {
      if(entry is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(entry.path))) await entry.delete();
      if(entry is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(entry.path))) await entry.delete(recursive:true);
    }
  }
}
).hasMatch(digest)) throw ArgumentError('Invalid snapshot digest');
    final root = await _root();
    if (root == null) return;
    final path = p.join(root.path, '$digest.${legacy ? 'json' : 'parts'}');
    final type = await FileSystemEntity.type(path,followLinks:false);
    if (legacy && type == FileSystemEntityType.file) await File(path).delete();
    if (!legacy && type == FileSystemEntityType.directory) await Directory(path).delete(recursive:true);
  }
  static void configureDirectory(String path) { _directory=path; }
  static Future<Directory?> _root() async {
    final path = _directory;
    return path==null?null:Directory(p.join(path,'epub-source-v1')).create(recursive:true);
  }
  static String _digest(List<int> bytes)=>sha256.convert(bytes).toString();
  static Map<String,dynamic> _metadata(Book b)=>{'id':b.bookId,'title':b.title,'author':b.author,'intro':b.intro,
    'words':b.wordsNum,'tags':b.tags,'category':b.category,'published':b.publishedDate,'status':b.publicationStatus,
    'catalog':[for(final c in b.catalog) {'id':c.id,'title':c.title,'sort':c.sort,'volume':c.volume,'md5':c.contentMd5}]};
  static Book _book(Map<String,dynamic> raw) {
    final catalog=(raw['catalog'] as List).map((v)=>BookChapter(id:v['id'] as String,title:v['title'] as String,
      sort:v['sort'] as int,volume:v['volume'] as String?,contentMd5:v['md5'] as String?)).toList();
    if(catalog.isEmpty || catalog.length>50000 || catalog.map((c)=>c.id).toSet().length!=catalog.length) {
      throw StateError('快照目录无效');
    }
    return Book(bookId:raw['id'] as String,title:raw['title'] as String,author:raw['author'] as String,
      intro:raw['intro'] as String,wordsNum:raw['words'] as int,tags:raw['tags'] as String,imgUrl:'',
      category:raw['category'] as String?,publishedDate:raw['published'] as String?,publicationStatus:raw['status'] as String?,catalog:catalog);
  }
  static Future<void> save(List<int> epub,EpubSourceSnapshot snapshot) async {
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final digest=_digest(epub);
    final target=Directory(p.join(root.path,'$digest.parts'));
    final temp=await root.createTemp('.snapshot-');
    try {
      final hashes=<String>[];
      var total=0;
      for(var i=0;i<snapshot.book.catalog.length;i++) {
        final text=snapshot.chapters[snapshot.book.catalog[i].id];
        if(text==null || text.trim().isEmpty) throw StateError('正文快照不完整');
        final bytes=utf8.encode(text);
        total+=bytes.length;
        if(bytes.length>maxChapterBytes || total>maxSnapshotBytes) throw StateError('正文快照容量超限');
        hashes.add(_digest(bytes));
        await File(p.join(temp.path,'chapter-$i.txt')).writeAsBytes(bytes,flush:true);
      }
      final meta=utf8.encode(jsonEncode({'version':2,'epubHash':digest,'book':_metadata(snapshot.book),
        'hashes':hashes,'options':snapshot.options.toJson(),'cover':snapshot.cover==null?null:base64Encode(snapshot.cover!)}));
      if(meta.length>maxBytes) throw StateError('快照元数据超限');
      await File(p.join(temp.path,'manifest.json')).writeAsBytes(meta,flush:true);
      // Same EPUB digest is immutable; never remove an existing valid snapshot.
      if(!await target.exists()) {
        // Keep explicit count and disk capacity instead of silently evicting books.
        final dirs=await root.list(followLinks:false).where((e)=>e is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(e.path))).cast<Directory>().toList();
        var stored=total+meta.length;
        for(final dir in dirs) {
          await for(final entry in dir.list(followLinks:false)) { if(entry is File) stored+=await entry.length(); }
        }
        if(dirs.length>=32 || stored>4*1024*1024*1024) throw StateError('正文快照达到 32 份或 4 GiB，请清理不再需要的快照');
        await temp.rename(target.path);
      }
    } finally { if(await temp.exists()) await temp.delete(recursive:true); }
  }
  static Future<EpubSnapshotReader> open(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file ||
        await source.length()>2*1024*1024*1024) {
      throw StateError('原 EPUB 不可用或超出 2 GiB 安全限制');
    }
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null) throw StateError('本地正文快照目录不可用');
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final modern=await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory;
    final file=modern?File(p.join(parts.path,'manifest.json')):File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file || await file.length()>maxBytes) {
      throw StateError('没有对应的原始章节快照。旧版或已修改文件不支持自动补评。');
    }
    final data=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    if(data['version']!=(modern?2:1) || data['epubHash']!=digest) throw StateError('快照校验失败');
    final book=_book(data['book'] as Map<String,dynamic>);
    final hashes=modern?List<String>.from(data['hashes'] as List):<String>[];
    if(modern && (hashes.length!=book.catalog.length || hashes.any((h)=>!RegExp(r'^[a-f0-9]{64}$').hasMatch(h)))) throw StateError('章节校验清单无效');
    final legacy=modern?null:Map<String,String>.from(data['chapters'] as Map);
    return EpubSnapshotReader(book,DownloadEpubOptions.fromJson(data['options'] as Map<String,dynamic>),
      data['cover']==null?null:base64Decode(data['cover'] as String),modern?parts:null,hashes,legacy,epubPath,digest);
  }
  static Future<EpubSourceSnapshot> load(String epubPath) async {
    final reader=await open(epubPath);
    return reader.readRange(1,reader.book.catalog.length);
  }
  /// Drop a matching temporary snapshot, never the user's exported EPUB.
  static Future<void> discardForFile(String epubPath) async {
    final source=File(epubPath);
    if(await FileSystemEntity.type(epubPath,followLinks:false)!=FileSystemEntityType.file) throw StateError('原文件不可用');
    final digest=(await sha256.bind(source.openRead()).first).toString();
    final root=await _root();
    if(root==null)return;
    final parts=Directory(p.join(root.path,'$digest.parts'));
    final legacy=File(p.join(root.path,'$digest.json'));
    if(await FileSystemEntity.type(parts.path,followLinks:false)==FileSystemEntityType.directory) await parts.delete(recursive:true);
    if(await FileSystemEntity.type(legacy.path,followLinks:false)==FileSystemEntityType.file) await legacy.delete();
  }
  static Future<void> clearAll() async {
    final root=await _root();
    if(root==null) return;
    await for(final entry in root.list(followLinks:false)) {
      if(entry is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(entry.path))) await entry.delete();
      if(entry is Directory && RegExp(r'^[a-f0-9]{64}\.parts$').hasMatch(p.basename(entry.path))) await entry.delete(recursive:true);
    }
  }
}
