import 'continuous_review_workspace.dart';
import 'download_epub.dart';
import 'epub_source_snapshot.dart';
import 'paragraph_collection_plan.dart';
import 'paragraph_coverage.dart';
import 'qimao_review_collector.dart';
import 'review_diagnostics.dart';

/// Sequential batches use one durable total budget, not fresh allowances.
class ContinuousReviewScheduler {
  static Future<void> run(ContinuousReviewWorkspace workspace,EpubSourceSnapshot snapshot,
    QimaoReviewCollector collector,{required bool bookDone,required Map<String,String> evaluation,
      required void Function(String) status,required Map<String,Object?> Function() readMetrics,
      required void Function(Map<String,Object?>) publish}) async {
    final book=snapshot.book,original=snapshot.options;
      final clock=Stopwatch()..start();
      final duration=Duration(minutes:(workspace.limit==100?8:workspace.limit==500?25:45)+
        (book.catalog.length>400?(book.catalog.length~/80).clamp(5,20).toInt():0));
      var batch=0,revalidated=0;
      var revalidationStarted=false;
      final index=ReviewTaskIndex(book,snapshot.chapters);
      var networkMs=0,waitMs=0,reusedMappings=0,skippedCompleted=0;
      final startingRows=(await workspace.rows()).length;
      var stopReason='taskLimitOrTime';
      ReviewDiagnostics.record('continuous.start',{'bookId':book.bookId,'limit':workspace.limit,'used':workspace.used,'storedRows':(await workspace.rows()).length});
      while(workspace.remaining>0&&clock.elapsed<duration&&!workspace.sourceStopped){
        final old=await workspace.rows();
        final prior=ParagraphCoverage.parse(workspace.coverage,expectedChapters:book.catalog.length);
        final before=workspace.used;
        batch++;
        final batchCap=workspace.limit==100?80:workspace.limit==500?180:250;
        final cap=workspace.remaining<batchCap?workspace.remaining:batchCap;
        final knownIds=<(String,int,String),Set<String>>{};
        for(final row in old){
          final anchor=row.anchor,id=row.id,chapter=row.chapterId;
          if(anchor!=null&&id!=null&&id.isNotEmpty&&chapter!=null&&row.source=='qimao-response'&&row.bookId==book.bookId){
            knownIds.putIfAbsent((chapter,anchor.index,anchor.hash),()=> <String>{}).add(id);
          }
        }
        final knownGaps=workspace.sourceCounts.entries.where((entry)=>
          (knownIds[entry.key]?.length??0)<(entry.value<original.paragraphReviewLimit?entry.value:original.paragraphReviewLimit)).length;
        final options=DownloadEpubOptions.fromJson({...original.toJson(),'bookReviews':original.bookReviews&&!bookDone},
          authorizedOnlineReviews:true,allowWithoutReviews:true,
          collectionPlan:ParagraphCollectionPlan(strategy:original.continuousStrategy,prior:prior,preserved:old,knownGapScopes:knownGaps));
        void report(){publish({'rc19Continuous':true,'rc19Used':workspace.used,
          'rc19Limit':workspace.limit,'rc19Batch':batch,'rc19StoredRows':workspace.storedRows});}
        report();
        final result=await collector.collect(book,snapshot.chapters,options,
          (message)=>status('第 $batch 批 · $message'),taskRequestLimit:cap,
          taskTimeBudget:duration-clock.elapsed,taskIndex:index,
          beforeNetwork:() async {await workspace.reserve();report();},
          persistRows:(rows) async {await workspace.persist(rows);report();});
        await workspace.persist(result.reviews);
        final metrics=readMetrics();
        revalidated+=(metrics['rc25RevalidatedPages'] as int?)??0;
        networkMs+=(metrics['rc24NetworkMs'] as int?)??0;
        waitMs+=(metrics['rc24WaitMs'] as int?)??0;
        reusedMappings+=(metrics['rc24ReusedMappings'] as int?)??0;
        skippedCompleted+=(metrics['rc24SkippedCompleted'] as int?)??0;
        final observed=ParagraphCoverage.parse(metrics['paragraphCoverageV1'],expectedChapters:book.catalog.length);
        if(observed!=null&&prior!=null){metrics['paragraphCoverageV1']=prior.updatedBy(observed).states;}
        bookDone=bookDone||result.bookComplete;
        evaluation={...evaluation,...result.evaluationFields};
        final merged=DownloadReviewData(reviews:result.reviews,bookComplete:bookDone,
          paragraphComplete:result.paragraphComplete,paragraphSourceCounts:result.paragraphSourceCounts,
          evaluationFields:evaluation,sourceWarnings:result.sourceWarnings);
        await workspace.saveReport(merged,metrics,bookDone:bookDone,stopped:metrics['rc19HardStop']==true&&metrics['paused']!=true);
        final all=await workspace.rows();
        publish({...metrics,'rc19Continuous':true,'rc19Used':workspace.used,'rc19Limit':workspace.limit,
          'rc19Batch':batch,'bookCollected':all.where((r)=>r.chapterId==null).length,
          'paragraphCollected':all.where((r)=>r.chapterId!=null).length,'bookComplete':bookDone,'rc19StoredRows':all.length});
        ReviewDiagnostics.record('continuous.batchEnd',{'bookId':book.bookId,'batch':batch,'used':workspace.used,'limit':workspace.limit,
          'storedRows':all.length,'paused':workspace.paused,'hardStop':workspace.sourceStopped,'paragraphComplete':result.paragraphComplete});
        if(metrics['rc24SoftStop']==true){stopReason='networkInterrupted';break;}
        if(workspace.paused||workspace.sourceStopped||(bookDone&&result.paragraphComplete)){
          stopReason=workspace.paused?'paused':workspace.sourceStopped?'sourceStop':'targetComplete';
          break;
        }
        // A cache-only incomplete round is not evidence of the current source.
        // Permit one targeted verification pass, using only the existing task
        // allowance. Never retry an actual network stop, or synthesize cursors.
        if(!revalidationStarted&&workspace.used==before&&workspace.remaining>0&&
          (((metrics['rc25TerminalGapScopes'] as int?)??0)>0||((metrics['rc25HashMissing'] as int?)??0)>0)){
          revalidationStarted=true;index.revalidate=true;
          ReviewDiagnostics.record('continuous.revalidateGaps',{'bookId':book.bookId,'used':workspace.used,'remaining':workspace.remaining});
          continue;
        }
        // Do not spin indefinitely when replay or an ambiguous source produces no useful progress.
        if(all.length==old.length&&workspace.coverage==prior?.states&&
          ((metrics['rc24NewCheckpointPages'] as int?)??0)<=0){
          stopReason=(((metrics['rc25TerminalGapScopes'] as int?)??0)>0||((metrics['unresolved'] as int?)??0)>0)?'sourceGaps':'noProgress';
          ReviewDiagnostics.record('continuous.noProgress',{'bookId':book.bookId,'used':workspace.used,'limit':workspace.limit});
          break;
        }
      }
      ReviewDiagnostics.record('continuous.end',{'revision':'rc25','bookId':book.bookId,'batches':batch,'used':workspace.used,'limit':workspace.limit,
        'storedRows':workspace.storedRows,'paused':workspace.paused,'hardStop':workspace.sourceStopped,'paragraphComplete':workspace.paragraphComplete,
        'stopReason':stopReason,'remaining':workspace.remaining,'revalidatedPages':revalidated});
      publish({'rc19StopReason':stopReason,'rc19Used':workspace.used,'rc19Limit':workspace.limit,
        'rc24TotalNetworkMs':networkMs,'rc24TotalWaitMs':waitMs,'rc24TotalReusedMappings':reusedMappings,
        'rc24TotalSkippedCompleted':skippedCompleted,'rc24ElapsedMs':clock.elapsedMilliseconds,
        'rc24NewRows':workspace.storedRows-startingRows,'rc25TotalRevalidatedPages':revalidated});
      await ReviewDiagnostics.flush();
  }
}
