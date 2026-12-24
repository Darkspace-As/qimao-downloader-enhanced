import 'dart:convert';
import '../../models/book.dart';
import '../reviews/review.dart';
import 'download_epub.dart';
import 'review_diagnostics.dart';
import 'review_source_fields.dart';
import '../epub3_exporter.dart' show EpubIllustration;
import 'book_review_images.dart';

/// Parses live API responses and previously supported imported response files.
class BookEvaluation {
  const BookEvaluation({this.score, this.peopleCount, this.commentCount, this.positivePercent,
    this.peopleCountDisplay, this.normalPercent, this.negativePercent});
  final String? score, positivePercent, peopleCountDisplay, normalPercent, negativePercent;
  final int? peopleCount, commentCount;

  static String? _decimal(Object? value, double max) {
    final raw = value?.toString().trim() ?? '';
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(raw) || raw.length > 20) return null;
    final n = double.tryParse(raw);
    return n != null && n.isFinite && n >= 0 && n <= max ? raw : null;
  }
  static int? _count(Object? value) {
    final raw = value?.toString() ?? '';
    if (!RegExp(r'^\d{1,15}$').hasMatch(raw)) return null;
    return int.tryParse(raw);
  }
  factory BookEvaluation.fromJson(Map<String, dynamic> json) => BookEvaluation(
    score: _decimal(json['score'], 100),
    peopleCount: _count(json['eval_people_count']),
    peopleCountDisplay: _peopleDisplay(json['eval_people_count']),
    commentCount: _count(json['eval_comment_count']),
    positivePercent: _decimal(json['positive_percent']?.toString().replaceFirst(RegExp(r'%$'), ''), 100),
    normalPercent: _decimal(json['normal_percent']?.toString().replaceFirst(RegExp(r'%$'), ''), 100),
    negativePercent: _decimal(json['negative_percent']?.toString().replaceFirst(RegExp(r'%$'), ''), 100),
  );
  BookEvaluation withTotal(int count) => BookEvaluation(score: score, peopleCount: peopleCount,
    commentCount: count, positivePercent: positivePercent, peopleCountDisplay: peopleCountDisplay,
    normalPercent: normalPercent, negativePercent: negativePercent);

  static String? _peopleDisplay(Object? value) {
    if (value is! String || !RegExp(r'^\d+(\.\d+)?[万亿]?人评价$').hasMatch(value)) return null;
    return value;
  }
  Map<String, String> get fields => {
    '评分': ?score,
    if (peopleCount != null) '评价人数': '$peopleCount',
    if (peopleCount == null && peopleCountDisplay != null) '评价人数': peopleCountDisplay!,
    if (commentCount != null) '评价评论数': '$commentCount',
    '好评率（来源值）': ?positivePercent,
    '中评率（来源值）': ?normalPercent,
    '差评率（来源值）': ?negativePercent,
  };
}

/// Confirmed endpoint-local invalid-parameter response. Never used for access
/// denial, throttling, transport errors, or unclassified business responses.
class FoldedReviewParameterException implements Exception {
  const FoldedReviewParameterException();
  static const code = '44010102';
}

class QimaoBookReviews {
  const QimaoBookReviews(this.evaluation, this.reviews, {this.nextId, this.cursorInvalid = false, this.skippedRows = 0, this.ratingOnlyRows = 0, this.sourceExhausted = false, this.ratingOnlyReviews = const [], this.sourceRows = const [], this.totalInvalid = false, this.warning, this.target, this.received, this.pagesRead});
  /// Valid rows in provider order, before splitting for presentation.
  final List<Review> sourceRows;
  final bool totalInvalid;
  final String? warning;
  final int? target, received;
  List<Review> get inSourceOrder => sourceRows.isEmpty ? reviews : sourceRows;
  final List<Review> ratingOnlyReviews;
  final int? pagesRead;
  final bool sourceExhausted;
  final int ratingOnlyRows;
  final bool cursorInvalid;
  final int skippedRows;
  final BookEvaluation evaluation;
  final List<Review> reviews;
  /// Provider continuation: folded routes wrap an unchanged source cursor.
  final String? nextId;
}

/// Shared by preview and collection. Keep only the accepted prefix across
/// pages. Each page has already been deduplicated by the response parser.
class QimaoBookWindow {
  QimaoBookWindow(this.limit);
  final int limit;
  final _accepted = <Object, Review>{};
  int? total;
  String? issue;
  bool truncated = false;
  int get length => _accepted.length;
  List<Review> get rows => List.unmodifiable(_accepted.values);

  List<Review> add(QimaoBookReviews page) {
    final reported = page.evaluation.commentCount;
    if (page.totalInvalid || (total != null && reported != null && total != reported)) {
      issue = '来源报告总数格式异常或跨页变化';
    }
    total ??= reported;
    final added = <Review>[];
    var observed = length;
    for (final row in page.inSourceOrder) {
      final key = row.id ?? (row.nickname, row.body);
      final previous = _accepted[key];
      if (previous != null) {
        if (previous.body != row.body || previous.rating != row.rating) {
          issue ??= '同一书评 ID 正文或评分冲突，保留首次记录';
        }
        continue;
      }
      observed++;
      if (length >= limit) {
        truncated = true;
        continue;
      }
      _accepted[key] = row;
      added.add(row);
    }
    if (total != null && observed > total!) {
      issue ??= '有效评价超过来源报告总数，数量存在冲突';
    }
    return added;
  }
}

/// Local routing only: these handles are never sent as an API next_id.
class QimaoBookPaging {
  static const foldPrefix = 'qimao-fold-v2:';
  static String folded(String? cursor) => foldPrefix + base64Url.encode(utf8.encode(cursor ?? ''));
  static String? sourceCursor(String handle) {
    if (!handle.startsWith(foldPrefix) || handle.length > 3000) {
      throw const FormatException('无效的折叠评价续页');
    }
    final value = utf8.decode(base64Url.decode(handle.substring(foldPrefix.length)));
    return QimaoReviewImport.cursor(value);
  }
}

class QimaoParagraphReviews {
  const QimaoParagraphReviews(this.reviews, this.reportedCount, {this.scopeTotal, this.totalInvalid = false, this.nextId, this.skippedRows = 0, this.cursorInvalid = false});
  final bool cursorInvalid;
  final List<Review> reviews;
  final int? reportedCount;
  // Only top-level counts cover the entire paragraph. Hot/time zones overlap.
  final int? scopeTotal;
  final bool totalInvalid;
  final int skippedRows;
  final String? nextId;
}

class QimaoReviewImport {
  /// Stable IDs take precedence; legacy rows use author and body within a scope.
  static List<Review> mergePages(Iterable<Review> rows, {int limit = 10000}) {
    final seen = <Object>{};
    final result = <Review>[];
    for (final row in rows) {
      if (!seen.add(row.id != null ? ('id', row.id!) : ('legacy', row.nickname, row.body))) continue;
      if (result.length >= limit) break;
      result.add(row);
    }
    return List.unmodifiable(result);
  }

  /// Apply the quota before grouping for display.
  static List<Review> selectBookEvaluations(Iterable<Review> rows, {required int limit}) {
    final input = mergePages(rows.where((r) => r.type == ReviewType.book), limit: limit);
    return List.unmodifiable([
      ...input.where((r) => !r.isRatingOnly),
      ...input.where((r) => r.isRatingOnly),
    ]);
  }

  static Map<String, dynamic> object(Object? value) {
    if (value is! Map<String, dynamic>) throw const FormatException('响应必须是 JSON 对象');
    return value;
  }
  static Map<String, dynamic> decode(String input) {
    if (utf8.encode(input).length > 5 * 1024 * 1024) throw const FormatException('JSON 超过 5 MiB');
    return object(jsonDecode(input));
  }
  static Map<String, dynamic> _data(Map<String, dynamic> root) {
    if (root['errors'] != null || (root['code'] != null && root['code'].toString() != '0')) {
      throw const FormatException('评论接口返回错误');
    }
    return object(root['data']);
  }
  static List<dynamic> _list(Object? value) {
    if (value is! List || value.length > 10000) throw const FormatException('评论列表缺失或超限');
    return value;
  }
  static String? _text(Object? value, {int max = 16000}) {
    if (value is! String || value.trim().isEmpty || value.length > max) return null;
    if (value.runes.any((c) => c < 32 && c != 9 && c != 10 && c != 13 ||
        c == 0xfffe || c == 0xffff)) {
      return null;
    }
    return value.trim();
  }
  static void _scope(Map<String, dynamic> row, String key, String expected) {
    if (row[key] != null && row[key].toString() != expected) {
      throw FormatException('响应中的 $key 与所选范围不一致');
    }
  }
  static List<Review> _rows(List<dynamic> rows, String bookId, {String? chapterId,
    String? paragraphId, ReviewAnchor? anchor, void Function()? onInvalidRow,
    void Function(Review)? onRatingOnly, void Function(Review)? onAccepted}) {
    final result = <Review>[];
    final ids = <String, Review>{};
    final legacyKeys = <(String?, String)>{};
    for (final raw in rows) {
      if (raw is! Map<String, dynamic>) {
        if (onInvalidRow == null) throw const FormatException('评论记录不是对象');
        onInvalidRow();
        continue;
      }
      final row = raw;
      _scope(row, 'book_id', bookId);
      if (chapterId != null) _scope(row, 'chapter_id', chapterId);
      if (paragraphId != null) _scope(row, 'paragraph_id', paragraphId);
      final rating = int.tryParse(row['eval_rating']?.toString() ?? '');
      // Preserve actual votes, with no invented body. Require a stable ID.
      final ratingOnly = onRatingOnly != null && row['content'] is String &&
          (row['content'] as String).trim().isEmpty && rating != null && rating >= 1 && rating <= 3;
      final body = _text(row['content']);
      if (body == null && !ratingOnly) {
        if (onInvalidRow == null) throw const FormatException('评论正文无效');
        onInvalidRow();
        continue;
      }
      final user = row['user_info'];
      final nickname = _text(row['nickname'], max: 200) ??
        (user is Map<String, dynamic> ? _text(user['nickname'], max: 200) : null);
      final id = ReviewSourceFields.stableId(row['comment_id']);
      if (id == null && (ratingOnly || row['comment_id'] != null)) {
        if (onInvalidRow == null) throw const FormatException('评论身份无效');
        onInvalidRow();
        continue;
      }
      if (id == null && !legacyKeys.add((nickname, body!))) continue;
      final review = Review(type: chapterId == null ? ReviewType.book : ReviewType.paragraph,
        source: 'qimao-response', id: id, bookId: bookId, chapterId: chapterId,
        nickname: nickname, body: body, anchor: anchor,
        likes: BookEvaluation._count(row['like_count']),
        time: ReviewSourceFields.explicitCreationTime(row['comment_time']),
        rating: rating != null && rating >= 1 && rating <= 3 ? rating.toDouble() : null);
      if (id != null) {
        final first = ids.putIfAbsent(id, () => review);
        if (!identical(first, review)) {
          if (first.body != review.body || first.rating != review.rating) {
            onInvalidRow?.call();
          }
          continue;
        }
      }
      onAccepted?.call(review);
      if (ratingOnly) { onRatingOnly(review); } else { result.add(review); }
      // Only a full timezone-bearing comment_time is usable; last_reply_time is not creation time.
    }
    return List.unmodifiable(result);
  }

  static String? cursor(Object? value) {
    if (value == null || value == '') return null;
    if (value is int && value >= 0) return value.toString();
    if (value is! String || value.length > 2048 || value.trim().isEmpty) {
      throw const FormatException('无效分页游标');
    }
    return value;
  }

  static (String?, bool) _safeCursor(Object? value) {
    try { return (cursor(value), false); }
    on FormatException { return (null, true); }
  }

  static QimaoBookReviews book(String bookId, Map<String, dynamic> root) {
    final data = _data(root);
    _scope(data, 'book_id', bookId);
    final info = data['evaluates_info'] == null ? <String, dynamic>{} : object(data['evaluates_info']);
    var skipped = 0;
    final ratingOnly = <Review>[], sourceRows = <Review>[];
    final folded = root['_qimao_book_source'] == 'folded' ||
      (data['list'] == null && data['comment_list'] is List);
    final list = _list(folded ? data['comment_list'] : data['list']);
    final rows = _rows(list, bookId,
      onInvalidRow: () => skipped++, onRatingOnly: ratingOnly.add, onAccepted: sourceRows.add);
    final (sourceNext, invalid) = _safeCursor(data['next_id']);
    final foldData = data['fold_data'];
    final hasFolded = foldData is Map && foldData['is_have']?.toString() == '1';
    final next = invalid ? null : folded
      ? (sourceNext == null ? null : QimaoBookPaging.folded(sourceNext))
      : sourceNext ?? (hasFolded ? QimaoBookPaging.folded(null) : null);
    ReviewDiagnostics.record('book.parse', {'rows': rows.length,
      'ratingOnly': ratingOnly.length, 'skipped': skipped, 'source': folded ? 'folded' : 'normal',
      'hasFolded': hasFolded, 'cursor': invalid ? 'invalid' : sourceNext == null ? 'missing' : 'present',
      'hasContinuation': next != null, 'reportedTotal': BookEvaluation.fromJson(info).commentCount});
    final evaluation = BookEvaluation.fromJson(info);
    return QimaoBookReviews(evaluation, rows,
      totalInvalid: info['eval_comment_count'] != null && evaluation.commentCount == null,
      received: list.length, sourceRows: List.unmodifiable(sourceRows),
      nextId: next, cursorInvalid: invalid, skippedRows: skipped, ratingOnlyRows: ratingOnly.length, ratingOnlyReviews: List.unmodifiable(ratingOnly),
      sourceExhausted: folded && next == null && !invalid && skipped == 0);
  }

  /// Explicitly supplied pages from the same book, not a verified online
  /// pagination chain. The imported bundle never authorizes further requests.
  static QimaoBookReviews bookPages(String bookId, List<dynamic> pages) {
    if (pages.isEmpty || pages.length > 100) throw const FormatException('书评资料页数必须为 1–100');
    var evaluation = const BookEvaluation();
    final window = QimaoBookWindow(10000);
    var skipped = 0;
    for (final page in pages) {
      final parsed = book(bookId, object(page));
      if (evaluation.fields.isEmpty && parsed.evaluation.fields.isNotEmpty) {
        evaluation = parsed.evaluation;
      }
      if (parsed.totalInvalid || (evaluation.commentCount != null && parsed.evaluation.commentCount != null &&
          evaluation.commentCount != parsed.evaluation.commentCount)) {
        throw const FormatException('书评资料报告总数无效或跨页变化');
      }
      if (evaluation.commentCount == null && parsed.evaluation.commentCount != null) {
        evaluation = evaluation.withTotal(parsed.evaluation.commentCount!);
      }
      window.add(parsed);
      if (window.issue != null) throw FormatException(window.issue!);
      if (window.truncated) throw const FormatException('书评资料数量超限');
      skipped += parsed.skippedRows;
    }
    final combined = window.rows;
    return QimaoBookReviews(evaluation, combined, skippedRows: skipped,
      ratingOnlyRows: combined.where((r) => r.isRatingOnly).length);
  }

  static QimaoBookReviews bookInput(String bookId, Map<String, dynamic> root) {
    if (!root.containsKey('bookResponses')) {
      return bookPages(bookId, [root]);
    }
    if (root['bookId']?.toString() != bookId || root.containsKey('bookResponse')) {
      throw const FormatException('多页书评资料的书籍身份或结构不正确');
    }
    final pages = root['bookResponses'];
    if (pages is! List) throw const FormatException('书评资料页列表无效');
    return bookPages(bookId, pages);
  }

  static QimaoParagraphReviews paragraph({required Book book, required String chapterId,
    required String paragraphId, required ReviewAnchor anchor,
    required Map<String, dynamic> root, bool preferTimeZone = false}) {
    if (!book.catalog.any((c) => c.id == chapterId) || paragraphId.trim().isEmpty ||
        paragraphId.length > 200 || ReviewAnchor.normalize(anchor.text).isEmpty) {
      throw const FormatException('需要当前书籍的真实章节、段落 ID 与原文');
    }
    final data = _data(root);
    _scope(data, 'book_id', book.bookId);
    _scope(data, 'chapter_id', chapterId);
    _scope(data, 'paragraph_id', paragraphId);
    final rows = <dynamic>[];
    var skipped = 0;
    var readable = false;
    void addList(Object? value) {
      if (value == null) return;
      try { rows.addAll(_list(value)); readable = true; }
      on FormatException { skipped++; }
    }
    addList(data['comment_list']);
    for (final key in preferTimeZone ? ['time_zone', 'hot_zone'] : ['hot_zone', 'time_zone']) {
      final value = data[key];
      if (value == null) continue;
      if ((value is List && value.isEmpty) || (value is Map && value.isEmpty)) continue;
      if (value is! Map<String, dynamic>) { skipped++; continue; }
      addList(value['comment_list']);
    }
    if (!readable) throw const FormatException('缺少有效评论列表');
    final time = data['time_zone'];
    final hot = data['hot_zone'];
    final timeCount = time is Map<String, dynamic> ? BookEvaluation._count(time['comment_count']) : null;
    final hotCount = hot is Map<String, dynamic> ? BookEvaluation._count(hot['comment_count']) : null;
    // These zones can overlap. Never add their totals.
    final parsed = _rows(rows, book.bookId, chapterId: chapterId,
      paragraphId: paragraphId, anchor: anchor, onInvalidRow: () => skipped++);
    final (next, invalid) = _safeCursor(time is Map<String, dynamic> ? time['next_id'] ?? data['next_id'] : data['next_id']);
    ReviewDiagnostics.record('paragraph.parse', { 'rows': parsed.length, 'skipped': skipped, 'cursor': invalid ? 'invalid' : next == null ? 'missing' : 'present'});
    final total = BookEvaluation._count(data['comment_count']);
    return QimaoParagraphReviews(parsed, total ?? timeCount ?? hotCount,
      scopeTotal: total, totalInvalid: data['comment_count'] != null && total == null,
      nextId: next, cursorInvalid: invalid, skippedRows: skipped);
  }
  /// Read only source-provided cursors, within the configured preview limit.
  /// Retain successfully parsed pages if a later page fails.
  static Future<(QimaoBookReviews, String?)> loadBookPreview(String bookId, int limit,
      Future<Map<String, dynamic>> Function(String?) readPage,
      {Duration interval = const Duration(milliseconds: 500)}) async {
    if (limit < 1 || limit > 100) throw ArgumentError('书评数量无效');
    final window = QimaoBookWindow(limit);
    var ratingOnly = 0, skipped = 0, pagesRead = 0, received = 0;
    var cursorInvalid = false;
    var sourceExhausted = false, issue = false;
    var evaluation = const BookEvaluation();
    final seen = <String>{};
    String? next, warning;
    for (var page = 0; page < 10; page++) {
      if (page > 0) await Future<void>.delayed(interval);
      QimaoBookReviews parsed;
      try {
        pagesRead++;
        parsed = book(bookId, await readPage(next));
      } on FoldedReviewParameterException {
        if (page == 0) rethrow;
        warning = '折叠书评参数错误（44010102），已保留有效评价';
        break;
      } catch (_) {
        if (page == 0) rethrow;
        warning = '后续书评来源请求或解析失败';
        break;
      }
      received += parsed.received ?? 0;
      ratingOnly += parsed.ratingOnlyRows;
      if (page == 0) evaluation = parsed.evaluation;
      window.add(parsed);
      if (evaluation.commentCount == null && window.total != null) {
        evaluation = evaluation.withTotal(window.total!);
      }
      next = parsed.nextId;
      skipped += parsed.skippedRows;
      cursorInvalid = cursorInvalid || parsed.cursorInvalid;
      issue = issue || parsed.skippedRows > 0 || parsed.cursorInvalid;
      sourceExhausted = parsed.sourceExhausted && !issue && !window.truncated;
      if (window.issue != null) {
        sourceExhausted = false;
        warning = window.issue;
        next = null;
        break;
      }
      if (parsed.cursorInvalid) {
        warning = '来源书评分页游标格式异常，已保留有效书评';
        break;
      }
      if (next != null && !seen.add(next)) {
        warning = '来源重复返回分页游标';
        next = null;
        sourceExhausted = false;
        break;
      }
      if (window.length >= limit) {
        sourceExhausted = false;
        break;
      }
      if (sourceExhausted) {
        if (window.total != null && window.length < window.total!) {
          sourceExhausted = false;
          warning = '来源结束但书评数量低于已报告总数，已保留有效评价';
        }
        break;
      }
      if (next == null) {
        if (!issue && window.length == window.total) break;
        warning = '来源未提供更多书评游标';
        break;
      }
      if (page == 9) warning = '达到书评分页上限';
    }
    final rows = selectBookEvaluations(window.rows, limit: limit);
    if (issue) {
      warning ??= '部分书评记录或分页格式异常，已保留有效评价';
      sourceExhausted = false;
    }
    ReviewDiagnostics.record('book.previewEnd', {'source': 'qimao', 'rows': rows.length, 'target': limit,
      'pages': pagesRead, 'rejected': skipped, 'textRows': rows.where((r) => !r.isRatingOnly).length,
      'ratingRows': rows.where((r) => r.isRatingOnly).length,
      'knownLikes': rows.where((r) => r.likes != null).length, 'knownTimes': rows.where((r) => r.time != null).length, 'reportedTotal': evaluation.commentCount, 'complete': warning == null, 'stopReason': warning == null ? (sourceExhausted ? 'source_exhausted' : rows.length == limit ? 'target' : 'reported_total') : next == null ? 'no_verified_continuation' : 'partial'});
    return (QimaoBookReviews(evaluation, rows, sourceRows: window.rows, nextId: next, ratingOnlyRows: ratingOnly,
      skippedRows: skipped, cursorInvalid: cursorInvalid, sourceExhausted: sourceExhausted,
      received: received, warning: warning, target: limit, pagesRead: pagesRead), warning);
  }

  /// One explicit bundle; all entries must validate before replacing a session.
  static QimaoReviewSession bundle(Book current, Map<String, dynamic> root) {
    if (root['bookId']?.toString() != current.bookId) {
      throw const FormatException('导入资料不属于当前书籍');
    }
    var result = const QimaoReviewSession();
    if (root.containsKey('bookResponses')) {
      result = result.withBook(bookInput(current.bookId, root));
    } else if (root['bookResponse'] != null) {
      result = result.withBook(bookInput(current.bookId, object(root['bookResponse'])));
    }
    final paragraphs = root['paragraphs'] ?? const [];
    if (paragraphs is! List || paragraphs.length > 1000) {
      throw const FormatException('段落资料超限');
    }
    var total = result.bookReviews?.reviews.length ?? 0;
    final seen = <(String, String)>{};
    for (final raw in paragraphs) {
      final row = object(raw);
      final chapter = row['chapterId'], id = row['paragraphId'], index = row['index'];
      final text = _text(row['text']);
      if (chapter is! String || id is! String || index is! int || index < 0 || text == null) {
        throw const FormatException('段落资料缺少真实 ID、原文或位置');
      }
      if (!seen.add((chapter, id))) throw const FormatException('重复段落 ID');
      final anchor = ReviewAnchor(index: index, text: text,
        previousText: _text(row['previousText']), nextText: _text(row['nextText']));
      final parsed = paragraph(book: current, chapterId: chapter, paragraphId: id,
        anchor: anchor, root: object(row['response']));
      total += parsed.reviews.length;
      if (total > 10000) throw const FormatException('评论数量超限');
      result = result.withParagraph(chapter, id, parsed);
    }
    final images = BookReviewImages.parse(root['reviewImages'], [
        ...?result.bookReviews?.inSourceOrder, for (final p in result.paragraphs.values) ...p.reviews],
      source: 'qimao-response', bookId: current.bookId);
    return QimaoReviewSession(bookReviews: result.bookReviews, paragraphs: result.paragraphs, reviewImages: images);
  }
}

/// Explicitly imported data, scoped to the selected book. First-page response
/// examples do not prove pagination or complete paragraph coverage.
class QimaoReviewSession {
  const QimaoReviewSession({this.bookReviews, this.paragraphs = const {}, this.reviewImages = const {}});
  final Map<Review, List<EpubIllustration>> reviewImages;
  final QimaoBookReviews? bookReviews;
  final Map<(String, String), QimaoParagraphReviews> paragraphs;
  QimaoReviewSession withBook(QimaoBookReviews value) => QimaoReviewSession(bookReviews: value, paragraphs: paragraphs,
    reviewImages: BookReviewImages.rebind(reviewImages, [
      ...value.inSourceOrder, for (final p in paragraphs.values) ...p.reviews]));
  QimaoReviewSession withParagraph(String chapterId, String paragraphId, QimaoParagraphReviews value) =>
    QimaoReviewSession(bookReviews: bookReviews, paragraphs: Map.unmodifiable({...paragraphs, (chapterId, paragraphId): value}), reviewImages: reviewImages);
  DownloadReviewData toDownload(Book book) {
    final ids = book.catalog.map((c) => c.id).toSet();
    return DownloadReviewData(
      reviews: List.unmodifiable([
        ...?bookReviews?.inSourceOrder,
        for (final entry in paragraphs.entries)
          if (ids.contains(entry.key.$1)) ...entry.value.reviews,
      ]),
      images: reviewImages,
      sourceWarnings: [
        if ((bookReviews?.skippedRows ?? 0) > 0) '导入书评含无效或冲突的记录',
        if (paragraphs.values.any((p) => p.skippedRows > 0 || p.totalInvalid ||
            p.cursorInvalid || (p.scopeTotal != null && p.reviews.length > p.scopeTotal!)))
          '导入段评存在数量、游标或记录异常',
      ],
      evaluationFields: bookReviews?.evaluation.fields ?? const {},
      bookComplete: false, paragraphComplete: false,
    );
  }
}
