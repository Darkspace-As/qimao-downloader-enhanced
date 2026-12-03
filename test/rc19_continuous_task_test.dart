import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/continuous_review_workspace.dart';
import 'package:swiftcat_downloader/enhanced/download/continuous_review_scheduler.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/qimao_review_collector.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';
import 'package:swiftcat_downloader/models/book.dart';

void main(){
  test('RC19 215 chapters: one budget, pause, reopen, single final file and cleanup',() async {
    final dir=await Directory.systemTemp.createTemp('rc19-task-');
    ContinuousReviewWorkspace.configureDirectory(dir.path);
    ContinuousReviewWorkspace.minimumDebitInterval=Duration.zero;
    EpubSourceSnapshot.configureDirectory(dir.path);
    ReviewCheckpoint.configureDirectory(dir.path);
    addTearDown(() async {
      ContinuousReviewWorkspace.minimumDebitInterval=const Duration(milliseconds:500);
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
    final target=File(dir.path + '/final.epub');
    var requests=0,paused=false;
    var metrics=<String,Object?>{};
    final pid=md5.convert(utf8.encode('原创正文')).toString().substring(0,8);
    late QimaoReviewCollector collector;
    void count(){
      requests++;
      if(requests==75&&!paused){paused=true;collector.pause();}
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
    expect(workspace.used,75);
    await run();
    expect(workspace.used,requests);
    expect(requests,lessThanOrEqualTo(1000));
    expect((await workspace.rows()).length,215);
    expect(workspace.paragraphComplete,isTrue);
    expect(await target.exists(),isFalse);
    final result=buildDownloadEpub(book,chapters,options:options,reviews:await workspace.data());
    expect(result.paragraphReviewCount,215);
    await target.writeAsBytes(result.bytes);
    await ContinuousReviewWorkspace.discard(id);
    expect(await target.exists(),isTrue);
    await expectLater(ContinuousReviewWorkspace.open(id),throwsStateError);
  },timeout:const Timeout(Duration(minutes:5)));
}
