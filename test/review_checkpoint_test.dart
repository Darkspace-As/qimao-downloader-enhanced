import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';

void main() {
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
