import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../enhanced/reviews/long_review_platform.dart';
import '../../enhanced/reviews/long_review_store.dart';
import '../../enhanced/reviews/review.dart';
import '../../enhanced/reviews/long_review_epub.dart';
import '../../enhanced/reviews/incremental_review_epub.dart';
import '../../core/ios_book_transfer.dart';
import '../../enhanced/download/epub_source_snapshot.dart';
import '../../enhanced/download/download_paths.dart';

class LongReviewArchiveScreen extends StatefulWidget {
  const LongReviewArchiveScreen({super.key});
  @override
  State<LongReviewArchiveScreen> createState()=>_LongReviewArchiveScreenState();
}
class _LongReviewArchiveScreenState extends State<LongReviewArchiveScreen> {
  final _book=TextEditingController(),_chapter=TextEditingController();
  List<Review> _rows=[];
  List<String> _books=[];
  String? _loadedBook,_loadedChapter;
  int? _next;
  int _count=0;
  bool _busy=false, _cancelMerge=false, _merging=false;
  String _message='临时处理区：导出成功后清理对应数据；不会长期收藏评论。';
  @override
  void initState(){super.initState(); _run((s) async { _books=await s.books(); });}
  @override
  void dispose(){_book.dispose();_chapter.dispose();super.dispose();}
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
  Future<void> _incremental(LongReviewStore s) async {
    final book=_id();
    if(!await _confirm('大容量 EPUB 增量合并','仅处理有权使用的本地评论。选择原 EPUB 或 RC17 增量副本；如无对应快照，再选择最初带有效快照的原 EPUB。保留图片及其他资源，修改段落的气泡显示实际文字计数。不联网、不覆盖、不自动删除原快照。'))return;
    final selected=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
    final path=selected?.files.single.path;
    if(path==null || !mounted)return;
    EpubSnapshotReader reader;
    try { reader=await EpubSourceSnapshot.open(path); }
    catch (_) {
      if(!mounted || !await _confirm('选择原始快照文件','请选择这本书最初带有效正文快照的 EPUB。不会猜测其他书籍的正文。'))return;
      final original=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['epub'],withData:false);
      final originalPath=original?.files.single.path;
      if(originalPath==null)return;
      reader=await EpubSourceSnapshot.open(originalPath);
    }
    if(reader.book.bookId!=book)throw StateError('书籍 ID 不一致');
    final dir=await _output(),name=safeBookFileName(reader.book.title,book);
    final target=await unusedBookPath(p.join(dir.path,'$name-增量合并.epub'));
    if(!mounted)return;
    setState((){_merging=true;_cancelMerge=false;});
    try {
      await IosBookTransfer.begin();
      final report=await IncrementalReviewEpub.merge(s,reader,File(path),File(target),
        onProgress:_progress,cancelled:()=>_cancelMerge);
      final saved='已保存 ${p.basename(target)}；保留 ${report.original} 条，新增 ${report.added} 条，重复 ${report.duplicates} 条';
      if(!report.allCovered){
        _message='$saved；未定位 ${report.unlocated} 条，目录外 ${report.outside} 条，保留临时评论';
      }else if(mounted && await _confirm('清理本书临时评论？','$saved。是否清理临时评论工作区？原 EPUB 和快照不删除。')){
        await _finishBook(s,book,saved);
      }else{_message='$saved；临时数据保留';}
    }finally{
      try{await IosBookTransfer.end();}
      finally{if(mounted)setState(()=>_merging=false);}
    }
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
        TextField(controller:_book,enabled:!_busy,decoration:const InputDecoration(labelText:'书籍 ID')),
        const SizedBox(height:8),
        TextField(controller:_chapter,enabled:!_busy,decoration:const InputDecoration(labelText:'章节 ID（留空查看全书）')),
        if(_books.isNotEmpty) SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,children:[
          for(final book in _books) Padding(padding:const EdgeInsets.only(right:6),child:ActionChip(label:Text(book),onPressed:_busy?null:(){_book.text=book;_run((s)=>_load(s));})),
        ])),
        Wrap(spacing:8,runSpacing:6,children:[
          FilledButton(onPressed:_busy?null:()=>_run((s)=>_load(s)),child:const Text('查询')),
          OutlinedButton(onPressed:_busy || _next==null?null:()=>_run((s)=>_load(s,more:true)),child:const Text('下一页')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_import),child:const Text('导入 JSONL')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_jsonl),child:const Text('导出 JSONL')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_backup),child:const Text('导出 SQLite')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_epub),child:const Text('完整评论分卷 EPUB')),
          OutlinedButton(onPressed:_busy?null:()=>_run(_incremental),child:const Text('大容量 EPUB 增量合并')),
          if(_merging) TextButton(onPressed:_cancelMerge?null:()=>setState(()=>_cancelMerge=true),child:const Text('取消合并')),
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
