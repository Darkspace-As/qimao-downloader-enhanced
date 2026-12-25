import 'dart:convert';
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/continuous_review_workspace.dart';
import 'package:swiftcat_downloader/core/api_client.dart';
import 'package:swiftcat_downloader/core/book_downloader.dart';
import 'package:swiftcat_downloader/enhanced/download/continuous_review_scheduler.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_collector.dart';
import 'package:swiftcat_downloader/enhanced/download/review_network_error.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_collection_plan.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';

void main(){
  test('resume rejects mixed conflicting batches atomically and keeps the original score',() async {
    final dir=await Directory.systemTemp.createTemp('rc19-conflict-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
    addTearDown(() async {await ReviewCheckpoint.clearAll();await dir.delete(recursive:true);});
    final book=Book(bookId:'resume',title:'原创',author:'原创',intro:'',wordsNum:1,tags:'',imgUrl:'',
      catalog:[BookChapter(id:'c1',title:'章',sort:1,contentMd5:'0123456789abcdef0123456789abcdef')]);
    const id='task-replay-boundary';
    final old=await ContinuousReviewWorkspace.create(id,EpubSourceSnapshot(book,{'c1':'正文'},
      const DownloadEpubOptions(continuousRequests:100),null));
    Review row(String key,{double score=3,String? text,int likes=0,String bookId='resume'}) =>
      Review(type:ReviewType.book,source:'qimao-response',bookId:bookId,id:key,
        body:text,rating:score,likes:likes);
    await old.persist([row('a')]);
    final listing=(await EpubSourceSnapshot.inventory()).single;
    expect(await ContinuousReviewWorkspace.reservedSnapshots(),contains(listing.digest));
    expect(await ContinuousReviewWorkspace.discardIdleSnapshot(listing),isFalse);
    expect((await old.snapshot()).chapters['c1'],'正文');
    final current=await ContinuousReviewWorkspace.open(id);
    await current.persist([row('a',likes:10)]);
    for(final invalid in [row('a',score:4),row('a',text:'改写'),row('b',score:2),row('c',bookId:'other')]){
      await expectLater(current.persist([row('b'),invalid]),throwsStateError);
      expect((await current.rows()).single.id,'a');
    }
    final resumed=await ContinuousReviewWorkspace.open(id);
    final saved=(await resumed.rows()).single;
    expect(saved.rating,3);
    expect(saved.isRatingOnly,isTrue);
    await resumed.persist([row('b'),row('b')]);
    expect((await (await ContinuousReviewWorkspace.open(id)).rows()).map((r)=>r.id),['a','b']);
    await ContinuousReviewWorkspace.discard(id);
    expect(await ContinuousReviewWorkspace.reservedSnapshots(),isEmpty);
    expect(await EpubSourceSnapshot.inventory(),isEmpty);
  });

  for(final updated in [true,false]){
    test('RC25 stale terminal checkpoint: one targeted verification, preserve old rows (updated=$updated)',() async {
      final dir=await Directory.systemTemp.createTemp('rc25-cache-gap-');
      ContinuousReviewWorkspace.configureDirectory(dir.path);
      ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
      EpubSourceSnapshot.configureDirectory(dir.path);
      ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
      addTearDown(() async {
        ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
        await ReviewCheckpoint.clearAll();await dir.delete(recursive:true);
      });
      final book=Book(bookId:'rc25-gap',title:'原创',author:'原创',intro:'',wordsNum:2,tags:'',imgUrl:'',
        catalog:[for(var i=1;i<=2;i++)BookChapter(id:'c$i',title:'章$i',sort:i,contentMd5:'0123456789abcdef0123456789abcdef')]);
      final chapters={'c1':'原创正文','c2':'原创正文'};
      const options=DownloadEpubOptions(bookReviews:false,paragraphReviewLimit:2,continuousRequests:1000,
        allowWithoutReviews:true,continuousExportPartial:true,authorizedOnlineReviews:true);
      final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
      var prime=true,bubbleCalls=0,detailCalls=0;
      var metrics=<String,Object?>{};
      final collector=QimaoReviewCollector(useCheckpoints:true,minimumInterval:Duration.zero,
        onMetrics:(v)=>metrics={...metrics,...v},
        bookPage:(_,_,_) async=>throw StateError('unexpected book request'),
        bubbles:(_,chapter,_) async{
          bubbleCalls++;
          return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid,'c':chapter=='c1'?2:1}]}]}};
        },paragraphPage:(_,chapter,_,_,_) async{
          detailCalls++;
          return {'data':{'time_zone':{'comment_list':[
            {'comment_id':'r-$chapter','content':'原创评论'},
            if(!prime&&updated&&chapter=='c1'){'comment_id':'new-c1','content':'新增原创评论'},
          ]}}};
        });
      final first=await collector.collect(book,chapters,DownloadEpubOptions.fromJson(options.toJson(),
        authorizedOnlineReviews:true,allowWithoutReviews:true,collectionPlan:ParagraphCollectionPlan()),null);
      expect(first.reviews.length,2);
      expect(first.paragraphComplete,isFalse);
      expect(bubbleCalls,2);expect(detailCalls,2);
      prime=false;metrics={};bubbleCalls=0;detailCalls=0;
      final downloader=BookDownloader(ApiClient(),onMetrics:(v)=>metrics={...metrics,...v},
        continuousSource:(workspace,snapshot,status)=>ContinuousReviewScheduler.run(workspace,snapshot,collector,
          bookDone:true,evaluation:const {},status:status,readMetrics:()=>Map.of(metrics),publish:(v)=>metrics={...metrics,...v}));
      const id='task-rc25-cache';
      final output=File('${dir.path}/final.epub');
      await downloader.beginContinuousSupplement(id,EpubSourceSnapshot(book,chapters,options,null),output.path,(_){},null,preservedReviews:first.reviews);
      expect(bubbleCalls,0,reason:'complete bubble pages are not refreshed');
      expect(detailCalls,1,reason:'only the deficient cached terminal scope is revalidated once');
      final workspace=await ContinuousReviewWorkspace.open(id);
      expect(workspace.used,1);
      expect(workspace.paragraphComplete,updated);
      expect(metrics['rc25TotalRevalidatedPages'],1);
      expect(metrics['rc19StopReason'],updated?'targetComplete':'sourceGaps');
      expect(EpubReviewRecovery.read(await output.readAsBytes(),book).rows.length,updated?3:2);
      await downloader.finalizeContinuous(id,output.path);
    });
  }

  test('RC24 transient timeout resumes the same task and exact budget without an intermediate EPUB',() async {
    final dir=await Directory.systemTemp.createTemp('rc24-resume-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
    addTearDown(() async {
      ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
      await ReviewCheckpoint.clearAll();await dir.delete(recursive:true);
    });
    final book=Book(bookId:'rc24-resume',title:'原创',author:'原创',intro:'',wordsNum:2,tags:'',imgUrl:'',
      catalog:[for(var i=1;i<=2;i++)BookChapter(id:'c$i',title:'章$i',sort:i,contentMd5:'0123456789abcdef0123456789abcdef')]);
    const options=DownloadEpubOptions(bookReviews:false,paragraphReviewLimit:1,continuousRequests:100,allowWithoutReviews:true,continuousExportPartial:false);
    final snapshot=EpubSourceSnapshot(book,{'c1':'原创正文','c2':'原创正文'},options,null);
    final target=File('${dir.path}/final.epub');
    final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
    var requests=0,fail=true;
    var metrics=<String,Object?>{};
    final collector=QimaoReviewCollector(useCheckpoints:true,minimumInterval:Duration.zero,
      onMetrics:(v)=>metrics={...metrics,...v},
      bookPage:(_,_,_) async=>throw StateError('unexpected book request'),
      bubbles:(_,chapter,_) async{
        requests++;return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid,'c':1}]}]}};
      },paragraphPage:(_,chapter,_,_,_) async{
        requests++;
        if(chapter=='c2'&&fail)throw const ReviewNetworkException(ReviewNetworkKind.receiveTimeout);
        return {'data':{'time_zone':{'comment_list':[{'comment_id':'r-$chapter','content':'原创评论'}]}}};
      });
    final downloader=BookDownloader(ApiClient(),continuousSource:(workspace,snapshot,status)=>
      ContinuousReviewScheduler.run(workspace,snapshot,collector,bookDone:true,evaluation:const {},
        status:status,readMetrics:()=>Map.of(metrics),publish:(v)=>metrics={...metrics,...v}));
    const id='task-rc24-resume';
    await expectLater(downloader.beginContinuousSupplement(id,snapshot,target.path,(_){},null,preservedReviews:const []),
      throwsA(isA<ContinuousReviewPending>()));
    expect(requests,4);expect(await target.exists(),isFalse);
    final saved=await ContinuousReviewWorkspace.open(id);
    expect(saved.sourceStopped,isFalse);expect(saved.used,4);
    expect((await saved.rows()).length,1);
    fail=false;metrics={};
    await downloader.resumeContinuous(id,target.path,(_){},null,exportOnly:false);
    expect(requests,5);
    expect((await ContinuousReviewWorkspace.open(id)).used,5);
    expect(EpubReviewRecovery.read(await target.readAsBytes(),book).rows.length,2);
    await downloader.finalizeContinuous(id,target.path);
  });


  for(final size in [936,4000]){
    test('RC24 $size chapters: multi-batch bounded partial output and mapping reuse',() async {
      final dir=await Directory.systemTemp.createTemp('rc24-scale-');
      ContinuousReviewWorkspace.configureDirectory(dir.path);
      ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
      EpubSourceSnapshot.configureDirectory(dir.path);
      ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
      addTearDown(() async {
        ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
        await ReviewCheckpoint.clearAll();await dir.delete(recursive:true);
      });
      final catalog=List.generate(size,(i)=>BookChapter(id:'c$i',title:'原创章$i',sort:i+1,
        contentMd5:'0123456789abcdef0123456789abcdef'));
      final book=Book(bookId:'rc24-scale-$size',title:'原创长书',author:'原创',intro:'',wordsNum:size,tags:'',imgUrl:'',catalog:catalog);
      final chapters={for(final c in catalog)c.id:'原创正文'};
      final limit=size==936?1000:500;
      final options=DownloadEpubOptions(bookReviews:false,paragraphReviewLimit:1,continuousRequests:limit,allowWithoutReviews:true);
      final snapshot=EpubSourceSnapshot(book,chapters,options,null);
      final target=File('${dir.path}/final.epub');
      final bubbles=<String>{},details=<String>{};
      var requests=0;
      var metrics=<String,Object?>{};
      final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
      final collector=QimaoReviewCollector(useCheckpoints:true,minimumInterval:Duration.zero,
        onMetrics:(v)=>metrics={...metrics,...v},bookPage:(_,_,_) async=>throw StateError('unexpected book request'),
        bubbles:(_,chapter,_) async {
          requests++;expect(bubbles.add(chapter),isTrue,reason:'verified bubble must not be requested again');
          return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid,'c':1}]}]}};
        },paragraphPage:(_,chapter,_,_,_) async{
          requests++;expect(details.add(chapter),isTrue,reason:'completed detail must not be requested again');
          return {'data':{'time_zone':{'comment_list':[{'comment_id':'r-$chapter','content':'原创评论'}]}}};
        });
      final downloader=BookDownloader(ApiClient(),onMetrics:(v)=>metrics={...metrics,...v},
        continuousSource:(workspace,snapshot,status)=>ContinuousReviewScheduler.run(workspace,snapshot,collector,
          bookDone:true,evaluation:const {},status:status,readMetrics:()=>Map.of(metrics),publish:(v)=>metrics={...metrics,...v}));
      const id='task-rc24-scale';
      await downloader.beginContinuousSupplement(id,snapshot,target.path,(_){},null,preservedReviews:const []);
      expect(requests,limit);
      expect(metrics['rc19Batch'],greaterThan(1));
      expect(metrics['rc24TotalReusedMappings'],greaterThan(0));
      final workspace=await ContinuousReviewWorkspace.open(id);
      expect(workspace.used,requests);
      expect(workspace.paragraphComplete,isFalse,reason:'bounded fixture cannot meet every target');
      expect(workspace.coverage?.length,size);
      expect(workspace.coverage, matches(RegExp(r'^[UEANPC]+$')));
      expect(EpubReviewRecovery.read(await target.readAsBytes(),book).rows.length,details.length);
      expect((await dir.list().where((e)=>e is File&&e.path.endsWith('.epub')).toList()).length,1);
      await downloader.finalizeContinuous(id,target.path);
    },timeout:const Timeout(Duration(minutes:5)));
  }


  test('RC24 durable ledger survives reopen and rejects stale duplicate debit',() async {
    final dir=await Directory.systemTemp.createTemp('rc24-ledger-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    addTearDown(() async {ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);await dir.delete(recursive:true);});
    final book=Book(bookId:'ledger',title:'原创',author:'原创',intro:'',wordsNum:1,tags:'',imgUrl:'',
      catalog:[BookChapter(id:'c1',title:'一',sort:1,contentMd5:'0123456789abcdef0123456789abcdef')]);
    const id='task-rc24-ledger';
    final first=await ContinuousReviewWorkspace.create(id,EpubSourceSnapshot(book,{'c1':'原创正文'},const DownloadEpubOptions(continuousRequests:100),null));
    final stale=await ContinuousReviewWorkspace.open(id);
    await first.reserve();
    await expectLater(stale.reserve(),throwsStateError);
    final reopened=await ContinuousReviewWorkspace.open(id);
    expect(reopened.used,1);
    await reopened.reserve();
    expect((await ContinuousReviewWorkspace.open(id)).used,2);
    // Recreate an RC23-format workspace: no ledger and a nonzero manifest balance.
    final root=Directory('${dir.path}/rc19-workspace-v1/$id');
    final manifest=File('${root.path}/state.json');
    final legacy=jsonDecode(await manifest.readAsString()) as Map<String,dynamic>;
    legacy.remove('ledgerV1');legacy['used']=37;
    await manifest.writeAsString(jsonEncode(legacy));
    ffi.sqfliteFfiInit();
    final db=await ffi.databaseFactoryFfi.openDatabase('${root.path}/reviews.sqlite');
    try{await db.execute('DROP TABLE request_ledger');}finally{await db.close();}
    final migrated=await ContinuousReviewWorkspace.open(id);
    expect(migrated.used,37);
    await migrated.reserve();
    expect((await ContinuousReviewWorkspace.open(id)).used,38);
    await ContinuousReviewWorkspace.discard(id);
  });

  for(final kind in [ReviewNetworkKind.receiveTimeout,ReviewNetworkKind.rateLimited,ReviewNetworkKind.httpDenied]){
    test('RC24 ${kind.name}: no automatic retry; verified text can export with zero comments',() async {
      final dir=await Directory.systemTemp.createTemp('rc24-network-');
      ContinuousReviewWorkspace.configureDirectory(dir.path);
      ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
      EpubSourceSnapshot.configureDirectory(dir.path);
      addTearDown(() async {ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);await dir.delete(recursive:true);});
      final book=Book(bookId:'network',title:'原创',author:'原创',intro:'',wordsNum:1,tags:'',imgUrl:'',
        catalog:[BookChapter(id:'c1',title:'一',sort:1,contentMd5:'0123456789abcdef0123456789abcdef')]);
      const options=DownloadEpubOptions(bookReviews:false,continuousRequests:100,allowWithoutReviews:true,continuousExportPartial:true);
      final snapshot=EpubSourceSnapshot(book,{'c1':'原创正文'},options,null);
      const id='task-rc24-network';
      final target=File('${dir.path}/final.epub');
      var calls=0;
      var metrics=<String,Object?>{};
      final collector=QimaoReviewCollector(minimumInterval:Duration.zero,onMetrics:(v)=>metrics={...metrics,...v},
        bookPage:(_,_,_) async=>throw StateError('unexpected book request'),
        bubbles:(_,_,_) async {calls++;throw ReviewNetworkException(kind);},
        paragraphPage:(_,_,_,_,_) async=>throw StateError('unexpected detail request'));
      final downloader=BookDownloader(ApiClient(),continuousSource:(workspace,snapshot,status)=>
        ContinuousReviewScheduler.run(workspace,snapshot,collector,bookDone:true,evaluation:const {},status:status,
          readMetrics:()=>Map.of(metrics),publish:(v)=>metrics={...metrics,...v}));
      await downloader.beginContinuousSupplement(id,snapshot,target.path,(_){},null,preservedReviews:const []);
      expect(calls,1);
      final workspace=await ContinuousReviewWorkspace.open(id);
      expect(workspace.sourceStopped,kind!=ReviewNetworkKind.receiveTimeout);
      expect(workspace.used,1);
      expect(workspace.paragraphComplete,isFalse);
      expect(await target.exists(),isTrue);
      expect(EpubReviewRecovery.read(await target.readAsBytes(),book).rows,isEmpty);
      await downloader.finalizeContinuous(id,target.path);
    });
  }

  test('RC21 source failure stops continuous task without exporting or resetting budget',() async {
    final dir=await Directory.systemTemp.createTemp('rc21-source-stop-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
    addTearDown(() async {
      ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
      await ReviewCheckpoint.clearAll();
      await dir.delete(recursive:true);
    });
    final book=Book(bookId:'rc21-stop',title:'原创',author:'原创',intro:'',wordsNum:1,tags:'',imgUrl:'',
      catalog:[BookChapter(id:'c1',title:'一',sort:1,contentMd5:'0123456789abcdef0123456789abcdef')]);
    const options=DownloadEpubOptions(bookReviews:false,continuousRequests:1000,authorizedOnlineReviews:true,continuousExportPartial:false);
    final snapshot=EpubSourceSnapshot(book,{'c1':'原创正文'},options,null);
    const id='task-rc21-source-stop';
    final target=File('${dir.path}/final.epub');
    var calls=0;
    var metrics=<String,Object?>{};
    final collector=QimaoReviewCollector(minimumInterval:Duration.zero,onMetrics:(v)=>metrics={...metrics,...v},
      bookPage:(_,_,_) async=>throw StateError('unexpected book request'),
      bubbles:(_,_,_) async {calls++;throw StateError('source refused');},
      paragraphPage:(_,_,_,_,_) async=>throw StateError('unexpected detail request'));
    final downloader=BookDownloader(ApiClient(),continuousSource:(workspace,snapshot,status)=>
      ContinuousReviewScheduler.run(workspace,snapshot,collector,bookDone:true,evaluation:const {},
        status:status,readMetrics:()=>Map.of(metrics),publish:(v)=>metrics={...metrics,...v}));
    await expectLater(downloader.beginContinuousSupplement(id,snapshot,target.path,(_){},null,preservedReviews:const []),
      throwsA(isA<ContinuousReviewPending>()));
    expect(calls,1);
    final workspace=await ContinuousReviewWorkspace.open(id);
    expect(workspace.sourceStopped,isTrue);
    expect(workspace.used,1);
    expect(await target.exists(),isFalse);
    await expectLater(downloader.resumeContinuous(id,target.path,(_){},null,exportOnly:false),
      throwsA(isA<ContinuousReviewPending>()));
    expect(calls,1);
    expect(await target.exists(),isFalse);
    await ContinuousReviewWorkspace.discard(id);
  });

  test('RC20 history supplement uses the selected total budget and preserves existing reviews',() async {
    final dir=await Directory.systemTemp.createTemp('rc20-history-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
    addTearDown(() async {
      ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
      // The checkpoint store retains a shared SQLite connection. Close it
      // before deleting its directory or configuring another fixture.
      await ReviewCheckpoint.clearAll();
      await dir.delete(recursive:true);
    });
    final catalog=List.generate(160,(i)=>BookChapter(id:'c$i',title:'章$i',sort:i+1,
      contentMd5:'0123456789abcdef0123456789abcdef'));
    final book=Book(bookId:'rc20-history',title:'原创小说',author:'原创',intro:'',wordsNum:160,tags:'',imgUrl:'',catalog:catalog);
    final chapters={for(final c in catalog)c.id:'原创正文'};
    const defaults=DownloadEpubOptions(bookReviewLimit:1,paragraphReviewLimit:1,continuousRequests:0,allowWithoutReviews:true,authorizedOnlineReviews:true);
    final options=defaults.withContinuousBudget(1000);
    final preserved=[
      Review(type:ReviewType.book,source:'qimao-response',bookId:book.bookId,id:'old-book',body:'原书评'),
      Review(type:ReviewType.paragraph,source:'qimao-response',bookId:book.bookId,chapterId:'c0',id:'r-c0',
        body:'原段评',anchor:ReviewAnchor(index:0,text:'原创正文')),
    ];
    final original=buildDownloadEpub(book,chapters,options:options,
      reviews:DownloadReviewData(bookComplete:true,paragraphComplete:false,reviews:preserved,evaluationFields:{'评分':'8.9'}));
    final source=File('${dir.path}/original.epub');
    await source.writeAsBytes(original.bytes);
    final initial=EpubReviewRecovery.read(original.bytes,book);
    expect(initial.evaluationFields['评分'],'8.9');
    final target=File('${dir.path}/final.epub');
    var requests=0,bookRequests=0;
    var metrics=<String,Object?>{};
    final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
    final collector=QimaoReviewCollector(useCheckpoints:true,minimumInterval:Duration.zero,
      onMetrics:(values)=>metrics={...metrics,...values},
      bookPage:(_,_,_) async {bookRequests++;throw StateError('existing book review already meets target');},
      bubbles:(_,chapter,_) async {
        requests++;
        expect(await target.exists(),isFalse);
        return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid,'c':1}]}]}};
      },
      paragraphPage:(_,chapter,_,_,_) async {
        requests++;
        expect(await target.exists(),isFalse);
        return {'data':{'time_zone':{'comment_list':[{'comment_id':'r-$chapter','content':'原创评论'}]}}};
      });
    final downloader=BookDownloader(ApiClient(),onMetrics:(values)=>metrics={...metrics,...values},
      continuousSource:(workspace,snapshot,status)=>ContinuousReviewScheduler.run(workspace,snapshot,collector,
        bookDone:workspace.bookComplete,evaluation:workspace.evaluation,status:status,
        readMetrics:()=>Map.of(metrics),publish:(values)=>metrics={...metrics,...values}));
    // The legacy path must reject a positive continuous budget before any IO.
    await expectLater(downloader.supplementEpub(EpubSourceSnapshot(book,chapters,options,null),target.path,options,(_){}),throwsStateError);
    expect(requests,0);
    expect(await target.exists(),isFalse);
    const id='task-rc20-history';
    await downloader.beginContinuousSupplement(id,EpubSourceSnapshot(book,chapters,options,null),
      target.path,(_){},null,preservedReviews:initial.rows,evaluationFields:initial.evaluationFields);
    expect(requests,greaterThan(100));
    expect(requests,lessThanOrEqualTo(1000));
    expect(bookRequests,0);
    final output=EpubReviewRecovery.read(await target.readAsBytes(),book);
    EpubReviewRecovery.verifyPreserved(output,initial.rows);
    expect(output.rows.where((r)=>r.type==ReviewType.paragraph).length,160);
    expect(output.evaluationFields['评分'],'8.9');
    expect(await source.readAsBytes(),original.bytes);
    expect(metrics['rc19Limit'],1000);
    expect(metrics['rc19Used'],requests);
    expect(metrics['rc19Batch'],greaterThan(1));
    expect(metrics['rc19StopReason'],'targetComplete');
    await downloader.finalizeContinuous(id,target.path);
  },timeout:const Timeout(Duration(minutes:5)));

  test('RC19 215 chapters: one budget, pause, reopen, single final file and cleanup',() async {
    final dir=await Directory.systemTemp.createTemp('rc19-task-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path,useFfi:true);
    addTearDown(() async {
      ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
      // The checkpoint store retains a shared SQLite connection. Close it
      // before deleting its directory or configuring another fixture.
      await ReviewCheckpoint.clearAll();
      await dir.delete(recursive:true);
    });
    final catalog=List.generate(215,(i)=>BookChapter(id:'c$i',title:'原创章$i',sort:i+1,
      contentMd5:'0123456789abcdef0123456789abcdef'));
    final book=Book(bookId:'rc19test',title:'原创合成书',author:'原创作者',intro:'',wordsNum:215,tags:'',imgUrl:'',catalog:catalog);
    final chapters={for(final c in catalog)c.id:'原创正文'};
    const options=DownloadEpubOptions(bookReviews:false,paragraphReviewLimit:1,continuousRequests:1000,allowWithoutReviews:true);
    final snapshot=EpubSourceSnapshot(book,chapters,options,null);
    const id='task-rc19-fixture';
    var workspace=await ContinuousReviewWorkspace.create(id,snapshot);
    final target=File('${dir.path}/final.epub');
    var requests=0,paused=false;
    var metrics=<String,Object?>{};
    final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
    late QimaoReviewCollector collector;
    void count(){
      requests++;
      if(requests==150&&!paused){paused=true;collector.pause();}
    }
    collector=QimaoReviewCollector(useCheckpoints:true,minimumInterval:Duration.zero,
      onMetrics:(values)=>metrics={...metrics,...values},
      bookPage:(_,_,_) async=>throw StateError('book disabled'),
      bubbles:(_,chapter,_) async {
        count();
        return {'data':{'chapters':[{'chapter_id':chapter,'bubbles':[{'p':pid,'c':1}]}]}};
      },
      paragraphPage:(_,chapter,_,_,_) async {
        count();
        return {'data':{'time_zone':{'comment_list':[{'comment_id':'r-$chapter','content':'原创评论'}]}}};
      });
    Future<void> run() async=>ContinuousReviewScheduler.run(workspace,await workspace.snapshot(),collector,
      bookDone:true,evaluation:const {},status:(_){},readMetrics:()=>Map.of(metrics),
      publish:(values)=>metrics={...metrics,...values});
    await run();
    expect(workspace.paused,isTrue);
    expect(workspace.used,requests);
    expect(await target.exists(),isFalse);
    final saved=(await workspace.rows()).length;
    expect(saved,greaterThan(0));
    workspace=await ContinuousReviewWorkspace.open(id);
    expect((await workspace.rows()).length,saved);
    expect(workspace.used,150);
    await run();
    expect(workspace.used,requests);
    expect(requests,lessThanOrEqualTo(1000));
    expect((await workspace.rows()).length,215);
    expect(metrics['checkpointFailed'],isFalse,reason:'checkpoint writes must survive both fixtures');
    expect(workspace.paragraphComplete,isTrue,reason:'all 215 chapter scopes must be verified');
    expect(requests,430,reason:'215 bubble pages and 215 detail pages; replay costs no new request');
    expect(await target.exists(),isFalse);
    final downloader=BookDownloader(ApiClient(),onMetrics:(values)=>metrics={...metrics,...values});
    await downloader.resumeContinuous(id,target.path,(_){},null,exportOnly:true);
    expect(metrics['writtenParagraph'],215);
    final digest=sha256.convert(await target.readAsBytes()).toString();
    // Replay the actual export path after a simulated crash before history commit.
    await downloader.resumeContinuous(id,target.path,(_){},null,exportOnly:true);
    expect(sha256.convert(await target.readAsBytes()).toString(),digest);
    expect((await dir.list().where((e)=>e is File&&e.path.endsWith('.epub')).toList()).length,1);
    final moved=await target.rename('${target.path}.saved');
    await expectLater(downloader.finalizeContinuous(id,target.path),throwsStateError);
    expect((await ContinuousReviewWorkspace.open(id)).used,requests);
    await moved.rename(target.path);
    await downloader.finalizeContinuous(id,target.path);
    expect(await target.exists(),isTrue);
    await expectLater(ContinuousReviewWorkspace.open(id),throwsStateError);
  },timeout:const Timeout(Duration(minutes:5)));
}
