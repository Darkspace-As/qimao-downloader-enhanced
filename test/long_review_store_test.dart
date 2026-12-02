import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
void main() {
  test('deduplication, pagination, anchor reuse, JSONL roundtrip, deletion', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('long-review-test');
    final a = await LongReviewStore.open(databaseFactoryFfi,dir.path + '/a.sqlite');
    final b = await LongReviewStore.open(databaseFactoryFfi,dir.path + '/b.sqlite');
    addTearDown(() async { await a.close(); await b.close(); await dir.delete(recursive:true); });
    final anchor = ReviewAnchor(index:0,text:'原创段落');
    Review make(int i) => Review(type:ReviewType.paragraph,bookId:'book',chapterId:'c1',id:'$i',body:'原创$i',anchor:anchor);
    expect(await a.add(List.generate(501,make)),501);
    expect(await a.add([make(0)]),0);
    final first = await a.page('book',limit:250);
    expect(first.rows.length,250);
    expect((await a.page('book',after:first.next!,limit:250)).rows.first.id,'250');
    final file = File(dir.path + '/export.jsonl');
    expect(await a.exportJsonl('book',file),501);
    expect(await b.importJsonl(file,'book'),501);
    expect((await b.page('book',chapter:'c1')).rows.first.anchor!.hash,anchor.hash);
    await a.deleteBook('book');
    await a.compact();
    expect(await a.count('book'),0);
    expect(await file.exists(),isTrue);
    expect(await b.count('book'),501);
  });
}
