// SSLA v1.0 or later; non-commercial. Local authorized records only.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'review.dart';

class ArchivedReviewPage {
  const ArchivedReviewPage(this.rows, this.next);
  final List<Review> rows;
  final int? next;
}

class LongReviewStore {
  LongReviewStore._(this._db);
  final Database _db;
  static const maxRecords = 5000000;
  static const maxLogicalBytes = 8 * 1024 * 1024 * 1024;
  static const maxRecordBytes = 256 * 1024;
  static const batchSize = 250;
  static Future<LongReviewStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(path, options: OpenDatabaseOptions(
      version: 1, onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys=ON');
        // Setter returns a result row on SQLite; executeUpdate can reject it on mobile.
        await db.rawQuery('PRAGMA busy_timeout=5000');
      }, onCreate: (db, _) async {
        await db.execute('CREATE TABLE anchors (key TEXT PRIMARY KEY, book TEXT NOT NULL, payload TEXT NOT NULL, bytes INTEGER NOT NULL)');
        await db.execute('CREATE TABLE records (seq INTEGER PRIMARY KEY AUTOINCREMENT, key TEXT UNIQUE NOT NULL, book TEXT NOT NULL, chapter TEXT NOT NULL, anchor TEXT REFERENCES anchors(key), payload TEXT NOT NULL, bytes INTEGER NOT NULL)');
        await db.execute('CREATE INDEX records_book_seq ON records(book,seq)');
        await db.execute('CREATE INDEX records_chapter_seq ON records(book,chapter,seq)');
        await db.execute('CREATE INDEX records_anchor_seq ON records(book,chapter,anchor,seq)');
        await db.execute('CREATE TABLE revisions (id INTEGER PRIMARY KEY AUTOINCREMENT, record_key TEXT NOT NULL REFERENCES records(key) ON DELETE CASCADE, anchor TEXT REFERENCES anchors(key), payload TEXT NOT NULL, bytes INTEGER NOT NULL, saved INTEGER NOT NULL)');
        await db.execute('CREATE INDEX revisions_record ON revisions(record_key)');
        await db.execute('CREATE TABLE quota (id INTEGER PRIMARY KEY, rows INTEGER NOT NULL, bytes INTEGER NOT NULL)');
        await db.execute('INSERT INTO quota VALUES(1,0,0)');
      }));
    return LongReviewStore._(db);
  }
  static String _digest(Object? value) => sha256.convert(utf8.encode(jsonEncode(value))).toString();
  static int _size(String value) => utf8.encode(value).length;
  static void _validate(Review row) {
    if (row.bookId == null || row.bookId!.trim().isEmpty || row.bookId!.length > 200 ||
        (row.chapterId?.length ?? 0) > 200 || (row.id?.length ?? 0) > 200 ||
        (row.type == ReviewType.paragraph && (row.chapterId == null || row.anchor == null))) {
      throw const FormatException('书籍、章节或段落身份无效');
    }
  }
  Future<int> add(Iterable<Review> input) async {
    var count = 0;
    var batch = <Review>[];
    for (final row in input) {
      batch.add(row);
      if (batch.length == batchSize) { count += await _addBatch(batch); batch = []; }
    }
    if (batch.isNotEmpty) count += await _addBatch(batch);
    return count;
  }
  Future<int> _addBatch(List<Review> batch) async {
    final candidates=<Map<String,Object?>>[], anchors=<String,Map<String,Object?>>{};
    for(final row in batch) {
      _validate(row);
      final book=row.bookId!,chapter=row.chapterId??'';
      final anchorJson=row.anchor==null?null:jsonEncode(row.anchor!.toJson());
      final anchor=anchorJson==null?null:_digest([book,chapter,anchorJson]);
      final payload=jsonEncode(row.toJson()..remove('anchor'));
      final size=_size(payload);
      if(_size(jsonEncode(row.toJson()))>maxRecordBytes) throw const FormatException('单条评论或锚点超过 256 KiB');
      if(anchor!=null) anchors[anchor]={'key':anchor,'book':book,'payload':anchorJson,'bytes':_size(anchorJson!)};
      final key=_digest([book,chapter,row.type.name,row.source,anchor,
        row.id??_digest([row.nickname,row.body,row.rating,row.time?.toIso8601String()])]);
      candidates.add({'key':key,'book':book,'chapter':chapter,'anchor':anchor,'payload':payload,'bytes':size});
    }
    return _db.transaction((tx) async {
      final q=(await tx.query('quota',where:'id=1')).single;
      var rows=q['rows'] as int,bytes=q['bytes'] as int,inserted=0;
      Future<List<Map<String,Object?>>> existing(String table,List<String> keys,List<String> columns) async {
        if(keys.isEmpty)return [];
        return tx.query(table,columns:columns,where:"key IN (${List.filled(keys.length,'?').join(',')})",whereArgs:keys);
      }
      final oldAnchors=(await existing('anchors',anchors.keys.toList(),['key'])).map((v)=>v['key']).toSet();
      final oldRecords={for(final v in await existing('records',candidates.map((v)=>v['key'] as String).toSet().toList(),
        ['key','payload','bytes','anchor'])) v['key'] as String:v};
      final operations=tx.batch();
      for(final entry in anchors.entries) {
        if(oldAnchors.contains(entry.key))continue;
        operations.insert('anchors',entry.value);
        bytes+=entry.value['bytes'] as int;
      }
      final pendingRevisions=<String>{};
      for(final record in candidates) {
        final key=record['key'] as String,size=record['bytes'] as int,previous=oldRecords[key];
        if(previous==null) {
          operations.insert('records',record);
          rows++;inserted++;bytes+=size;
        } else if(previous['payload']!=record['payload']) {
          final revisionKey=_digest([key,previous['payload'],previous['anchor']]);
          if(pendingRevisions.add(revisionKey)) {
            final prior=await tx.query('revisions',columns:['id'],where:'record_key=? AND payload=? AND anchor IS ?',
              whereArgs:[key,previous['payload'],previous['anchor']],limit:1);
            if(prior.isEmpty) {
              operations.insert('revisions',{'record_key':key,'anchor':previous['anchor'],'payload':previous['payload'],
                'bytes':previous['bytes'],'saved':DateTime.now().toUtc().millisecondsSinceEpoch});
              bytes+=previous['bytes'] as int;
            }
          }
          operations.update('records',{'payload':record['payload'],'bytes':size},where:'key=?',whereArgs:[key]);
          bytes+=size-(previous['bytes'] as int);
        }
        oldRecords[key]=record;
        if(rows>maxRecords || bytes>maxLogicalBytes) throw StateError('长期资料库容量已满；请先导出并清理');
      }
      operations.update('quota',{'rows':rows,'bytes':bytes},where:'id=1');
      await operations.commit(noResult:true);
      return inserted;
    });
  }
  Future<int> count(String book, {String? chapter}) async {
    final rows = await _db.rawQuery("SELECT COUNT(*) AS n FROM records WHERE book=?${chapter == null ? '' : ' AND chapter=?'}",
      [book,?chapter]);
    return rows.single['n'] as int;
  }
  Future<List<String>> books({String after = '', int limit = 100}) async {
    if (limit < 1 || limit > 1000) throw RangeError('limit');
    final rows = await _db.rawQuery('SELECT DISTINCT book FROM records WHERE book>? ORDER BY book LIMIT ?', [after,limit]);
    return rows.map((r) => r['book'] as String).toList();
  }
  Future<ArchivedReviewPage> page(String book, {String? chapter, int after = 0, int limit = 100}) async {
    if (limit < 1 || limit > 1000 || after < 0) throw RangeError('page');
    final rows = await _db.rawQuery("SELECT r.seq,r.payload,a.payload AS anchor_payload FROM records r LEFT JOIN anchors a ON r.anchor=a.key WHERE r.book=? AND r.seq>?${chapter == null ? '' : ' AND r.chapter=?'} ORDER BY r.seq LIMIT ?",
      [book,after,?chapter,limit+1]);
    final selected = rows.take(limit).toList();
    final reviews = selected.map((r) {
      final value = jsonDecode(r['payload'] as String) as Map<String,dynamic>;
      if (r['anchor_payload'] != null) value['anchor'] = jsonDecode(r['anchor_payload'] as String);
      return Review.fromJson(value);
    }).toList();
    return ArchivedReviewPage(reviews, rows.length > limit ? selected.last['seq'] as int : null);
  }
  static Stream<String> lines(File input) async* {
    final pending = <int>[];
    await for (final chunk in input.openRead()) {
      for (final byte in chunk) {
        if (byte == 10) {
          if (pending.isNotEmpty) yield utf8.decode(pending);
          pending.clear();
        } else {
          if (pending.length >= maxRecordBytes) throw const FormatException('JSONL 单行超过 256 KiB');
          pending.add(byte);
        }
      }
    }
    if (pending.isNotEmpty) yield utf8.decode(pending);
  }
  Future<int> importJsonl(File input, String book, {void Function(int)? onProgress}) async {
    var batch = <Review>[], inserted = 0, processed = 0;
    await for (final line in lines(input)) {
      if (line.trim().isEmpty) continue;
      final row = Review.fromJson(jsonDecode(line) as Map<String,dynamic>);
      if (row.bookId != book) throw const FormatException('导入记录与选定书籍 ID 不一致');
      batch.add(row); processed++;
      if (batch.length == batchSize) {
        inserted += await _addBatch(batch); batch = []; onProgress?.call(processed);
      }
    }
    if (batch.isNotEmpty) inserted += await _addBatch(batch);
    onProgress?.call(processed);
    return inserted;
  }
  Future<int> exportJsonl(String book, File target) async {
    if (await target.exists()) throw StateError('目标已存在');
    final temp = await target.parent.createTemp('.review-export-');
    final pending = File('${temp.path}/reviews.jsonl');
    final sink = pending.openWrite();
    var closed = false, cursor = 0, count = 0;
    try {
      // Stable read transaction across pages; use the same connection and
      // prevent concurrent edits from changing the export.
      await _db.transaction((tx) async {
        while (true) {
          final records = await tx.rawQuery('SELECT r.seq,r.payload,a.payload AS anchor_payload FROM records r LEFT JOIN anchors a ON r.anchor=a.key WHERE r.book=? AND r.seq>? ORDER BY r.seq LIMIT 250',[book,cursor]);
          if (records.isEmpty) break;
          for (final r in records) {
            final value = jsonDecode(r['payload'] as String) as Map<String,dynamic>;
            value['anchor'] = r['anchor_payload'] == null ? null : jsonDecode(r['anchor_payload'] as String);
            sink.writeln(jsonEncode(value)); count++; cursor = r['seq'] as int;
          }
          await sink.flush();
        }
      });
      await sink.close(); closed = true;
      var verified=0;
      await for(final line in lines(pending)) {
        final row=Review.fromJson(jsonDecode(line) as Map<String,dynamic>);
        if(row.bookId!=book) throw StateError('JSONL 导出校验失败');
        verified++;
      }
      if(verified!=count) throw StateError('JSONL 导出计数不一致');
      if (await target.exists()) throw StateError('目标已存在');
      await pending.rename(target.path);
      return count;
    } finally {
      if (!closed) await sink.close();
      await temp.delete(recursive:true);
    }
  }
  Future<void> backup(File target) async {
    if (await target.exists()) throw StateError('目标已存在');
    final temp = await target.parent.createTemp('.review-backup-');
    try {
      final pending = File('${temp.path}/archive.sqlite');
      await _db.execute('VACUUM INTO ?', [pending.path]);
      if(!await pending.exists() || await pending.length()<100) throw StateError('SQLite 导出文件不可用');
      if (await target.exists()) throw StateError('目标已存在');
      await pending.rename(target.path);
    } finally { await temp.delete(recursive:true); }
  }
  Future<void> deleteBook(String book) => _db.transaction((tx) async {
    final sums = (await tx.rawQuery('SELECT COUNT(*) AS n, COALESCE(SUM(bytes),0) AS b FROM records WHERE book=?',[book])).single;
    final rev = (await tx.rawQuery('SELECT COALESCE(SUM(v.bytes),0) AS b FROM revisions v JOIN records r ON v.record_key=r.key WHERE r.book=?',[book])).single;
    final anchors = (await tx.rawQuery('SELECT COALESCE(SUM(bytes),0) AS b FROM anchors WHERE book=?',[book])).single;
    await tx.delete('records',where:'book=?',whereArgs:[book]);
    await tx.delete('anchors',where:'book=?',whereArgs:[book]);
    await tx.rawUpdate('UPDATE quota SET rows=rows-?,bytes=bytes-? WHERE id=1',
      [sums['n'],(sums['b'] as int)+(rev['b'] as int)+(anchors['b'] as int)]);
  });
  /// Explicit temporary workspace cleanup after a verified successful export.
  Future<void> compact() async { await _db.execute('VACUUM'); }
  Future<void> clearWorkspace() async {
    await _db.transaction((tx) async {
      await tx.delete('records');
      await tx.delete('anchors');
      await tx.update('quota',{'rows':0,'bytes':0},where:'id=1');
    });
    await compact();
  }
  /// Hold a consistent local view for a streaming export. No network work inside it.
  Future<T> readSnapshot<T>(Future<T> Function(DatabaseExecutor) action) => _db.transaction((tx) => action(tx));
  /// A private task ledger; never used by the shared long review archive.
  /// The old manifest is only a migration floor, never a fresh allowance.
  Future<(int,String?)> openRequestLedger(int used,int limit,String? lastDebit,{required bool migrated}) =>
      _db.transaction((tx) async {
    await tx.execute('CREATE TABLE IF NOT EXISTS request_ledger (id INTEGER PRIMARY KEY CHECK(id=1), used INTEGER NOT NULL CHECK(used>=0), limit_value INTEGER NOT NULL CHECK(used<=limit_value), last_debit TEXT)');
    final rows=await tx.query('request_ledger',where:'id=1');
    if(rows.isEmpty){
      if(migrated)throw StateError('连续任务请求账本丢失，拒绝恢复联网');
      await tx.insert('request_ledger',{'id':1,'used':used,'limit_value':limit,'last_debit':lastDebit});
      return (used,lastDebit);
    }
    final row=rows.single;
    final actual=row['used'] as int;
    final stamp=row['last_debit'] as String?;
    if(row['limit_value']!=limit||actual<used||actual>limit)throw StateError('连续任务请求账本不一致');
    return (actual,stamp);
  });
  Future<int> debitRequest(int expected,int limit,String stamp) => _db.transaction((tx) async {
    final changed=await tx.rawUpdate('UPDATE request_ledger SET used=used+1,last_debit=? WHERE id=1 AND used=? AND limit_value=? AND used<limit_value',
      [stamp,expected,limit]);
    if(changed!=1)throw StateError('连续任务额度不足或账本已变化');
    return expected+1;
  });
  Future<void> close() => _db.close();
}
