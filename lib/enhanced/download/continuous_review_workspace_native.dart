// SSLA 1.0. Private, expiring task workspace. No user-visible intermediate EPUB.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../reviews/long_review_platform.dart';
import '../reviews/long_review_store.dart';
import '../reviews/review.dart';
import 'download_epub.dart';
import 'epub_source_snapshot.dart';
import 'epub_review_recovery.dart';
import 'review_diagnostics.dart';
import 'workspace_epub_media.dart';

class ContinuousReviewPending implements Exception {
  const ContinuousReviewPending(this.reason);
  final String reason;
  @override
  String toString()=>reason;
}

class ContinuousReviewWorkspace {
  ContinuousReviewWorkspace._(this.id,this.directory,this._state);
  final String id;
  final Directory directory;
  final Map<String,dynamic> _state;
  static const retention=Duration(hours:24);
  static const maxMetadata=16*1024*1024;
  static String digest(String id)=>sha256.convert(utf8.encode('rc19:$id')).toString();
  static String? _directory;
  static Duration minimumDebitInterval=const Duration(milliseconds:500);
  static void configureDirectory(String path) {_directory=path;}
  static Future<Directory> _root() async=>Directory(p.join(_directory??(await getApplicationSupportDirectory()).path,'rc19-workspace-v1')).create(recursive:true);
  List<Review>? _cachedRows;
  Map<Object,Review>? _identities;
  int _rowBytes=0;
  LongReviewStore? _session;
  Future<LongReviewStore> _openStore()=>openTemporaryReviewStore(p.join(directory.path,'reviews.sqlite'));
  Future<void> startSession() async {_session??=await _openStore();}
  Future<void> closeSession() async {final store=_session;_session=null;await store?.close();}
  Future<T> _withStore<T>(Future<T> Function(LongReviewStore) action) async {
    final active=_session;
    if(active!=null)return action(active);
    final store=await _openStore();
    try{return await action(store);}finally{await store.close();}
  }
  Future<void> _loadLedger() async {
    final migrated=_state['ledgerV1']==true;
    if(migrated&&await FileSystemEntity.type(p.join(directory.path,'reviews.sqlite'),followLinks:false)!=FileSystemEntityType.file){
      throw StateError('连续任务数据库缺失，拒绝恢复联网');
    }
    final value=await _withStore((store)=>store.openRequestLedger(used,limit,_state['lastDebit'] as String?,migrated:migrated));
    _state['used']=value.$1;
    _state['lastDebit']=value.$2;
    if(!migrated){_state['ledgerV1']=true;await _write();}
  }
  int get storedRows=>_cachedRows?.length??0;
  bool get paused=>_state['paused']==true;
  String? get outputDigest=>_state['outputDigest'] as String?;
  Map<String,Object?> get outputMetrics=>Map<String,Object?>.from(_state['outputMetrics'] as Map? ?? const {});
  List<String> get outputWarnings=>List<String>.from(_state['outputWarnings'] as List? ?? const []);
  Future<void> recordOutput(String digest,Map<String,Object?> metrics,List<String> warnings) async {
    _state.addAll({'outputDigest':digest,'outputMetrics':metrics,'outputWarnings':warnings});
    await _write();
  }
  static void _checkId(String id){
    if(!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)){throw ArgumentError('任务身份无效');}
  }
  int get limit=>_state['limit'] as int;
  int get used=>_state['used'] as int;
  int get remaining=>limit-used;
  bool get allowPartial=>_state['allowPartial']==true;
  bool get bookComplete=>_state['bookComplete']==true;
  bool get paragraphComplete=>_state['paragraphComplete']==true;
  bool get sourceStopped=>_state['sourceStopped']==true;
  String? get coverage=>_state['coverage'] as String?;
  Map<String,String> get evaluation=>Map<String,String>.from(_state['evaluation'] as Map? ?? const {});
  List<String> get warnings=>List<String>.from(_state['warnings'] as List? ?? const []);
  Map<(String,int,String),int> get sourceCounts=>{
    for(final entry in (_state['counts'] as List? ?? const []))
      (entry[0] as String,entry[1] as int,entry[2] as String):entry[3] as int,
  };
  Future<void> _write() async {
    final bytes=utf8.encode(jsonEncode(_state));
    if(bytes.length>maxMetadata){throw StateError('连续任务元数据超限');}
    final temp=File(p.join(directory.path,'state.tmp'));
    await temp.writeAsBytes(bytes,flush:true);
    await temp.rename(p.join(directory.path,'state.json'));
  }
  static Future<ContinuousReviewWorkspace> create(String id,EpubSourceSnapshot snapshot,{
    List<Review> preservedReviews=const [],PreservedEpubMedia preservedMedia=PreservedEpubMedia.empty,
    String? priorCoverage,Map<String,String> evaluationFields=const {},
  }) async {
    _checkId(id);
    final limit=snapshot.options.continuousRequests;
    if(!const [100,500,1000].contains(limit)){throw ArgumentError('任务额度无效');}
    final dir=Directory(p.join((await _root()).path,id));
    if(await FileSystemEntity.type(dir.path,followLinks:false)!=FileSystemEntityType.notFound){
      throw StateError('任务已存在，请从历史恢复');
    }
    await dir.create();
    final workspace=ContinuousReviewWorkspace._(id,dir,{
      'version':preservedMedia.isEmpty ? 1 : 2,'id':id,'bookId':snapshot.book.bookId,'limit':limit,'used':0,
      'created':DateTime.now().toUtc().toIso8601String(),
      'allowPartial':snapshot.options.allowWithoutReviews,
      'bookComplete':!snapshot.options.bookReviews || preservedReviews.where((r)=>r.type==ReviewType.book).length>=snapshot.options.bookReviewLimit,
      'coverage':priorCoverage,'evaluation':evaluationFields,
      'preserved':[for(final row in preservedReviews) _key(row)],
      'paragraphComplete':!snapshot.options.paragraphReviews,
    });
    var stage='snapshot';
    try {
      await EpubSourceSnapshot.save(utf8.encode('rc19:$id'),snapshot);
      stage='sqlite';
      ReviewDiagnostics.record('continuous.workspaceStage',{'revision':'rc22','stage':stage});
      if(preservedReviews.any((r)=>r.bookId!=snapshot.book.bookId)){throw StateError('原评论书籍身份不一致');}
      await workspace.persist(preservedReviews);
      if((await workspace.preservedRows()).length!=preservedReviews.length){throw StateError('原评论无法完整保存');}
      if (!preservedMedia.isEmpty) {
        stage='media';
        preservedMedia.bind(await workspace.preservedRows(), snapshot.book.catalog.map((c) => c.id));
        workspace._state['mediaDigest'] = await WorkspaceEpubMedia.save(dir, preservedMedia);
      }
      stage='manifest';
      await workspace._loadLedger();
      await workspace._write();
      ReviewDiagnostics.record('continuous.workspaceReady',{'revision':'rc22','limit':limit});
      return workspace;
    }catch(e){
      ReviewDiagnostics.record('continuous.workspaceFailed',{'revision':'rc22','stage':stage,'kind':e.runtimeType.toString()});
      // Cleanup is best effort; never mask the original initialization error.
      try {await EpubSourceSnapshot.discardSnapshot(digest(id),legacy:false);} catch (_) {}
      try {await dir.delete(recursive:true);} catch (_) {}
      rethrow;
    }
  }
  static Future<ContinuousReviewWorkspace> open(String id) async {
    _checkId(id);
    final dir=Directory(p.join((await _root()).path,id));
    if(await FileSystemEntity.type(dir.path,followLinks:false)!=FileSystemEntityType.directory){
      throw StateError('连续任务资料不存在或已清理');
    }
    final file=File(p.join(dir.path,'state.json'));
    if(await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file||
       await file.length()>maxMetadata){throw StateError('连续任务清单不可用');}
    final state=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    final created=DateTime.tryParse(state['created']?.toString()??'');
    final age=created==null?null:DateTime.now().difference(created);
    if(!const [1,2].contains(state['version']) ||
      (state['version']==2)!=(state['mediaDigest'] is String) ||state['id']!=id||age==null||age.isNegative||age>=retention||
      !const [100,500,1000].contains(state['limit'])||state['used'] is! int||
      (state['used'] as int)<0||(state['used'] as int)>(state['limit'] as int)){
      throw StateError('连续任务清单异常或已超过24小时');
    }
    final workspace=ContinuousReviewWorkspace._(id,dir,state);
    await workspace._loadLedger();
    return workspace;
  }
  // Include interrupted workspaces whose manifests have not been restored
  // yet. Only discard(id) and the expiry policy own those snapshots.
  static Future<Set<String>> reservedSnapshots() async {
    final result=<String>{};
    await for(final entry in (await _root()).list(followLinks:false)){
      if(entry is! Directory)continue;
      final id=p.basename(entry.path);
      if(RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)) result.add(digest(id));
    }
    return result;
  }

  static Future<bool> discardIdleSnapshot(EpubSnapshotInfo selected) async {
    // Check after the confirmation sheet closes, even if the displayed list
    // had no running tasks when it was first built.
    if((await reservedSnapshots()).contains(selected.digest))return false;
    await EpubSourceSnapshot.discardSnapshot(selected.digest,legacy:selected.legacy);
    return true;
  }

  static Future<void> discard(String id) async {
    _checkId(id);
    final dir=Directory(p.join((await _root()).path,id));
    if(await FileSystemEntity.type(dir.path,followLinks:false)==FileSystemEntityType.directory){
      await EpubSourceSnapshot.discardSnapshot(digest(id),legacy:false);
      await dir.delete(recursive:true);
    }
  }
  static Future<void> purgeExpired() async {
    await for(final entry in (await _root()).list(followLinks:false)){
      if(entry is! Directory){continue;}
      final id=p.basename(entry.path);
      if(!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)){continue;}
      try{await open(id);}
      catch(_){
        // Only app-owned stale directories; an interrupted fresh write is retained.
        if((await entry.stat()).modified.isBefore(DateTime.now().subtract(retention))){
          await discard(id);
        }
      }
    }
  }
  Future<PreservedEpubMedia> preservedMedia() async {
    if (_state['version'] == 2) return WorkspaceEpubMedia.load(directory, _state['mediaDigest']);
    if (await FileSystemEntity.type(p.join(directory.path,'original-media'),followLinks:false)
        != FileSystemEntityType.notFound) {
      throw StateError('连续任务缺少原图清单');
    }
    return PreservedEpubMedia.empty;
  }
  Future<EpubSnapshotReader> reader() async {
    final reader=await EpubSourceSnapshot.openDigest(digest(id));
    if(reader.book.bookId!=_state['bookId']||reader.options.continuousRequests!=limit){
      throw StateError('连续任务与正文快照身份不一致');
    }
    return reader;
  }
  Future<EpubSourceSnapshot> snapshot() async {
    final source=await reader();
    return source.readRange(1,source.book.catalog.length);
  }
  Future<void> reserve() async {
    if(sourceStopped||remaining<=0){throw StateError('任务额度已用尽或来源已停止');}
    final previous=DateTime.tryParse(_state['lastDebit']?.toString()??'');
    if(previous!=null){
      final delay=minimumDebitInterval-DateTime.now().difference(previous);
      if(delay>Duration.zero&&delay<=minimumDebitInterval){await Future<void>.delayed(delay);}
    }
    final stamp=DateTime.now().toUtc().toIso8601String();
    // Commit before issuing the request. An interrupted operation is charged,
    // and a stale session cannot issue another request with the same balance.
    final next=await _withStore((store)=>store.debitRequest(used,limit,stamp));
    _state['used']=next;
    _state['lastDebit']=stamp;
  }
  Future<List<Review>> rows() async {
    if(_cachedRows!=null){return List.unmodifiable(_cachedRows!);}
    return _withStore((store) async {
      final result=<Review>[];
      var after=0,bytes=0;
      do{
        final page=await store.page(_state['bookId'] as String,after:after,limit:250);
        for(final row in page.rows){
          bytes+=utf8.encode(jsonEncode(row.toJson())).length;
          if(result.length>=EpubReviewRecovery.maxRows||bytes>maxMetadata){
            throw StateError('连续任务达到普通 EPUB 容量上限');
          }
          result.add(row);
        }
        if(page.next==null){break;}
        after=page.next!;
      }while(true);
      final identities={for(final r in result) EpubReviewRecovery.lookupKey(r):r};
      if(identities.length!=result.length){throw StateError('连续任务评论身份重复');}
      _cachedRows=result;
      _identities=identities;
      _rowBytes=bytes;
      return List<Review>.unmodifiable(result);
    });
  }
  static String _key(Review row)=>sha256.convert(utf8.encode(EpubReviewRecovery.identity(row))).toString();
  Future<List<Review>> preservedRows() async {
    final keys=Set<String>.from(_state['preserved'] as List? ?? const []);
    final result=(await rows()).where((r)=>keys.contains(_key(r))).toList();
    if(result.length!=keys.length){throw StateError('原评论恢复资料不完整');}
    return result;
  }
  Future<void> persist(List<Review> incoming) async {
    if(incoming.isEmpty){return;}
    if(_cachedRows==null)await rows();
    // Validate the whole batch before changing SQLite or the live cache.
    // Replays may update likes, but cannot change an accepted rating/text.
    final seen=<Object,Review>{};
    for(final row in incoming){
      if(row.bookId!=_state['bookId']){throw StateError('评论与当前任务书籍不符');}
      final key=EpubReviewRecovery.lookupKey(row);
      final first=_identities![key]??seen[key];
      if(first==null){
        seen[key]=row;
      }else if(first.body!=row.body||first.rating!=row.rating){
        throw StateError('同一评价的正文或评分冲突，本批未写入，先前进度保留');
      }
    }
    final additions=seen.values.toList(growable:false);
    final bytes=additions.fold<int>(_rowBytes,(n,r)=>n+utf8.encode(jsonEncode(r.toJson())).length);
    if(storedRows+additions.length>EpubReviewRecovery.maxRows||bytes>maxMetadata){
      throw StateError('评论达到普通 EPUB 安全容量，已保存的评论保留');
    }
    if(additions.isEmpty){return;}
    await _withStore((store) async {
      await store.add(additions);
      _cachedRows!.addAll(additions);
      _identities!.addAll(seen);
      _rowBytes=bytes;
    });
  }
  Future<void> saveReport(DownloadReviewData data,Map<String,Object?> metrics,{required bool bookDone,required bool stopped}) async {
    final counts={...sourceCounts,...data.paragraphSourceCounts};
    _state.addAll({
      'bookComplete':bookDone,'paragraphComplete':data.paragraphComplete,
      'sourceStopped':stopped,'paused':metrics['paused']==true,
      'networkStop':metrics['rc24NetworkStop'],
      'chapterErrors':{...Map<String,String>.from(_state['chapterErrors'] as Map? ?? const {}),
        ...Map<String,String>.from(metrics['rc24ChapterErrors'] as Map? ?? const {})},
      'evaluation':{...evaluation,...data.evaluationFields},
      'warnings':data.sourceWarnings.take(8).toList(),
      'coverage':metrics['paragraphCoverageV1']??coverage,
      'counts':[for(final e in counts.entries)[e.key.$1,e.key.$2,e.key.$3,e.value]],
    });
    await _write();
  }
  Future<DownloadReviewData> data() async=>DownloadReviewData(reviews:await rows(),
    bookComplete:bookComplete,paragraphComplete:paragraphComplete,evaluationFields:evaluation,
    sourceWarnings:warnings,paragraphSourceCounts:sourceCounts);
}
