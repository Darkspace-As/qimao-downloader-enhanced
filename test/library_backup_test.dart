// SSLA v1.0 or later; non-commercial.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/library/library_store.dart';
import 'package:swiftcat_downloader/enhanced/library/reading_state.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

String source(String id) => jsonEncode({
  'bookId': id, 'title': 'Book $id', 'author': 'Original author',
  'chapters': [
    {'id': 'c1', 'title': 'One', 'content': 'Original local text.'},
    {'id': 'c2', 'title': 'Two', 'content': 'More original text.'},
  ],
});
String reviews(String id) => jsonEncode({'version': 1, 'reviews': [
  Review(type: ReviewType.book, bookId: id, body: 'Original review').toJson(),
]});

void main() {
  late Directory root;
  late LibraryStore store;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-backup-test-');
    store = await LibraryStore.open(databaseFactoryFfi, p.join(root.path, 'library.sqlite'));
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  test('reading settings and bookmarks persist after reopening', () async {
    await store.importSource(source('a'));
    const progress = ReadingState(chapterId: 'c2', offset: 120, fontSize: 24,
      background: 'paper', showComments: false, bookmarks: {'c1': 42});
    await store.saveProgress('a', progress);
    await store.close();
    store = await LibraryStore.open(databaseFactoryFfi, p.join(root.path, 'library.sqlite'));
    expect((await store.readProgress('a'))!.toJson(), progress.toJson());
    await store.remove('a');
    await store.importSource(source('a'));
    expect(await store.readProgress('a'), isNull);
  });

  test('portable backup restores source, metadata, comments and progress', () async {
    await store.importSource(source('a'));
    await store.organize('a', 'Category', ['Tag']);
    await store.setFavorite('a', true);
    await store.replaceReviews('a', reviews('a'));
    await store.saveProgress('a', const ReadingState(chapterId: 'c2', offset: 15));
    final backup = await store.backup();
    final other = await LibraryStore.open(databaseFactoryFfi, p.join(root.path, 'other.sqlite'));
    try {
      expect(await other.restoreBackup(backup), (restored: 1, skipped: 0));
      expect(await other.readSource('a'), source('a'));
      expect((await other.get('a')).favorite, isTrue);
      expect((await other.get('a')).tags, ['Tag']);
      expect((await other.readReviews('a')).single.body, 'Original review');
      expect((await other.readProgress('a'))!.chapterId, 'c2');
      await other.setFavorite('a', false);
      expect(await other.restoreBackup(backup), (restored: 0, skipped: 1));
      expect((await other.get('a')).favorite, isFalse);
    } finally {
      await other.close();
    }
  });

  test('corrupt backup cannot partially restore preceding valid book', () async {
    await store.importSource(source('a'));
    await store.importSource(source('b'));
    final backup = jsonDecode(utf8.decode(await store.backup())) as Map<String, dynamic>;
    (backup['books'] as List).last['sha256'] = 'invalid hash';
    await store.remove('a');
    await store.remove('b');
    await expectLater(store.restoreBackup(Uint8List.fromList(utf8.encode(jsonEncode(backup)))), throwsFormatException);
    expect(await store.list(), isEmpty);
  });

  test('single-book backup excludes other books', () async {
    await store.importSource(source('a'));
    await store.importSource(source('b'));
    final backup = await store.backup(bookId: 'a');
    await store.remove('a');
    await store.remove('b');
    expect(await store.restoreBackup(backup), (restored: 1, skipped: 0));
    expect((await store.list()).single.id, 'a');
  });
}
