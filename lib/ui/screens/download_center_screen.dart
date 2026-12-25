import '../../enhanced/download/file_digest.dart';
import '../../enhanced/download/staged_epub.dart';
import '../../core/ios_book_transfer.dart';
import '../../enhanced/download/epub_review_recovery.dart';
import '../../enhanced/download/fanqie_novel_bundle.dart';
import 'dart:io' show File, Platform, FileSystemEntity, FileSystemEntityType;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart' as p;
import '../../enhanced/download/download_history.dart';
import '../../providers/book_provider.dart';
import 'offline_task_panel.dart';
import 'review_diagnostics_screen.dart';
import 'diagnostic_export_button.dart';
import '../../enhanced/download/epub_source_snapshot.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_paths.dart';
import '../../enhanced/download/paragraph_coverage.dart';
import '../../enhanced/download/paragraph_collection_plan.dart';
import '../../enhanced/download/continuous_review_workspace.dart';
import 'paragraph_management_screen.dart';
import '../widgets/review_task_budget_dialog.dart';
import '../widgets/publication_activity.dart';
import '../widgets/paragraph_coverage_chart.dart';
import 'dart:convert';
import '../../providers/reader_tasks.dart';

Future<(FanqieNovelBundle, EpubReviewRecovery)> _readSupplement(
    String path, Map<String, dynamic> record, String json) =>
    FileEpub.verified(File(path), record['outputSha256'] as String,
        (data) => FanqieNovelBundle.supplementInput(history:record,source:data,input:json),
        background: true);

class DownloadCenterScreen extends ConsumerStatefulWidget {
  const DownloadCenterScreen({super.key});
  @override
  ConsumerState<DownloadCenterScreen> createState() => _DownloadCenterScreenState();
}

class _DownloadCenterScreenState extends ConsumerState<DownloadCenterScreen> {
  Future<List<Map<String, dynamic>>>? _history;
  final _selected = <String>{};
  bool _selecting = false;
  bool _busy = false;
  String? _localActivity;
  void _activity(String? value) {
    if (mounted && _localActivity != value) setState(() => _localActivity = value);
  }
  bool _wasDownloading = false;
  String _filter = 'all';
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filterHistory({String? query, String? filter}) {
    setState(() {
      if (query != null) _query = query.trim().toLowerCase();
      if (filter != null) _filter = filter;
      _visible = _pageSize;
      _selected.clear();
    });
  }

  bool _matchesHistory(Map<String, dynamic> row) {
    final exists = row['existingPath'] != null;
    final matches = switch (_filter) {
      'pending' => row['status'] == '待确认文件',
      'partial' => row['status'] == '部分完成',
      'exists' => exists && row['status'] != '待确认文件',
      'missing' => !exists && row['status'] != '待确认文件',
      _ => true,
    };
    return matches && ['title', 'author', 'bookId'].any((key) =>
        (row[key]?.toString() ?? '').toLowerCase().contains(_query));
  }
  static const _pageSize = 20;
  int _visible = _pageSize;

  Future<List<Map<String, dynamic>>> _load() => ref.read(downloadHistoryLoaderProvider)();

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _history = _load();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() { _history = kIsWeb ? null : _load(); });
  }

  void _notify(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String detail) async =>
    await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      scrollable: true, title: Text(title), content: Text(detail), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认')),
      ])) ?? false;

  Future<void> _remove(List<String> ids, {required bool fileOnly, bool both = false}) async {
    if (_busy || ids.isEmpty || ref.read(downloadProvider).isDownloading) return;
    final confirmed = await _confirm(both ? '同时删除文件与记录？' : fileOnly ? '删除下载文件？' : '删除历史记录？',
      both ? '永久删除所选文件与历史记录。文件校验或删除失败时保留该条记录。' : fileOnly ? '删除所选已校验的 EPUB / TXT 文件，保留历史记录。旧记录或已变化文件不会自动删除。' : '只删除所选历史记录，不会删除实际文件。');
    if (!mounted || !confirmed || _busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    var succeeded = 0;
    final errors = <String>[];
    for (final id in ids) {
      try {
        // A refused file deletion must not destroy its resumable workspace.
        if (both) {
          await DownloadHistory.deleteOutput(id);
          await ContinuousReviewWorkspace.discard(id);
          await DownloadHistory.removeRecord(id);
        } else if (fileOnly) {
          await DownloadHistory.deleteOutput(id);
        } else {
          await ContinuousReviewWorkspace.discard(id);
          await DownloadHistory.removeRecord(id);
        }
        succeeded++;
      } catch (e) { errors.add(e.toString()); }
    }
    if (!mounted) return;
    setState(() { _busy = false; _selecting = false; _selected.clear(); });
    _refresh();
    _notify('成功 $succeeded 项${errors.isEmpty ? "" : "；失败 ${errors.length} 项：${errors.first}"}');
  }

  Future<void> _export(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await DownloadHistory.verifiedPath(id);
      if (source == null) throw StateError('原文件不存在或已变化');
      final file = File(source);
      if (Platform.isIOS) {
        final exported = await IosBookTransfer.exportCopy(source);
        if (exported != null) {
          if (exported) _notify('已另存副本');
          return;
        }
      }
      final mobilePicker = Platform.isIOS || Platform.isAndroid;
      if (mobilePicker && await file.length() > 100 * 1024 * 1024) {
        _notify('文件超过 100 MiB，请在系统文件管理器中复制');
        return;
      }
      final bytes = mobilePicker ? await file.readAsBytes() : null;
      if (!mounted) return;
      final target = await FilePicker.platform.saveFile(dialogTitle: '另存电子书副本',
        fileName: p.basename(source), type: FileType.custom,
        allowedExtensions: [p.extension(source).substring(1)], bytes: bytes);
      if (target == null) return;
      if (!mobilePicker) {
        if (p.normalize(p.absolute(target)) == p.normalize(p.absolute(source))) {
          throw StateError('请选择不同的保存路径');
        }
        if (await FileSystemEntity.type(target, followLinks: false) != FileSystemEntityType.notFound) {
          throw StateError('目标文件已存在，请选择新文件名');
        }
        final copy = await File(target).create(exclusive: true);
        await file.openRead().pipe(copy.openWrite());
        if (await copy.length() != await file.length() ||
            await fileDigest(copy.path) != await fileDigest(file.path)) {
          throw StateError('副本核验失败');
        }
      }
      _notify('已另存副本');
    } catch (_) { _notify('另存未完成，请检查可用空间和目标文件名。原书已保留'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _open(String id) async {
    try {
      final path = await DownloadHistory.verifiedPath(id);
      if (path == null) { _notify('文件不存在或已变化'); _refresh(); return; }
      await OpenFile.open(path);
    } catch (e) { _notify('打开失败：$e'); }
  }

  Future<(int, int)?> _chooseSupplementRange(int total, {(int, int)? suggested, bool mergeWhole = false, bool scan = false}) async {
    var first = suggested?.$1 ?? 1, last = suggested?.$2 ?? (total < 100 ? total : 100);
    String? error;
    return showDialog<(int, int)>(context: context, builder: (dialogContext) =>
      StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        scrollable: true,
        title: Text(scan ? '扫描章节气泡' : mergeWhole ? '指定章节补评 · 全书副本' : '按章节范围补评并另存'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(scan ? '共 $total 章。本轮最多100章，仅核验气泡，不请求评论详情、不生成文件。' : mergeWhole ? '共 $total 章。仅采集选中范围（最多100章），输出完整小说新副本，不覆盖原 EPUB。'
            : '共 $total 章。选择连续范围，每个副本最多 100 章；不覆盖原 EPUB。'),
          if (suggested != null) const Text('已根据核验过的历史报告预填未完成范围。'),
          TextFormField(initialValue: '$first', keyboardType: TextInputType.number, textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: '起始章节（序号）'),
            onChanged: (v) => first = int.tryParse(v) ?? 0),
          TextFormField(initialValue: '$last', keyboardType: TextInputType.number, textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '结束章节（序号）'),
            onChanged: (v) => last = int.tryParse(v) ?? 0),
          if (error != null) Text(error!),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('取消')),
          FilledButton(onPressed: () {
            if (first < 1 || last < first || last > total || last - first + 1 > 100) {
              setDialogState(() => error = '请选择有效范围，每个副本最多 100 章');
              return;
            }
            Navigator.pop(dialogContext, (first, last));
          }, child: const Text('确认')),
        ],
      )));
  }

  Future<void> _supplementFanqie(Map<String,dynamic> record) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    final client=ref.read(fanqieContentProvider);
    if(client==null || record['fanqieCatalog']==null){
      _notify('缺少获准的番茄来源或原书章节身份，已保留原文件');
      return;
    }
    if(!await ref.read(reviewConsentProvider.future)){
      if(mounted)_notify('请在账号管理中确认评论访问权限');
      return;
    }
    if (!mounted || _busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    String? id;
    var pending = false;
    StagedPublication? stage;
    try {
      _activity('正在核验原书、评论和配图');
      final sourcePath = await DownloadHistory.verifiedPath(record['recordId'] as String);
      if (sourcePath == null || await File(sourcePath).length() > EpubReviewRecovery.maxFileBytes) {
        throw StateError('原书不可用或超限');
      }
      final settings = await DownloadSettings.load();
      final rawId=(record['bookId'] as String).replaceFirst(RegExp('^fanqie:'),'');
      final report=settings.bookReviews?await client.previewBookReviews(rawId,settings.bookReviewLimit,
        cancelled:()=>!mounted||ref.read(reviewConsentProvider).asData?.value!=true):null;
      final input=jsonEncode({'version':1,'reviews':report?.rows??[]});
      final (original, old) = await _readSupplement(sourcePath,record,input);
      if(!mounted||!await ref.read(reviewConsentProvider.future))return;
      var bundle=original.withSourceResult(report?.complete??false,warnings:report?.warnings??const []);
      if(settings.paragraphReviews && client.paragraphSource!=null){
        final details=await client.detail(rawId);
        final byId={for(final chapter in details.catalog)chapter.id:chapter.title};
        if(details.title!=original.book.title || details.author!=original.book.author ||
           original.book.catalog.any((c)=>byId[c.id]!=c.title)) {
          throw StateError('目录已更改');
        }
        bundle=bundle.withSourceNotes(await client.paragraphSource!(details.copyWith(catalog:original.book.catalog),original.chapters));
      }
      if(!mounted || !await ref.read(reviewConsentProvider.future))return;
      if (!settings.wantsReviews) {
        _notify('请先在书籍设置开启书评或段评');
        return;
      }
      final book = bundle.book;
      final dir = await bookDownloadDirectory(epub:true);
      stage = StagedPublication(dir, fanqie:true);
      _activity('正在合并番茄评论并生成副本');
      final result = await stage.render(bundle.renderEpub(settings,1,book.catalog.length,baseline:old),onStatus:_activity);
      _activity(null);
      final added = result.bookReviewCount + result.paragraphReviewCount - old.rows.length;
      final imageDelta = (result.bookImageCount ?? 0) + (result.paragraphImageCount ?? 0) - old.media.reviewCount;
      if (!mounted || ref.read(downloadProvider).isDownloading) return;
      if (added == 0 && imageDelta == 0) {
        _notify('没有可新增的评论或图片，请检查重复记录、内容冲突和收录上限');
        return;
      }
      if (!await _confirm('保存补评副本？', '保留原评论 ${old.rows.length} 条、配图 ${old.media.reviewCount} 张、正文插图 ${old.media.chapterCount} 张。新增评论 $added 条、配图 $imageDelta 张。已核验副本，未确认来源全量。')) return;
      if (!mounted || ref.read(downloadProvider).isDownloading) return;
      _activity('正在保存并核验补评副本');
      final path = await unusedBookPath(p.join(dir.path,'番茄-${safeBookFileName(book.title,book.bookId)}-补评.epub'));
      final history = <String,dynamic>{'source':'fanqie','bookId':book.bookId,'title':book.title,
        'author':book.author,'wordsNum':book.wordsNum,'format':'epub','path':path,
        'requestedChapters':book.catalog.length, 'fanqieCatalog':FanqieNovelBundle.historyCatalog(book),
        'startedAt':DateTime.now().toUtc().toIso8601String(),'status':'进行中','progress':0.0};
      final task = await DownloadHistory.begin(history);
      id = task;
      await stage.commit(path,onPrepared:(digest) async {
        await DownloadHistory.update(task,{...history,'status':'待确认文件','outputCommitVersion':1,
          'preparedStatus':'部分完成','completedChapters':book.catalog.length,
          'reviewFinalized':true,'outputSha256':digest,'bytes':result.length,
          'warnings':['已核验副本，未确认来源全量',...result.warnings],
          'metrics':{...result.bookWriteMetrics,'writtenParagraph':result.paragraphReviewCount,
            'writtenParagraphChapters':result.paragraphChapterCount,'outputEpubSha256':digest,
            'preservedReviewImages':old.media.reviewCount,'preservedChapterImages':old.media.chapterCount,
            'preservedReviewRows':old.rows.length}});
        pending = true;
      });
      if (!await DownloadHistory.recoverPreparedOutput(task)) throw StateError('待确认文件');
      _notify('番茄补评副本已核验，新增 $added 条评论、$imageDelta 张配图');
    } catch (_) {
      if (id != null && !pending) {
        try { await DownloadHistory.removeRecord(id); } catch (_) {}
      }
      _notify(pending ? '请在任务管理核验补评副本，原书已保留' :
          '未生成副本，请检查原书、同书资料、章节范围和图片。原书已保留');
    } finally {
      _activity(null);
      await stage?.dispose();
      if (mounted) { setState(() => _busy = false); _refresh(); }
    }
  }

  Future<void> _supplement(String id, {bool range = false, bool mergeWhole = false,
      ParagraphCollectionStrategy strategy = ParagraphCollectionStrategy.coverage}) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    if (!await _confirm('补充书评与段评？', '仅处理有权使用的本地书籍。沿用原排版与当前评论数量设置，保存新的 EPUB 副本，不覆盖原文件。启用连续采集时，全书补评会使用当前任务总额度，批次间不输出 EPUB。原有评论、配图和正文插图会按所选范围保留，降低上限不删除旧评论。缺少恢复标识的旧书只能确认后另存独立副本。')) return;
    if (!mounted || _busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    try {
      if (!await ref.read(reviewConsentProvider.future)) throw StateError('请先在设置开启评论访问授权');
      final path = await DownloadHistory.verifiedPath(id);
      if (path == null) throw StateError('原文件不存在或已变化');
      _activity('正在核验原书与正文快照');
      final reader = await EpubSourceSnapshot.open(path);
      final defaults = await DownloadSettings.load();
      final records = await DownloadHistory.list();
      final sourceRecord = records.where((r) => r['recordId'] == id).firstOrNull;
      final sourceMetrics = sourceRecord?['metrics'];
      _activity('正在核验原评论、配图与脚注');
      final recovered = await reader.readReviews();
      _activity(null);
      final independent = !recovered.supportsLosslessMerge;
      if (mergeWhole && independent) {
        throw StateError('原 EPUB 包含无法无损恢复的评论或插图，不能生成全书合并副本');
      }
      final prior = !independent && defaults.paragraphReviews && sourceMetrics is Map
        ? ParagraphCoverage.fromHistory(sourceMetrics, digest: reader.epubDigest,
            chapters: reader.book.catalog.length, limit: defaults.paragraphReviewLimit,
            sort: defaults.sort.name) : null;
      final scan = sourceRecord?['rc16Scan'];
      final scanned = !independent && scan is Map && scan['digest']==reader.epubDigest
        ? ParagraphCoverage.parse(scan['states'],expectedChapters:reader.book.catalog.length) : null;
      var first = 1, last = reader.book.catalog.length;
      var rangeLabel = '';
      if (range || mergeWhole) {
        if (!mounted) return;
        final total = reader.book.catalog.length;
        final suggested = ParagraphCollectionPlan(strategy:strategy,prior:prior,scanned:scanned).suggestedRange(total);
        final selection = await _chooseSupplementRange(total, suggested: suggested, mergeWhole: mergeWhole);
        if (selection == null || !mounted) return;
        first = selection.$1;
        last = selection.$2;
        rangeLabel = '-第$first-$last章';
      }
      final snapshot = await reader.readRange(mergeWhole ? 1 : first,
        mergeWhole ? reader.book.catalog.length : last);
      if (independent) {
        if (!mounted) return;
        final reason = [
          if (recovered.legacy) '有 ${recovered.legacyRows} 条旧评论缺少恢复标识',
          if (recovered.hasImages) '包含评论图片',
          if (recovered.hasBodyIllustrations) '包含无法从快照恢复的正文插图',
        ].join('；');
        if (!await _confirm('仅独立另存新版？',
          '$reason。不能可靠合并旧评论。原 EPUB 及其评论全部保留；新副本仅收录本次取得的评论，不继承原评论、不计算跨文件累计数，也不结束原任务。')) {
          return;
        }
        if (!mounted || ref.read(downloadProvider).isDownloading) return;
      }
      final selectedIds = snapshot.book.catalog.map((c) => c.id).toSet();
      final preserved = recovered.rows.where((r) => !independent &&
        (r.chapterId == null || selectedIds.contains(r.chapterId))).toList();
      final eligible=!range&&!mergeWhole&&!independent&&defaults.paragraphReviews;
      var budget=0;
      if(eligible){
        if(!mounted)return;
        final selected=await chooseReviewTaskBudget(context,
          initial:defaults.continuousRequests>0?defaults.continuousRequests:reader.options.continuousRequests,
          title:'确认全书补评采集额度');
        if(!mounted||selected==null)return;
        budget=selected;
      }else if(defaults.paragraphReviews){
        if(!mounted||!await _confirm('当前入口仅支持单轮补评','指定范围、独立副本等入口为1000次/30分钟单轮。要使用连续总额度，请选择可可靠恢复的全书继续采集。仍执行本次单轮？'))return;
      }
      if(budget>0 && reader.options.sort!=defaults.sort){throw StateError('连续补评请保持原 EPUB 评论排序，避免不同排序混合计算缺口');}
      final options = DownloadEpubOptions.fromJson({...snapshot.options.toJson(),
        'bookReviews': defaults.bookReviews, 'paragraphReviews': defaults.paragraphReviews,
        'bookReviewLimit': defaults.bookReviewLimit, 'paragraphReviewLimit': defaults.paragraphReviewLimit,
        'sort': defaults.sort.name,'continuousRequests':budget,
        'continuousStrategy':defaults.continuousStrategy.name,'continuousExportPartial':defaults.continuousExportPartial}, allowWithoutReviews: true, authorizedOnlineReviews: true,
        collectionPlan: independent ? null : ParagraphCollectionPlan(strategy:strategy,
          prior: prior?.slice(first,last), scanned:scanned?.slice(first,last),
          preserved: reader.options.sort == defaults.sort ? preserved : const []));
      if (!options.wantsReviews) throw StateError('请在书籍设置开启书评或段评收录');
      final dir = await bookDownloadDirectory(epub: true);
      final suffix = independent ? '独立评论新版' : mergeWhole ? '全书补评' : '补评';
      final output = await unusedBookPath(p.join(dir.path, '${safeBookFileName(snapshot.book.title, snapshot.book.bookId)}$rangeLabel-$suffix.epub'));
      if (!mounted || ref.read(downloadProvider).isDownloading) return;
      await ref.read(downloadProvider.notifier).supplement(snapshot, output, options, originalPath: path, finalize: !range && !mergeWhole && !independent, preservedReviews: preserved, independent: independent,
        preservedMedia: independent ? PreservedEpubMedia.empty : recovered.media.subset(preserved, selectedIds),
        priorCoverage: mergeWhole ? prior : prior?.slice(first,last),
        scannedCoverage: mergeWhole ? scanned : scanned?.slice(first,last),
        collectionRange: mergeWhole ? (first,last) : null,evaluationFields:recovered.evaluationFields);
      if (mounted) _refresh();
    } catch (e) { _notify('无法补评：$e'); }
    finally { _activity(null); if (mounted) setState(() => _busy = false); }
  }

  Future<void> _scanParagraphs(String id) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    if (!await _confirm('扫描章节气泡？','仅处理有权使用的内容。本轮最多1000次请求/30分钟，不读取段评详情，不修改 EPUB。需要时由你主动启动下一轮。')) return;
    if (!mounted || _busy || ref.read(downloadProvider).isDownloading) return;
    setState(()=>_busy=true);
    try {
      if (!await ref.read(reviewConsentProvider.future)) throw StateError('请先开启评论访问授权');
      final path = await DownloadHistory.verifiedPath(id);
      if (path == null) throw StateError('原文件不存在或已变化');
      final reader = await EpubSourceSnapshot.open(path);
      final defaults = await DownloadSettings.load();
      final records = await DownloadHistory.list();
      final record = records.where((r)=>r['recordId']==id).firstOrNull;
      if (record == null) throw StateError('历史记录不存在');
      final old = record['rc16Scan'];
      final total = reader.book.catalog.length;
      final prior = old is Map && old['digest']==reader.epubDigest
        ? ParagraphCoverage.parse(old['states'],expectedChapters:total) : null;
      if (!mounted) return;
      // Prefer a genuinely unobserved range; P is a positive bubble observation,
      // not a completed detail scope, and must not monopolize future scans.
      final unknown=prior?.states.indexOf('U') ?? -1;
      final suggested=unknown<0 ? null : (unknown+1,unknown+100<total?unknown+100:total);
      final selection = await _chooseSupplementRange(total,scan:true,suggested:suggested);
      if (selection == null || !mounted) return;
      final (first,last)=selection;
      final snapshot = await reader.readRange(first,last);
      final options = DownloadEpubOptions.fromJson({...snapshot.options.toJson(),
        'bookReviews':false,'paragraphReviews':true,'sort':defaults.sort.name,
        'paragraphReviewLimit':defaults.paragraphReviewLimit},authorizedOnlineReviews:true,
        allowWithoutReviews:true,collectionPlan:ParagraphCollectionPlan(scanOnly:true,
          prior:prior?.slice(first,last)));
      if (!mounted || ref.read(downloadProvider).isDownloading) return;
      final metrics = await ref.read(downloadProvider.notifier).scanParagraphs(snapshot,options,
        ref.read(qimaoCollectorProvider));
      final observation = ParagraphCoverage.parse(metrics['paragraphCoverageV1'],expectedChapters:last-first+1);
      if (observation == null || total > ParagraphCoverage.maxChapters) throw StateError('本轮扫描未取得有效报告');
      final currentPath = await DownloadHistory.verifiedPath(id);
      if (currentPath != path || (await EpubSourceSnapshot.open(path)).epubDigest != reader.epubDigest) {
        throw StateError('原 EPUB 已变化，未保存扫描报告');
      }
      final full = observation.expanded(first:first,total:total);
      final merged = prior?.updatedBy(full) ?? full;
      await DownloadHistory.update(id,{...record,'rc16Scan':{
        'digest':reader.epubDigest,'states':merged.states,
        'first':first,'last':last,'requests':metrics['requests'],
        'sourceRows':metrics['matchedSourceRows'],'scopes':metrics['discoveredParagraphScopes'],
        'unmatched':metrics['rc16Unmatched'],
        'at':DateTime.now().toUtc().toIso8601String(),
      }});
      _notify('扫描报告已保存，原 EPUB 未修改');
      _refresh();
    } catch(e) { _notify('扫描未完成：$e'); }
    finally { if(mounted)setState(()=>_busy=false); }
  }

  Future<void> _manageParagraphs(Map<String,dynamic> record) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    final id = record['recordId'];
    if (id is! String) return;
    final selection = await Navigator.of(context).push<(String,ParagraphCollectionStrategy)>(
      MaterialPageRoute(builder: (_) => ParagraphManagementScreen(record:record)));
    if (selection == null || !mounted) return;
    final (action,strategy)=selection;
    switch(action) {
      case 'scan': await _scanParagraphs(id);
      case 'smart': await _supplement(id,mergeWhole:true,strategy:strategy);
      case 'all': await _supplement(id,strategy:strategy);
      case 'range': await _supplement(id,range:true,strategy:strategy);
      case 'snapshots': await _manageSnapshots();
      case 'finish':
        final bookId = record['bookId'];
        if (bookId is String) await _finishPartial(id,bookId);
    }
  }

  Future<void> _manageSnapshots() async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    try {
      while (mounted) {
        final entries = await EpubSourceSnapshot.inventory();
        if (!mounted) return;
        final total = entries.fold<int>(0,(sum,e)=>sum+e.bytes);
        final chosen = await showDialog<EpubSnapshotInfo>(context: context, builder: (dialogContext) =>
          AlertDialog(title: const Text('正文快照管理'), content: SizedBox(width: 420,
            child: ListView(shrinkWrap: true, children: [
              Text('${entries.length} / 32 份 · ${(total/1048576).toStringAsFixed(1)} MiB / 4 GiB'),
              const Text('仅清理补评使用的正文快照，不删除 EPUB 或其中的评论。清单正常不代表原文件及正文已通过完整校验。'),
              if (entries.isEmpty) const Padding(padding: EdgeInsets.all(12),child: Text('暂无正文快照')),
              for (final item in entries) ListTile(
                title: Text(item.title),
                subtitle: Text('${item.chapters} 章 · ${(item.bytes/1048576).toStringAsFixed(1)} MiB\n'
                  '${item.legacy ? '旧版' : '新版'} · ${item.manifestValid ? '清单正常' : '清单异常'} · ${item.digest.substring(0,8)}'),
                trailing: IconButton(tooltip:'清理此快照',icon: const Icon(Icons.delete_outline),
                  onPressed:()=>Navigator.pop(dialogContext,item))),
            ])), actions: [TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('关闭'))]));
        if (chosen == null || !mounted) return;
        if (!await _confirm('清理正文快照？','仅删除所选快照。原 EPUB 保留，但此文件以后可能无法直接补评。')) continue;
        if (!mounted || ref.read(downloadProvider).isDownloading) return;
        await EpubSourceSnapshot.discardSnapshot(chosen.digest,legacy:chosen.legacy);
        _notify('已清理所选正文快照');
      }
    } catch (e) { _notify('快照操作失败：$e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _finishPartial(String id, String bookId) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    if (!await _confirm('结束补评并清理临时数据？','保留已生成的 EPUB，不再继续本书未完成的评论收录。清理本书各排序的评论断点及当前文件对应的正文快照；其他书籍不受影响。之后如需补评须重新获取原文与评论。')) return;
    if (!mounted || _busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    try {
      final path = await DownloadHistory.verifiedPath(id);
      if (path == null) throw StateError('已保存文件不存在或已变化');
      if (!mounted || ref.read(downloadProvider).isDownloading) return;
      final cleanup=ref.read(finishReviewExportProvider);
      await cleanup(bookId);
      await EpubSourceSnapshot.discardForFile(path);
      final records=await DownloadHistory.list();
      final record=records.where((r)=>r['recordId']==id).firstOrNull;
      if(record!=null) await DownloadHistory.update(id,{...record,'reviewFinalized':true});
      _notify('已保留 EPUB 并清理本书临时评论数据');
      _refresh();
    } catch(e) { _notify('文件保留，清理未完成：$e'); }
    finally { if(mounted)setState(()=>_busy=false); }
  }

  Future<void> _showCoverage(ParagraphCoverage coverage, Map<dynamic, dynamic> metrics) async {
    final historical = ParagraphCoverage.parse(metrics['historicalParagraphCoverageV1'],
      expectedChapters: coverage.states.length);
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('段评收录报告'),
      content: SizedBox(width: 440, child: ListView(shrinkWrap: true, children: [
        const Text('以本次任务的章节顺序为准，达到目标不等于收录来源所有评论。'),
        if (metrics['collectionFirst'] != null)
          Text('本轮仅采集第 ${metrics['collectionFirst']}–${metrics['collectionLast']} 章；其余章节保留原评论，输出全书。'),
        const SizedBox(height: 8),
        ParagraphCoverageChart(coverage: coverage),
        if (historical != null) ...[
          const Divider(),
          const Text('跨轮历史来源观察（本副本章节范围）'),
          Text('曾核验章节：${historical.states.length - historical.count('U')} / ${historical.states.length} 章'),
          ParagraphCoverageChart(coverage: historical, compact: true),
          const Text('未重新核验的章节沿用历史状态；不保证来源当前完整，也不保证已写入全部评论。'),
          for (final span in historical.ranges.take(100))
            Text('第 ${span.first}–${span.last} 章 · ${ParagraphCoverage.labels[span.state]}'),
        ],
        const Divider(),
        Text('已匹配来源段评：${metrics['matchedSourceRows'] ?? '未知'} 条（仅已匹配段落）'),
        Text('这些段落的收录目标：${metrics['matchedTargetRows'] ?? '未知'} 条'),
        if (metrics['rc16PlannedGap'] != null) Text('本轮识别缺口：${metrics['rc16PlannedGap']} 条 · 已有评论满足 ${metrics['rc16SatisfiedScopes']} 段'),
        if (metrics['rc16Unmatched'] is List)
          for (final reason in (metrics['rc16Unmatched'] as List).take(100)) Text(reason.toString()),
        Text('实际 EPUB 写入段评：${metrics['writtenParagraph'] ?? '未知'} 条'),
        if (metrics['writtenParagraphChapters'] is int) ...[
          Text('本 EPUB 含段评章节：${metrics['writtenParagraphChapters']} / ${coverage.states.length} 章'),
          const Text('只统计本副本至少含一条已定位段评的章节；不代表来源完整率。'),
        ],
        if (metrics['independentReviewCopy'] == true)
          const Text('独立评论新版：未继承原 EPUB 评论，不是跨文件累计收录。'),
        if (metrics['preservedReviewRows'] != null && metrics['independentReviewCopy'] != true) ...[
          Text('本次核验保留原评论（含书评）：${metrics['preservedReviewRows']} 条'),
          Text('原段评 ${metrics['preservedParagraphRows']} 条 · 新增 ${metrics['addedParagraphRows']} 条'),
          const Text('累计评论数以本副本实际写入为准；历史来源观察另列。'),
        ],
        const Divider(),
        for (final span in coverage.ranges.take(100))
          Text('第 ${span.first}${span.first == span.last ? '' : '–${span.last}'} 章 · ${ParagraphCoverage.labels[span.state]}'),
        if (coverage.ranges.length > 100) const Text('仅显示前 100 个连续范围；上方统计包含全部章节。'),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('关闭'))],
    ));
  }

  Future<void> _resumeContinuous(Map<String,dynamic> record,bool exportOnly) async {
    if(_busy||ref.read(downloadProvider).isDownloading)return;
    if(!await _confirm(exportOnly?'结束采集并导出？':'继续原任务？',exportOnly?'仅使用已保存的评论与正文，导出一个最终 EPUB 并清理临时资料。未取得的评论不会被标记完整。':'在原任务剩余授权额度内顺序采集，不新建文件或任务。'))return;
    if(!mounted||ref.read(downloadProvider).isDownloading)return;
    setState(()=>_busy=true);
    try{await ref.read(downloadProvider.notifier).resumeContinuous(record,exportOnly:exportOnly);}
    catch(e){_notify('操作失败：$e');}
    finally{if(mounted){setState(()=>_busy=false);_refresh();}}
  }

  Future<void> _recoverPrepared(String id) async {
    if (_busy || ref.read(downloadProvider).isDownloading) return;
    setState(() => _busy = true);
    try {
      final recovered = await DownloadHistory.recoverPreparedOutput(id);
      _notify(recovered ? '已核验原成品并恢复历史，无需重新下载' : '成品不存在或摘要不一致，保留未确认记录');
    } catch (_) {
      _notify('核验未完成，原文件与记录保留');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _refresh();
      }
    }
  }

  Widget _historyCard(Map<String, dynamic> record, bool active) {
    final id = record['recordId'];
    final exists = record['existingPath'] != null && record['status'] != '待确认文件';
    final status = record['status'] == '进行中' && !active ? '中断或未确认' : record['status']?.toString() ?? '未知';
    final queued=ref.watch(readerTasksProvider).any((item)=>item.id==id);
    final manageable = id is String && !active && !_busy && !queued;
    final kind=ReaderAction.values.where((a)=>a.name==record['taskKind']).firstOrNull;
    final fileKind = ['epub', 'singleTxt'].contains(record['format']);
    final finalized = record['reviewFinalized'] == true;
    final pendingContinuous=record['rc19Continuous']==true&&!exists&&!finalized;
    final pendingCommit = record['status'] == '待确认文件' && (
        (record['source'] == 'fanqie' && record['outputCommitVersion'] == 1) ||
        (record['source'] == 'qimao' && record['format'] == 'epub' && record['outputCommitVersion'] == 2) ||
        (record['rc17Incremental'] == true && record['format'] == 'epub' && record['outputCommitVersion'] == 3));
    final large=record['rc17Incremental']==true;
    final fanqie = record['source']=='fanqie' && record['format']=='epub' && !large;
    final canSupplementFanqie=fanqie && record['fanqieCatalog']!=null && ref.watch(fanqieContentProvider)!=null;
    final bookId = record['bookId'];
    final metrics = record['metrics'];
    final requested = record['requestedChapters'];
    final coverage = metrics is Map && requested is int
      ? ParagraphCoverage.parse(metrics['paragraphCoverageV1'], expectedChapters: requested) : null;
    final details = [
      if(kind!=null)'${record['source']=='fanqie'?'番茄':'七猫'} · ${kind.label}',
      record['format']?.toString().toUpperCase() ?? '',
      if (record['requestedChapters'] != null) '${record['completedChapters'] ?? '?'} / ${record['requestedChapters']} 章',
      if (record['bytes'] is num) '${((record['bytes'] as num) / 1024 / 1024).toStringAsFixed(2)} MB',
      if (record['startedAt'] is String) (DateTime.tryParse(record['startedAt'] as String)?.toLocal().toString().split('.').first ?? ''),
    ].where((v) => v.isNotEmpty).join(' · ');
    final title = record['title']?.toString() ?? '未命名';
    final canOpen = !_selecting && id is String && exists && !active && !_busy;
    final theme = Theme.of(context);
    final subtitle = pendingCommit ? '待确认文件 · 核验后可打开'
        : pendingContinuous ? '$status · 尚未导出最终 EPUB'
        : '$status · ${fileKind ? exists ? "文件存在" : "文件缺失或未校验" : "不支持目录文件操作"}';
    return Card(key: id is String ? ValueKey(id) : null, child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (_selecting && id is String)
            Checkbox(value: _selected.contains(id), onChanged: manageable ? (v) => setState(() {
              if (v == true) { _selected.add(id); } else { _selected.remove(id); }
            }) : null)
          else ...[
            Icon(pendingCommit ? Icons.fact_check_outlined : exists ? Icons.description_outlined : Icons.history,
              color: theme.colorScheme.primary),
            const SizedBox(width: 10),
          ],
          Expanded(child: InkWell(onTap: canOpen ? () => _open(id) : null,
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48),
              child: Align(alignment: AlignmentDirectional.centerStart, child: Text(title,
                style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis))))),
          if (!_selecting && id is String) PopupMenuButton<String>(
            tooltip: '管理这条记录',
            enabled: !_busy, onSelected: (action) async {
              if (action == 'open') { await _open(id); }
              if (action == 'export') { await _export(id); }
              if (action == 'paragraphManagement') { await _manageParagraphs(record); }
              if (action == 'fanqie') { await _supplementFanqie(record); }
              if (action == 'supplement') { await _supplement(id); }
              if (action == 'supplementRange') { await _supplement(id, range: true); }
              if (action == 'supplementWhole') { await _supplement(id, mergeWhole: true); }
              if (action == 'finishReview' && bookId is String) { await _finishPartial(id, bookId); }
              if (action == 'record') { await _remove([id], fileOnly: false); }
              if (action == 'file') { await _remove([id], fileOnly: true); }
              if (action == 'both') { await _remove([id], fileOnly: true, both: true); }
              if (action == 'check') { _refresh(); }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'open', enabled: exists, child: const Text('打开文件')),
              PopupMenuItem(value: 'export', enabled: exists, child: const Text('另存 / 再次导出文件')),
              if (canSupplementFanqie) PopupMenuItem(value:'fanqie',enabled:manageable&&exists,
                child:const Text('自动补评并另存')),
              if (!fanqie && record['format'] == 'epub' && !finalized && !large) PopupMenuItem(value: 'paragraphManagement', enabled: manageable && exists, child: const Text('段评管理中心')),
              if (!fanqie && record['format'] == 'epub' && !finalized && !large) PopupMenuItem(value: 'supplement', enabled: manageable && exists, child: const Text('补充评论 / 继续采集')),
              if (!fanqie && record['format'] == 'epub' && !finalized && !large) PopupMenuItem(value: 'supplementWhole', enabled: manageable && exists, child: const Text('指定章节补评 · 全书副本')),
              if (!fanqie && record['format'] == 'epub' && !finalized && !large) PopupMenuItem(value: 'supplementRange', enabled: manageable && exists, child: const Text('按章节范围补评并另存')),
              if (!fanqie && record['format'] == 'epub' && !finalized && !large && bookId is String) PopupMenuItem(value: 'finishReview', enabled: manageable && exists, child: const Text('结束补评并清理临时数据')),
              const PopupMenuItem(value: 'check', child: Text('检查文件是否存在')),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'record', enabled: manageable, child: const Text('仅删除历史记录')),
              PopupMenuItem(value: 'file', enabled: manageable && exists, child: const Text('仅删除下载文件')),
              PopupMenuItem(value: 'both', enabled: manageable && exists, child: const Text('同时删除文件和记录')),
            ]),
        ]),
        Text(subtitle, style: theme.textTheme.bodyMedium?.copyWith(
          color: pendingCommit || pendingContinuous ? theme.colorScheme.primary : null)),
        if(pendingContinuous && !_selecting) ...[
          TextButton.icon(onPressed:manageable?()=>_resumeContinuous(record,false):null,icon:const Icon(Icons.play_arrow),label:const Text('继续同一采集任务')),
          TextButton.icon(onPressed:manageable?()=>_resumeContinuous(record,true):null,icon:const Icon(Icons.file_download_outlined),label:const Text('立即导出最终 EPUB')),
          const Text('不生成中间文件；中断资料保留24小时。'),
        ],
        if (pendingCommit && id is String && !_selecting)
          FilledButton.tonalIcon(onPressed: manageable ? () => _recoverPrepared(id) : null,
            icon: const Icon(Icons.fact_check_outlined), label: const Text('核验已保存文件')),
        if(queued && id is String && ref.read(readerTasksProvider).first.id!=id)
          TextButton.icon(icon:const Icon(Icons.remove_circle_outline),label:const Text('取消排队'),onPressed:()async{
            try{await ref.read(readerTasksProvider.notifier).cancelWaiting(id);}
            catch(_){if(mounted)_notify('任务状态已变化，请刷新记录');}
          }),
        if(kind!=null && !queued && ['等待中','进行中','失败','已暂停','已取消'].contains(record['status']) &&
           record['rc19Continuous']!=true && !exists && !pendingCommit && !_selecting)...[
          if(record['message'] is String)Text(record['message'] as String),
          TextButton.icon(icon:const Icon(Icons.play_arrow_rounded),label:Text(record['status']=='失败'?'重试下载':'继续下载'),
            onPressed:!manageable?null:()async{
              setState(()=>_busy=true);
              try{await ref.read(readerTasksProvider.notifier).retry(record);}
              catch(_){if(mounted)_notify('请确认来源可用且书籍信息未变更');}
              finally{if(mounted)setState(()=>_busy=false);}
            }),
        ],
        if (details.isNotEmpty) Text(details, style: Theme.of(context).textTheme.bodySmall),
        if (!pendingCommit && !pendingContinuous && metrics is Map &&
            (metrics['writtenBook'] is int || metrics['writtenParagraph'] is int))
          Text('实际写入：书评 ${metrics['writtenBook'] ?? '—'} · 段评 ${metrics['writtenParagraph'] ?? '—'}'),
        if(fanqie && !canSupplementFanqie && exists && kind!=ReaderAction.bookReviews && !_selecting)
          TextButton.icon(icon:const Icon(Icons.info_outline),label:const Text('为何无法自动补评？'),
            onPressed:()=>showAdaptiveDialog<void>(context:context,builder:(ctx)=>AlertDialog.adaptive(
              title:const Text('补评条件'),content:Text(record['fanqieCatalog']==null?
                '旧历史没有章节编号，无法逐章核对评论归属。已保留原书、图片和脚注。':
                '本版本暂未接入获准的番茄评论服务。原文件可继续使用。'),
              actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('关闭'))]))),
        if (canSupplementFanqie && exists && !_selecting)
          TextButton.icon(onPressed:manageable ? () => _supplementFanqie(record) : null,
            icon:const Icon(Icons.add_photo_alternate_outlined),label:const Text('自动补评并另存')),
        if (!fanqie && id is String && exists && record['format'] == 'epub' && status == '部分完成' && !finalized && !_selecting && !large)
          TextButton.icon(onPressed: manageable ? () => _supplement(id) : null,
            icon: const Icon(Icons.play_arrow), label: const Text('继续采集评论')),
        if (!pendingCommit && (metrics is Map || record['warnings'] is List || large ||
            record['reviewTaskBudget'] is int || record['collectionFirst'] != null || finalized))
          ExpansionTile(
            tilePadding: EdgeInsets.zero, childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedAlignment: Alignment.centerLeft,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: const Text('收录与文件详情'),
            children: [
              if(record['reviewTaskBudget'] is int) Text('采集模式：${record['reviewTaskBudget']==0?'单轮（上限见实际请求统计）':'连续 ${record['reviewTaskBudget']} 次总额度'}'),
              if (record['metrics'] case final Map values) ...[
                if (values['bookReceived'] is int && values['bookCollected'] is int && !pendingContinuous)
                  Text('${values['bookPreviewReused'] == true ? '复用预览' : '本轮响应'} ${values['bookReceived']} 条 · 接受 ${values['bookCollected']} 条书评'),
                if (values['bookCompletion'] == 'reported_total') const Text('已收录来源报告的数量，未明确结束'),
                if (values['bookReportedTotal'] is int) Text('来源报告 ${values['bookReportedTotal']} 条评价'),
                if (values['bookCompletion'] == 'target') const Text('达到本次上限，未核实全量'),
                if (values['bookCompletion'] == 'source_end') const Text('来源明确结束'),
                if (values['bookStopReason'] case final String reason)
                  Text('书评部分收录 · $reason'),
                if (values['bookCompletion'] == 'source') const Text('已达到来源报告数量或读到末页'),
                if (values['preservedReviewImages'] is int && values['preservedChapterImages'] is int)
                  Text('原图核验通过 · 评论配图 ${values['preservedReviewImages']} 张 · 正文插图 ${values['preservedChapterImages']} 张'),
                if (values['writtenParagraphImages'] is int) Text('实写段评图片 ${values['writtenParagraphImages']} 张'),
                if (values['writtenBookImages'] is int) Text('实写书评图片：${values['writtenBookImages']} 张'),
                if (values['writtenBookText'] is int && values['writtenBookRatings'] is int)
                  Text('文字书评 ${values['writtenBookText']} · 纯评分 ${values['writtenBookRatings']}'
                    '${(values['writtenBookUnclassified'] as int? ?? 0) > 0 ? ' · 未分类 ${values['writtenBookUnclassified']}' : ''}'),
              ],
              if (coverage == null && metrics is Map && metrics['writtenParagraphChapters'] is int)
                Text('本 EPUB 含段评章节 ${metrics['writtenParagraphChapters']} / ${record['requestedChapters'] ?? '—'} 章（非来源完整率）'),
              if (coverage != null && metrics is Map) ...[
                const SizedBox(height: 8),
                ParagraphCoverageChart(coverage: coverage, compact: true),
                TextButton(onPressed: () => _showCoverage(coverage, metrics), child: const Text('查看段评收录报告')),
              ],
              if (record['collectionFirst'] != null)
                Text('全书副本 · 本轮补评第 ${record['collectionFirst']}–${record['collectionLast']} 章'),
              if (record['independentReviewCopy'] == true) const Text('独立评论新版 · 原文件评论未合并'),
              if (large && metrics is Map) Text('大容量增量：原评论 ${metrics['rc17OriginalRows'] ?? '—'} · 新增 ${metrics['rc17AddedRows'] ?? '—'}（含各类评论）'),
              if (large && metrics is Map && metrics['rc17BookTexts'] is int) ...[
                Text('副本核验 · 文字书评 ${metrics['rc17BookTexts']} · 仅评分 ${metrics['rc17Ratings']} · 段评 ${metrics['rc17ParagraphRows']}'),
                Text('书评图 ${metrics['rc17BookImages']} · 段评图 ${metrics['rc17ParagraphImages']} · 旧版未分类 ${metrics['rc17Legacy']}'),
              ],
              if (large && metrics is Map) Text('本轮未定位 ${metrics['rc17Unlocated'] ?? '—'} · 冲突 ${metrics['rc17Conflicts'] ?? '—'}'),
              if (record['warnings'] case final List warnings)
                for (final warning in warnings.whereType<String>().take(8)) Text(warning),
              if (record['source'] == 'qimao' && status == '部分完成' && record['message'] is String)
                Text(record['message'] as String),
              if (finalized && !fanqie) const Text('评论任务已结束'),
            ],
          ),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final jobs=ref.watch(readerTasksProvider);
    ref.listen<int>(readerHistoryRevision,(_,_) {if(mounted && !kIsWeb)_refresh();});
    final state = ref.watch(downloadProvider);
    final metrics = ref.watch(downloadMetricsProvider);
    if (_wasDownloading && !state.isDownloading && !kIsWeb) _history = _load();
    _wasDownloading = state.isDownloading;
    final compact = MediaQuery.sizeOf(context).width < 420 || MediaQuery.textScalerOf(context).scale(16) > 22;
    final toggle = _busy || state.isDownloading ? null : () => setState(() {
      _selecting = !_selecting;
      _selected.clear();
    });
    return Scaffold(appBar: AppBar(title: const Text('任务管理', maxLines: 1, overflow: TextOverflow.ellipsis), actions: [
      if (!kIsWeb) IconButton(tooltip: '正文快照管理', onPressed: _busy || state.isDownloading ? null : _manageSnapshots, icon: const Icon(Icons.storage)),
      if (!kIsWeb) IconButton(tooltip: '刷新历史与文件状态', onPressed: _busy ? null : _refresh, icon: const Icon(Icons.refresh)),
      if (!kIsWeb && compact)
        IconButton(tooltip: _selecting ? '取消选择' : '选择记录', onPressed: toggle,
            icon: Icon(_selecting ? Icons.close : Icons.checklist))
      else if (!kIsWeb)
        TextButton(onPressed: toggle, child: Text(_selecting ? '取消' : '选择')),
    ]), body: SafeArea(top: false, child: LayoutBuilder(builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final split = constraints.maxWidth >= 960 && constraints.maxWidth >= 810 * scale &&
          constraints.maxHeight >= 460;
      final current = Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('当前任务', style: Theme.of(context).textTheme.titleMedium),
        if(jobs.isNotEmpty)...[
          Text(jobs.first.label),
          if(jobs.length>1)Text('另有 ${jobs.length-1} 项等待中'),
          if(jobs.first.site==ReaderSite.fanqie && jobs.first.action!=ReaderAction.bookReviews)
            OutlinedButton.icon(icon:const Icon(Icons.pause),label:Text(jobs.first.pause?'正在暂停':'暂停下载'),
              onPressed:jobs.first.pause?null:()=>setState(()=>jobs.first.pause=true)),
        ],
        const SizedBox(height: 8),
        if (!state.isDownloading && state.status.isNotEmpty) SelectableText(state.status),
        if (!state.isDownloading && (state.status.startsWith('错误:') || state.status.contains('失败') || state.status.contains('部分内容不可用') || state.status.contains('补评副本已保存'))) const DiagnosticExportButton(),
        if (state.isDownloading) ...[
          // Native chapter acquisition uses 0..0.7. Packaging, recovery and
          // incremental jobs have no overall fraction until the file is saved.
          PublicationActivity(state.status, progress: state.progress > 0 && state.progress < 0.7 ? state.progress : null),
          const SizedBox(height: 8),
          if (ref.read(qimaoCollectorProvider).isActive)
            OutlinedButton.icon(onPressed: ref.read(qimaoCollectorProvider).pauseRequested ? null : () {
              ref.read(qimaoCollectorProvider).pause();
              setState(() {});
            }, icon: const Icon(Icons.pause), label: Text(ref.read(qimaoCollectorProvider).pauseRequested ? '正在暂停评论收录' : '暂停评论收录并保存进度')),
          const Text('iOS 后台可继续传输正文。请回到前台完成评论收录和 EPUB 导出。')
        ],
        ExpansionTile(tilePadding: EdgeInsets.zero,
          title: Text(metrics.isEmpty ? '任务诊断' : '运行状态与详细信息'),
          children: [
            if (metrics.isNotEmpty) _TaskMetrics(metrics: metrics),
            TextButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const ReviewDiagnosticsScreen())),
              icon: const Icon(Icons.bug_report_outlined), label: const Text('查看诊断日志')),
          ]),
      ])));
      final history = <Widget>[
      Text('下载历史', style: Theme.of(context).textTheme.titleLarge),
      if (!kIsWeb) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: TextField(
        controller: _search,
        onChanged: (v) => _filterHistory(query: v),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), labelText: '搜索书名、作者或 ID',
          suffixIcon: _search.text.isEmpty ? null : IconButton(tooltip: '清除搜索', icon: const Icon(Icons.clear),
            onPressed: () { _search.clear(); _filterHistory(query: ''); }),
          border: const OutlineInputBorder()),
      )),
      if (kIsWeb) const Text('Web 端不提供本地文件历史操作。')
      else ...[
        Wrap(spacing: 8, children: [
          for (final filter in [('all', '全部'), ('pending', '待核验'), ('partial', '部分完成'),
              ('exists', '文件存在'), ('missing', '缺失 / 未校验')])
            ChoiceChip(label: Text(filter.$2), selected: _filter == filter.$1,
                onSelected: (_) => _filterHistory(filter: filter.$1)),
        ]),
        FutureBuilder<List<Map<String, dynamic>>>(future: _history, builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: TextButton.icon(onPressed: _busy ? null : _refresh,
              icon: const Icon(Icons.refresh), label: const Text('读取历史失败，点击重试')));
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final records = snapshot.data!;
          final rows = records.where(_matchesHistory).toList();
          final pending = records.where((r) => r['status'] == '待确认文件').length;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('匹配 ${rows.length} / ${records.length} 条 · 待核验 $pending 条'),
            if (_filter == 'pending' && rows.isNotEmpty)
              const Text('核对文件大小和摘要后才能确认完成。缺失或变更的文件会保留待确认状态。'),
            if (records.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Text('暂无下载记录。完成下载后可在这里打开或分享文件。'))
            else if (rows.isEmpty) ...[
              const Text('暂无符合条件的记录'),
              TextButton.icon(icon: const Icon(Icons.filter_alt_off_outlined), label: const Text('清除搜索和筛选'),
                onPressed: () { _search.clear(); _filterHistory(query: '', filter: 'all'); }),
            ],
            for (final row in rows.take(_visible)) _historyCard(row, state.isDownloading),
            if (rows.length > _visible) Center(child: OutlinedButton(
              onPressed: () => setState(() => _visible += _pageSize),
              child: Text('显示更多记录（剩余 ${rows.length - _visible} 条）'))),
          ]);
        }),
      ],
      ];
      const local = ExpansionTile(title: Text('辅助：本地导出任务'), children: [OfflineTaskPanel()]);
      final inset = ((constraints.maxWidth - 760) / 2).clamp(16.0, double.infinity);
      if (!split) {
        return ListView(key: const ValueKey('tasks-stacked'),
          padding: EdgeInsets.symmetric(vertical: 16, horizontal: inset),
          children: [current, const SizedBox(height: 16), ...history, const SizedBox(height: 20), local]);
      }
      return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1380),
        child: Row(key: const ValueKey('task-panes'), children: [
          Expanded(flex: 4, child: ListView(primary: false, key: const ValueKey('tasks-current'),
            padding: const EdgeInsets.all(16), children: [current, local])),
          const VerticalDivider(width: 1),
          Expanded(flex: 6, child: ListView(primary: false, key: const ValueKey('tasks-history'),
            padding: const EdgeInsets.all(20), children: history)),
        ])));
    })), bottomNavigationBar: _localActivity != null ? SafeArea(top:false, child: Padding(
      padding: const EdgeInsets.fromLTRB(16,4,16,12), child: Align(heightFactor:1,
        child: ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:PublicationActivity(_localActivity!)))))
        : _selecting ? SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: Wrap(
      alignment: WrapAlignment.spaceEvenly, spacing: 8, children: [
        Text('已选 ${_selected.length} 项'),
        OutlinedButton(onPressed: _busy || _selected.isEmpty || state.isDownloading ? null : () => _remove(_selected.toList(), fileOnly: false), child: const Text('删除记录')),
        OutlinedButton(onPressed: _busy || _selected.isEmpty || state.isDownloading ? null : () => _remove(_selected.toList(), fileOnly: true), child: const Text('删除文件')),
        OutlinedButton(onPressed: _busy || _selected.isEmpty || state.isDownloading ? null : () => _remove(_selected.toList(), fileOnly: true, both: true), child: const Text('同时删除')),
      ]))) : null);
  }
}

class _TaskMetrics extends StatelessWidget {
  const _TaskMetrics({required this.metrics});
  final Map<String, Object?> metrics;
  String value(String key) => metrics[key]?.toString() ?? '—';
  Widget row(String label, String detail, [double? progress]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (context, constraints) {
        final stack = constraints.maxWidth < 360 || MediaQuery.textScalerOf(context).scale(14) > 19;
        if (stack) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 2), Text(detail),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label)), const SizedBox(width: 8),
          Flexible(child: Text(detail, textAlign: TextAlign.end)),
        ]);
      }),
      if (progress != null) ...[const SizedBox(height: 6), LinearProgressIndicator(value: progress.clamp(0.0, 1.0).toDouble())],
    ]));
  double? ratio(String numerator, String denominator) {
    final a = metrics[numerator], b = metrics[denominator];
    return a is num && b is num && b > 0 ? a / b : null;
  }
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(value('title'), style: Theme.of(context).textTheme.titleMedium),
    if (metrics['paragraphEnabled'] == true)
      if (ParagraphCoverage.parse(metrics['paragraphCoverageV1'],
          expectedChapters: metrics['totalChapters'] is int ? metrics['totalChapters'] as int : null)
          case final ParagraphCoverage coverage)
        Padding(padding: const EdgeInsets.only(top: 12),
          child: ParagraphCoverageChart(coverage: coverage, compact: true)),
    row('正文核验', '${value('bodyChapters')} / ${value('totalChapters')} 章', ratio('bodyChapters', 'totalChapters')),
    if (metrics['bodyPhase'] == 'transfer')
      row('文件传输', metrics['receivedBytes'] is num ? '${((metrics['receivedBytes'] as num) / 1048576).toStringAsFixed(2)} MiB' : '等待数据', ratio('receivedBytes', 'totalBytes')),
    if (metrics['bookEnabled'] == true)
      row('已接受书评 / 本次上限', '${value('bookCollected')} / ${value('bookTarget')} 条', ratio('bookCollected', 'bookTarget')),
    if (metrics['bookReceived'] is int)
      row('本轮响应条目', '${value('bookReceived')} 条（含缓存重放）'),
    if (metrics['paragraphEnabled'] == true) ...[
      row('段评气泡核验', '${value('checkedChapters')} / ${value('totalChapters')} 章', ratio('checkedChapters', 'totalChapters')),
      row('已采集段评', '${value('paragraphCollected')} 条'),
      row('已采集有效段评的章节', '${value('coveredChapters')} / ${value('totalChapters')} 章'),
      row('完成本次段评范围的章节', '${value('fullyCoveredChapters')} / ${value('totalChapters')} 章'),
      row('已完成段落 / 已发现', '${value('completedParagraphScopes')} / ${value('discoveredParagraphScopes')}'),
      if (metrics['matchedSourceRows'] != null) row('已匹配段评来源数 / 本次目标', '${value('matchedSourceRows')} / ${value('matchedTargetRows')} 条'),
    ],
    if(metrics['rc19Continuous']==true) ...[
      row('连续任务总额度','${value('rc19Used')} / ${value('rc19Limit')} 次'),
      row('当前采集批次',value('rc19Batch')),
      if(metrics['rc19StopReason']!=null) row('连续任务停止原因',switch(metrics['rc19StopReason']){
        'targetComplete'=>'达到收录目标','sourceStop'=>'来源停止或授权失效','paused'=>'主动暂停',
        'sourceGaps'=>'来源缺少后续游标或段落无法唯一匹配，已保留原评论','networkInterrupted'=>'网络中断，已保留进度','noProgress'=>'无有效新增进度','taskLimitOrTime'=>'达到任务额度或时间限制',_=>'未确认'}),
      row('已持久化评论', '${value('rc19StoredRows')} 条'),
      if(metrics['rc25TotalRevalidatedPages'] is int)...[
        row('本次缺口重新核验页数',value('rc25TotalRevalidatedPages')),
        row('来源数量不足且无游标的段落',value('rc25TerminalGapScopes')),
        row('原文哈希未匹配 / 重复冲突','${value('rc25HashMissing')} / ${value('rc25Ambiguous')}'),
      ],
      if(metrics['rc24ElapsedMs'] is int)...[
        row('本次采集耗时','${((metrics['rc24ElapsedMs'] as int)/60000).toStringAsFixed(1)} 分钟'),
        row('本次新增有效评论',value('rc24NewRows')),
        row('网络 / 等待耗时','${((metrics['rc24TotalNetworkMs'] as int? ?? 0)/1000).toStringAsFixed(1)} / ${((metrics['rc24TotalWaitMs'] as int? ?? 0)/1000).toStringAsFixed(1)} 秒'),
        row('复用气泡索引 / 跳过已完成详情','${value('rc24TotalReusedMappings')} / ${value('rc24TotalSkippedCompleted')}'),
      ],
      if(metrics['rc19Exported']!=true) const Text('最终导出前不生成 EPUB；暂停后从原任务恢复。'),
    ],
    if (metrics['writtenBook'] is int || metrics['writtenParagraph'] is int)
      row('实际 EPUB 写入', '书评 ${value('writtenBook')} · 段评 ${value('writtenParagraph')}'),
    if (metrics['writtenBookImages'] is int || metrics['writtenParagraphImages'] is int)
      row('实写配图', '书评 ${value('writtenBookImages')} · 段评 ${value('writtenParagraphImages')}'),
    if (metrics['preservedReviewImages'] is int && metrics['preservedChapterImages'] is int)
      row('原图核验通过', '配图 ${value('preservedReviewImages')} · 正文插图 ${value('preservedChapterImages')}'),
    if (metrics['writtenBookText'] is int && metrics['writtenBookRatings'] is int)
      row('实际写入文字 / 纯评分', '${value('writtenBookText')} / ${value('writtenBookRatings')} 条'),
    if (metrics['writtenBookUnclassified'] is int && (metrics['writtenBookUnclassified'] as int) > 0)
      row('实际写入未分类书评', '${value('writtenBookUnclassified')} 条'),
    if (metrics['bookEnabled'] == true && metrics['bookComplete'] != null) row('书评完整性', metrics['bookCompletion'] == 'target' ? '达到收录上限' : metrics['bookCompletion'] == 'source' ? '来源可用范围已收录' : metrics['bookComplete'] == true ? '达到来源可用范围' : '部分收录'),
    if (metrics['bookEnabled'] == true && metrics['bookRatingOnlyRows'] != null) row('来源无文字评分记录', '${value('bookRatingOnlyRows')} 条'),
    if (metrics['bookRatingsCollected'] != null) row('收录文字 / 纯评分', '${value('bookTextCollected')} / ${value('bookRatingsCollected')} 条'),
    if (metrics['bookComplete'] == false && metrics['bookStopReason'] != null) Text(value('bookStopReason')),
    if (metrics['paragraphEnabled'] == true && metrics['paragraphComplete'] != null) row('段评完整性', metrics['paragraphComplete'] == true ? '本次范围完成' : '部分收录'),
    if (metrics['rc19Continuous']!=true && metrics['paragraphComplete'] == false && metrics['requests'] != null && metrics['requests'] == metrics['requestLimit'])
      const Text('本次请求预算已用尽，可在下载历史中继续补评。'),
    if (metrics['requests'] != null) ...[
      const Divider(),
      row(metrics['rc19Continuous']==true?'本批网络请求 / 上限':'网络请求 / 上限', '${value('requests')} / ${value('requestLimit')}'),
      if(metrics['timeLimitSeconds'] is int) row('本轮时间预算', '${((metrics['timeLimitSeconds'] as int)/60).toStringAsFixed(1)} 分钟'),
      if (metrics['bookRequests'] != null) row('书评 / 气泡 / 段评请求', '${value('bookRequests')} / ${value('bubbleRequests')} / ${value('paragraphRequests')}'),
      row('复用缓存页面', value('reusedPages')),
      row('段落未匹配 / 解析异常', '${value('unresolved')} / ${value('malformed')}'),
      if (metrics['checkpointFailed'] == true) const Text('部分缓存保存失败'),
    ],
    if (metrics['transferMode'] == 'iosBackground') const Text('传输模式：iOS 系统后台 URLSession'),
    if (metrics['transferMode'] == 'local') const Text('补评模式：复用原文快照，无须重新下载正文'),
  ]);
}
