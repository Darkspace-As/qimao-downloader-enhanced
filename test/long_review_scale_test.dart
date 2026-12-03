// Opt-in; no network and no IPA. Use only synthetic data.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/models/book.dart';

void main(){
  const n=int.fromEnvironment('LONG_REVIEW_SCALE');
  test('opt-in synthetic SQLite, reopen, JSONL and streaming EPUB scale',() async {
    if(!const [10000,50000,100000,400000,500000,1000000,4000000].contains(n))throw ArgumentError('Unsupported scale');
    sqfliteFfiInit();
    final dir=await Directory.systemTemp.createTemp('long-review-scale');
    final path='${dir.path}/archive.sqlite';
    var store=await LongReviewStore.open(databaseFactoryFfi,path);
    final watch=Stopwatch()..start();
    try {
      final count=(n+999)~/1000;
      final catalog=[for(var i=0;i<count;i++)BookChapter(id:'c$i',title:'原创章节$i',sort:i+1)];
      final book=Book(bookId:'synthetic',title:'原创压力样本',author:'原创',intro:'',wordsNum:count*20,tags:'',imgUrl:'',catalog:catalog);
      const settings=DownloadEpubOptions(bookReviews:false,paragraphReviews:false);
      final texts={for(final ch in catalog)ch.id:'原创段落 ${ch.id}'};
      Review row(int i){
        final ch=catalog[i~/1000];
        return Review(type:ReviewType.paragraph,bookId:book.bookId,chapterId:ch.id,id:'$i',source:'synthetic',body:'原创离线评论$i',
          anchor:ReviewAnchor(index:0,text:texts[ch.id]!));
      }
      final split=n~/2;
      expect(await store.add(Iterable.generate(split,row)),split);
      await store.close();
      store=await LongReviewStore.open(databaseFactoryFfi,path);
      expect(await store.count(book.bookId),split);
      expect(await store.add(Iterable.generate(n-split,(i)=>row(i+split))),n-split);
      expect(await store.add([row(0)]),0);
      expect(await store.count(book.bookId),n);
      final insertMs=watch.elapsedMilliseconds;
      final jsonl=File('${dir.path}/archive.jsonl');
      expect(await store.exportJsonl(book.bookId,jsonl),n);
      final digest=(await sha256.bind(jsonl.openRead()).first).toString();
      var verified=0;
      await for(final line in LongReviewStore.lines(jsonl)) {
        final item=Review.fromJson(jsonDecode(line) as Map<String,dynamic>);
        expect(item.id,'$verified');verified++;
      }
      expect(verified,n);
      final jsonlMs=watch.elapsedMilliseconds-insertMs;
      EpubSourceSnapshot.configureDirectory(dir.path);
      final original=buildDownloadEpub(book,texts,options:settings);
      final file=File('${dir.path}/original.epub');await file.writeAsBytes(original.bytes);
      await EpubSourceSnapshot.save(original.bytes,EpubSourceSnapshot(book,texts,settings,null));
      final target=Directory('${dir.path}/volumes');
      final start=watch.elapsedMilliseconds;
      final volumes=await LongReviewExport.export(store,await EpubSourceSnapshot.open(file.path),target);
      final manifest=jsonDecode(await File('${target.path}/manifest.json').readAsString()) as Map;
      expect(manifest['writtenRows'],n);
      expect(manifest['outsideCatalogRows'],0);
      expect(manifest['volumes'].length,volumes);
      // ignore: avoid_print
      print(jsonEncode({'rows':n,'insertMs':insertMs,'jsonlMs':jsonlMs,'epubMs':watch.elapsedMilliseconds-start,
        'dbBytes':await File(path).length(),'jsonlBytes':await jsonl.length(),'jsonlSha256':digest,'volumes':volumes,'peakRssBytes':ProcessInfo.maxRss}));
    } finally { await store.close();await dir.delete(recursive:true); }
  },skip:n==0,timeout:const Timeout(Duration(hours:8)));
}
