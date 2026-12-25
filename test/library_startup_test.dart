import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:swiftcat_downloader/enhanced/library/library_store.dart';
import 'package:swiftcat_downloader/ui/screens/library_screen_native.dart';

class _DarwinDatabase extends Fake implements Database {
  final statements = <String>[];
  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    if (sql.contains('busy_timeout')) throw StateError('query returns a row');
    statements.add(sql);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    statements.add(sql);
    return [
      {'timeout': 5000},
    ];
  }
}

class _Factory extends Fake implements DatabaseFactory {
  final db = _DarwinDatabase();
  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    await options!.onConfigure!(db);
    return db;
  }
}

class _Store extends Fake implements LibraryStore {
  _Store(this.fail);
  final bool fail;
  bool closed = false;
  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Future<List<LibraryBook>> list({
    String search = '',
    bool favoritesOnly = false,
    String? category,
    String? tag,
  }) async {
    if (fail) throw StateError('SQL: private-data');
    return [];
  }
}

void main() {
  test(
    'library consumes the Darwin busy timeout row and enables foreign keys',
    () async {
      final factory = _Factory();
      await LibraryStore.open(factory, 'unused');
      expect(factory.db.statements, [
        'PRAGMA foreign_keys = ON',
        'PRAGMA busy_timeout = 5000',
      ]);
    },
  );
  testWidgets(
    'a failed library query closes the handle and supports a clean retry without leaking SQL',
    (tester) async {
      final failed = _Store(true);
      final fresh = _Store(false);
      await tester.pumpWidget(
        MaterialApp(
          home: LibraryScreen(
            openStore: () async => failed.closed ? fresh : failed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(failed.closed, isTrue);
      expect(find.textContaining('private-data'), findsNothing);
      expect(find.text('暂无符合条件的书籍'), findsNothing);
      expect(find.textContaining('书库暂时无法打开'), findsOneWidget);
      await tester.tap(find.text('重新加载书库'));
      await tester.pumpAndSettle();
      expect(find.text('重新加载书库'), findsNothing);
      expect(find.text('共 0 本 · 当前 0 本'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(fresh.closed, isTrue);
    },
  );
}
