// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/library/library_store.dart';

String sample(String id, String title, {String content = 'Original sample.'}) => jsonEncode({
  'bookId': id, 'title': title, 'author': 'Test author',
  'chapters': [{'id': 'c1', 'title': 'One', 'content': content}],
});

void main() {
  late Directory root;
  late String path;
  late LibraryStore store;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-test-');
    path = p.join(root.path, 'library.sqlite');
    store = await LibraryStore.open(databaseFactoryFfi, path);
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  test('exact source survives chunking and database reopen', () async {
    final source = sample('b', '测试书', content: '汉字' * 40000);
    final book = await store.importSource(source);
    expect(book.chapterCount, 1);
    expect(book.sourceBytes, greaterThan(65536));
    await store.close();
    store = await LibraryStore.open(databaseFactoryFfi, path);
    expect(await store.readSource('b'), source);
    expect((await store.list()).single.title, '测试书');
  });

  test('duplicate ID never overwrites original body or favorite', () async {
    final original = sample('b', 'Original');
    await store.importSource(original);
    await store.setFavorite('b', true);
    await expectLater(store.importSource(sample('b', 'Replacement')), throwsStateError);
    expect(await store.readSource('b'), original);
    expect((await store.get('b')).favorite, isTrue);
  });

  test('metadata and combined filters persist', () async {
    await store.importSource(sample('a', 'Space'));
    await store.importSource(sample('b', 'Forest'));
    await store.organize('a', '小说', ['科幻', ' 科幻 ', '短篇']);
    await store.setFavorite('a', true);
    await store.markOpened('a');
    expect((await store.list(search: 'SPACE', favoritesOnly: true, category: '小说', tag: '科幻')).single.id, 'a');
    expect((await store.list(tag: '短篇')).single.tags, ['科幻', '短篇']);
    expect((await store.get('a')).lastOpened, isNotNull);
    expect(await store.list(search: 'Forest', favoritesOnly: true), isEmpty);
  });

  test('deletion cascades and allows same ID to be imported again', () async {
    await store.importSource(sample('b', 'First'));
    await store.remove('b');
    expect(await store.list(), isEmpty);
    await expectLater(store.readSource('b'), throwsStateError);
    final second = sample('b', 'Second');
    await store.importSource(second);
    expect(await store.readSource('b'), second);
  });

  test('empty source chapter and invalid ID are rejected', () async {
    await expectLater(store.importSource(sample('b', 'Empty', content: '   ')), throwsFormatException);
    await expectLater(store.importSource(sample(' b ', 'Bad ID')), throwsFormatException);
    expect(await store.list(), isEmpty);
  });
}
