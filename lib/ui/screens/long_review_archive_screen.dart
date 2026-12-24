import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/book_provider.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/paragraph_collection_plan.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../enhanced/reviews/long_review_platform.dart';
import '../../enhanced/reviews/long_review_store.dart';
import '../../enhanced/reviews/review.dart';
import '../../enhanced/reviews/long_review_epub.dart';
import '../../enhanced/reviews/incremental_review_epub.dart';
import '../../enhanced/download/download_history.dart';
import '../../enhanced/download/epub_source_snapshot.dart';
import '../../enhanced/download/download_paths.dart';

class LongReviewArchiveScreen extends ConsumerStatefulWidget {
  const LongReviewArchiveScreen({super.key,this.initialBookId,this.initialSourcePath});
  final String? initialBookId,initialSourcePath;
  @override
  ConsumerState<LongReviewArchiveScreen> createState()=>_LongReviewArchiveScreenState();
}
class _LongReviewArchiveScreenState extends ConsumerState<LongReviewArchiveScreen> {
  final _book=TextEditingController(),_chapter=TextEditingController();
  List<Review> _rows=[];
  List<String> _books=[];
  String? _loadedBook,_loadedChapter,_sourcePath,_baselinePath;
  int? _next;
  int _count=0;
  bool _busy=false, _cancelMerge=false, _merging=false;
  String _message='临时处理区：导出成功后清理对应数据；不会长期收藏评论。';
  @override
  void initState(){super.initState();_book.text=widget.initialBookId??'';_sourcePath=widget.initialSourcePath;
    _run((s) async { _books=await s.books();
      if(!mounted||ref.read(downloadProvider).isDownloading)return;
      await IncrementalReviewEpub.purgeStaging(await _output());
      await IncrementalReviewEpub.purgeStaging(await bookDownloadDirectory(epub:true));
      await IncrementalReviewEpub.purgeStaging(await getApplicationSupportDirectory());
    });
  }
  @override
  void dispose(){_cancelMerge=true;_book.dispose();_chapter.dispose();super.dispose();}
  Future<void> _run(Future<void> Function(LongReviewStore) action) async {
    if(_busy)return;
    setState(()=>_busy=true);
    try {
      final store=await openLongReviewStore();
      if(!mounted)return;
      await action(store);
    }
    catch(e) { _message='操作未完成：$e。已提交的导入批次仍保留。'; }
    finally { if(mounted)setState(()=>_busy=false); }
  }
  void _progress(String message){if(mounted)setState(()=>_message=message);}
  String _id(){
    final id=_book.text.trim();
    if(id.isEmpty || id.length>200)throw const FormatException('请输入有效书籍 ID');
    return id;
  }
  Future<void> _load(LongReviewStore s,{bool more=false}) async {
    final book=more?_loadedBook!:_id();
    final chapter=more?_loadedChapter:_chapter.text.trim().isEmpty?null:_chapter.text.trim();
    final page=await s.page(book,chapter:chapter,after:more?_next!:0,limit:100);
    _loadedBook=book;_loadedChapter=chapter;_rows=page.rows;_next=page.next;
    _count=await s.count(book,chapter:chapter);
    _message='本次显示 ${_rows.length} 条；当前范围共 $_count 条。下一页替换当前页，不累积到内存。';
  }
  Future<Directory> _output() async {
    final root=await getApplicationDocumentsDirectory();
    return Directory(p.join(root.path,'评论资料库')).create(recursive:true);
  }
  Future<bool> _confirm(String title,String text) async =>
    await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:Text(text),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('取消')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('确认')),
    ]))??false;
  Future<void> _import(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('导入评论资料','仅导入有权使用的本地 JSONL。每行一个 Review JSON 对象；按 250 条事务保存，发生错误时已完成批次保留。'))return;
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['jsonl'],withData:false);
    final path=result?.files.single.path;
    if(path==null)return;
    final added=await s.importJsonl(File(path),book,onProgress:(n)=>_progress('已处理 $n 条'));
    _books=await s.books();await _load(s);
    _message='导入完成：新增 $added 条。导出前暂存，重复记录已合并。';
  }
  Future<void> _jsonl(LongReviewStore s) async {
    final book=_id(),dir=await _output();
    final name=safeBookFileName(book,'archive');
    final path=await unusedBookPath(p.join(dir.path,'$name-reviews.jsonl'));
    final count=await s.exportJsonl(book,File(path));
    await _finishBook(s,book,'已导出 $count 条至 文件 App / 评论资料库：${p.basename(path)}');
  }
  Future<void> _backup(LongReviewStore s) async {
    if(!await _confirm('导出完整 SQLite 文件','保存所有临时书籍评论和历史版本。文件成功生成后清空此独立工作区。请自行保管导出的文件。'))return;
    final dir=await _output(),path=await unusedBookPath(p.join(dir.path,'reviews-archive.sqlite'));
    await s.backup(File(path));
    _rows=[];_next=null;_count=0;
    final saved='已保存 SQLite 至 文件 App / 评论资料库：${p.basename(path)}';
    try { await s.clearWorkspace(); _books=[];_message='$saved；临时工作区已清理'; }
    catch (_) { _message='$saved；临时工作区清理未完成'; }
  }
  Future<void> _epub(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('离线完整评论分卷 EPUB','选择本应用生成且仍有原文快照的 EPUB。仅使用本地资料库；按章数、评论数量和大小拆分，不联网，不覆盖原文件。'))return;
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
    final path=result?.files.single.path;
    if(path==null)return;
    final reader=await EpubSourceSnapshot.open(path);
    if(reader.book.bookId!=book)throw StateError('原 EPUB 与当前书籍 ID 不一致');
    final dir=await _output(),name=safeBookFileName(reader.book.title,book);
    final target=await unusedBookPath(p.join(dir.path,'$name-完整评论分卷'));
    final n=await LongReviewExport.export(s,reader,Directory(target),onProgress:_progress);
    final saved='已导出 $n 卷及清单至 文件 App / 评论资料库：${p.basename(target)}';
    final report=jsonDecode(await File(p.join(target,'manifest.json')).readAsString()) as Map;
    if(report['outsideCatalogRows'] != 0) {
      _message='$saved；仍有目录外评论未写入，保留临时数据，请另存 JSONL 或 SQLite';
      return;
    }
    await _finishBook(s,book,saved);
    try { await EpubSourceSnapshot.discardForFile(path); }
    catch (_) { _message+='；原文快照清理未完成'; }
  }
  Future<String?> _pickSource() async {
    final current=_sourcePath;
    if(current!=null&&await FileSystemEntity.type(current,followLinks:false)==FileSystemEntityType.file)return current;
    final selected=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
    return selected?.files.single.path;
  }
  Future<Map<String,List<List<int>>>> _pickImages() async {
    if(!await _confirm('添加本地评论图片？','可选：JSON 文件，version=1，images 为数组；每项包含完整 Review JSON（review）和 base64 编码的 PNG/JPEG（data）。只为本轮新增评论添加，原评论不会覆盖。取消即仅合并文字。'))return const {};
    final selected=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json'],withData:false);
    final path=selected?.files.single.path;
    if(path==null)return const {};
    final file=File(path);
    if(await file.length()>28*1024*1024)throw StateError('图片资料超过28MiB');
    final value=jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    if(value['version']!=1||value['images'] is! List)throw StateError('图片资料格式不正确');
    final result=<String,List<List<int>>>{};
    var size=0;
    for(final raw in value['images'] as List){
      final item=raw as Map;
      final row=Review.fromJson(Map<String,dynamic>.from(item['review'] as Map));
      if(row.bookId!=_id())throw StateError('图片书籍身份不一致');
      final bytes=base64Decode(item['data'] as String);
      size+=bytes.length;
      if(size>IncrementalReviewEpub.maxAddedImageBytes||bytes.length>5*1024*1024)throw StateError('图片资料超限');
      result.putIfAbsent(IncrementalReviewEpub.imageIdentity(row),()=>[]).add(bytes);
    }
    return result;
  }
  Future<void> _incremental(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('大容量 EPUB 增量合并','仅处理有权使用的本地评论。选择原 EPUB 或 RC17 增量副本；如无对应快照，再选择最初带有效快照的原 EPUB。保留图片及其他资源，修改段落的气泡显示实际文字计数。不联网、不覆盖、不自动删除原快照。'))return;
    final path=await _pickSource();
    if(path==null || !mounted)return;
    EpubSnapshotReader reader;
    try { reader=await EpubSourceSnapshot.open(_baselinePath??path); }
    catch (_) {
      if(!mounted || !await _confirm('选择原始快照文件','请选择这本书最初带有效正文快照的 EPUB。不会猜测其他书籍的正文。'))return;
      final original=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
      final originalPath=original?.files.single.path;
      if(originalPath==null)return;
      reader=await EpubSourceSnapshot.open(originalPath);
      _baselinePath=originalPath;
    }
    if(reader.book.bookId!=book)throw StateError('书籍 ID 不一致');
    _baselinePath??=path;
    final dir=await _output(),name=safeBookFileName(reader.book.title,book);
    final target=await unusedBookPath(p.join(dir.path,'$name-增量合并.epub'));
    if(!mounted)return;
    final images=await _pickImages();
    if(!mounted)return;
    setState((){_merging=true;_cancelMerge=false;});
    try {
      final report=await ref.read(downloadProvider.notifier).runIncrementalTask(reader.book,reader.options,(status)=>
        IncrementalReviewEpub.merge(s,reader,File(path),File(target),
          onProgress:(v){status(v);_progress(v);},cancelled:()=>_cancelMerge,imageAttachments:images));
      _sourcePath=target;
      final saved='已保存 ${p.basename(target)}；保留 ${report.original} 条，新增 ${report.added} 条，重复 ${report.duplicates} 条';
      if(!report.allCovered){
        _message='$saved；未定位 ${report.unlocated} 条，目录外 ${report.outside} 条，同身份内容冲突 ${report.conflicts} 条，保留临时评论';
      }else if(mounted && await _confirm('清理本书临时评论？','$saved。是否清理临时评论工作区？原 EPUB 和快照不删除。')){
        await _finishBook(s,book,saved);
      }else{_message='$saved；临时数据保留';}
    }finally{
      if(mounted)setState(()=>_merging=false);
    }
  }
  Future<void> _onlineIncremental(LongReviewStore unused) async {
    final bookId=_id();
    if(ref.read(downloadProvider).isDownloading)throw StateError('已有下载任务');
    if(!await _confirm('在线大容量段评补评','仅对有权使用的七猫书籍进行本轮补评。每轮最多100章、1000次网络请求、30分钟；保留现有评论及图片，只生成全书新副本。'))return;
    if(!mounted)return;
    if(!await ref.read(reviewConsentProvider.future))throw StateError('请先在设置开启评论访问授权');
    if(!mounted)return;
    final path=await _pickSource();
    if(path==null || !mounted)return;
    EpubSnapshotReader reader;
    try{reader=await EpubSourceSnapshot.open(_baselinePath??path);}
    catch(_){
      if(!mounted||!await _confirm('选择原始正文快照','选择最初带有效正文快照的原 EPUB，不需要重复下载正文。'))return;
      final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
      final original=result?.files.single.path;
      if(original==null)return;
      reader=await EpubSourceSnapshot.open(original);
      _baselinePath=original;
    }
    if(reader.book.bookId!=bookId)throw StateError('书籍 ID 不一致');
    _baselinePath??=path;
    final total=reader.book.catalog.length;
    var first=1,last=total<20?total:20;
    if(!mounted)return;
    final range=await showDialog<(int,int)>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('本轮在线补评范围'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('全书 $total 章，最多选择连续100章'),
        TextFormField(initialValue:'$first',keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'起始章'),onChanged:(v)=>first=int.tryParse(v)??0),
        TextFormField(initialValue:'$last',keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'结束章'),onChanged:(v)=>last=int.tryParse(v)??0),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,(first,last)),child:const Text('开始本轮'))]));
    if(range==null || !mounted)return;
    final (start,end)=range;
    if(start<1||end<start||end>total||end-start+1>100)throw StateError('章节范围无效');
    final snapshot=await reader.readRange(start,end);
    final defaults=await DownloadSettings.load();
    final old=await IncrementalReviewEpub.existingScope(reader,File(path),start,end);
    final options=DownloadEpubOptions.fromJson({...reader.options.toJson(),
      'bookReviews':false,'paragraphReviews':true,'paragraphReviewLimit':defaults.paragraphReviewLimit,'sort':defaults.sort.name},
      allowWithoutReviews:true,authorizedOnlineReviews:true,collectionPlan:ParagraphCollectionPlan(
        // For an offline merged copy the provenance of sorting is unknown.
        preserved: reader.options.sort==defaults.sort &&
          (await sha256.bind(File(path).openRead()).first).toString()==reader.epubDigest ? old : const []));
    final dir=await bookDownloadDirectory(epub:true);
    final target=await unusedBookPath(p.join(dir.path,'${safeBookFileName(reader.book.title,bookId)}-大容量补评.epub'));
    if(!mounted)return;
    final collector=ref.read(qimaoCollectorProvider);
    final notifier=ref.read(downloadProvider.notifier);
    setState((){_merging=true;_cancelMerge=false;});
    final record=<String,dynamic>{'title':reader.book.title,'author':reader.book.author,'bookId':bookId,'format':'epub',
      'path':target,'requestedChapters':total,'startedAt':DateTime.now().toUtc().toIso8601String(),'status':'进行中','progress':0.0,
      'rc17Incremental':true,'collectionFirst':start,'collectionLast':end};
    String? recordId;
    try{
      final id=await DownloadHistory.begin(record);
      recordId=id;
      await notifier.runIncrementalTask(reader.book,options,(status) async{
        final temp=await (await getApplicationSupportDirectory()).createTemp('.rc17-online-');
        LongReviewStore? local;
        var committed=false;
        try{
          local=await openTemporaryReviewStore(p.join(temp.path,'round.sqlite'));
          final collected=await collector.collect(snapshot.book,snapshot.chapters,options,(v){status(v);_progress(v);});
          await local.add(collected.reviews.where((r)=>r.type==ReviewType.paragraph));
          final recovery=File(p.join(temp.path,'round.jsonl'));
          await local.exportJsonl(bookId,recovery);
          if(_cancelMerge)throw StateError('已取消本轮；已采集数据保留至临时恢复区');
          final report=await IncrementalReviewEpub.merge(local,reader,File(path),File(target),
            onProgress:(v){status(v);_progress(v);},cancelled:()=>_cancelMerge);
          final metrics=<String,Object?>{...?notifier.readMetrics?.call(),'rc17OriginalRows':report.original,'rc17AddedRows':report.added,
            'rc17Duplicates':report.duplicates,'rc17Unlocated':report.unlocated,'rc17Outside':report.outside,'rc17Conflicts':report.conflicts,
            'outputEpubSha256':(await sha256.bind(File(target).openRead()).first).toString()};
          // Collector chapter metrics refer only to the requested range.
          metrics.remove('paragraphCoverageV1');
          metrics['rc17ScopeCoverage']=notifier.readMetrics?.call()['paragraphCoverageV1'];
          await DownloadHistory.update(id,{...record,'metrics':metrics,'status':'部分完成','completedChapters':total,
            'progress':1.0,'bytes':report.bytes,'outputModified':await DownloadHistory.outputModified(target),
            'finishedAt':DateTime.now().toUtc().toIso8601String(),'reviewFinalized':false});
          committed=report.allCovered;
          _sourcePath=target;
          _progress('全书新副本已保存：新增 ${report.added} 条，未定位 ${report.unlocated} 条，冲突 ${report.conflicts} 条；原 EPUB 保留。');
        }finally{
          try{await local?.close();}
          finally{if(committed)await temp.delete(recursive:true);}
        }
      });
    }catch(_){
      if(recordId!=null)await DownloadHistory.update(recordId,{...record,'status':'失败','message':'原 EPUB 未覆盖；如已产生副本请在文件 App 核查'});
      rethrow;
    }finally{if(mounted)setState(()=>_merging=false);}
  }

  Future<void> _recoverRounds(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('恢复中断的本轮评论','将24小时内已写入的本书临时评论合并进本地处理区，不联网。恢复后可使用大容量 EPUB 增量合并。'))return;
    if(!mounted||ref.read(downloadProvider).isDownloading)throw StateError('请先结束当前下载任务');
    final root=await getApplicationSupportDirectory();
    var recovered=0,rounds=0;
    await for(final entry in root.list(followLinks:false)){
      if(entry is! Directory||!p.basename(entry.path).startsWith('.rc17-online-'))continue;
      if((await entry.stat()).modified.isBefore(DateTime.now().subtract(const Duration(hours:24))))continue;
      final jsonl=File(p.join(entry.path,'round.jsonl'));
      if(await FileSystemEntity.type(jsonl.path,followLinks:false)!=FileSystemEntityType.file)continue;
      // Verify every row before importing; a different book is not touched.
      var count=0,valid=true;
      await for(final line in LongReviewStore.lines(jsonl)){
        final row=Review.fromJson(jsonDecode(line) as Map<String,dynamic>);
        if(row.bookId!=book){valid=false;break;}
        count++;
      }
      if(!valid||count==0)continue;
      recovered+=await s.importJsonl(jsonl,book);
      rounds++;
      await entry.delete(recursive:true);
    }
    _books=await s.books();
    _message='已恢复 $rounds 轮，新增 $recovered 条至临时处理区。请手动合并至 EPUB。';
  }
  Future<void> _finishBook(LongReviewStore s,String book,String saved) async {
    _rows=[];_next=null;_count=0;
    try {
      await s.deleteBook(book);
      await s.compact();
      _books=await s.books();
      _message='$saved；本书临时评论已清理';
    } catch (_) { _message='$saved；临时评论清理未完成'; }
  }
  Future<void> _delete(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('清理本书临时评论？','删除此工作区本书尚未导出的评论，不删除已导出的文件或其他书籍。'))return;
    await _finishBook(s,book,'本书处理已结束');
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('评论临时处理区')),
    body:Column(children:[
      Flexible(flex: 2,child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        TextField(controller:_book,enabled:!_busy,decoration:const InputDecoration(labelText:'书籍 ID'),onChanged:(_){_sourcePath=null;_baselinePath=null;}),
        if(_sourcePath!=null) ListTile(contentPadding:EdgeInsets.zero,title:Text('当前增量源：${p.basename(_sourcePath!)}'),
          trailing:TextButton(onPressed:_busy?null:()=>setState((){_sourcePath=null;_baselinePath=null;}),child:const Text('重新选择'))),
        const SizedBox(height:8),
        TextField(controller:_chapter,enabled:!_busy,decoration:const InputDecoration(labelText:'章节 ID（留空查看全书）')),
        if(_books.isNotEmpty) SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,children:[
          for(final book in _books) Padding(padding:const EdgeInsets.only(right:6),child:ActionChip(label:Text(book),onPressed:_busy?null:(){_book.text=book;_sourcePath=null;_baselinePath=null;_run((s)=>_load(s));})),
        ])),
        Wrap(spacing:8,runSpacing:6,children:[
          FilledButton(onPressed:_busy?null:()=>_run((s)=>_load(s)),child:const Text('查询')),
          OutlinedButton(onPressed:_busy || _next==null?null:()=>_run((s)=>_load(s,more:true)),child:const Text('下一页')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_import),child:const Text('导入 JSONL')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_jsonl),child:const Text('导出 JSONL')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_backup),child:const Text('导出 SQLite')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_epub),child:const Text('完整评论分卷 EPUB')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_incremental),child:const Text('大容量 EPUB 增量合并')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_recoverRounds),child:const Text('恢复中断评论')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_onlineIncremental),child:const Text('在线大容量补评')),
          if(_merging) TextButton(onPressed:_cancelMerge?null:(){setState(()=>_cancelMerge=true);ref.read(qimaoCollectorProvider).pause();},child:const Text('取消合并')),
          TextButton(onPressed:_busy?null:()=>_run(_delete),child:const Text('清理本书临时数据')),
        ]),
        if(_busy)const LinearProgressIndicator(),
        Text(_message,maxLines:4,overflow:TextOverflow.ellipsis),
      ])))),
      Expanded(flex: 3,child:ListView.builder(itemCount:_rows.length,itemBuilder:(context,i){
        final row=_rows[i];
        return ListTile(title:Text(row.nickname??'匿名'),subtitle:Text(
          [if(row.chapterId!=null)'章节 ${row.chapterId!}',if(row.rating!=null)row.evaluationLabel,
            row.isRatingOnly?'仅评分（无文字正文）':row.body??''].join('\n'),maxLines:6,overflow:TextOverflow.ellipsis));
      })),
    ]));
}
