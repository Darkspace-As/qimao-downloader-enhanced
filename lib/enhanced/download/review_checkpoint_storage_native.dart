import 'dart:io';
import 'dart:convert';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as desktop;
import 'package:path/path.dart' as p;

String? _directory;
final _memory = <String, String>{};
bool _forceFfi = false;
Future<mobile.Database>? _opening;
void configureDirectory(String path, {bool useFfi = false}) {
  _directory = path;
  _forceFfi = useFfi;
}
bool get persistentPages => _directory != null;
const _maxStoredBytes = 1024 * 1024 * 1024;
const _maxStoredPages = 250000;
const _maxPageBytes = 2 * 1024 * 1024;
const _retention = Duration(hours: 24);
mobile.DatabaseFactory _factory() {
  if (_forceFfi || Platform.isLinux || Platform.isWindows) {
    desktop.sqfliteFfiInit();
    return desktop.databaseFactoryFfi;
  }
  return mobile.databaseFactory;
}
String get _dbPath => p.join(_directory!, 'review-pages-v2.sqlite');
int get _cutoff => DateTime.now().toUtc().subtract(_retention).millisecondsSinceEpoch;
Future<mobile.Database> _database() => _opening ??= _open();
Future<mobile.Database> _open() async {
  await Directory(_directory!).create(recursive: true);
  final db = await _factory().openDatabase(_dbPath, options: mobile.OpenDatabaseOptions(
    version: 1, onCreate: (db, _) async {
      await db.execute('CREATE TABLE pages (scope TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, bytes INTEGER NOT NULL, saved INTEGER NOT NULL, PRIMARY KEY(scope,id))');
      await db.execute('CREATE INDEX page_age ON pages(saved)');
      await db.execute('CREATE TABLE totals (id INTEGER PRIMARY KEY, bytes INTEGER NOT NULL, count INTEGER NOT NULL)');
      await db.execute('INSERT INTO totals VALUES (1,0,0)');
    }));
  try {
    await db.transaction((tx) async {
      await tx.delete('pages', where: 'saved < ?', whereArgs: [_cutoff]);
      await tx.execute('UPDATE totals SET bytes=(SELECT COALESCE(SUM(bytes),0) FROM pages), count=(SELECT COUNT(*) FROM pages) WHERE id=1');
    });
    return db;
  } catch (_) { await db.close(); rethrow; }
}
Future<String?> readStoredPage(String scope, String id) async {
  if (!persistentPages) return null;
  _name(scope); _name(id);
  final db = await _database();
  final rows = await db.query('pages', columns: ['payload'], where: 'scope=? AND id=? AND saved>=?',
    whereArgs: [scope,id,_cutoff], limit: 1);
  return rows.isEmpty ? null : rows.single['payload'] as String;
}
Future<int> storedPageCount(String scope) async {
  if (!persistentPages) return 0;
  _name(scope);
  final db = await _database();
  // The database connection may remain open for days. Reclaim expired logical
  // capacity at the beginning of each explicit collection, not just on open.
  return db.transaction((tx) async {
    final cutoff = _cutoff;
    final deleted = await tx.delete('pages', where: 'saved < ?', whereArgs: [cutoff]);
    if (deleted > 0) {
      await tx.execute('UPDATE totals SET bytes=(SELECT COALESCE(SUM(bytes),0) FROM pages), count=(SELECT COUNT(*) FROM pages) WHERE id=1');
    }
    final rows = await tx.rawQuery('SELECT COUNT(*) AS n FROM pages WHERE scope=? AND saved>=?', [scope,cutoff]);
    return rows.single['n'] as int;
  });
}
/// Return true when inserted, false when replacing an existing page.
Future<bool> writeStoredPage(String scope, String id, String payload) async {
  _name(scope); _name(id);
  final bytes = utf8.encode(payload).length;
  if (bytes > _maxPageBytes) throw StateError('page capacity');
  final db = await _database();
  return db.transaction((tx) async {
    final old = await tx.query('pages', columns: ['bytes'], where: 'scope=? AND id=?', whereArgs: [scope,id], limit: 1);
    final oldBytes = old.isEmpty ? 0 : old.single['bytes'] as int;
    final totals = (await tx.query('totals', where: 'id=1')).single;
    final nextBytes = (totals['bytes'] as int) - oldBytes + bytes;
    final nextCount = (totals['count'] as int) + (old.isEmpty ? 1 : 0);
    if (nextBytes > _maxStoredBytes || nextCount > _maxStoredPages) throw StateError('review storage capacity');
    await tx.insert('pages', {'scope':scope,'id':id,'payload':payload,'bytes':bytes,
      'saved':DateTime.now().toUtc().millisecondsSinceEpoch}, conflictAlgorithm: mobile.ConflictAlgorithm.replace);
    await tx.update('totals', {'bytes':nextBytes,'count':nextCount}, where:'id=1');
    return old.isEmpty;
  });
}
Future<bool> discardStoredPage(String scope, String id) async {
  if (!persistentPages) return false;
  final db = await _database();
  return db.transaction((tx) async {
    final rows = await tx.query('pages', columns:['bytes'], where:'scope=? AND id=?', whereArgs:[scope,id],limit:1);
    if (rows.isEmpty) return false;
    await tx.delete('pages', where:'scope=? AND id=?', whereArgs:[scope,id]);
    await tx.rawUpdate('UPDATE totals SET bytes=bytes-?, count=count-1 WHERE id=1', [rows.single['bytes']]);
    return true;
  });
}
Future<Directory?> _root() async {
  final path = _directory;
  return path == null ? null : Directory(p.join(path, 'review-checkpoints-v1')).create(recursive: true);
}
String _name(String key) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key)) throw ArgumentError('Invalid checkpoint key');
  return '$key.json';
}
Future<String?> read(String key) async {
  final name = _name(key);
  final root = await _root();
  if (root == null) return _memory[key];
  final file = File(p.join(root.path, name));
  if (!await file.exists() || await file.length() > 8 * 1024 * 1024) return null;
  return file.readAsString();
}
Future<void> write(String key, String value) async {
  final name = _name(key);
  final root = await _root();
  if (root == null) {
    _memory.remove(key);
    _memory[key] = value;
    while (_memory.length > 4) { _memory.remove(_memory.keys.first); }
    return;
  }
  final file = File(p.join(root.path, name));
  final temp = File('${file.path}.tmp');
  await temp.writeAsString(value, flush: true);
  await temp.rename(file.path);
  final entries = await root.list(followLinks: false).where((e) =>
    e is File && RegExp(r'^[a-f0-9]{64}\.json$').hasMatch(p.basename(e.path))).cast<File>().toList();
  final times = <String, DateTime>{};
  for (final entry in entries) { times[entry.path] = await entry.lastModified(); }
  entries.sort((a, b) => times[b.path]!.compareTo(times[a.path]!));
  final others = entries.where((entry) => entry.path != file.path);
  for (final entry in others.skip(3)) { await entry.delete(); }
}
/// Delete only the requested book/sort scopes, including legacy JSON.
Future<void> clearScopes(Iterable<String> scopes) async {
  final keys=scopes.toSet();
  for(final key in keys) { _name(key); _memory.remove(key); }
  if(persistentPages && (await File(_dbPath).exists() || _opening!=null)) {
    final db=await _database();
    final remaining=await db.transaction((tx) async {
      for(final key in keys) {
        await tx.delete('pages',where:'scope=?',whereArgs:[key]);
      }
      await tx.execute('UPDATE totals SET bytes=(SELECT COALESCE(SUM(bytes),0) FROM pages),count=(SELECT COUNT(*) FROM pages) WHERE id=1');
      return (await tx.query('totals',columns:['count'],where:'id=1')).single['count'] as int;
    });
    if(remaining==0) {
      await db.close(); _opening=null;
      await _factory().deleteDatabase(_dbPath);
    } else {
      // SQLite DELETE alone does not shrink an existing file.
      await db.execute('VACUUM');
    }
  }
  final root=await _root();
  if(root!=null) {
    for(final key in keys) {
      for(final suffix in ['.json','.json.tmp']) {
        final file=File(p.join(root.path,key+suffix));
        if(await FileSystemEntity.type(file.path,followLinks:false)==FileSystemEntityType.file) await file.delete();
      }
    }
  }
}
Future<void> clearAll() async {
  _memory.clear();
  if (persistentPages) {
    final opening = _opening;
    _opening = null;
    if (opening != null) { try { await (await opening).close(); } catch (_) {} }
    await _factory().deleteDatabase(_dbPath);
  }
  final root = await _root();
  if (root == null) return;
  await for (final e in root.list(followLinks: false)) {
    if (e is File && RegExp(r'^[a-f0-9]{64}\.json(\.tmp)?$').hasMatch(p.basename(e.path))) await e.delete();
  }
}
