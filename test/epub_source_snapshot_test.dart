import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/models/book.dart';

void main() {
  test('recovery compares visible body to the snapshot except for line separators', () async {
    final dir = await Directory.systemTemp.createTemp('epub-source-body-');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(() => dir.delete(recursive: true));
    final book = Book(bookId:'1', title:'书', author:'作者', intro:'', tags:'', imgUrl:'', wordsNum:4,
        catalog:[BookChapter(id:'a', title:'一', sort:1)]);
    const options = DownloadEpubOptions(bookReviews:false,paragraphReviews:false);
    const chapters = {'a':' 开头\r\n中间\r结尾\n'};
    final exported = buildDownloadEpub(book, chapters, options: options);
    final path = await File('${dir.path}/book.epub').writeAsBytes(exported.bytes);
    await EpubSourceSnapshot.save(exported.bytes, EpubSourceSnapshot(book,chapters,options,null));
    final reader = await EpubSourceSnapshot.open(path.path);
    expect((await reader.readReviews()).supportsLosslessMerge, isTrue);
    expect((await reader.readRange(1,1)).chapters, chapters);
    final root = '${dir.path}/epub-source-v1/${reader.epubDigest}.parts';
    final file = File('$root/manifest.json');
    final data = jsonDecode(await file.readAsString()) as Map;
    final changed = utf8.encode('开头\n中间\n结尾\n');
    await File('$root/chapter-0.txt').writeAsBytes(changed);
    data['hashes'] = [sha256.convert(changed).toString()];
    await file.writeAsString(jsonEncode(data));
    final reopened = await EpubSourceSnapshot.open(path.path);
    await expectLater(reopened.readReviews(), throwsStateError);
    expect(await path.readAsBytes(), exported.bytes);
  });

  test('startup cleanup removes only abandoned staging and keeps committed files', () async {
    final dir = await Directory.systemTemp.createTemp('snapshot-staging-test-');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(() async { await dir.delete(recursive:true); });
    final root = await Directory('${dir.path}/epub-source-v1').create();
    final abandoned = await root.createTemp('.snapshot-');
    final committed = await Directory('${root.path}/${'a' * 64}.parts').create();
    final unrelated = await File('${dir.path}/keep.epub').writeAsString('original');
    await EpubSourceSnapshot.purgeAbandonedStaging(now: DateTime.now());
    expect(await abandoned.exists(), isTrue);
    await EpubSourceSnapshot.purgeAbandonedStaging(now: DateTime.now().add(const Duration(hours:25)));
    expect(await abandoned.exists(), isFalse);
    expect(await committed.exists(), isTrue);
    expect(await unrelated.readAsString(), 'original');
  });

  test('snapshot keeps original paragraph whitespace and rejects changed file', () async {
    final dir = await Directory.systemTemp.createTemp('epub-source-test-');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(() async { await EpubSourceSnapshot.clearAll(); await dir.delete(recursive: true); });
    final book = Book(bookId: '123', title: '原创', author: '测试', intro: '', wordsNum: 4, tags: '', imgUrl: '',
      catalog: [BookChapter(id: 'c1', title: '第一章', sort: 1)]);
    const chapters = {'c1': ' 原创正文 \n下一段 '};
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviews: false);
    final output = buildDownloadEpub(book, chapters, options: options);
    final path = File('${dir.path}/book.epub');
    await path.writeAsBytes(output.bytes);
    await EpubSourceSnapshot.save(output.bytes, EpubSourceSnapshot(book, chapters, options, null));
    final digest = sha256.convert(output.bytes).toString();
    await EpubSourceSnapshot.save(output.bytes, EpubSourceSnapshot(book, chapters, options, null));
    final entries = await EpubSourceSnapshot.inventory();
    expect(entries.single.digest, digest);
    expect(entries.single.title, book.title);
    expect(entries.single.chapters, 1);
    expect(entries.single.manifestValid, isTrue);
    expect(entries.single.bytes, greaterThan(0));
    final root = Directory('${dir.path}/epub-source-v1');
    final manifest = File('${root.path}/$digest.parts/manifest.json');
    final old = jsonDecode(await manifest.readAsString()) as Map<String,dynamic>;
    old['version'] = 1;
    old['chapters'] = chapters;
    final legacy = File('${root.path}/$digest.json');
    await legacy.writeAsString(jsonEncode(old));
    expect((await EpubSourceSnapshot.inventory()).length, 2);
    await EpubSourceSnapshot.discardSnapshot(digest,legacy:false);
    expect(await path.exists(),isTrue);
    expect((await EpubSourceSnapshot.inventory()).single.legacy,isTrue);
    final reader = await EpubSourceSnapshot.open(path.path);
    expect(reader.book.catalog.length,1);
    final restored = await reader.readRange(1,1);
    expect(restored.book.bookId, '123');
    expect(restored.chapters, chapters);
    await EpubSourceSnapshot.discardForFile(path.path);
    expect(await path.exists(),isTrue);
    await expectLater(EpubSourceSnapshot.open(path.path),throwsStateError);
    await EpubSourceSnapshot.save(output.bytes,EpubSourceSnapshot(book,chapters,options,null));
    await path.writeAsBytes([...output.bytes, 0]);
    await expectLater(EpubSourceSnapshot.load(path.path), throwsStateError);
  });
}
