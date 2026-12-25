// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../../ui/screens/review_tools_body.dart';
import '../reviews/review.dart';
import 'reading_state.dart';

const librarySourceLimit = 10 * 1024 * 1024;
const libraryCoverLimit = 512 * 1024;
const libraryReviewLimit = 5 * 1024 * 1024;
const libraryReviewCountLimit = 10000;
const libraryBackupLimit = 50 * 1024 * 1024;
const _chunkSize = 64 * 1024;

class LibraryBook {
  const LibraryBook({
    required this.id, required this.title, required this.author,
    required this.chapterCount, required this.favorite, required this.tags,
    required this.category, required this.importedAt, required this.sourceHash,
    required this.sourceBytes, this.lastOpened, this.cover,
  });
  final String id, title, author, category, sourceHash;
  final int chapterCount, sourceBytes;
  final bool favorite;
  final List<String> tags;
  final DateTime importedAt;
  final DateTime? lastOpened;
  final Uint8List? cover;

  factory LibraryBook.fromRow(Map<String, Object?> row) => LibraryBook(
    id: row['id'] as String, title: row['title'] as String,
    author: row['author'] as String, category: row['category'] as String,
    chapterCount: row['chapter_count'] as int,
    sourceBytes: row['source_bytes'] as int,
    sourceHash: row['source_hash'] as String,
    favorite: row['favorite'] == 1,
    tags: List.unmodifiable((jsonDecode(row['tags'] as String) as List).cast<String>()),
    importedAt: DateTime.fromMillisecondsSinceEpoch(row['imported_at'] as int, isUtc: true),
    lastOpened: row['last_opened'] == null ? null :
      DateTime.fromMillisecondsSinceEpoch(row['last_opened'] as int, isUtc: true),
    cover: row['cover'] as Uint8List?,
  );
}

/// Versioned SQLite repository. Original source is stored as bounded BLOB
/// chunks (not one large cursor row), with metadata in a separate table.
class LibraryStore {
  LibraryStore._(this._db);
  final Database _db;

  static Future<LibraryStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(path, options: OpenDatabaseOptions(
      singleInstance: false,
      version: 3,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // SQLite returns a row even on assignment. The Darwin driver
        // rejects that result on execute(), aborting library startup.
        await db.rawQuery('PRAGMA busy_timeout = 5000');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE books (
            id TEXT PRIMARY KEY NOT NULL,
            title TEXT NOT NULL,
            author TEXT NOT NULL,
            chapter_count INTEGER NOT NULL,
            source_bytes INTEGER NOT NULL,
            source_hash TEXT NOT NULL,
            favorite INTEGER NOT NULL DEFAULT 0 CHECK(favorite IN (0,1)),
            tags TEXT NOT NULL DEFAULT '[]',
            category TEXT NOT NULL DEFAULT '',
            imported_at INTEGER NOT NULL,
            last_opened INTEGER,
            cover BLOB
          )
        ''');
        await db.execute('''
          CREATE TABLE source_chunks (
            book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            bytes BLOB NOT NULL,
            PRIMARY KEY (book_id, position)
          )
        ''');
        await db.execute('CREATE INDEX books_recent ON books(last_opened, imported_at)');
        await _createReviews(db);
        await _createReading(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createReviews(db);
        if (oldVersion < 3) await _createReading(db);
      },
      onDowngrade: (db, oldVersion, newVersion) async {
        throw StateError('不支持将书库从 $oldVersion 降级到 $newVersion');
      },
    ));
    return LibraryStore._(db);
  }

  static Future<void> _createReviews(Database db) async {
    await db.execute('''
      CREATE TABLE book_reviews (
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        payload TEXT NOT NULL,
        PRIMARY KEY (book_id, position)
      )
    ''');
  }

  static Future<void> _createReading(Database db) => db.execute('''
    CREATE TABLE reading_state (
      book_id TEXT PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE,
      payload TEXT NOT NULL
    )
  ''');

  Future<ReadingState?> readProgress(String id) async {
    final rows = await _db.query('reading_state', where: 'book_id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return ReadingState.fromJson(jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>);
  }

  Future<void> saveProgress(String id, ReadingState progress) async {
    final validated = ReadingState.fromJson(progress.toJson());
    await _db.insert('reading_state', {'book_id': id, 'payload': jsonEncode(validated.toJson())},
      conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> close() => _db.close();

  Future<List<LibraryBook>> list({String search = '', bool favoritesOnly = false,
      String? category, String? tag}) async {
    final rows = await _db.query('books', orderBy: 'COALESCE(last_opened, imported_at) DESC, id');
    final query = search.trim().toLowerCase();
    return rows.map(LibraryBook.fromRow).where((book) {
      final fields = [book.title, book.author, book.id, book.category, ...book.tags];
      return (!favoritesOnly || book.favorite) &&
        (category == null || book.category == category) &&
        (tag == null || book.tags.contains(tag)) &&
        (query.isEmpty || fields.any((value) => value.toLowerCase().contains(query)));
    }).toList(growable: false);
  }

  Future<LibraryBook> get(String id) async {
    final rows = await _db.query('books', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw StateError('书籍不存在');
    return LibraryBook.fromRow(rows.single);
  }

  /// Duplicate IDs are rejected, never silently replaced. The caller owns the
  /// input or has permission to use it. Preserve the exact UTF-8 JSON.
  static (Map<String, Object?>, Uint8List) _prepareSource(String source) {
    final bytes = Uint8List.fromList(utf8.encode(source));
    if (bytes.length > librarySourceLimit) throw const FormatException('正文超过 10 MB');
    final body = ReviewToolsBody.parse(source);
    if (body.bookId != body.bookId.trim() || body.bookId.length > 512) {
      throw const FormatException('书籍 ID 不可含首尾空白或超过 512 字符');
    }
    if (body.chapters.length > 5000 ||
        body.chapters.values.any((paragraphs) => paragraphs.every((s) => s.trim().isEmpty))) {
      throw const FormatException('章节为空或超过 5000 章');
    }
    final title = body.title?.trim();
    if (title == null || title.isEmpty || title.length > 512) {
      throw const FormatException('书名须非空且不超过 512 字符');
    }
    final author = body.author?.trim() ?? '';
    if (author.length > 512) throw const FormatException('作者名称过长');
    final row = <String, Object?>{
      'id': body.bookId, 'title': title, 'author': author,
      'chapter_count': body.chapters.length, 'source_bytes': bytes.length,
      'source_hash': sha256.convert(bytes).toString(),
      'imported_at': DateTime.now().millisecondsSinceEpoch,
      'favorite': 0, 'tags': '[]', 'category': '',
    };
    return (row, bytes);
  }

  static Future<void> _insertSource(Transaction txn, Map<String, Object?> row, Uint8List bytes) async {
    final id = row['id'] as String;
    await txn.insert('books', row);
    final batch = txn.batch();
    for (var offset = 0; offset < bytes.length; offset += _chunkSize) {
      final end = (offset + _chunkSize).clamp(0, bytes.length).toInt();
      batch.insert('source_chunks', {'book_id': id, 'position': offset ~/ _chunkSize,
        'bytes': Uint8List.sublistView(bytes, offset, end)});
    }
    await batch.commit(noResult: true);
  }

  Future<LibraryBook> importSource(String source) async {
    final (row, bytes) = _prepareSource(source);
    final id = row['id'] as String;
    await _db.transaction((txn) async {
      if ((await txn.query('books', columns: ['id'], where: 'id = ?', whereArgs: [id])).isNotEmpty) {
        throw StateError('相同书籍 ID 已存在，原书及收藏不会被覆盖');
      }
      await _insertSource(txn, row, bytes);
    });
    return get(id);
  }

  Future<String> readSource(String id) async {
    return _db.transaction((txn) async {
      final meta = await txn.query('books', columns: ['source_bytes', 'source_hash'],
        where: 'id = ?', whereArgs: [id]);
      if (meta.isEmpty) throw StateError('书籍不存在');
      final expected = meta.single['source_bytes'] as int;
      if (expected <= 0 || expected > librarySourceLimit) throw const FormatException('书籍大小记录损坏');
      final builder = BytesBuilder(copy: false);
      var position = 0;
      // Fetch bounded batches so no giant row or unbounded result is needed.
      while (builder.length < expected) {
        final rows = await txn.query('source_chunks', where: 'book_id = ? AND position >= ?',
          whereArgs: [id, position], orderBy: 'position ASC', limit: 8);
        if (rows.isEmpty) throw const FormatException('正文缺块');
        for (final row in rows) {
          final chunk = row['bytes'] as Uint8List;
          if (row['position'] != position++ || chunk.isEmpty || chunk.length > _chunkSize ||
              builder.length + chunk.length > expected) {
            throw const FormatException('正文数据损坏');
          }
          builder.add(chunk);
        }
      }
      final bytes = builder.takeBytes();
      if (sha256.convert(bytes).toString() != meta.single['source_hash']) {
        throw const FormatException('正文完整性校验失败');
      }
      return utf8.decode(bytes);
    });
  }

  Future<void> _update(String id, Map<String, Object?> values) async {
    if (await _db.update('books', values, where: 'id = ?', whereArgs: [id]) != 1) {
      throw StateError('书籍不存在');
    }
  }
  Future<void> setFavorite(String id, bool value) => _update(id, {'favorite': value ? 1 : 0});
  Future<void> markOpened(String id) => _update(id, {'last_opened': DateTime.now().millisecondsSinceEpoch});

  Future<void> organize(String id, String category, Iterable<String> tags) async {
    final normalized = tags.map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toSet().toList();
    final name = category.trim();
    if (name.length > 64 || normalized.length > 20 || normalized.any((tag) => tag.length > 48)) {
      throw const FormatException('分类最多 64 字符；最多 20 个标签，每个最多 48 字符');
    }
    await _update(id, {'category': name, 'tags': jsonEncode(normalized)});
  }

  Future<void> setCover(String id, Uint8List? cover) async {
    if (cover != null && (cover.length < 8 || cover.length > libraryCoverLimit ||
        cover[0] != 137 || cover[1] != 80 || cover[2] != 78 || cover[3] != 71 ||
        cover[4] != 13 || cover[5] != 10 || cover[6] != 26 || cover[7] != 10)) {
      throw const FormatException('封面须为优化后的 PNG，最大 512 KB');
    }
    await _update(id, {'cover': cover});
  }


  /// Validate every row before replacing; reject wrong-book or missing book IDs
  /// instead of guessing or silently attaching another book's comments.
  Future<int> replaceReviews(String id, String source) async {
    if (utf8.encode(source).length > libraryReviewLimit) {
      throw const FormatException('评论文件超过 5 MB');
    }
    final batch = ReviewBatch.importJson(source.replaceFirst(RegExp('^\uFEFF'), ''));
    if (batch.issues.isNotEmpty) {
      throw FormatException('评论导入失败：${batch.issues.first}（共 ${batch.issues.length} 个问题）');
    }
    if (batch.reviews.isEmpty) throw const FormatException('评论文件为空；清空请使用独立操作');
    if (batch.reviews.length > libraryReviewCountLimit) throw const FormatException('最多 10000 条评论');
    if (batch.reviews.any((r) => r.bookId != id)) {
      throw const FormatException('评论必须全部属于当前书籍，且 bookId 不可缺失');
    }
    final rows = batch.reviews.map((r) => jsonEncode(r.toJson())).toList();
    if (rows.any((row) => utf8.encode(row).length > 64 * 1024) ||
        rows.fold<int>(0, (sum, row) => sum + utf8.encode(row).length) > libraryReviewLimit) {
      throw const FormatException('规范化评论超过存储限制（单条 64 KB，总计 5 MB）');
    }
    await _db.transaction((txn) async {
      final book = await txn.query('books', columns: ['id'], where: 'id = ?', whereArgs: [id]);
      if (book.isEmpty) throw StateError('书籍不存在');
      await txn.delete('book_reviews', where: 'book_id = ?', whereArgs: [id]);
      final writes = txn.batch();
      for (var i = 0; i < rows.length; i++) {
        writes.insert('book_reviews', {'book_id': id, 'position': i, 'payload': rows[i]});
      }
      await writes.commit(noResult: true);
    });
    return rows.length;
  }

  Future<List<Review>> readReviews(String id) async {
    return _db.transaction((txn) async {
      if ((await txn.query('books', columns: ['id'], where: 'id = ?', whereArgs: [id])).isEmpty) {
        throw StateError('书籍不存在');
      }
      final result = <Review>[];
      var bytes = 0;
      while (true) {
        final rows = await txn.query('book_reviews', where: 'book_id = ? AND position >= ?',
          whereArgs: [id, result.length], orderBy: 'position ASC', limit: 8);
        if (rows.isEmpty) break;
        for (final row in rows) {
          final payload = row['payload'] as String;
          bytes += utf8.encode(payload).length;
          if (row['position'] != result.length || result.length >= libraryReviewCountLimit ||
              bytes > libraryReviewLimit) {
            throw const FormatException('评论记录损坏或超过限制');
          }
          final review = Review.fromJson(jsonDecode(payload) as Map<String, dynamic>);
          if (review.bookId != id) throw const FormatException('评论所属书籍不一致');
          result.add(review);
        }
      }
      return List<Review>.unmodifiable(result);
    });
  }

  Future<void> clearReviews(String id) async {
    await _db.delete('book_reviews', where: 'book_id = ?', whereArgs: [id]);
  }


  /// Portable library-only backup. Original source text is included verbatim.
  /// Export from the library page while no other operation is modifying it.
  Future<Uint8List> backup({String? bookId}) async {
    final books = bookId == null ? await list() : [await get(bookId)];
    final records = <Map<String, dynamic>>[];
    var size = 0;
    for (final book in books) {
      final source = await readSource(book.id);
      final reviews = await readReviews(book.id);
      final progress = await readProgress(book.id);
      final record = <String, dynamic>{
        'source': source, 'sha256': book.sourceHash,
        'favorite': book.favorite, 'tags': book.tags, 'category': book.category,
        'importedAt': book.importedAt.millisecondsSinceEpoch,
        'lastOpened': book.lastOpened?.millisecondsSinceEpoch,
        'cover': book.cover == null ? null : base64Encode(book.cover!),
        'reviews': reviews.map((r) => r.toJson()).toList(),
        'progress': progress?.toJson(),
      };
      size += utf8.encode(jsonEncode(record)).length + 1;
      if (size > libraryBackupLimit - 256) {
        throw const FormatException('整库备份超过 50 MB，请分书备份');
      }
      records.add(record);
    }
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode({
      'format': 'qimao-library', 'version': 1, 'books': records,
    })));
    if (bytes.length > libraryBackupLimit) throw const FormatException('备份过大');
    return bytes;
  }

  /// Validate all rows before a single restore transaction. Existing books
  /// are skipped, never overwritten; malformed input rolls back the batch.
  Future<({int restored, int skipped})> restoreBackup(Uint8List bytes) async {
    if (bytes.length > libraryBackupLimit) throw const FormatException('备份超过 50 MB');
    final root = jsonDecode(utf8.decode(bytes));
    if (root is! Map<String, dynamic> || root['format'] != 'qimao-library' ||
        root['version'] != 1 || root['books'] is! List) {
      throw const FormatException('不支持的书库备份格式');
    }
    final prepared = <(Map<String, Object?>, Uint8List, List<String>, ReadingState?)>[];
    final ids = <String>{};
    for (final item in root['books'] as List) {
      if (item is! Map<String, dynamic>) throw const FormatException('备份记录无效');
      final (row, source) = _prepareSource(item['source'] as String);
      final id = row['id'] as String;
      if (!ids.add(id) || row['source_hash'] != item['sha256']) {
        throw const FormatException('备份重复书籍 ID 或正文校验失败');
      }
      final category = item['category'];
      final tags = item['tags'];
      final favorite = item['favorite'];
      final imported = item['importedAt'];
      final opened = item['lastOpened'];
      if (category is! String || category.length > 64 || tags is! List ||
          tags.length > 20 || tags.any((tag) => tag is! String || tag.trim().isEmpty || tag.length > 48) ||
          favorite is! bool || imported is! int || imported < 0 || imported > 8640000000000000 ||
          (opened != null && (opened is! int || opened < 0 || opened > 8640000000000000))) {
        throw const FormatException('备份书籍元数据无效');
      }
      final rawCover = item['cover'];
      final cover = rawCover == null ? null : base64Decode(rawCover as String);
      if (cover != null && (cover.length < 8 || cover.length > libraryCoverLimit ||
          base64Encode(cover.sublist(0, 8)) != 'iVBORw0KGgo=')) {
        throw const FormatException('备份封面无效');
      }
      final rawReviews = item['reviews'];
      if (rawReviews is! List || rawReviews.length > libraryReviewCountLimit) {
        throw const FormatException('备份评论无效');
      }
      final reviews = <String>[];
      var reviewBytes = 0;
      for (final value in rawReviews) {
        final review = Review.fromJson(value as Map<String, dynamic>);
        if (review.bookId != id) throw const FormatException('备份评论所属书籍不一致');
        final payload = jsonEncode(review.toJson());
        final length = utf8.encode(payload).length;
        reviewBytes += length;
        if (length > 64 * 1024 || reviewBytes > libraryReviewLimit) {
          throw const FormatException('备份评论超过限制');
        }
        reviews.add(payload);
      }
      final rawProgress = item['progress'];
      final progress = rawProgress == null ? null : ReadingState.fromJson(rawProgress as Map<String, dynamic>);
      final body = ReviewToolsBody.parse(item['source'] as String);
      if (progress != null && (!body.chapters.containsKey(progress.chapterId) ||
          progress.bookmarks.keys.any((key) => !body.chapters.containsKey(key)))) {
        throw const FormatException('备份阅读章节不存在');
      }
      row.addAll({'category': category, 'tags': jsonEncode(tags), 'favorite': favorite ? 1 : 0,
        'imported_at': imported, 'last_opened': opened, 'cover': cover});
      prepared.add((row, source, reviews, progress));
    }
    return _db.transaction((txn) async {
      var restored = 0, skipped = 0;
      for (final (row, source, reviews, progress) in prepared) {
        final id = row['id'] as String;
        if ((await txn.query('books', columns: ['id'], where: 'id = ?', whereArgs: [id])).isNotEmpty) {
          skipped++;
          continue;
        }
        await _insertSource(txn, row, source);
        final batch = txn.batch();
        for (var i = 0; i < reviews.length; i++) {
          batch.insert('book_reviews', {'book_id': id, 'position': i, 'payload': reviews[i]});
        }
        if (progress != null) {
          batch.insert('reading_state', {'book_id': id, 'payload': jsonEncode(progress.toJson())});
        }
        await batch.commit(noResult: true);
        restored++;
      }
      return (restored: restored, skipped: skipped);
    });
  }

  Future<void> remove(String id) async {
    if (await _db.delete('books', where: 'id = ?', whereArgs: [id]) != 1) {
      throw StateError('书籍不存在');
    }
  }
}
