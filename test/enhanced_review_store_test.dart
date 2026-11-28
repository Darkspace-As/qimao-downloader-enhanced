import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_store.dart';

void main() {
  test('评论快照互不覆盖且跨书籍读取失败', () async {
    final dir = await Directory.systemTemp.createTemp('review-store-test-');
    try {
      final store = ReviewStore(dir);
      final first = await store.save('book-a', {'version':1,'reviews':[]});
      final second = await store.save('book-a', {'version':1,'reviews':[]});
      await store.save('book-b', {'version':1,'reviews':[]});
      expect(first.path,isNot(second.path));
      expect((await store.list('book-a')).length,2);
      expect((await store.read('book-a',first))['version'],1);
      await expectLater(store.read('book-b',first),throwsArgumentError);
      expect(await Directory('${dir.path}/chapters').exists(),false);
    } finally { await dir.delete(recursive:true); }
  });
  test('空书籍ID与外部快照拒绝', () async {
    final dir = await Directory.systemTemp.createTemp('review-store-test-');
    try {
      final store = ReviewStore(dir);
      await expectLater(store.save('',{}),throwsArgumentError);
      await store.save('a',{'version':1,'reviews':[]});
      final external = await File('${dir.path}/reviews.json').writeAsString('{}');
      await expectLater(store.read('a',external),throwsArgumentError);
    } finally { await dir.delete(recursive:true); }
  });
}
