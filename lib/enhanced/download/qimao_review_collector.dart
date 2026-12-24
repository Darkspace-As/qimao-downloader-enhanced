import 'dart:convert';
import 'dart:async';
import 'review_network_error.dart';
import 'dart:collection';
import 'package:crypto/crypto.dart';
import '../../models/book.dart';
import '../reviews/review.dart';
import 'download_epub.dart';
import 'qimao_review_data.dart';
import 'review_diagnostics.dart';
import 'review_checkpoint.dart';
import 'paragraph_coverage.dart';
import 'paragraph_collection_plan.dart';

typedef BookPageReader = Future<Map<String, dynamic>> Function(String bookId, String? cursor, ReviewSort sort);
typedef BubbleReader = Future<Map<String, dynamic>> Function(String bookId, String chapterId, String contentMd5);
typedef ParagraphPageReader = Future<Map<String, dynamic>> Function(String bookId, String chapterId, String paragraphId, String? cursor, ReviewSort sort);

class MappedBubble {
  const MappedBubble(this.id, this.count, this.anchor);
  final String id;
  final int count;
  final ReviewAnchor anchor;
}

class BubbleMapping {
  const BubbleMapping(this.matches, this.unresolved, {this.malformedRows = 0,
    this.unresolvedReasons = const {}});
  final int malformedRows;
  final List<MappedBubble> matches;
  final List<String> unresolved;
  final Map<String,String> unresolvedReasons;

  /// Match only the original UTF-8 line. No whitespace normalization or
  /// first-match guesses: duplicated text and hash collisions stay unresolved.
  factory BubbleMapping.parse(String chapterId, String text, Map<String, dynamic> root) {
    if (root['errors'] != null || (root['code'] != null && root['code'].toString() != '0')) {
      throw const FormatException('气泡来源返回错误');
    }
    final data = QimaoReviewImport.object(root['data']);
    final chapters = data['chapters'];
    if (chapters is! List) throw const FormatException('气泡章节列表缺失');
    final matching = chapters.map(QimaoReviewImport.object)
      .where((c) => c['chapter_id'].toString() == chapterId).toList();
    if (matching.length != 1) throw const FormatException('气泡章节身份不明确');
    final bubbles = matching.single['bubbles'];
    if (bubbles is! List || bubbles.length > 10000) throw const FormatException('气泡列表无效');
    final lines = text.split('\n');
    final positions = <String, List<int>>{};
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim().isEmpty) continue;
      final id = md5.convert(utf8.encode(lines[i])).toString().substring(0, 8);
      positions.putIfAbsent(id, () => []).add(i);
      if (i < lines.length - 1 && lines[i].endsWith('\r')) {
        final canonical = md5.convert(utf8.encode(lines[i].substring(0,lines[i].length - 1))).toString().substring(0,8);
        if (canonical != id) positions.putIfAbsent(canonical,()=>[]).add(i);
      }
    }
    final matches = <MappedBubble>[];
    final unresolved = <String>[];
    final reasons = <String,String>{};
    var malformed = 0;
    final counts = <String, int>{};
    final conflicts = <String>{};
    for (final raw in bubbles) {
      if (raw is! Map<String, dynamic>) { malformed++; continue; }
      final id = raw['p'];
      final count = int.tryParse(raw['c']?.toString() ?? '');
      if (id is! String || !RegExp(r'^[0-9a-f]{8}$').hasMatch(id) ||
          count == null || count < 0) {
        malformed++;
        continue;
      }
      if (counts.containsKey(id) && counts[id] != count) {
        if (conflicts.add(id)) malformed++;
      } else {
        counts[id] = count;
      }
    }
    for (final entry in counts.entries) {
      final id = entry.key, count = entry.value;
      if (conflicts.contains(id) || count == 0) continue;
      final indices = positions[id];
      if (indices == null || indices.length != 1) {
        unresolved.add(id);
        reasons[id] = indices == null ? '原文哈希无匹配' : '原文重复或哈希冲突';
      } else {
        matches.add(MappedBubble(id, count, ReviewAnchor.capture(lines, indices.single)));
      }
    }
    return BubbleMapping(List.unmodifiable(matches), List.unmodifiable(unresolved), malformedRows: malformed, unresolvedReasons: Map.unmodifiable(reasons));
  }
}

/// In-memory index for one scheduler run over one verified immutable snapshot.
/// Historical coverage letters alone are never treated as verified evidence.
class ReviewTaskIndex {
  ReviewTaskIndex(this.book,this.chapters);
  final Book book;
  final Map<String,String> chapters;
  final _mappings=<(String,String),(String,BubbleMapping)>{};
  int _units=0;
  // Only explicitly started online tasks can enter one bounded revalidation pass.
  bool revalidate=false;
  final _freshPages=<String>{};
  bool mayRefresh(String id)=>revalidate&&!_freshPages.contains(id);
  void markFresh(String id)=>_freshPages.add(id);
  (String,BubbleMapping)? lookup(BookChapter chapter)=>_mappings[(chapter.id,chapter.contentMd5??'')];
  void remember(BookChapter chapter,String version,BubbleMapping mapping,{bool replace=false}){
    final key=(chapter.id,chapter.contentMd5??'');
    if(replace)_mappings.remove(key);
    if(_mappings.containsKey(key)||_mappings.length>=2048||mapping.malformedRows>0)return;
    final units=mapping.matches.fold<int>(mapping.unresolved.length*32,(n,m)=>n+64+
      m.anchor.text.length+(m.anchor.previousText?.length??0)+(m.anchor.nextText?.length??0));
    if(_units+units>2000000)return;
    _mappings[key]=(version,mapping);
    _units+=units;
  }
}

class _ReviewBudgetStop implements Exception {
  const _ReviewBudgetStop(this.reason);
  final String reason;
}

class QimaoReviewCollector {
  QimaoReviewCollector({required this.bookPage, required this.bubbles, required this.paragraphPage,
    this.maxRequests = 1000, this.maxPagesPerScope = 10, this.maxRows = 10000, this.maxTextUnits = 2000000,
    this.timeBudget = const Duration(minutes: 30), this.cacheTtl = const Duration(minutes: 10),
    this.minimumInterval = const Duration(milliseconds: 500), this.isAuthorized, this.useCheckpoints = false, this.onMetrics,this.cancelNetwork}) {
    if (maxRequests < 1 || maxPagesPerScope < 1 || maxRows < 1 || maxTextUnits < 1 ||
        timeBudget <= Duration.zero || cacheTtl < Duration.zero || minimumInterval < Duration.zero) {
      throw ArgumentError('Invalid review collection budget');
    }
  }
  final BookPageReader bookPage;
  final BubbleReader bubbles;
  final ParagraphPageReader paragraphPage;
  final int maxRequests, maxPagesPerScope, maxRows, maxTextUnits;
  final Duration timeBudget, cacheTtl, minimumInterval;
  final Future<bool> Function()? isAuthorized;
  final bool useCheckpoints;
  final void Function()? cancelNetwork;
  final void Function(Map<String, Object?>)? onMetrics;
  bool _active = false, _pauseRequested = false;
  bool get isActive => _active;
  bool get pauseRequested => _pauseRequested;
  void pause() { if (_active) _pauseRequested = true; }
  final _cache = <String, (DateTime, DownloadReviewData, Map<String, Object?>)>{};
  void clearCache() => _cache.clear();
  /// Finalization runs only after the collector has returned and output is verified.
  Future<void> finishBook(String bookId) async {
    if (_active) throw StateError('评论任务仍在运行');
    _cache.clear();
    await ReviewCheckpoint.clearScopes(ReviewSort.values.map((sort) =>
      ReviewCheckpoint.pageKey(['chapter-scoped-v2', bookId, sort.name])));
  }

  String _key(Book book, Map<String, String> chapters, DownloadEpubOptions options) =>
    sha256.convert(utf8.encode(jsonEncode([
      book.bookId, options.bookReviews, options.paragraphReviews, options.bookReviewLimit,
      options.paragraphReviewLimit, options.sort.name,
      if (options.paragraphReviews) for (final chapter in book.catalog)
        [chapter.id, chapter.contentMd5, sha256.convert(utf8.encode(chapters[chapter.id] ?? '')).toString()],
    ]))).toString();

  String _checkpointKey(Book book, DownloadEpubOptions options) =>
    ReviewCheckpoint.pageKey(['chapter-scoped-v2', book.bookId, options.sort.name]);

  String _chapterVersion(BookChapter chapter, String text) =>
    ReviewCheckpoint.pageKey([chapter.id, chapter.contentMd5, text]);

  Future<DownloadReviewData> collect(Book book, Map<String, String> chapters, DownloadEpubOptions options,
      void Function(String)? status, {int? taskRequestLimit, Duration? taskTimeBudget,
        Future<void> Function()? beforeNetwork, Future<void> Function(List<Review>)? persistRows,ReviewTaskIndex? taskIndex}) async {
    if(taskIndex!=null&&(!identical(taskIndex.book,book)||!identical(taskIndex.chapters,chapters)))throw ArgumentError('任务索引与快照不一致');
    if (taskRequestLimit != null && (taskRequestLimit < 1 || taskRequestLimit > 1000)) throw ArgumentError('任务额度无效');
    if (_active) throw StateError('已有评论收录任务');
    _active = true;
    _pauseRequested = false;
    try { return await _collect(book, chapters, options, status, taskRequestLimit ?? maxRequests,
      taskTimeBudget ?? timeBudget, beforeNetwork, persistRows,taskIndex); }
    finally { _active = false; _pauseRequested = false; }
  }

  Future<DownloadReviewData> _collect(Book book, Map<String, String> chapters, DownloadEpubOptions options,
      void Function(String)? status, int requestLimit, Duration durationLimit,
      Future<void> Function()? beforeNetwork, Future<void> Function(List<Review>)? persistRows,ReviewTaskIndex? taskIndex) async {
    if (!options.authorizedOnlineReviews || (isAuthorized != null && !await isAuthorized!())) {
      if (beforeNetwork != null) {
        onMetrics?.call({'rc19HardStop':true,'paused':false,'requests':0,
          'stopReason':'评论授权已关闭','bookComplete':false,'paragraphComplete':false,
          'rc24SoftStop':false,'rc24NetworkStop':null,'rc24ChapterErrors':<String,String>{},
          'rc24NetworkMs':0,'rc24WaitMs':0,'rc24ReusedMappings':0,'rc24SkippedCompleted':0,'rc24NewCheckpointPages':0});
        return const DownloadReviewData(sourceWarnings:['评论授权已关闭']);
      }
      return const DownloadReviewData();
    }
    options.validate();
    final plan = options.collectionPlan;
    final scanOnly = plan?.scanOnly == true;
    final key = beforeNetwork==null&&plan==null?_key(book, chapters, options):null;
    final cached = key==null?null:_cache[key];
    if (beforeNetwork == null && plan == null && cached != null && DateTime.now().difference(cached.$1) < cacheTtl) {
      onMetrics?.call({...cached.$3, 'reviewPhase': 'cached', 'bookRequests': 0, 'bubbleRequests': 0, 'paragraphRequests': 0, 'bookCollected': cached.$2.reviews.where((r) => r.chapterId == null).length, 'paragraphCollected': cached.$2.reviews.where((r) => r.chapterId != null).length, 'requests': 0, 'requestLimit': requestLimit, 'bookComplete': cached.$2.bookComplete, 'paragraphComplete': cached.$2.paragraphComplete,
        'bookRatingsCollected': cached.$2.reviews.where((r) => r.isRatingOnly).length,
        'bookTextCollected': cached.$2.reviews.where((r) => r.chapterId == null && !r.isRatingOnly).length,
        'bookCompletion': !options.bookReviews ? 'disabled' : cached.$2.reviews.where((r) => r.chapterId == null).length >= options.bookReviewLimit ? 'target' : 'source',
        'checkedChapters': options.paragraphReviews ? book.catalog.length : 0, 'fullyCoveredChapters': options.paragraphReviews ? book.catalog.length : 0,
        'coveredChapters': cached.$2.reviews.map((r) => r.chapterId).whereType<String>().toSet().length});
      status?.call('使用本次会话已核验的评论缓存');
      return cached.$2;
    }
    final checkpoint = useCheckpoints ? await ReviewCheckpoint.open(_checkpointKey(book, options)) : null;
    ReviewDiagnostics.record('checkpoint.open', {'bookId': book.bookId, 'schema': 'chapter-scoped-v2', 'storedPages': checkpoint?.pageCount ?? 0, 'enabled': useCheckpoints});
    final clock = Stopwatch()..start();
    var lastStatus=-500;
    void showStatus(String message){
      if(clock.elapsedMilliseconds-lastStatus<500)return;
      lastStatus=clock.elapsedMilliseconds;
      status?.call(message);
    }
    final checkpointStart=checkpoint?.pageCount??0;
    var reusedMappings=0,skippedCompleted=0;
    var reusedPages = 0, bookCacheHits = 0, bubbleCacheHits = 0, paragraphCacheHits = 0;
    var checkpointFailed = false;
    var bookIssue = false;
    var bookRatingOnlyRows = 0, bookRatingsWritten = 0;
    var ratingCandidates = <Review>[];
    var bookSourceExhausted = false;
    var bookTerminalObserved = false;
    var bookCompletion = options.bookReviews ? 'partial' : 'disabled';
    var bookRequests = 0, bubbleRequests = 0, paragraphRequests = 0;
    var discoveredParagraphScopes = 0;
    final coveredChapters = <int>{};
    final fullyCoveredChapters = <int>{};
    final completeByChapter = <int, int>{};
    final sourceCounts = <(String, int, String), int>{};
    final chapterStates = List.filled(book.catalog.length, 'U');
    var knownSourceRows = 0, knownTargetRows = 0;
    var existingMatchedRows = 0, satisfiedByExisting = 0, plannedGapRows = 0;
    final unmatchedReport = <String>[];
    String? scopeStopReason;
    String? stopReason;
    String? bookStopReason;
    ReviewDiagnostics.record('collect.start', {'bookId': book.bookId, 'chapters': book.catalog.length, 'target': options.bookReviewLimit, 'paragraphLimit': options.paragraphReviewLimit, 'requestLimit': requestLimit});
    var requests = 0;
    var textUnits = 0;
    var stopped = false;
    ReviewNetworkKind? networkStop;
    final chapterErrors=<String,String>{};
    var networkMs=0,waitMs=0;
    var verifiedFreshPages=0,revalidatedPages=0,terminalGapScopes=0,hashMissing=0,ambiguous=0;
    var unresolvedCount = 0, malformedCount = 0, checkedChapters = 0;
    var completedParagraphScopes = 0, attemptedParagraphScopes = 0;
    String? firstFormatIssue;
    var lastRequest = Duration.zero;
    final rows = <Review>[];
    final notes = <String>[];
    var evaluation = const BookEvaluation();
    final bookCursors = <String>{};
    var bookComplete = !options.bookReviews;
    var paragraphComplete = !options.paragraphReviews;

    var bookRows = 0, paragraphRows = 0;
    void publish({String phase = 'collecting', Map<String, Object?> extra = const {}}) {
      onMetrics?.call({'reviewPhase': phase, 'bookCollected': bookRows,
        'paragraphCollected': paragraphRows, 'checkedChapters': checkedChapters,
        'completedParagraphScopes': completedParagraphScopes, 'attemptedParagraphScopes': attemptedParagraphScopes,
        'discoveredParagraphScopes': discoveredParagraphScopes, 'coveredChapters': coveredChapters.length,
        'fullyCoveredChapters': fullyCoveredChapters.length, 'bookRequests': bookRequests,
        'bubbleRequests': bubbleRequests, 'paragraphRequests': paragraphRequests, 'bookCompletion': bookCompletion,
        'requests': requests, 'requestLimit': requestLimit, 'timeLimitSeconds':durationLimit.inSeconds, 'reusedPages': reusedPages,
        'unresolved': unresolvedCount, 'malformed': malformedCount,
        'bookComplete': bookComplete, 'paragraphComplete': paragraphComplete,
        'bookRatingOnlyRows': bookRatingOnlyRows, 'bookRatingsCollected': bookRatingsWritten,
        'bookTextCollected': bookRows - bookRatingsWritten,
        'checkpointFailed': checkpointFailed, 'paused': _pauseRequested,
        'elapsedMs': clock.elapsedMilliseconds, 'bookStopReason': bookStopReason, 'stopReason': stopReason, ...extra});
    }
    publish();

    Future<Map<String, dynamic>> request(Future<Map<String, dynamic>> Function() read) async {
      if (isAuthorized != null && !await isAuthorized!()) {
        stopped = true;
        throw StateError('已关闭评论访问授权');
      }
      if (_pauseRequested) { stopped = true; throw StateError('已暂停评论收录'); }
      if (stopped) throw StateError('评论收录已停止');
      if (requests >= requestLimit || clock.elapsed >= durationLimit) {
        stopReason = requests >= requestLimit ? '达到请求预算' : '达到时间预算';
        throw _ReviewBudgetStop(stopReason!);
      }
      if (requests > 0) {
        final delay = minimumInterval - (clock.elapsed - lastRequest);
        if (delay > Duration.zero) {
          final wait=Stopwatch()..start();
          await Future<void>.delayed(delay);
          waitMs+=wait.elapsedMilliseconds;
        }
      }
      if (_pauseRequested || (isAuthorized != null && !await isAuthorized!())) {
        stopped = true;
        throw StateError('评论收录已暂停或授权已关闭');
      }
      final remaining = durationLimit - clock.elapsed;
      if (remaining <= Duration.zero) {
        stopReason = '达到时间预算';
        throw _ReviewBudgetStop(stopReason!);
      }
      await beforeNetwork?.call(); // durable debit before any online request
      if (_pauseRequested || (isAuthorized != null && !await isAuthorized!())) {
        stopped=true;
        throw StateError('评论收录已暂停或授权已关闭');
      }
      final afterDebitRemaining=durationLimit-clock.elapsed;
      if(afterDebitRemaining<=Duration.zero){
        stopReason='达到时间预算';
        throw _ReviewBudgetStop(stopReason!);
      }
      requests++;
      publish();
      final networkClock=Stopwatch()..start();
      try {
        return await read().timeout(afterDebitRemaining < const Duration(seconds: 36) ? afterDebitRemaining : const Duration(seconds: 36));
      } on FoldedReviewParameterException {
        // A confirmed local parameter error ends the book scope, not all scopes.
        rethrow;
      } on ReviewNetworkException catch(e){
        networkStop=e.kind;
        stopReason=e.kind.name;
        stopped=true; // End this online run; no automatic retry after transport failure.
        ReviewDiagnostics.record('collect.networkStop',{'bookId':book.bookId,'kind':e.kind.name,
          'status':e.statusCode,'retryAfterSeconds':e.retryAfter?.inSeconds,'soft':e.isSoft});
        if(e.isSoft)throw _ReviewBudgetStop(e.kind.name);
        rethrow;
      } on TimeoutException {
        cancelNetwork?.call();
        networkStop=ReviewNetworkKind.totalTimeout;
        stopReason=ReviewNetworkKind.totalTimeout.name;
        stopped=true;
        ReviewDiagnostics.record('collect.networkStop',{'bookId':book.bookId,'kind':stopReason,'soft':true});
        throw _ReviewBudgetStop(stopReason!);
      } catch (_) {
        // Do not retry or switch identity on transport or permission failures.
        stopped = true;
        rethrow;
      } finally {
        networkMs+=networkClock.elapsedMilliseconds;
        lastRequest = clock.elapsed;
      }
    }
    Future<T> verifiedPage<T>(List<Object?> scope, Future<Map<String, dynamic>> Function() read,
        T Function(Map<String, dynamic>) parse, bool Function(T) cacheable,
        {bool allowNetwork = true, String limitReason = '达到本次分页上限',bool Function(T)? revalidateCached}) async {
      if (_pauseRequested || (isAuthorized != null && !await isAuthorized!())) {
        stopped = true;
        throw StateError('评论收录已暂停或授权已关闭');
      }
      final id = ReviewCheckpoint.pageKey(scope);
      final saved = await checkpoint?.readStoredPage(id);
      var refresh=false;
      if (saved != null) {
        try {
          final parsed = parse(saved);
          if (cacheable(parsed)) {
            refresh=allowNetwork&&!stopped&&requests<requestLimit&&clock.elapsed<durationLimit&&
              taskIndex?.mayRefresh(id)==true&&revalidateCached?.call(parsed)==true;
            if(!refresh){
            reusedPages++;
            switch (scope.first) {
              case 'book': bookCacheHits++;
              case 'bubble': bubbleCacheHits++;
              case 'paragraph': paragraphCacheHits++;
            }
            return parsed;
            }
          }
        } catch (_) { /* invalid cache is not trusted */ }
        // Keep the old page until a fresh validated response replaces it.
        if(!refresh)await checkpoint?.discardStoredPage(id);
      }
      if (!allowNetwork) throw _ReviewBudgetStop(limitReason);
      final before = requests;
      late Map<String, dynamic> raw;
      try {
        raw = await request(read);
        taskIndex?.markFresh(id);
        if(refresh)revalidatedPages++;
      }
      finally {
        final used = requests - before;
        switch (scope.first) {
          case 'book': bookRequests += used;
          case 'bubble': bubbleRequests += used;
          case 'paragraph': paragraphRequests += used;
        }
      }
      final parsed = parse(raw);
      final valid=cacheable(parsed);
      if(valid)verifiedFreshPages++;
      if (checkpoint != null && valid) {
        if (!await checkpoint.savePage(id, raw)) checkpointFailed = true;
      }
      return parsed;
    }
    void note(String value) {
      if (notes.length < 8 && !notes.contains(value)) notes.add(value);
    }
    Object identity(Review r) => r.id != null ? ('id', r.id!) : ('legacy', r.nickname, r.body);
    Future<bool> collectPages(int limit, Future<(List<Review>, String?)> Function(String?, bool) page,
        {required bool retain, int? Function()? expectedCount, bool Function()? terminalComplete,
        int? freshPageLimit, Set<String> existingIds = const {}, bool paragraphScope=false}) async {
      scopeStopReason = null;
      final startRequests = requests;
      final seen = <String>{};
      final identities = <Object>{for (final id in existingIds) ('id',id)};
      String? cursor;
      var kept = existingIds.length;
      // Replaying already-verified local pages must not consume this run's
      // fresh-page allowance. Bound traversal independently and reject cycles.
      for (var i = 0; i < maxPagesPerScope + ReviewCheckpoint.maxPages; i++) {
        late (List<Review>, String?) result;
        try {
          result = await page(cursor, requests - startRequests < (freshPageLimit ?? maxPagesPerScope));
        } on _ReviewBudgetStop catch (error) {
          scopeStopReason = error.reason;
          return false;
        }
        final accepted = <Review>[];
        for (final review in result.$1) {
          if (kept >= limit || !retain) break;
          if (!identities.add(identity(review))) continue;
          final units = (review.body?.length ?? 0) + (review.nickname?.length ?? 0) + (review.anchor?.text.length ?? 0) + (review.anchor?.previousText?.length ?? 0) + (review.anchor?.nextText?.length ?? 0);
          if (rows.length >= maxRows || textUnits + units > maxTextUnits) {
            stopped = true;
            if (accepted.isNotEmpty) await persistRows?.call(accepted);
            return false;
          }
          textUnits += units;
          rows.add(review);
          accepted.add(review);
          kept++;
          if (review.chapterId == null) { bookRows++; } else { paragraphRows++; }
        }
        if (accepted.isNotEmpty) await persistRows?.call(accepted);
        publish();
        final next = result.$2;
        if (next != null && !seen.add(next)) {
          // Do not persist a cycle as a resumable chain; keep the valid rows
          // already obtained this run. Clearing a cycle's task is explicit.
          note('来源重复分页游标，已停止当前范围');
          return false;
        }
        if (!retain || kept >= limit) return true;
        if (next == null) {
          if (terminalComplete?.call() == true) return true;
          final expected = expectedCount?.call();
          final complete=expected != null && kept >= (expected < limit ? expected : limit);
          if(!complete&&paragraphScope)scopeStopReason='来源返回数量不足且未提供后续游标';
          return complete;
        }
        cursor = next;
      }
      return false;
    }

    var bookPagesComplete = false;
    if (!scanOnly && (plan == null || options.bookReviews)) {
    try {
      showStatus('正在获取评分、评价人数及书评');
      bookPagesComplete = await collectPages(options.bookReviewLimit, (cursor, allowNetwork) async {
        final parsed = await verifiedPage(['book', 'folded-v2', cursor],
          () => bookPage(book.bookId, cursor, options.sort),
          (raw) => QimaoReviewImport.book(book.bookId, raw),
          (parsed) => !parsed.cursorInvalid && parsed.skippedRows == 0 &&
            (parsed.nextId == null || !bookCursors.contains(parsed.nextId)), allowNetwork: allowNetwork);
        bookSourceExhausted = parsed.sourceExhausted;
        bookTerminalObserved = parsed.nextId == null && !parsed.cursorInvalid;
        bookRatingOnlyRows += parsed.ratingOnlyRows;
        ratingCandidates = QimaoReviewImport.mergePages([...ratingCandidates, ...parsed.ratingOnlyReviews], limit: options.bookReviewLimit);
        if (parsed.cursorInvalid) {
          bookStopReason = '来源书评分页游标格式异常';
        } else if (parsed.nextId == null) {
          bookStopReason = '来源未提供更多书评游标';
        }
        if (parsed.nextId != null && !bookCursors.add(parsed.nextId!)) {
          bookIssue = true;
          bookStopReason = '来源重复分页游标';
        }
        if (cursor == null) evaluation = parsed.evaluation;
        if (parsed.cursorInvalid) { bookIssue = true; note('书评分页游标格式异常，已保留有效书评'); }
        if (parsed.skippedRows > 0) { bookIssue = true; note('部分书评记录格式异常，已跳过'); }
        return (parsed.reviews, parsed.nextId);
      }, retain: options.bookReviews, expectedCount: () => evaluation.commentCount,
        terminalComplete: () => bookSourceExhausted && !bookIssue);
    } on FoldedReviewParameterException {
      bookIssue = true;
      bookStopReason = '折叠书评参数错误（44010102），段评仍可独立核验';
      note(bookStopReason!);
      ReviewDiagnostics.record('book.scopeFailure', {'bookId': book.bookId,
        'businessCode': FoldedReviewParameterException.code, 'paragraphsMayContinue': true});
    } catch (_) {
      stopped = true;
      bookIssue = true;
      bookStopReason = _pauseRequested ? '书评收录已暂停' : stopReason ?? '书籍评价请求失败或响应异常';
      note(bookStopReason!);
    }
    }
    // Finalize the valid rows even when a later page failed.
    if (options.bookReviews) {
      final existing = rows.where((r) => r.chapterId == null).toList();
      final candidates = QimaoReviewImport.selectBookEvaluations([...existing, ...ratingCandidates], limit: options.bookReviewLimit);
      rows.removeWhere((r) => r.chapterId == null);
      for (final review in candidates) {
        if (review.isRatingOnly) {
          final units = (review.nickname?.length ?? 0);
          if (rows.length >= maxRows || textUnits + units > maxTextUnits) {
            bookIssue = true;
            stopped = true;
            note('达到评论内存保护上限');
            break;
          }
          textUnits += units;
        }
        rows.add(review);
      }
      await persistRows?.call(List.unmodifiable(rows.where((r) => r.type == ReviewType.book)));
      bookRows = rows.length;
      bookRatingsWritten = rows.where((r) => r.isRatingOnly).length;
    }
    final reportedBookTotal = evaluation.commentCount;
    // The generic page collector counts written reviews only. At a verified
    // terminal observation, include real unique rating-only records in its
    // comparison against the source's evaluation count.
    if (options.bookReviews && bookTerminalObserved && !bookIssue &&
        reportedBookTotal != null && bookRows >= reportedBookTotal) {
      bookPagesComplete = true;
    }
    if (options.bookReviews && bookPagesComplete && bookRows < options.bookReviewLimit &&
        reportedBookTotal != null && bookRows < reportedBookTotal) {
      bookIssue = true;
      bookStopReason = '来源结束但书评数量低于已报告总数';
    }
    if (options.bookReviews && reportedBookTotal == 0 && bookRows > 0 &&
        bookRows < options.bookReviewLimit) {
      bookIssue = true;
      bookStopReason = '来源报告零条但返回了有效评价，数量存在冲突';
    }
    bookComplete = !options.bookReviews || (!bookIssue && (bookPagesComplete || bookRows >= options.bookReviewLimit));
    bookCompletion = !options.bookReviews ? 'disabled' : !bookComplete ? 'partial' : bookRows >= options.bookReviewLimit ? 'target' : 'source';
    if (!bookComplete) {
      bookStopReason = scopeStopReason ?? bookStopReason ?? '书评未达到本次收录上限';
      note(bookStopReason!);
      if (bookRatingOnlyRows > 0 && bookRatingsWritten == 0) note('来源含无文字评分，文字优先收录');
    } else { bookStopReason = null; }
    if (!scanOnly && (plan == null || options.bookReviews) && (evaluation.score == null || (evaluation.peopleCount == null && evaluation.peopleCountDisplay == null))) {
      note('评分或评价人数未返回');
    }
    publish();
    if (options.paragraphReviews) {
      paragraphComplete = true;
      final remaining = requestLimit - requests;
      final softQuota = plan?.bubbleBudget(remaining,book.catalog.length) ?? (remaining + 1) ~/ 2;
      // A single explicitly bounded continuous task can scan all affordable chapters.
      final bubbleQuota = beforeNetwork == null ? softQuota :
        book.catalog.length < softQuota ? book.catalog.length : softQuota;
      final queue = Queue<({int index, BookChapter chapter, String version, BubbleMapping mapping, int next})>();
      for (final i in plan?.chapterOrder(book.catalog.length) ?? List.generate(book.catalog.length,(i)=>i)) {
        if (stopped || _pauseRequested || rows.length >= maxRows) {
          paragraphComplete = false;
          break;
        }
        final chapter = book.catalog[i];
        final hash = chapter.contentMd5;
        final text = chapters[chapter.id];
        if (hash == null || text == null) {
          paragraphComplete = false;
          chapterStates[i] = 'E';
          note('部分章节缺少目录校验值或原文');
          continue;
        }
        final cachedMapping=taskIndex?.lookup(chapter);
        final chapterVersion=cachedMapping?.$1??_chapterVersion(chapter,text);
        final refreshMapping=cachedMapping!=null&&cachedMapping.$2.unresolvedReasons.containsValue('原文哈希无匹配')&&
          taskIndex?.mayRefresh(ReviewCheckpoint.pageKey(['bubble',chapterVersion]))==true;
        final indexed=refreshMapping?null:cachedMapping;
        showStatus('正在核验段评气泡 ${i + 1}/${book.catalog.length} 章');
        try {
          final BubbleMapping mapping = indexed?.$2??await verifiedPage<BubbleMapping>(['bubble', chapterVersion],
            () => bubbles(book.bookId, chapter.id, hash),
            (raw) => BubbleMapping.parse(chapter.id, text, raw),
            (parsed) => parsed.malformedRows == 0,
            allowNetwork: bubbleRequests < bubbleQuota || discoveredParagraphScopes == 0,
            limitReason: '本次气泡核验配额已用尽',
            revalidateCached:(parsed)=>parsed.unresolvedReasons.containsValue('原文哈希无匹配'));
          if(indexed!=null){reusedMappings++;}else{taskIndex?.remember(chapter,chapterVersion,mapping,replace:refreshMapping);}
          if (mapping.unresolved.isNotEmpty || mapping.malformedRows > 0) {
            paragraphComplete = false;
            unresolvedCount += mapping.unresolved.length;
            malformedCount += mapping.malformedRows;
            final missing = mapping.unresolvedReasons.values.where((v)=>v == '原文哈希无匹配').length;
            hashMissing+=missing;ambiguous+=mapping.unresolved.length-missing;
            if (unmatchedReport.length < 100) {
              unmatchedReport.add('本轮范围内第 ${i+1} 章：哈希无匹配 $missing；重复/冲突 ${mapping.unresolved.length-missing}；格式异常 ${mapping.malformedRows}');
            }
          }
          checkedChapters++;
          chapterStates[i] = mapping.unresolved.isNotEmpty || mapping.malformedRows > 0 ? 'A' : mapping.matches.isEmpty ? 'N' : 'P';
          discoveredParagraphScopes += mapping.matches.length;
          if (mapping.matches.isNotEmpty) {
            for (final match in mapping.matches) {
              sourceCounts[(chapter.id, match.anchor.index, match.anchor.hash)] = match.count;
              knownSourceRows += match.count;
              final target = match.count < options.paragraphReviewLimit ? match.count : options.paragraphReviewLimit;
              knownTargetRows += target;
              final count = plan?.existing(book.bookId,chapter.id,match.anchor).length ?? 0;
              existingMatchedRows += count;
              plannedGapRows += plan?.gap(match.count,options.paragraphReviewLimit,count) ?? target;
            }
            if(!scanOnly&&mapping.unresolved.isEmpty&&mapping.malformedRows==0&&mapping.matches.every((m)=>
                (plan?.existing(book.bookId,chapter.id,m.anchor).length??0)>=(m.count<options.paragraphReviewLimit?m.count:options.paragraphReviewLimit))){
              skippedCompleted++;
              satisfiedByExisting+=mapping.matches.length;
              completedParagraphScopes+=mapping.matches.length;
              fullyCoveredChapters.add(i);
              chapterStates[i]='C';
              publish();
              continue;
            }
            // Keep cross-chapter fairness; within each chapter prioritize the
            // highest expected usable yield, with original order as tie break.
            final ranked = mapping.matches.toList()..sort((a, b) {
              final aYield = a.count < options.paragraphReviewLimit ? a.count : options.paragraphReviewLimit;
              final bYield = b.count < options.paragraphReviewLimit ? b.count : options.paragraphReviewLimit;
              final aGap = plan == null ? aYield : plan.gap(a.count,options.paragraphReviewLimit,plan.existing(book.bookId,chapter.id,a.anchor).length);
              final bGap = plan == null ? bYield : plan.gap(b.count,options.paragraphReviewLimit,plan.existing(book.bookId,chapter.id,b.anchor).length);
              final order = plan?.strategy == ParagraphCollectionStrategy.custom ? 0 :
                plan?.strategy == ParagraphCollectionStrategy.popular ? b.count.compareTo(a.count) :
                plan?.strategy == ParagraphCollectionStrategy.complete ? aGap.compareTo(bGap) : bGap.compareTo(aGap);
              return order == 0 ? a.anchor.index.compareTo(b.anchor.index) : order;
            });
            if (!scanOnly) {
            queue.add((index: i, chapter: chapter, version: chapterVersion,
              mapping: BubbleMapping(ranked, mapping.unresolved, malformedRows: mapping.malformedRows), next: 0));
            }
          } else if (mapping.unresolved.isEmpty && mapping.malformedRows == 0) {
            fullyCoveredChapters.add(i);
          }
          publish();
          ReviewDiagnostics.record('bubble.match', {'bookId': book.bookId, 'chapter': i + 1,
            'matched': mapping.matches.length, 'unresolved': mapping.unresolved.length, 'malformedRows': mapping.malformedRows});
        } on _ReviewBudgetStop {
          // Keep U/P rather than introducing an incompatible coverage symbol.
          paragraphComplete = false;
          if(networkStop!=null){chapterErrors['$i']=networkStop!.name;break;}
        } on FormatException catch (error) {
          paragraphComplete = false;
          chapterStates[i] = 'E';
          firstFormatIssue ??= error.message;
          ReviewDiagnostics.record('bubble.formatError', {'bookId': book.bookId, 'chapter': i + 1, 'kind': error.message});
          if (stopped) { note('来源请求失败，停止后续收录'); break; }
          malformedCount++;
        } catch (_) {
          paragraphComplete = false;
          stopped = true;
          chapterStates[i] = 'E';
          note('章节来源请求失败，停止后续收录并保留已取得内容');
          break;
        }
      }
      if (plan?.strategy == ParagraphCollectionStrategy.popular && !scanOnly) {
        final ranked = queue.toList()..sort((a,b) {
          int peak(List<MappedBubble> matches) => matches.fold<int>(0,(n,m)=>m.count > n ? m.count : n);
          final order = peak(b.mapping.matches).compareTo(peak(a.mapping.matches));
          return order == 0 ? a.index.compareTo(b.index) : order;
        });
        queue..clear()..addAll(ranked);
      }
      // Round-robin by chapter: give each discovered chapter a chance before
      // reading another paragraph from a very popular early chapter.
      while (queue.isNotEmpty && !stopped && !_pauseRequested && rows.length < maxRows &&
          attemptedParagraphScopes < maxRows) {
        final work = queue.removeFirst();
        final j = work.next;
        if (j + 1 < work.mapping.matches.length) {
          queue.add((index: work.index, chapter: work.chapter, version: work.version,
            mapping: work.mapping, next: j + 1));
        }
        final match = work.mapping.matches[j];
        final chapter = work.chapter;
        final limit = match.count < options.paragraphReviewLimit ? match.count : options.paragraphReviewLimit;
        final existingIds = plan?.existing(book.bookId,chapter.id,match.anchor) ?? const <String>{};
        if (existingIds.length >= limit) {
          satisfiedByExisting++;
          completedParagraphScopes++;
          final done = (completeByChapter[work.index] ?? 0) + 1;
          completeByChapter[work.index] = done;
          if (done == work.mapping.matches.length && work.mapping.unresolved.isEmpty && work.mapping.malformedRows == 0) {
            fullyCoveredChapters.add(work.index);
            chapterStates[work.index] = 'C';
          }
          continue;
        }
        final paragraphCursors = <String>{};
        // Uncached scopes cannot start after budget exhaustion. Cached scopes
        // remain eligible so a supplemental EPUB never drops earlier valid pages.
        if ((requests >= requestLimit || clock.elapsed >= durationLimit) &&
            await checkpoint?.readStoredPage(ReviewCheckpoint.pageKey(['paragraph', work.version, match.id, null])) == null) {
          paragraphComplete = false;
          continue;
        }
        showStatus('段评 ${work.index + 1}/${book.catalog.length} 章 · ${j + 1}/${work.mapping.matches.length} 段');
        attemptedParagraphScopes++;
        var scopeIssue = false;
        final beforeRows = paragraphRows;
        // Under a scarce remaining budget, leave room for the next discovered
        // scopes. Cached pages do not consume the fresh-page allowance.
        final fairLimit = queue.isNotEmpty && requestLimit - requests <= queue.length + 1 ? 1 : maxPagesPerScope;
        try {
          final complete = await collectPages(limit, (cursor, allowNetwork) async {
            final parsed = await verifiedPage(['paragraph', work.version, match.id, cursor],
              () => paragraphPage(book.bookId, chapter.id, match.id, cursor, options.sort),
              (raw) => QimaoReviewImport.paragraph(book: book, chapterId: chapter.id,
                paragraphId: match.id, anchor: match.anchor, preferTimeZone: options.sort == ReviewSort.newest, root: raw),
              (parsed) => !parsed.cursorInvalid && parsed.skippedRows == 0 &&
                (parsed.nextId == null || !paragraphCursors.contains(parsed.nextId)), allowNetwork: allowNetwork,
              revalidateCached:(parsed)=>parsed.nextId==null&&
                {...existingIds,...parsed.reviews.map((r)=>r.id).whereType<String>()}.length<limit);
            if (parsed.nextId != null) paragraphCursors.add(parsed.nextId!);
            if (parsed.cursorInvalid) { scopeIssue = true; paragraphComplete = false; note('部分段评分页游标格式异常'); }
            if (parsed.skippedRows > 0) {
              scopeIssue = true;
              malformedCount += parsed.skippedRows;
              paragraphComplete = false;
            }
            return (parsed.reviews, parsed.nextId);
          }, retain: true, expectedCount: () => match.count, freshPageLimit: fairLimit, existingIds: existingIds,paragraphScope:true);
          if (complete && !scopeIssue) {
            completedParagraphScopes++;
            final done = (completeByChapter[work.index] ?? 0) + 1;
            completeByChapter[work.index] = done;
            if (done == work.mapping.matches.length && work.mapping.unresolved.isEmpty && work.mapping.malformedRows == 0) {
              fullyCoveredChapters.add(work.index);
              chapterStates[work.index] = 'C';
            }
          } else {
            paragraphComplete = false;
            if (scopeIssue) chapterStates[work.index] = 'A';
            if(networkStop!=null)chapterErrors['${work.index}']=networkStop!.name;
            if(scopeStopReason=='来源返回数量不足且未提供后续游标')terminalGapScopes++;
            note(scopeStopReason ?? '部分段落未达到收录上限');
          }
        } on FormatException catch (error) {
          paragraphComplete = false;
          firstFormatIssue ??= error.message;
          chapterStates[work.index] = 'A';
          ReviewDiagnostics.record('paragraph.formatError', {'bookId': book.bookId, 'chapter': work.index + 1, 'paragraph': j + 1, 'kind': error.message});
          if (stopped) { note('来源请求失败，停止后续收录'); break; }
          malformedCount++;
        } catch (_) {
          paragraphComplete = false;
          stopped = true;
          chapterStates[work.index] = 'E';
          note('段评来源请求失败，停止后续收录并保留已取得内容');
        } finally {
          if (paragraphRows > beforeRows) coveredChapters.add(work.index);
          publish();
        }
      }
      if (checkedChapters != book.catalog.length || completedParagraphScopes != discoveredParagraphScopes || queue.isNotEmpty) {
        paragraphComplete = false;
      }
      if (!paragraphComplete && requests >= requestLimit) {
        stopReason ??= '达到请求预算';
        note('达到请求预算，剩余章节或段落可继续补评');
      }
    }
    if(networkStop!=null){
      if(options.paragraphReviews)paragraphComplete=false;
      note('在线采集已停止：${networkStop!.name}；已验证数据可本地导出');
    }
    if (_pauseRequested) { if (options.paragraphReviews) paragraphComplete = false; notes.insert(0, '评论收录已暂停；可用相同书籍和收录设置再次下载以恢复'); }
    if (checkpointFailed) note('部分评论检查点未保存（存储空间或写入异常）');
    if (reusedPages > 0) status?.call('已复用 $reusedPages 页本地评论检查点');
    ReviewDiagnostics.record('checkpoint.end', {'bookId': book.bookId, 'reusedPages': reusedPages, 'bookCacheHits': bookCacheHits, 'bubbleCacheHits': bubbleCacheHits, 'paragraphCacheHits': paragraphCacheHits, 'storedPages': checkpoint?.pageCount ?? 0, 'saveFailed': checkpointFailed, 'paused': _pauseRequested});
    if (unresolvedCount > 0) note('$unresolvedCount 个段落无法唯一匹配，已跳过');
    if (malformedCount > 0) note('$malformedCount 处局部响应格式异常，已跳过');
    if (firstFormatIssue != null) note('首次解析异常：$firstFormatIssue');
    if (scanOnly) note('本轮仅扫描气泡，未采集段评详情');
    if (options.paragraphReviews && !paragraphComplete) note('已核验 $checkedChapters/${book.catalog.length} 章气泡；未保证全量段评');
    ReviewDiagnostics.record('collect.end', {'revision':'rc25','mode':beforeNetwork==null?'single':'continuous','selectedBudget':options.continuousRequests,'batchLimit':requestLimit,'bookId': book.bookId, 'requests': requests, 'elapsedMs': clock.elapsedMilliseconds, 'checked': checkedChapters, 'attemptedParagraphScopes': attemptedParagraphScopes, 'completedParagraphScopes': completedParagraphScopes, 'bookRows': rows.where((r) => r.chapterId == null).length, 'paragraphRows': rows.where((r) => r.chapterId != null).length, 'bookCompletion': bookCompletion,
      'bookRatingOnlyRows': bookRatingOnlyRows, 'bookRatingsCollected': bookRatingsWritten, 'bookTextCollected': bookRows - bookRatingsWritten, 'bookRequests': bookRequests, 'bubbleRequests': bubbleRequests,
      'paragraphRequests': paragraphRequests, 'coveredChapters': coveredChapters.length,
      'fullyCoveredChapters': fullyCoveredChapters.length, 'discoveredParagraphScopes': discoveredParagraphScopes, 'malformed': malformedCount, 'unresolved': unresolvedCount,'hashMissing':hashMissing,'ambiguous':ambiguous,
      'terminalGapScopes':terminalGapScopes,'revalidatedPages':revalidatedPages,'bookComplete': bookComplete, 'paragraphComplete': paragraphComplete});
    final report = options.paragraphReviews ? ParagraphCoverage.parse(chapterStates.join()) : null;
    final coverageMetrics = <String, Object?>{
      if (report != null) 'paragraphCoverageV1': report.states,
      if (options.paragraphReviews) ...{
        'matchedSourceRows': knownSourceRows,
        'matchedTargetRows': knownTargetRows,
        'matchedCollectedRows': paragraphRows,
        'reviewSort': options.sort.name,
        'rc16Strategy': plan?.strategy.name ?? 'coverage',
        'rc16ScanOnly': scanOnly,
        'rc16ExistingMatched': existingMatchedRows,
        'rc16SatisfiedScopes': satisfiedByExisting,
        'rc16PlannedGap': plannedGapRows,
        'rc16Unmatched': unmatchedReport,
      },
    };
    publish(phase: _pauseRequested ? 'paused' : 'finished', extra: {...coverageMetrics,
      'rc19HardStop': stopped && !(networkStop!=null && ReviewNetworkException(networkStop!).isSoft),
      'rc24NetworkStop':networkStop?.name,'rc24SoftStop':networkStop!=null&&ReviewNetworkException(networkStop!).isSoft,
      'rc24ChapterErrors':chapterErrors,'rc24VerifiedFreshPages':verifiedFreshPages,
      'rc25RevalidatedPages':revalidatedPages,'rc25TerminalGapScopes':terminalGapScopes,'rc25HashMissing':hashMissing,'rc25Ambiguous':ambiguous,
      'rc24NetworkMs':networkMs,'rc24WaitMs':waitMs,
      'rc24ReusedMappings':reusedMappings,'rc24SkippedCompleted':skippedCompleted,
      'rc24NewCheckpointPages':(checkpoint?.pageCount??0)-checkpointStart,
      'rc19TimeExhausted': clock.elapsed >= durationLimit});
    final data = DownloadReviewData(reviews: List.unmodifiable(rows),
      evaluationFields: Map.unmodifiable(evaluation.fields), bookComplete: bookComplete,
      paragraphComplete: paragraphComplete, paragraphSourceCounts: Map.unmodifiable(sourceCounts),
      sourceWarnings: List.unmodifiable(notes));
    if (key!=null && bookComplete && paragraphComplete && notes.isEmpty && cacheTtl > Duration.zero) {
      _cache.removeWhere((_, value) => DateTime.now().difference(value.$1) >= cacheTtl);
      if (_cache.length >= 4) _cache.remove(_cache.keys.first);
      _cache[key] = (DateTime.now(), data, coverageMetrics);
    }
    status?.call('评价收录结束 · ${rows.length} 条评论 · $requests 次请求');
    return data;
  }
}
