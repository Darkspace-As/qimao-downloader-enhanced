import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/reviews/bounded_epub_zip.dart';
import 'package:swiftcat_downloader/enhanced/reviews/incremental_review_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/long_review_store.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/models/book.dart';

void main(){
  const requested=int.fromEnvironment('RC17_ROWS',defaultValue:20);
  test('RC17 incremental merge preserves source, untouched XHTML and deduplicates across rounds',() async {
    if(!const [20,50000,100000,500000,1000000].contains(requested))throw ArgumentError('Unsupported scale');
    sqfliteFfiInit();
    final dir=await Directory.systemTemp.createTemp('rc17-test-');
    final store=await LongReviewStore.open(databaseFactoryFfi,dir.path+'/temp.sqlite');
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(()async{await store.close();await dir.delete(recursive:true);});
    final n=(requested+499)~/500;
    final catalog=[for(var i=0;i<=n;i++)BookChapter(id:'c$i',title:'章$i',sort:i+1)];
    final book=Book(bookId:'rc17',title:'原创长篇',author:'原创',intro:'',wordsNum:0,tags:'',imgUrl:'',catalog:catalog);
    final texts={for(final c in catalog)c.id:'正文 '+c.id};
    const settings=DownloadEpubOptions(bookReviews:false,paragraphReviews:false);
    final original=buildDownloadEpub(book,texts,options:settings);
    final source=File(dir.path+'/original.epub');await source.writeAsBytes(original.bytes);
    await EpubSourceSnapshot.save(original.bytes,EpubSourceSnapshot(book,texts,settings,null));
    final reader=await EpubSourceSnapshot.open(source.path);
    final before=(await sha256.bind(source.openRead()).first).toString();
    Review row(int i){
      final c=catalog[i~/500];
      return Review(type:ReviewType.paragraph,source:'synthetic',bookId:book.bookId,
        chapterId:c.id,id:'r$i',body:'原创评论 $i',anchor:ReviewAnchor(index:0,text:texts[c.id]!));
    }
    final watch=Stopwatch()..start();
    expect(await store.add(Iterable.generate(requested,row)),requested);
    final out=File(dir.path+'/merged.epub');
    final report=await IncrementalReviewEpub.merge(store,reader,source,out);
    expect(report.added,requested);expect(report.allCovered,isTrue);
    final zip=await BoundedEpubZip.open(out);
    final initial=await BoundedEpubZip.open(source);
    final untouched='EPUB/text/chapter-'+(n+1).toString()+'.xhtml';
    expect(await zip.bytes(zip.require(untouched)),await initial.bytes(initial.require(untouched)));
    expect((await sha256.bind(source.openRead()).first).toString(),before);
    if(requested==20){
      final second=File(dir.path+'/second.epub');
      final again=await IncrementalReviewEpub.merge(store,reader,out,second);
      expect(again.original,requested);expect(again.duplicates,requested);expect(again.added,0);
      final cancelled=File(dir.path+'/cancelled.epub');
      await expectLater(IncrementalReviewEpub.merge(store,reader,second,cancelled,cancelled:()=>true),throwsStateError);
      expect(await cancelled.exists(),isFalse);
      expect(await store.count(book.bookId),requested);
    }
    // ignore: avoid_print
    print(jsonEncode({'rows':requested,'elapsedMs':watch.elapsedMilliseconds,'bytes':report.bytes,'peakRssBytes':ProcessInfo.maxRss}));
  },timeout:const Timeout(Duration(hours:8)));
}
