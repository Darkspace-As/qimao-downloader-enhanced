import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';

void main() {
  test('expired native pages release quota without restarting the process', () async {
    final dir = await Directory.systemTemp.createTemp('review-expiry-test-');
    ReviewCheckpoint.configureDirectory(dir.path, useFfi: true);
    addTearDown(() async { await ReviewCheckpoint.clearAll(); await dir.delete(recursive: true); });
    final scope = ReviewCheckpoint.pageKey(['book', 'expiry']);
    final old = ReviewCheckpoint.pageKey(['page', 'old']);
    final fresh = ReviewCheckpoint.pageKey(['page', 'fresh']);
    final cache = await ReviewCheckpoint.open(scope);
    expect(await cache.savePage(old, {'data': {'list': []}}), isTrue);
    expect(await cache.savePage(fresh, {'data': {'list': []}}), isTrue);
    final db = await ffi.databaseFactoryFfi.openDatabase('${dir.path}/review-pages-v2.sqlite',
      options: ffi.OpenDatabaseOptions(singleInstance: false));
    try {
      await db.update('pages', {'saved': DateTime.now().subtract(const Duration(hours: 25)).millisecondsSinceEpoch},
        where: 'id=?', whereArgs: [old]);
      final reopened = await ReviewCheckpoint.open(scope);
      expect(reopened.pageCount, 1);
      expect(await reopened.readStoredPage(old), isNull);
      expect(await reopened.readStoredPage(fresh), isNotNull);
      expect((await db.query('totals')).single['count'], 1);
      expect((await db.query('pages')).length, 1);
    } finally { await db.close(); }
  });

  test('native checkpoint survives reopening, projects fields and clears', () async {
    final dir = await Directory.systemTemp.createTemp('review-checkpoint-test-');
    ReviewCheckpoint.configureDirectory(dir.path, useFfi: true);
    addTearDown(() async { await ReviewCheckpoint.clearAll(); await dir.delete(recursive: true); });
    final key = ReviewCheckpoint.pageKey(['book', '123']);
    final page = ReviewCheckpoint.pageKey(['page', null]);
    final first = await ReviewCheckpoint.open(key);
    expect(await first.savePage(page, {'data': {'list': [{'content': '原创', 'token': 'secret'}],
      'next_id': 'provided-cursor'}, 'headers': {'authorization': 'secret'}}), isTrue);
    final reopened = await ReviewCheckpoint.open(key);
    expect(reopened.pageCount, 1);
    expect(reopened.pages, isEmpty);
    final data = (await reopened.readStoredPage(page))!;
    expect(data['data']['next_id'], 'provided-cursor');
    expect(data.toString(), isNot(contains('secret')));
    expect(await (await ReviewCheckpoint.open(ReviewCheckpoint.pageKey(['book', 'other']))).readStoredPage(page), isNull);
    final otherKey=ReviewCheckpoint.pageKey(['book','other']);
    final other=await ReviewCheckpoint.open(otherKey);
    expect(await other.savePage(page, {'data': {'list': []}}),isTrue);
    await ReviewCheckpoint.clearScopes([key]);
    expect(await (await ReviewCheckpoint.open(key)).readStoredPage(page),isNull);
    expect(await (await ReviewCheckpoint.open(otherKey)).readStoredPage(page),isNotNull);
    await ReviewCheckpoint.clearScopes([otherKey]);
    expect(await (await ReviewCheckpoint.open(otherKey)).readStoredPage(page),isNull);
  });
}
