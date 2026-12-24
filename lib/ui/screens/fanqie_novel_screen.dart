// Online-only Fanqie UI; temporary data exists only during a confirmed download.
import 'dart:io';
import 'dart:isolate';
import '../widgets/publication_activity.dart';
import 'dart:typed_data';
import '../../enhanced/download/staged_epub.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../../enhanced/download/fanqie_novel_bundle.dart';
import '../../enhanced/download/fanqie_service_client.dart';
import '../../models/book.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_paths.dart';
import '../../enhanced/download/download_history.dart';
import '../../enhanced/txt_exporter.dart';
import 'book_review_preview_screen.dart';
import '../../enhanced/reviews/review.dart';

Future<FanqieNovelBundle> _attachReviews(FanqieNovelBundle bundle, String input) =>
    Isolate.run(() => bundle.withReviewFile(input), debugName:'maofan-import-reviews');

class FanqieNovelScreen extends StatefulWidget {
  const FanqieNovelScreen({super.key});
  @override
  State<FanqieNovelScreen> createState() => _FanqieNovelScreenState();
}
class _FanqieNovelScreenState extends State<FanqieNovelScreen> {
  final _search = TextEditingController(), _first = TextEditingController(text: '1'), _last = TextEditingController();
  final _public = FanqieServiceClient.publicMetadata();
  FanqieServiceClient? _service;
  List<SearchResultBook> _onlineResults = [];
  Book? _onlineBook;
  String _status = '';
  bool _busy = false;
  @override
  void dispose() {
    _search.dispose(); _first.dispose(); _last.dispose(); super.dispose();
  }
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _status = ''; });
    try { await action(); }
    catch (_) {
      if (mounted) setState(() => _status = '在线请求或导出未完成。请检查网络、来源可用性及章节范围；不会使用本地资料替代。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _connect() async {
    final address = TextEditingController(), token = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('连接自有番茄只读服务'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('兼容 fysh1010/mcp-server-fanqie 公开 HTTP 契约。电脑本机或自有受保护 HTTPS 服务；仅访问有权保存的内容。令牌仅本次会话使用。'),
          TextField(controller: address, decoration: const InputDecoration(labelText: '服务根地址')),
          TextField(controller: token, obscureText: true, decoration: const InputDecoration(labelText: '服务访问令牌')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('连接'))],
      ));
      if (confirmed != true || !mounted) return;
      final service = FanqieServiceClient.connect(address.text, token.text);
      final health = await service.read('/health', {});
      if (health['status'] != 'ok' || health['mode'] != 'direct_website') throw const FormatException('不兼容的服务');
      if (!mounted) return;
      setState(() {
        _service = service;
        _status = '已连接自有服务。仅支持官网可见正文与书评。';
      });
    } finally { address.dispose(); token.dispose(); }
  }

  Future<void> _searchOnline() async {
    final service = _service ?? _public;
    final keyword = _search.text.trim();
    if (keyword.isEmpty) {
      setState(() => _status = '请输入书名或 ID');
      return;
    }
    FocusScope.of(context).unfocus();
    if (RegExp(r'^[0-9]{1,30}$').hasMatch(keyword)) {
      await _openOnline(keyword);
      return;
    }
    final results = await service.search(keyword);
    if (!mounted) return;
    setState(() { _onlineResults = results; _onlineBook = null; _status = '返回 ${results.length} 条搜索结果（首屏，不代表全站范围）'; });
  }

  Future<void> _openOnline(String id) async {
    final book = await (_service ?? _public).detail(id);
    if (!mounted) return;
    setState(() {
      _onlineBook = book; _onlineResults = [];
      _first.text = '1';
      _last.text = '${book.catalog.length > FanqieServiceClient.maxChapters ? FanqieServiceClient.maxChapters : book.catalog.length}';
      _status = '目录 ${book.catalog.length} 章；每次最多 60 章，仅官网可见范围。';
    });
  }

  Future<void> _batchImport() async {
    var input='';
    final raw=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('番茄批量导入'),
        content:TextField(onChanged:(value)=>input=value,maxLines:6,maxLength:1200,decoration:const InputDecoration(labelText:'小说 ID（每行一个）',hintText:'仅支持数字 ID，最多30本')),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,input),child:const Text('获取信息'))]));
    if(!mounted||raw==null)return;
    final ids=raw.split(RegExp(r'[\s,，;；]+')).where((s)=>s.isNotEmpty).toSet().toList();
    if(ids.isEmpty||ids.length>30||ids.any((id)=>!RegExp(r'^[0-9]{1,30}$').hasMatch(id))){
      setState(()=>_status='请输入1–30个有效番茄小说ID');return;
    }
    final books=<Book>[];
    for(final id in ids){
      if(!mounted)return;
      setState(()=>_status='正在获取 ${books.length+1}/${ids.length} 本资料');
      books.add(await (_service??_public).detail(id));
    }
    if(!mounted)return;
    final selection=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('已获取 ${books.length} 本小说'),
      content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('可选择单本查看，或确认仅下载有权保存的官网可见正文；每本前60章（不足60章则全部），来源拒绝即停止。'),
        for(final b in books)ListTile(title:Text(b.title),subtitle:Text('${b.author} · ${b.catalog.length} 章'),onTap:()=>Navigator.pop(ctx,b.bookId)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('取消')),
        if(_service!=null)FilledButton(onPressed:()=>Navigator.pop(ctx,'batch'),child:const Text('确认批量 EPUB'))]));
    if(!mounted||selection==null)return;
    if(selection!='batch'){await _openOnline(selection);return;}
    final service=_service;
    if(service==null)return;
    final settings=await DownloadSettings.load();
    for(final book in books){
      if(!mounted)return;
      final last=book.catalog.length>FanqieServiceClient.maxChapters?FanqieServiceClient.maxChapters:book.catalog.length;
      if(last==0)throw StateError('无可用章节');
      final bundle=await service.download(book,1,last,reviewLimit:settings.bookReviews?settings.bookReviewLimit:0,
        onStatus:(s){if(mounted)setState(()=>_status='${book.title} · $s');});
      if(!mounted)return;
      final confirmed = await _export(bundle,true, settings);
      if (!confirmed || !bundle.bookReviewsComplete) {
        if (mounted) setState(() => _status = '$_status 批量任务已停止，请在任务管理检查本书。');
        return;
      }
    }
    if(mounted)setState(()=>_status='批量导出已完成，文件见书籍设置 → 任务管理');
  }

  Future<void> _previewBookReviews() async {
    final service = _service;
    final book = _onlineBook;
    if (service == null || book == null) return;
    final settings = await DownloadSettings.load();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('预览书评'),
      content: Text('最多接受 ${settings.bookReviewLimit} 条评价，文字与仅评分共用上限。最多请求 10 页，不下载正文或保存评论。仅访问你有权读取的数据。'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('预览'))],
    ));
    if (confirmed != true || !mounted) return;
    final report = await service.previewBookReviews(book.bookId, settings.bookReviewLimit);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) =>
      BookReviewPreviewScreen(title: book.title, source: '番茄', status: report.statusLabel,
        rows: report.rows.map(Review.fromJson).toList(growable: false),
        received: report.received, target: report.requested, pages: report.pages,
        rejected: report.rejected, duplicates: report.duplicates, reportedTotal: report.reportedTotal)));
    if (mounted) setState(() => _status = '书评预览已接受 ${report.rows.length} 条 · ${report.statusLabel}');
  }

  Future<void> _downloadOnline(bool epub, {bool attachReviews = false}) async {
    final service = _service;
    if (service == null) {
      setState(() => _status = '实时搜索不需要服务；下载正文与书评需要可用的自有只读服务。');
      return;
    }
    final book = _onlineBook!;
    final first = int.tryParse(_first.text) ?? 0, last = int.tryParse(_last.text) ?? 0;
    if (first < 1 || last < first || last > book.catalog.length ||
        last - first + 1 > FanqieServiceClient.maxChapters) {
      throw const FormatException('请填写有效章节范围，每次最多 60 章');
    }
    final settings = await DownloadSettings.load();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(epub ? '确认导出 EPUB' : '确认导出 TXT'),
      content: Text([
        '《${book.title}》第 $first–$last 章',
        '仅获取有权保存的官网可见正文，可能与 App 全文不同。权限错误或限流时停止。',
        if (!epub) 'TXT 仅包含正文。',
        if (epub) settings.bookReviews
            ? '书评上限 ${settings.bookReviewLimit} 条，含纯评分。' : '书评已关闭。',
        if (epub) !settings.paragraphReviews ? '段评已关闭。' : attachReviews
            ? '段评每段最多 ${settings.paragraphReviewLimit} 条，须匹配所选章节的完整原文。'
            : '当前服务不提供段评。可返回选择附加评论资料。',
        if (attachReviews) '仅选择已获授权的同书 JSON，不执行外部脚本。',
      ].join('\n\n')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认'))],
    ));
    if (confirmed != true || !mounted) return;
    String? reviewInput;
    if (attachReviews) {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: ['json'], withData: false);
      if (picked == null || !mounted) return;
      final item = picked.files.single;
      final path = item.path;
      if (path == null || item.size > FanqieNovelBundle.maxBytes ||
          await File(path).length() > FanqieNovelBundle.maxBytes) {
        throw const FormatException('评论资料过大或不可读取');
      }
      reviewInput = await File(path).readAsString();
    }
    var bundle = await service.download(book, first, last,
      reviewLimit: epub && settings.bookReviews ? settings.bookReviewLimit : 0,
      onStatus: (status) { if (mounted) setState(() => _status = status); });
    if (!mounted) return;
    if (reviewInput != null) {
      if (mounted) setState(() => _status = '正在核对评论资料和配图');
      bundle = await _attachReviews(bundle, reviewInput);
    }
    await _export(bundle, epub, settings);
  }

  Future<bool> _export(FanqieNovelBundle bundle, bool epub, DownloadEpubOptions settings) async {
    const first = 1;
    final last = bundle.book.catalog.length;
    final book = bundle.selectBook(first, last);
    final dir = await bookDownloadDirectory(epub: epub);
    // Best-effort reclaim on a subsequent export after a terminated process.
    // Current task staging is not created yet; final books are excluded.
    try { if (!epub) await purgeFanqieExportStaging(dir); } catch (_) {
      if (mounted) setState(() => _status = '旧临时文件清理未完成；本次仍可导出。');
    }
    final ext = epub ? 'epub' : 'txt';
    final path = await unusedBookPath(p.join(dir.path, '番茄-${safeBookFileName(book.title, book.bookId)}.$ext'));
    final record = <String, dynamic>{'source': 'fanqie', 'bookId': book.bookId, 'title': book.title, 'author': book.author,
      'format': epub ? 'epub' : 'singleTxt', 'path': path, 'requestedChapters': book.catalog.length,
      if (epub) 'fanqieCatalog': FanqieNovelBundle.historyCatalog(book),
      if (epub) 'wordsNum': book.wordsNum,
      'status': '进行中', 'progress': 0.0, 'startedAt': DateTime.now().toUtc().toIso8601String()};
    final id = await DownloadHistory.begin(record);
    final stage = StagedPublication(dir, fanqie: true, txt: !epub);
    try {
      if (mounted) setState(() => _status = epub ? '正在生成 EPUB' : '正在生成 TXT');
      final result = epub ? await stage.render(bundle.renderEpub(settings, first, last),
          onStatus: (value) { if (mounted) setState(() => _status = value); }) : null;
      final txt = epub ? null : TxtExporter().merged(book, bundle.chapters);
      if (txt != null) stage.writeBytes(txt is Uint8List ? txt : Uint8List.fromList(txt));
      final warnings = result?.warnings ?? const <String>[];
      if (mounted) setState(() => _status = '正在保存并核验文件');
      await stage.commit(path, onPrepared: (digest) async {
        // Persist commit intent first. After a crash only an exact final file
        // can complete this history record; a missing file stays unconfirmed.
        await DownloadHistory.update(id, {...record, 'status': '待确认文件',
          'outputCommitVersion': 1, 'preparedStatus': warnings.isEmpty ? '完成' : '部分完成',
          'message': '番茄资料导出', 'progress': 0.95, 'completedChapters': book.catalog.length,
          if (result != null) 'metrics': {...bundle.reviewMetrics, ...result.bookWriteMetrics,
            'writtenParagraph': result.paragraphReviewCount,
            'writtenParagraphChapters': result.paragraphChapterCount,
            'bodyChapters': book.catalog.length, 'totalChapters': book.catalog.length,
            'outputEpubSha256': digest},
          'warnings': warnings, 'reviewFinalized': true,
          'bytes': result?.length ?? txt!.length, 'outputSha256': digest,
        });
      });
      if (!await DownloadHistory.recoverPreparedOutput(id)) {
        throw StateError('已保存文件尚未确认');
      }
      final description = result == null ? 'TXT 正文' :
        '实际写入书评 ${result.bookReviewCount} 条（纯评分 ${result.bookRatingOnlyCount ?? '未知'} 条）'
        ' · 段评 ${result.paragraphReviewCount} 条 · 评论图片 ${(result.bookImageCount ?? 0) + (result.paragraphImageCount ?? 0)} 张';
      final detail = warnings.isEmpty ? '' : ' 部分完成。 ${warnings.first} 详情见任务管理。';
      if (mounted) setState(() => _status = '已核验并保存 ${p.basename(path)}，$description。$detail');
      return true;
    } catch (_) {
      if (stage.saved) {
        if (mounted) setState(() => _status = '文件已保存：${p.basename(path)}；历史尚未确认，请在任务管理核验已保存文件。');
        return false;
      } else {
        await DownloadHistory.update(id, {...record, 'status': '失败', 'message': '在线下载导出失败'});
        rethrow;
      }
    } finally {
      await stage.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('番茄小说', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:8),
      const Text('搜索小说，使用书籍设置中的默认配置下载。'),
      const SizedBox(height: 20),
      TextField(key:const ValueKey('fanqie-search-box'),controller: _search, enabled: !_busy, textInputAction: TextInputAction.search,
        onSubmitted: (_) => _run(_searchOnline),
        decoration: InputDecoration(hintText: '在线搜索番茄小说（书名或 ID）', prefixIcon: const Icon(Icons.search),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 56),
          suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 56),
          suffixIcon: IconButton(tooltip: '在线搜索', onPressed: _busy ? null : () => _run(_searchOnline), icon: const Icon(Icons.arrow_forward)))),
      const SizedBox(height:12),
      Material(color:Colors.transparent,child:InkWell(borderRadius:BorderRadius.circular(20),onTap:_busy?null:()=>_run(_batchImport),child:InputDecorator(
        key:const ValueKey('fanqie-batch-box'),decoration:const InputDecoration(contentPadding:EdgeInsets.symmetric(horizontal:16,vertical:16),prefixIcon:Icon(Icons.playlist_add),suffixIcon:Icon(Icons.chevron_right),prefixIconConstraints:BoxConstraints(minWidth:48,minHeight:56),suffixIconConstraints:BoxConstraints(minWidth:48,minHeight:56)),child:Text('批量导入',style:Theme.of(context).textTheme.bodyLarge)))),
      if (!_busy && _status.isNotEmpty) ...[
        const SizedBox(height: 12),
        Semantics(liveRegion: true, child: Text(_status)),
      ],
    ]);
    final hasDetail = _onlineBook != null || _onlineResults.isNotEmpty;
    const empty=Card(child:Padding(padding:EdgeInsets.all(24),child:Center(child:Text('请输入小说ID以获取信息'))));
    final detail = Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_onlineBook != null) ...[
        Text(_onlineBook!.title, style: Theme.of(context).textTheme.titleLarge),
        Text('${_onlineBook!.author} · ${_onlineBook!.catalog.length} 章'),
        TextField(controller: _first, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '起始章')),
        TextField(controller: _last, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '结束章（最多 60 章）')),
        if (_service == null) ...[
          OutlinedButton.icon(onPressed: _busy ? null : () => _run(_connect),
            icon: const Icon(Icons.link), label: const Text('连接下载服务')),
          const Text('正文与书评下载需要连接自有服务。'),
        ],
        if (_service != null) OutlinedButton.icon(onPressed: _busy ? null : () => _run(_previewBookReviews),
          icon: const Icon(Icons.chat_bubble_outline), label: const Text('预览书评')),
        FilledButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(true)), child: const Text('下载并导出 EPUB')),
        if (_service != null) TextButton.icon(onPressed: _busy ? null : () => _run(() => _downloadOnline(true, attachReviews: true)),
          icon: const Icon(Icons.add_comment_outlined), label: const Text('附加已授权评论资料')),
        OutlinedButton(onPressed: _busy ? null : () => _run(() => _downloadOnline(false)), child: const Text('下载并导出 TXT')),
      ] else if (_onlineResults.isNotEmpty) ...[
        for (final item in _onlineResults) ListTile(title: Text(item.title), subtitle: Text(item.author),
          onTap: _busy ? null : () => _run(() => _openOnline(item.id))),
      ],
    ])));
    final content = LayoutBuilder(builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      if (constraints.maxWidth >= 840 && constraints.maxWidth >= 790 * scale && constraints.maxHeight >= 420) {
        return Padding(padding: const EdgeInsets.all(24), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SingleChildScrollView(child: header)), const SizedBox(width: 20),
          Expanded(flex: 2, child: hasDetail ? SingleChildScrollView(child: detail) : empty),
        ]));
      }
      final inset=((constraints.maxWidth-680)/2).clamp(16.0,double.infinity);
      return ListView(padding: EdgeInsets.symmetric(horizontal:inset,vertical:20),
        children: [header,const SizedBox(height:20),hasDetail?detail:empty]);
    });
    return Column(children:[
      Expanded(child: content),
      if (_busy) SafeArea(top:false, child: Padding(padding:const EdgeInsets.fromLTRB(16,4,16,12),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth:680), child: PublicationActivity(_status)))),
    ]);
  }
}
