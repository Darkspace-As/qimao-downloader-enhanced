import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/models/book.dart';
void main(){
  test('streamed volume retains real records, links and unlocated rows',() async {
    sqfliteFfiInit();
    final dir=await Directory.systemTemp.createTemp('stream-epub-test');
    EpubSourceSnapshot.configureDirectory(dir.path);
    final store=await LongReviewStore.open(databaseFactoryFfi,'${dir.path}/archive.sqlite');
    addTearDown(()async{await store.close();await EpubSourceSnapshot.clearAll();await dir.delete(recursive:true);});
    final book=Book(bookId:'b',title:'原创书',author:'作者',intro:'',wordsNum:4,tags:'',imgUrl:'',
      catalog:[BookChapter(id:'c',title:'章节',sort:1)]);
    const text={'c':'原创段落'};
    const settings=DownloadEpubOptions(bookReviews:false,paragraphReviews:false);
    final original=buildDownloadEpub(book,text,options:settings);
    final path=File('${dir.path}/original.epub');await path.writeAsBytes(original.bytes);
    await EpubSourceSnapshot.save(original.bytes,EpubSourceSnapshot(book,text,settings,null));
    await store.add([
      Review(type:ReviewType.book,bookId:'b',id:'v',rating:1),
      Review(type:ReviewType.paragraph,bookId:'b',chapterId:'c',id:'1',body:'原创评论',anchor:ReviewAnchor(index:0,text:'原创段落')),
      Review(type:ReviewType.paragraph,bookId:'b',chapterId:'c',id:'2',body:'旧版本评论',anchor:ReviewAnchor(index:0,text:'旧正文')),
    ]);
    final target=Directory('${dir.path}/volumes');
    expect(await LongReviewExport.export(store,await EpubSourceSnapshot.open(path.path),target),1);
    final zip=ZipDecoder().decodeBytes(await File('${target.path}/volume-0001.epub').readAsBytes(),verify:true);
    expect(zip.files.first.name,'mimetype');
    final chapter=utf8.decode(zip.findFile('EPUB/chapter-1.xhtml')!.content);
    expect(chapter,contains('href="#group-0"'));
    expect(chapter,contains('href="#p-0"'));
    expect(chapter,contains('未能唯一定位的评论'));
    final report=jsonDecode(await File('${target.path}/manifest.json').readAsString()) as Map;
    expect(report['writtenRows'],3);
    expect(report['outsideCatalogRows'],0);
    expect((report['volumes'] as List).single['unlocatedOrChapterOnly'],1);
    expect(await path.readAsBytes(),original.bytes);
  });
}
