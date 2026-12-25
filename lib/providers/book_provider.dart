// lib/providers/book_provider.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/api_client.dart';
import '../models/book.dart';
import '../core/book_downloader.dart';
import '../core/ios_book_transfer.dart';
import '../enhanced/download/download_epub.dart';
import '../enhanced/reviews/review.dart';
import '../enhanced/download/download_history.dart';
import '../enhanced/download/download_settings.dart';
import '../enhanced/download/qimao_review_data.dart';
import '../enhanced/download/qimao_review_client.dart';
import '../enhanced/download/qimao_review_collector.dart';
import '../enhanced/download/epub_source_snapshot.dart';
import '../enhanced/download/paragraph_coverage.dart';
import '../enhanced/download/continuous_review_workspace.dart';
import '../enhanced/download/continuous_review_scheduler.dart';
import '../enhanced/download/review_diagnostics.dart';
import '../enhanced/download/book_review_images.dart';

// API Client 的单例 Provider
final apiClientProvider = Provider((ref) => ApiClient());

// --- 书籍信息状态 ---
class BookState {
  final Book? book;
  final bool isLoading;
  final String? error;

  BookState({this.book, this.isLoading = false, this.error});

  BookState copyWith({Book? book, bool? isLoading, String? error, bool clearError = false}) {
    return BookState(
      book: book ?? this.book,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : error ?? this.error,
    );
  }
}

class BookNotifier extends StateNotifier<BookState> {
  final ApiClient _apiClient;
  BookNotifier(this._apiClient, {this.onBookLoaded}) : super(BookState());
  final Future<void> Function(Book)? onBookLoaded;
  int _generation = 0;

  Future<void> fetchBook(String bookId) async {
    final generation = ++_generation;
    state = BookState(isLoading: true);
    try {
      final bookInfo = await _apiClient.fetchBookInfo(bookId);
      final chapters = await _apiClient.fetchChapterList(bookId);
      final fullBook = bookInfo.copyWith(catalog: chapters);
      if (!mounted || generation != _generation) return;
      state = BookState(book: fullBook);
      // Review lookup is independent of successful book search.
      try { await onBookLoaded?.call(fullBook); } catch (_) { /* provider reports review failure */ }
    } catch (e) {
      if (mounted && generation == _generation) state = BookState(error: '未取到完整资料，请检查网络与来源状态');
    }
  }

  void clear() {
    _generation++;
    state = BookState();
  }
}

final StateNotifierProvider<BookNotifier, BookState> bookProvider = StateNotifierProvider<BookNotifier, BookState>((ref) {
  return BookNotifier(ref.watch(apiClientProvider), onBookLoaded: (book) =>
    ref.read(autoBookReviewLoaderProvider)(book));
});


// --- 下载状态 ---
class DownloadState {
  final bool isDownloading;
  final double progress;
  final String status;
  final Uint8List? data; // 新增：用于在Web平台存储下载的文件字节

  DownloadState({
    this.isDownloading = false,
    this.progress = 0.0,
    this.status = '准备就绪',
    this.data,
  });

  DownloadState copyWith({
    bool? isDownloading,
    double? progress,
    String? status,
    Uint8List? data,
    bool clearData = false, // 新增：用于强制清除数据
  }) {
    return DownloadState(
      isDownloading: isDownloading ?? this.isDownloading,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      data: clearData ? null : data ?? this.data,
    );
  }
}

class DownloadNotifier extends StateNotifier<DownloadState> {
  final BookDownloader _downloader;
  final void Function(Map<String, Object?>)? resetMetrics;
  final Map<String, Object?> Function()? readMetrics;
  DownloadNotifier(this._downloader, {this.resetMetrics, this.readMetrics}) : super(DownloadState());
  void _reset(Book book, DownloadEpubOptions options, bool epub) => resetMetrics?.call({
    'title': book.title, 'bookId': book.bookId, 'totalChapters': book.catalog.length,
    'bodyPhase': 'pending', 'bodyChapters': 0, 'reviewPhase': 'pending',
    'bookEnabled': epub && options.bookReviews, 'paragraphEnabled': epub && options.paragraphReviews,
    'bookTarget': options.bookReviewLimit, 'paragraphLimit': options.paragraphReviewLimit});

  /// Native local and online incremental work shares the normal task lock.
  Future<T> runIncrementalTask<T>(Book book,DownloadEpubOptions options,
      Future<T> Function(void Function(String)) action) async {
    if(state.isDownloading)throw StateError('已有下载任务');
    state=DownloadState(isDownloading:true,status:'正在准备增量合并');
    _reset(book,options,true);
    try {
      await IosBookTransfer.begin();
      final value=await action((s)=>state=state.copyWith(status:s));
      state=state.copyWith(progress:1,status:'增量合并文件已保存');
      return value;
    } catch (_) {
      state=state.copyWith(status:'增量合并未完成，原文件保留');
      rethrow;
    } finally {
      try {await IosBookTransfer.end();}
      finally {state=state.copyWith(isDownloading:false);}
    }
  }

  /// User-confirmed scan uses the same task lock as a download.
  Future<Map<String,Object?>> scanParagraphs(EpubSourceSnapshot snapshot, DownloadEpubOptions options,
      QimaoReviewCollector collector) async {
    if (state.isDownloading) throw StateError('已有下载任务');
    state = DownloadState(isDownloading: true,status: '正在扫描段评气泡');
    _reset(snapshot.book,options,true);
    try {
      await IosBookTransfer.begin();
      await collector.collect(snapshot.book,snapshot.chapters,options,
        (s) => state = state.copyWith(status:s));
      state = state.copyWith(progress:1,status:'段评扫描结束，原 EPUB 未修改');
      return Map.of(readMetrics?.call() ?? const <String,Object?>{});
    } finally {
      try { await IosBookTransfer.end(); }
      finally { state = state.copyWith(isDownloading:false); }
    }
  }

  Future<void> supplement(EpubSourceSnapshot snapshot, String path, DownloadEpubOptions options,
      {String? originalPath, bool finalize = true, List<Review> preservedReviews = const [],
        PreservedEpubMedia preservedMedia = PreservedEpubMedia.empty,
        bool independent = false, ParagraphCoverage? priorCoverage, ParagraphCoverage? scannedCoverage,
        (int, int)? collectionRange, Map<String,String> evaluationFields=const {}}) async {
    if (state.isDownloading) return;
    state = DownloadState(isDownloading: true, status: '正在补充评论（不重新下载正文）');
    final book = snapshot.book;
    _reset(book, options, true);
    final continuous=!kIsWeb&&options.continuousRequests>0&&options.paragraphReviews&&options.authorizedOnlineReviews;
    if(continuous&&(independent||collectionRange!=null)){state=state.copyWith(isDownloading:false);throw StateError('连续补评只支持可可靠恢复的全书 EPUB');}
    ReviewDiagnostics.record('task.route',{'revision':'rc22','entry':'history','selectedBudget':options.continuousRequests,'mode':continuous?'continuous':'single'});
    final record = <String, dynamic>{'title': book.title, 'author': book.author,
      if(options.paragraphReviews&&options.authorizedOnlineReviews) 'reviewTaskBudget':options.continuousRequests,
      if(continuous) 'rc19Continuous':true,
      'bookId': book.bookId, 'format': 'epub', 'path': path,
      'requestedChapters': book.catalog.length, 'startedAt': DateTime.now().toUtc().toIso8601String(),
      if (independent) 'independentReviewCopy': true,
      if (collectionRange != null) ...{
        'collectionFirst': collectionRange.$1, 'collectionLast': collectionRange.$2,
      },
      'status': '进行中', 'progress': 0.0};
    String? id;
    Map<String, Object?>? preparedMetrics;
    try {
      id = await DownloadHistory.begin(record);
      await IosBookTransfer.begin();
      if(continuous){
        final warnings=<String>[];
        await _downloader.beginContinuousSupplement(id,EpubSourceSnapshot(book,snapshot.chapters,options,snapshot.cover),path,
          (s)=>state=state.copyWith(status:s),warnings.addAll,preservedReviews:preservedReviews,preservedMedia:preservedMedia,
          priorCoverage:priorCoverage?.states,evaluationFields:evaluationFields);
        final message=warnings.isEmpty?'连续补评完成':'连续补评部分收录：${warnings.join('；')}';
        await DownloadHistory.update(id,{...record,'metrics':readMetrics?.call(),'status':warnings.isEmpty?'完成':'部分完成',
          'message':message,'progress':1.0,'completedChapters':book.catalog.length,'reviewFinalized':warnings.isEmpty,
          'bytes':await DownloadHistory.outputBytes(path),'outputModified':await DownloadHistory.outputModified(path),
          'finishedAt':DateTime.now().toUtc().toIso8601String()});
        state=state.copyWith(progress:1,status:message);
        await _downloader.finalizeContinuous(id,path);
        return;
      }
      final historyId = id;
      final result = await _downloader.supplementEpub(snapshot, path, options, (s) => state = state.copyWith(status: s),
        finalize: finalize, preservedReviews: preservedReviews, preservedMedia: preservedMedia,
        evaluationFields: evaluationFields, collectionRange: collectionRange, onPrepared: (output, proof) async {
          final measured = <String,Object?>{...?readMetrics?.call(), ...proof};
          record.addAll({'source': 'qimao', 'outputCommitVersion': 2,
            'outputSha256': proof['outputEpubSha256'], 'bytes': output.length});
          await DownloadHistory.update(historyId, {
            ...record, 'metrics': measured, 'status': '待确认文件',
            'preparedStatus': output.warnings.isEmpty ? '完成' : '部分完成',
            'completedChapters': book.catalog.length, 'warnings': output.warnings,
            'reviewFinalized': finalize && output.warnings.isEmpty,
          });
          preparedMetrics = measured;
        });
      final message = '${independent ? '独立评论新版' : '补评副本'}已保存 · 书评 ${result.bookReviewCount} 条 · 已定位段评 ${result.paragraphReviewCount} 条'
        '${result.warnings.isEmpty ? '' : '；${result.warnings.join('；')}'}';
      final metrics = <String,Object?>{...?readMetrics?.call(), ...?preparedMetrics, if (independent) 'independentReviewCopy': true};
      final observed = ParagraphCoverage.parse(metrics['paragraphCoverageV1'],
        expectedChapters: collectionRange == null ? book.catalog.length :
          collectionRange.$2 - collectionRange.$1 + 1);
      final current = collectionRange == null ? observed :
        (book.catalog.length <= ParagraphCoverage.maxChapters
          ? observed?.expanded(first: collectionRange.$1, total: book.catalog.length) : null);
      if (collectionRange != null) {
        metrics['collectionFirst'] = collectionRange.$1;
        metrics['collectionLast'] = collectionRange.$2;
        metrics['paragraphCoverageV1'] = current?.states;
      }
      if (options.paragraphReviews && current != null && metrics['reviewSort'] == options.sort.name) {
        final prior = independent ? null : priorCoverage;
        final historical = prior != null && prior.states.length == current.states.length
          ? prior.updatedBy(current) : current;
        metrics['historicalParagraphCoverageV1'] = historical.states;
      }
      if (!independent && scannedCoverage?.states.length == book.catalog.length &&
          metrics['outputEpubSha256'] is String && !(finalize && result.warnings.isEmpty)) {
        record['rc16Scan'] = {'digest':metrics['outputEpubSha256'],'states':scannedCoverage!.states,'inherited':true};
      }
      record.addAll({'metrics': metrics, 'status': result.warnings.isEmpty ? '完成' : '部分完成', 'message': message,
        'progress': 1.0, 'completedChapters': book.catalog.length, 'reviewFinalized': finalize && result.warnings.isEmpty, 'bytes': await DownloadHistory.outputBytes(path),
        'outputModified': await DownloadHistory.outputModified(path), 'finishedAt': DateTime.now().toUtc().toIso8601String()});
      await DownloadHistory.update(id, record);
      if (finalize && result.warnings.isEmpty && originalPath != null) {
        try { await EpubSourceSnapshot.discardForFile(originalPath); }
        catch (_) { /* Manual snapshot cleanup remains available. */ }
      }
      state = state.copyWith(progress: 1, status: message);
    } on ContinuousReviewPending catch(e){
      state=state.copyWith(status:e.reason);
      if(id!=null){await DownloadHistory.update(id,{...record,'status':'暂停待导出','message':e.reason,'metrics':readMetrics?.call()});}
    } catch (_) {
      if (preparedMetrics != null) {
        state = state.copyWith(status: '补评副本待确认，请在任务管理核验已保存文件');
        return;
      }
      state = state.copyWith(status: '补评失败，原 EPUB 保留不变');
      if (id != null) {
        try { await DownloadHistory.update(id, {...record, 'status': '失败', 'message': state.status}); } catch (_) {}
      }
    } finally { await IosBookTransfer.end(); state = state.copyWith(isDownloading: false); }
  }

  // --- 新增: 清理下载数据的方法 ---
  void clearDownloadData() {
    if (state.data != null) {
      state = state.copyWith(clearData: true);
    }
  }

  Future<void> resumeContinuous(Map<String,dynamic> record,{required bool exportOnly}) async {
    if (state.isDownloading) return;
    final id=record['recordId'],path=record['path'];
    if(id is! String || path is! String || record['rc19Continuous']!=true) throw StateError('任务记录无效');
    state=DownloadState(isDownloading:true,status:'正在恢复原任务');
    final warnings=<String>[];
    var done=false;
    var message='暂停待导出';
    try {
      final workspace=await ContinuousReviewWorkspace.open(id);
      final snapshot=await workspace.reader();
      if(snapshot.book.bookId!=record['bookId']) throw StateError('任务书籍身份不一致');
      _reset(snapshot.book,snapshot.options,true);
      await IosBookTransfer.begin();
      await _downloader.resumeContinuous(id,path,(s)=>state=state.copyWith(status:s),warnings.addAll,exportOnly:exportOnly);
      done=true;
      message=warnings.isEmpty?'下载成功！':'已生成部分收录版：${warnings.join('；')}';
      state=state.copyWith(progress:1,status:message);
    } on ContinuousReviewPending catch(e){message=e.reason;state=state.copyWith(status:message);}
    catch(e){message='恢复未完成：$e';state=state.copyWith(status:message);}
    finally{
      try {
        await DownloadHistory.update(id,{...record,'status':done?(warnings.isEmpty?'完成':'部分完成'):'暂停待导出',
          'message':message,'progress':done?1.0:state.progress,'metrics':readMetrics?.call(),
          if(done) 'completedChapters':record['requestedChapters'],
          if(done) 'reviewFinalized':warnings.isEmpty,
          if(done) 'bytes':await DownloadHistory.outputBytes(path),
          if(done) 'outputModified':await DownloadHistory.outputModified(path),
          if(done) 'finishedAt':DateTime.now().toUtc().toIso8601String(),});
        if(done){await _downloader.finalizeContinuous(id,path);}
      } catch(e){state=state.copyWith(status:'$message；历史或临时数据清理未完成：$e');}
      finally {try{await IosBookTransfer.end();}finally{state=state.copyWith(isDownloading:false);}}
    }
  }

  Future<void> runPublication(Future<String> Function(void Function(String)) task) async {
    if (state.isDownloading) throw StateError('已有任务正在下载');
    state=DownloadState(isDownloading:true,status:'正在准备文件');
    try{
      final result=await task((message)=>state=state.copyWith(status:message));
      state=DownloadState(status:result,progress:1);
    }catch(_){
      state=DownloadState(status:'当前任务未完成，请在任务记录中查看');
      rethrow;
    }
  }

  Future<void> startDownload({
    String? reservedId, String? taskKind,
    required Book book,
    required DownloadFormat format,
    required String savePath,
    DownloadEpubOptions epubOptions = const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
  }) async {
    if (state.isDownloading) return;

    // 重置数据字段，开始新的下载
    state = DownloadState(isDownloading: true, status: '开始下载...');
    _reset(book, epubOptions, format == DownloadFormat.epub);

    final warnings = <String>[];
    final continuous = !kIsWeb && format == DownloadFormat.epub && epubOptions.paragraphReviews &&
      epubOptions.authorizedOnlineReviews && epubOptions.continuousRequests > 0;
    var pending = false;
    ReviewDiagnostics.record('task.route',{'revision':'rc22','entry':'download','selectedBudget':epubOptions.continuousRequests,'mode':continuous?'continuous':'single'});
    final record = <String, dynamic>{
      if(taskKind!=null)...{'taskKind':taskKind,'source':'qimao'},
      if(format==DownloadFormat.epub&&epubOptions.paragraphReviews&&epubOptions.authorizedOnlineReviews&&!kIsWeb) 'reviewTaskBudget':epubOptions.continuousRequests,
      if (continuous) 'rc19Continuous':true,
      'title': book.title, 'author': book.author, 'bookId': book.bookId, 'format': format.name,
      'requestedChapters': book.catalog.length, 'path': savePath,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'status': '进行中', 'progress': 0.0,
    };
    String? historyId;
    if (!kIsWeb) {
      try {
        if(reservedId!=null){
          await DownloadHistory.update(reservedId,record);
          historyId=reservedId;
        }else{
          historyId=await DownloadHistory.begin(record);
        }
      } catch (error) {
        state = DownloadState(status: '无法写入下载历史，请检查存储空间');
        return;
      }
    }
    // Serialize bounded progress checkpoints; finish waits for pending writes.
    Future<void> checkpoints = Future<void>.value();
    var lastCheckpoint = DateTime.now();
    var checkpointProgress = 0.0;
    var checkpointFailed = false;
    Map<String, dynamic>? prepared;
    void progressChanged(double value) {
      if (!value.isFinite) return;
      final progress = value.clamp(0.0, 1.0).toDouble();
      state = state.copyWith(progress: progress);
      final id = historyId;
      if (id == null || prepared != null || progress < checkpointProgress ||
          (progress - checkpointProgress < .1 &&
          DateTime.now().difference(lastCheckpoint) < const Duration(seconds: 5))) {
        return;
      }
      checkpointProgress = progress;
      lastCheckpoint = DateTime.now();
      final snapshot = <String, dynamic>{...record,
        'progress': progress, 'message': state.status, 'metrics': readMetrics?.call(),
        'updatedAt': lastCheckpoint.toUtc().toIso8601String()};
      checkpoints = checkpoints.then((_) async {
        try { await DownloadHistory.update(id, snapshot); }
        catch (_) { checkpointFailed = true; }
      });
    }
    try {
      await IosBookTransfer.begin();
      if (kIsWeb) {
        // --- Web 平台逻辑 ---
        final fileData = await _downloader.downloadBookForWeb(
          book: book,
          format: format,
          epubOptions: epubOptions,
          onEpubWarnings: warnings.addAll,
          onStatusUpdate: (status) => state = state.copyWith(status: status),
          onProgressUpdate: progressChanged,
        );
        // 下载成功后，将文件数据存入 state
        state = state.copyWith(
            status: warnings.isEmpty ? '下载成功！' : '已生成（部分内容不可用）：${warnings.join('；')}', data: fileData);
      } else {
        // --- 原生平台逻辑 ---
        await _downloader.downloadBook(
          book: book,
          format: format,
          epubOptions: epubOptions,
          onEpubWarnings: warnings.addAll,
          savePath: savePath,
          continuousTaskId: continuous ? historyId : null,
          onEpubPrepared: (bytes, metrics) async {
            final id = historyId;
            if (id == null || continuous) throw StateError('无法建立 EPUB 保存记录');
            await checkpoints;
            final intent = <String, dynamic>{
              ...record, 'source': 'qimao', 'outputCommitVersion': 2,
              'status': '待确认文件', 'preparedStatus': warnings.isEmpty ? '完成' : '部分完成',
              'bytes': bytes, 'outputSha256': metrics['outputEpubSha256'],
              'metrics': {...?readMetrics?.call(), ...metrics},
              'completedChapters': book.catalog.length,
              'reviewFinalized': warnings.isEmpty,
              if (warnings.isNotEmpty) 'message': warnings.join('；'),
            };
            await DownloadHistory.update(id, intent);
            prepared = intent;
          },
          onStatusUpdate: (status) => state = state.copyWith(status: status),
          onProgressUpdate: progressChanged,
        );
        state = state.copyWith(status: warnings.isEmpty ? '下载成功！' : '已生成（部分内容不可用）：${warnings.join('；')}');
      }
    } on ContinuousReviewPending catch (e) {
      pending = true;
      state = state.copyWith(status:e.reason);
    } catch (e) {
      ReviewDiagnostics.record('task.failed',{'revision':'rc22','entry':'download','kind':e.runtimeType.toString()});
      state = state.copyWith(status: '错误: 下载未完成，请检查网络、访问权限和存储空间');
    } finally {
      if (historyId != null) {
        await checkpoints;
        try {
          final done = !pending && state.progress >= 1 && !state.status.startsWith('错误:');
          record.addAll({
            'status': pending ? '暂停待导出' : done ? (warnings.isEmpty ? '完成' : '部分完成') : '失败',
            'message': state.status, 'progress': state.progress, 'metrics': readMetrics?.call(),
            'finishedAt': DateTime.now().toUtc().toIso8601String(),
            if (done && format == DownloadFormat.epub) 'completedChapters': book.catalog.length,
            if (done && format == DownloadFormat.epub && warnings.isEmpty) 'reviewFinalized': true,
            if (done && format != DownloadFormat.chapterTxt) 'bytes': await DownloadHistory.outputBytes(savePath),
            if (done && format != DownloadFormat.chapterTxt) 'outputModified': await DownloadHistory.outputModified(savePath),
          });
          // Never replace a durable intent with a late progress or failure
          // snapshot. A crash after rename is recoverable without a request.
          if (prepared == null) {
            await DownloadHistory.update(historyId, record);
          } else if (done) {
            final intent = prepared!;
            if (record['bytes'] != intent['bytes'] || record['outputModified'] == null) {
              throw StateError('成品已变化，保留待确认记录');
            }
            await DownloadHistory.update(historyId, {
              ...intent, ...record, 'metrics': intent['metrics'],
            }..remove('preparedStatus'));
          } else {
            state = state.copyWith(status: '文件尚未确认，请在下载历史核验成品');
          }
          if(done&&continuous){await _downloader.finalizeContinuous(historyId,savePath);}
          if (checkpointFailed) {
            state = state.copyWith(status: '${state.status}；部分中间进度未保存');
          }
        } catch (error) {
          state = state.copyWith(status: '${state.status}，历史记录未能保存，请刷新后核对文件');
        }
      }
      await IosBookTransfer.end();
      state = state.copyWith(isDownloading: false);
    }
  }
}

// Override only with a verified, authorized review source. Null means unsupported.
final downloadHistoryLoaderProvider = Provider<Future<List<Map<String, dynamic>>> Function()>((ref) => () => DownloadHistory.list(includeOutput: true));

final downloadReviewSourceProvider = Provider<DownloadReviewSource?>((ref) => null);

// Imported or explicitly retrieved response data stays in this app session.
final qimaoReviewSessionsProvider = StateProvider<Map<String, QimaoReviewSession>>((ref) => const {});

// Native consent is stored separately from EPUB defaults, and can be revoked.
final reviewConsentProvider = FutureProvider<bool>((ref) => DownloadSettings.loadReviewConsent());
// In-flight responses must not repopulate the session after a revoke and re-enable.
final reviewAccessRevisionProvider = StateProvider<int>((ref) => 0);
final autoReviewStatusProvider = StateProvider<Map<String, String>>((ref) => const {});
final verifiedPreviewProvider=StateProvider<Map<String,(DateTime,ReviewSort,QimaoBookReviews)>>((ref)=>const {});

/// Only reuse a complete preview from the same book, order and access session.
/// A smaller new quota always takes the provider prefix, never the display order.
QimaoBookReviews? reusableBookPreview(
  (DateTime, ReviewSort, QimaoBookReviews)? entry,
  String bookId,
  DownloadEpubOptions options,
) {
  if (entry == null || entry.$2 != options.sort || !options.bookReviews) return null;
  final age = DateTime.now().difference(entry.$1);
  final page = entry.$3;
  final rows = page.inSourceOrder;
  if (age.isNegative || age >= const Duration(minutes: 10) ||
      page.warning != null || page.totalInvalid || page.cursorInvalid ||
      page.skippedRows != 0 || page.pagesRead == null || page.received == null ||
      page.received! < rows.length || rows.length != page.reviews.length ||
      rows.any((row) => row.bookId != bookId || row.source != 'qimao-response' ||
          row.type != ReviewType.book)) {
    return null;
  }
  if (rows.length < options.bookReviewLimit && !page.sourceExhausted &&
      (page.nextId != null || page.evaluation.commentCount != rows.length)) {
    return null;
  }
  return page;
}

final Provider<Future<void> Function(Book)> autoBookReviewLoaderProvider = Provider<Future<void> Function(Book)>((ref) {
  final fetched = <String, DateTime>{};
  Future<void>? active;
  return (book) async {
    final revision = ref.read(reviewAccessRevisionProvider);
    bool expired() => revision != ref.read(reviewAccessRevisionProvider);
    if (!await ref.read(reviewConsentProvider.future) || expired()) return;
    if (ref.read(downloadProvider).isDownloading) return;
    final id = book.bookId;
    final previous = fetched[id];
    if (previous != null && DateTime.now().difference(previous) < const Duration(minutes: 10) &&
        ref.read(qimaoReviewSessionsProvider)[id]?.bookReviews != null) {
      return;
    }
    // Serialize selection requests. If the selection changed while waiting,
    // discard the obsolete request instead of fetching all search results.
    while (active != null) { await active; }
    if (ref.read(bookProvider).book?.bookId != id ||
        ref.read(downloadProvider).isDownloading ||
        !(await ref.read(reviewConsentProvider.future))) {
      return;
    }
    if (active != null || expired()) return;
    final finished = Completer<void>();
    active = finished.future;
    final status = ref.read(autoReviewStatusProvider.notifier);
    void setStatus(String message) {
      if (expired()) return;
      final entries = Map<String, String>.of(status.state)..remove(id);
      entries[id] = message;
      if (entries.length > 32) entries.remove(entries.keys.first);
      status.state = entries;
    }
    setStatus('正在自动加载评分与书评');
    try {
      final defaults = await DownloadSettings.load();
      final client = QimaoReviewClient();
      final (data, warning) = await QimaoReviewImport.loadBookPreview(id, defaults.bookReviewLimit, (cursor) async {
        if (!(await ref.read(reviewConsentProvider.future)) || expired() ||
            ref.read(bookProvider).book?.bookId != id ||
            ref.read(downloadProvider).isDownloading) {
          throw StateError('自动书评查询已停止');
        }
        return client.fetchBook(id, nextId: cursor, sort: defaults.sort == ReviewSort.hot ? '0' : '1');
      });
      if (!await ref.read(reviewConsentProvider.future) || expired() || ref.read(downloadProvider).isDownloading ||
          ref.read(bookProvider).book?.bookId != id) {
        return;
      }
      final provider = ref.read(qimaoReviewSessionsProvider.notifier);
      final entries = Map<String, QimaoReviewSession>.of(provider.state);
      entries[id] = (entries.remove(id) ?? const QimaoReviewSession()).withBook(data);
      // Evict only automatic previews, never a pending supplement with media.
      if (entries.length > 32) {
        final oldest = entries.entries.where((e) => e.key != id &&
          e.value.paragraphs.isEmpty && e.value.reviewImages.isEmpty).firstOrNull;
        if (oldest != null) entries.remove(oldest.key);
      }
      provider.state = entries;
      final preview=ref.read(verifiedPreviewProvider.notifier);
      final verified=Map<String,(DateTime,ReviewSort,QimaoBookReviews)>.of(preview.state)..remove(id);
      if(warning==null) verified[id]=(DateTime.now(),defaults.sort,data);
      if(verified.length>32) verified.remove(verified.keys.first);
      preview.state=verified;
      fetched.remove(id);
      fetched[id] = DateTime.now();
      if (fetched.length > 32) fetched.remove(fetched.keys.first);
      setStatus('已自动加载 ${data.reviews.length}/${defaults.bookReviewLimit} 条书评${data.sourceExhausted ? ' · 来源已读完' : warning == null ? '' : ' · $warning'}');
    } catch (_) {
      setStatus('评价来源暂不可用，正文搜索不受影响');
    } finally {
      if (!expired() && status.state[id] == '正在自动加载评分与书评') {
        status.state = Map.of(status.state)..remove(id);
      }
      active = null;
      finished.complete();
    }
  };
});

final downloadMetricsProvider = StateProvider<Map<String, Object?>>((ref) => const {});

/// Logic reads exact counters; only the visual observer is rate limited.
class DownloadMetricsBuffer {
  DownloadMetricsBuffer(this.show);
  final void Function(Map<String,Object?>) show;
  Map<String,Object?> _raw={};
  final _clock=Stopwatch()..start();
  int _lastShown=-500;
  Map<String,Object?> read()=>Map.of(_raw);
  void reset(Map<String,Object?> values){_raw=Map.of(values);_emit();}
  void _emit(){_lastShown=_clock.elapsedMilliseconds;show(Map.of(_raw));}
  void publish(Map<String,Object?> values){
    final oldPhase=_raw['reviewPhase'],oldBody=_raw['bodyPhase'];
    _raw.addAll(values);
    final terminal=values.containsKey('rc19StopReason')||values.containsKey('writtenParagraph')||
      values['reviewPhase']=='finished'||values['reviewPhase']=='paused'||values['reviewPhase']=='cached'||
      values['rc19HardStop']==true||values['rc24SoftStop']==true;
    if(terminal||_raw['reviewPhase']!=oldPhase||_raw['bodyPhase']!=oldBody||
      _clock.elapsedMilliseconds-_lastShown>=500){_emit();}
  }
}
final downloadMetricsBufferProvider=Provider<DownloadMetricsBuffer>((ref)=>
  DownloadMetricsBuffer((values)=>ref.read(downloadMetricsProvider.notifier).state=values));

// Keep the collector stable across task state updates, with an in-memory cache.
final qimaoCollectorProvider = Provider<QimaoReviewCollector>((ref) {
  final client = QimaoReviewClient();
  return QimaoReviewCollector(
    cancelNetwork:client.cancelActive,
    useCheckpoints: true,
    onMetrics: ref.read(downloadMetricsBufferProvider).publish,
    isAuthorized: DownloadSettings.loadReviewConsent,
    bookPage: (id, cursor, sort) => client.fetchBook(id, nextId: cursor,
      sort: sort == ReviewSort.hot ? '0' : '1'),
    bubbles: client.fetchBubbles,
    paragraphPage: (bookId, chapterId, paragraphId, cursor, sort) =>
      client.fetchParagraph(bookId, chapterId, paragraphId, nextId: cursor,
        hot: sort == ReviewSort.hot ? '1' : '0'),
  );
});
final qimaoEvaluationCacheProvider = StateProvider<Map<String, Map<String, String>>>((ref) => const {});
// Last automatic task results, separately from manually imported sessions.
final qimaoTaskReviewsProvider = StateProvider<Map<String, DownloadReviewData>>((ref) => const {});

/// Release only the completed book's session objects and persistent pages.
final finishReviewExportProvider = Provider<Future<void> Function(String)>((ref) {
  return (id) async {
    try { await ref.read(qimaoCollectorProvider).finishBook(id); }
    finally {
    final previews=ref.read(verifiedPreviewProvider.notifier);
    previews.state=Map.of(previews.state)..remove(id);
    final sessions=ref.read(qimaoReviewSessionsProvider.notifier);
    sessions.state=Map.of(sessions.state)..remove(id);
    final tasks=ref.read(qimaoTaskReviewsProvider.notifier);
    tasks.state=Map.of(tasks.state)..remove(id);
    final evaluations=ref.read(qimaoEvaluationCacheProvider.notifier);
    evaluations.state=Map.of(evaluations.state)..remove(id);
    final status=ref.read(autoReviewStatusProvider.notifier);
    status.state=Map.of(status.state)..remove(id);
    }
  };
});

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, DownloadState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return DownloadNotifier(BookDownloader(apiClient,
    onFinalReviewExport: ref.read(finishReviewExportProvider),
    onMetrics: ref.read(downloadMetricsBufferProvider).publish,
    continuousSource: (workspace,snapshot,status) async {
      final authorized=await DownloadSettings.loadReviewConsent();
      final book=snapshot.book, original=snapshot.options;
      if (original.commentImages && original.bookReviews &&
          (ref.read(qimaoReviewSessionsProvider)[book.bookId]?.reviewImages.isNotEmpty ?? false)) {
        throw const ContinuousReviewPending('已导入书评图片，请使用单轮模式完整导出；连续工作区尚不保存图片');
      }
      var bookDone=workspace.bookComplete;
      var evaluation=workspace.evaluation;
      final preview = reusableBookPreview(
        ref.read(verifiedPreviewProvider)[book.bookId], book.bookId, original);
      if (authorized && !bookDone && preview != null) {
        await workspace.persist(QimaoReviewImport.mergePages(preview.inSourceOrder, limit: original.bookReviewLimit));
        evaluation = {...evaluation, ...preview.evaluation.fields};
        bookDone=true;
      }
      if(ref.read(downloadReviewSourceProvider)!=null) throw const ContinuousReviewPending('自定义评论来源不支持此连续采集模式');
      final metrics=ref.read(downloadMetricsBufferProvider);
      await ContinuousReviewScheduler.run(workspace,snapshot,ref.read(qimaoCollectorProvider),
        bookDone:bookDone,evaluation:evaluation,status:status,
        readMetrics:metrics.read,publish:metrics.publish);
    },
    contextReviewSource: (book, chapters, options, status) async {
      if(!kIsWeb&&options.continuousRequests>0&&options.paragraphReviews&&options.authorizedOnlineReviews){
        throw StateError('连续任务不允许调用单轮来源入口');
      }
      final source = ref.read(downloadReviewSourceProvider);
      if (source != null && options.wantsReviews) return source(book, options);
      final revision = ref.read(reviewAccessRevisionProvider);
      final imported = ref.read(qimaoReviewSessionsProvider)[book.bookId]?.toDownload(book);
      if (!options.authorizedOnlineReviews || !(await ref.read(reviewConsentProvider.future)) ||
          revision != ref.read(reviewAccessRevisionProvider)) {
        return const DownloadReviewData();
      }
      final collector = ref.read(qimaoCollectorProvider);
      final result = await collector.collect(book, chapters, options, status);
      if (revision != ref.read(reviewAccessRevisionProvider)) {
        collector.clearCache();
        return const DownloadReviewData();
      }
      final snapshots = ref.read(qimaoTaskReviewsProvider.notifier);
      final valuesByBook = Map<String, DownloadReviewData>.of(snapshots.state)..remove(book.bookId);
      valuesByBook[book.bookId] = result;
      if (valuesByBook.length > 4) valuesByBook.remove(valuesByBook.keys.first);
      snapshots.state = valuesByBook;
      if (result.evaluationFields.isNotEmpty) {
        final cache = ref.read(qimaoEvaluationCacheProvider.notifier);
        final values = {...cache.state, book.bookId: result.evaluationFields};
        if (values.length > 32) values.remove(values.keys.first);
        cache.state = values;
      }
      // Preserve a previously imported scope if this request returned nothing for it.
      final liveParagraph = result.reviews.any((r) => r.chapterId != null);
      // Keep valid same-book preview rows when a later task obtains fewer.
      // Do not infer completeness from mixed snapshots.
      final bookRows = QimaoReviewImport.mergePages([
        ...result.reviews.where((r) => r.chapterId == null),
        if (!result.bookComplete)
          ...(imported?.reviews.where((r) => r.chapterId == null) ?? const []),
      ], limit: options.bookReviewLimit);
      final selected = <Review>[
        ...bookRows,
        ...result.reviews.where((r) => r.chapterId != null),
        if (!liveParagraph && !result.paragraphComplete)
          ...(imported?.reviews.where((r) => r.chapterId != null) ?? const []),
      ];
      return DownloadReviewData(reviews: List.unmodifiable(selected),
        images: {...result.images, ...BookReviewImages.rebind(imported?.images ?? const {}, selected)},
        evaluationFields: {...?imported?.evaluationFields, ...result.evaluationFields},
        bookComplete: result.bookComplete, paragraphComplete: result.paragraphComplete,
        paragraphSourceCounts: result.paragraphSourceCounts,
        sourceWarnings: [...result.sourceWarnings, if (!result.bookComplete || !result.paragraphComplete) ...?imported?.sourceWarnings]);
    },
    evaluationSource: (book) => {
      ...?ref.read(qimaoEvaluationCacheProvider)[book.bookId],
      ...?ref.read(qimaoReviewSessionsProvider)[book.bookId]?.bookReviews?.evaluation.fields,
    },
  ), resetMetrics: ref.read(downloadMetricsBufferProvider).reset,
    readMetrics: ref.read(downloadMetricsBufferProvider).read);
});