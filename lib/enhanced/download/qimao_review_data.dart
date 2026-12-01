import 'dart:convert';
import '../../models/book.dart';
import '../reviews/review.dart';
import 'download_epub.dart';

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
    positivePercent: _decimal(json['positive_percent']?.toString().replaceFirst(RegExp(r'%
  );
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

class QimaoBookReviews {
  const QimaoBookReviews(this.evaluation, this.reviews, {this.nextId});
  final BookEvaluation evaluation;
  final List<Review> reviews;
  final String? nextId;
}

class QimaoParagraphReviews {
  const QimaoParagraphReviews(this.reviews, this.reportedCount, {this.nextId});
  final List<Review> reviews;
  final int? reportedCount;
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
    String? paragraphId, ReviewAnchor? anchor}) {
    final result = <Review>[];
    final ids = <String>{};
    final legacyKeys = <(String?, String)>{};
    for (final raw in rows) {
      final row = object(raw);
      _scope(row, 'book_id', bookId);
      if (chapterId != null) _scope(row, 'chapter_id', chapterId);
      if (paragraphId != null) _scope(row, 'paragraph_id', paragraphId);
      final body = _text(row['content']);
      if (body == null) throw const FormatException('评论正文无效');
      final user = row['user_info'];
      final nickname = _text(row['nickname'], max: 200) ??
        (user is Map<String, dynamic> ? _text(user['nickname'], max: 200) : null);
      final id = _text(row['comment_id']?.toString(), max: 200);
      if (id != null ? !ids.add(id) : !legacyKeys.add((nickname, body))) continue;
      final rating = int.tryParse(row['eval_rating']?.toString() ?? '');
      result.add(Review(type: chapterId == null ? ReviewType.book : ReviewType.paragraph,
        source: 'qimao-response', id: id, bookId: bookId, chapterId: chapterId,
        nickname: nickname, body: body, anchor: anchor,
        likes: BookEvaluation._count(row['like_count']),
        rating: rating != null && rating >= 1 && rating <= 3 ? rating.toDouble() : null));
      // comment_time is a display string. last_reply_time is not creation time.
    }
    return List.unmodifiable(result);
  }

  static String? cursor(Object? value) {
    if (value == null || value == '') return null;
    if (value is! String || value.length > 2048 || value.trim().isEmpty) {
      throw const FormatException('无效分页游标');
    }
    return value;
  }

  static QimaoBookReviews book(String bookId, Map<String, dynamic> root) {
    final data = _data(root);
    _scope(data, 'book_id', bookId);
    final info = data['evaluates_info'] == null ? <String, dynamic>{} : object(data['evaluates_info']);
    final rows = _rows(_list(data['list']), bookId);
    return QimaoBookReviews(BookEvaluation.fromJson(info), rows,
      nextId: cursor(data['next_id']));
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
    if (data['comment_list'] is List) rows.addAll(_list(data['comment_list']));
    for (final key in preferTimeZone ? ['time_zone', 'hot_zone'] : ['hot_zone', 'time_zone']) {
      if (data[key] == null) continue;
      rows.addAll(_list(object(data[key])['comment_list']));
    }
    if (data['hot_zone'] == null && data['time_zone'] == null && data['comment_list'] == null) {
      throw const FormatException('缺少评论分区');
    }
    final time = data['time_zone'];
    final hot = data['hot_zone'];
    final timeCount = time is Map<String, dynamic> ? BookEvaluation._count(time['comment_count']) : null;
    final hotCount = hot is Map<String, dynamic> ? BookEvaluation._count(hot['comment_count']) : null;
    // These zones can overlap. Never add their totals.
    return QimaoParagraphReviews(_rows(rows, book.bookId, chapterId: chapterId,
      paragraphId: paragraphId, anchor: anchor), timeCount ?? hotCount ?? BookEvaluation._count(data['comment_count']),
      nextId: cursor(time is Map<String, dynamic> ? time['next_id'] ?? data['next_id'] : data['next_id']));
  }
  /// One explicit bundle; all entries must validate before replacing a session.
  static QimaoReviewSession bundle(Book current, Map<String, dynamic> root) {
    if (root['bookId']?.toString() != current.bookId) {
      throw const FormatException('导入资料不属于当前书籍');
    }
    var result = const QimaoReviewSession();
    if (root['bookResponse'] != null) {
      result = result.withBook(book(current.bookId, object(root['bookResponse'])));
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
    return result;
  }
}

/// Explicitly imported data, scoped to the selected book. First-page response
/// examples do not prove pagination or complete paragraph coverage.
class QimaoReviewSession {
  const QimaoReviewSession({this.bookReviews, this.paragraphs = const {}});
  final QimaoBookReviews? bookReviews;
  final Map<(String, String), QimaoParagraphReviews> paragraphs;
  QimaoReviewSession withBook(QimaoBookReviews value) => QimaoReviewSession(bookReviews: value, paragraphs: paragraphs);
  QimaoReviewSession withParagraph(String chapterId, String paragraphId, QimaoParagraphReviews value) =>
    QimaoReviewSession(bookReviews: bookReviews, paragraphs: Map.unmodifiable({...paragraphs, (chapterId, paragraphId): value}));
  DownloadReviewData toDownload(Book book) {
    final ids = book.catalog.map((c) => c.id).toSet();
    return DownloadReviewData(
      reviews: List.unmodifiable([
        ...?bookReviews?.reviews,
        for (final entry in paragraphs.entries)
          if (ids.contains(entry.key.$1)) ...entry.value.reviews,
      ]),
      evaluationFields: bookReviews?.evaluation.fields ?? const {},
      bookComplete: false, paragraphComplete: false,
    );
  }
}
), ''), 100),
    normalPercent: _decimal(json['normal_percent']?.toString().replaceFirst(RegExp(r'%
  );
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
  };
}

class QimaoBookReviews {
  const QimaoBookReviews(this.evaluation, this.reviews, {this.nextId});
  final BookEvaluation evaluation;
  final List<Review> reviews;
  final String? nextId;
}

class QimaoParagraphReviews {
  const QimaoParagraphReviews(this.reviews, this.reportedCount, {this.nextId});
  final List<Review> reviews;
  final int? reportedCount;
  final String? nextId;
}

class QimaoReviewImport {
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
    String? paragraphId, ReviewAnchor? anchor}) {
    final result = <Review>[];
    final ids = <String>{};
    final legacyKeys = <(String?, String)>{};
    for (final raw in rows) {
      final row = object(raw);
      _scope(row, 'book_id', bookId);
      if (chapterId != null) _scope(row, 'chapter_id', chapterId);
      if (paragraphId != null) _scope(row, 'paragraph_id', paragraphId);
      final body = _text(row['content']);
      if (body == null) throw const FormatException('评论正文无效');
      final user = row['user_info'];
      final nickname = _text(row['nickname'], max: 200) ??
        (user is Map<String, dynamic> ? _text(user['nickname'], max: 200) : null);
      final id = _text(row['comment_id']?.toString(), max: 200);
      if (id != null ? !ids.add(id) : !legacyKeys.add((nickname, body))) continue;
      final rating = int.tryParse(row['eval_rating']?.toString() ?? '');
      result.add(Review(type: chapterId == null ? ReviewType.book : ReviewType.paragraph,
        source: 'qimao-response', id: id, bookId: bookId, chapterId: chapterId,
        nickname: nickname, body: body, anchor: anchor,
        likes: BookEvaluation._count(row['like_count']),
        rating: rating != null && rating >= 1 && rating <= 3 ? rating.toDouble() : null));
      // comment_time is a display string. last_reply_time is not creation time.
    }
    return List.unmodifiable(result);
  }

  static String? cursor(Object? value) {
    if (value == null || value == '') return null;
    if (value is! String || value.length > 2048 || value.trim().isEmpty) {
      throw const FormatException('无效分页游标');
    }
    return value;
  }

  static QimaoBookReviews book(String bookId, Map<String, dynamic> root) {
    final data = _data(root);
    _scope(data, 'book_id', bookId);
    final info = data['evaluates_info'] == null ? <String, dynamic>{} : object(data['evaluates_info']);
    final rows = _rows(_list(data['list']), bookId);
    return QimaoBookReviews(BookEvaluation.fromJson(info), rows,
      nextId: cursor(data['next_id']));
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
    if (data['comment_list'] is List) rows.addAll(_list(data['comment_list']));
    for (final key in preferTimeZone ? ['time_zone', 'hot_zone'] : ['hot_zone', 'time_zone']) {
      if (data[key] == null) continue;
      rows.addAll(_list(object(data[key])['comment_list']));
    }
    if (data['hot_zone'] == null && data['time_zone'] == null && data['comment_list'] == null) {
      throw const FormatException('缺少评论分区');
    }
    final time = data['time_zone'];
    final hot = data['hot_zone'];
    final timeCount = time is Map<String, dynamic> ? BookEvaluation._count(time['comment_count']) : null;
    final hotCount = hot is Map<String, dynamic> ? BookEvaluation._count(hot['comment_count']) : null;
    // These zones can overlap. Never add their totals.
    return QimaoParagraphReviews(_rows(rows, book.bookId, chapterId: chapterId,
      paragraphId: paragraphId, anchor: anchor), timeCount ?? hotCount ?? BookEvaluation._count(data['comment_count']),
      nextId: cursor(time is Map<String, dynamic> ? time['next_id'] ?? data['next_id'] : data['next_id']));
  }
  /// One explicit bundle; all entries must validate before replacing a session.
  static QimaoReviewSession bundle(Book current, Map<String, dynamic> root) {
    if (root['bookId']?.toString() != current.bookId) {
      throw const FormatException('导入资料不属于当前书籍');
    }
    var result = const QimaoReviewSession();
    if (root['bookResponse'] != null) {
      result = result.withBook(book(current.bookId, object(root['bookResponse'])));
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
    return result;
  }
}

/// Explicitly imported data, scoped to the selected book. First-page response
/// examples do not prove pagination or complete paragraph coverage.
class QimaoReviewSession {
  const QimaoReviewSession({this.bookReviews, this.paragraphs = const {}});
  final QimaoBookReviews? bookReviews;
  final Map<(String, String), QimaoParagraphReviews> paragraphs;
  QimaoReviewSession withBook(QimaoBookReviews value) => QimaoReviewSession(bookReviews: value, paragraphs: paragraphs);
  QimaoReviewSession withParagraph(String chapterId, String paragraphId, QimaoParagraphReviews value) =>
    QimaoReviewSession(bookReviews: bookReviews, paragraphs: Map.unmodifiable({...paragraphs, (chapterId, paragraphId): value}));
  DownloadReviewData toDownload(Book book) {
    final ids = book.catalog.map((c) => c.id).toSet();
    return DownloadReviewData(
      reviews: List.unmodifiable([
        ...?bookReviews?.reviews,
        for (final entry in paragraphs.entries)
          if (ids.contains(entry.key.$1)) ...entry.value.reviews,
      ]),
      evaluationFields: bookReviews?.evaluation.fields ?? const {},
      bookComplete: false, paragraphComplete: false,
    );
  }
}
), ''), 100),
    negativePercent: _decimal(json['negative_percent']?.toString().replaceFirst(RegExp(r'%
  );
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
  };
}

class QimaoBookReviews {
  const QimaoBookReviews(this.evaluation, this.reviews, {this.nextId});
  final BookEvaluation evaluation;
  final List<Review> reviews;
  final String? nextId;
}

class QimaoParagraphReviews {
  const QimaoParagraphReviews(this.reviews, this.reportedCount, {this.nextId});
  final List<Review> reviews;
  final int? reportedCount;
  final String? nextId;
}

class QimaoReviewImport {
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
    String? paragraphId, ReviewAnchor? anchor}) {
    final result = <Review>[];
    final ids = <String>{};
    final legacyKeys = <(String?, String)>{};
    for (final raw in rows) {
      final row = object(raw);
      _scope(row, 'book_id', bookId);
      if (chapterId != null) _scope(row, 'chapter_id', chapterId);
      if (paragraphId != null) _scope(row, 'paragraph_id', paragraphId);
      final body = _text(row['content']);
      if (body == null) throw const FormatException('评论正文无效');
      final user = row['user_info'];
      final nickname = _text(row['nickname'], max: 200) ??
        (user is Map<String, dynamic> ? _text(user['nickname'], max: 200) : null);
      final id = _text(row['comment_id']?.toString(), max: 200);
      if (id != null ? !ids.add(id) : !legacyKeys.add((nickname, body))) continue;
      final rating = int.tryParse(row['eval_rating']?.toString() ?? '');
      result.add(Review(type: chapterId == null ? ReviewType.book : ReviewType.paragraph,
        source: 'qimao-response', id: id, bookId: bookId, chapterId: chapterId,
        nickname: nickname, body: body, anchor: anchor,
        likes: BookEvaluation._count(row['like_count']),
        rating: rating != null && rating >= 1 && rating <= 3 ? rating.toDouble() : null));
      // comment_time is a display string. last_reply_time is not creation time.
    }
    return List.unmodifiable(result);
  }

  static String? cursor(Object? value) {
    if (value == null || value == '') return null;
    if (value is! String || value.length > 2048 || value.trim().isEmpty) {
      throw const FormatException('无效分页游标');
    }
    return value;
  }

  static QimaoBookReviews book(String bookId, Map<String, dynamic> root) {
    final data = _data(root);
    _scope(data, 'book_id', bookId);
    final info = data['evaluates_info'] == null ? <String, dynamic>{} : object(data['evaluates_info']);
    final rows = _rows(_list(data['list']), bookId);
    return QimaoBookReviews(BookEvaluation.fromJson(info), rows,
      nextId: cursor(data['next_id']));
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
    if (data['comment_list'] is List) rows.addAll(_list(data['comment_list']));
    for (final key in preferTimeZone ? ['time_zone', 'hot_zone'] : ['hot_zone', 'time_zone']) {
      if (data[key] == null) continue;
      rows.addAll(_list(object(data[key])['comment_list']));
    }
    if (data['hot_zone'] == null && data['time_zone'] == null && data['comment_list'] == null) {
      throw const FormatException('缺少评论分区');
    }
    final time = data['time_zone'];
    final hot = data['hot_zone'];
    final timeCount = time is Map<String, dynamic> ? BookEvaluation._count(time['comment_count']) : null;
    final hotCount = hot is Map<String, dynamic> ? BookEvaluation._count(hot['comment_count']) : null;
    // These zones can overlap. Never add their totals.
    return QimaoParagraphReviews(_rows(rows, book.bookId, chapterId: chapterId,
      paragraphId: paragraphId, anchor: anchor), timeCount ?? hotCount ?? BookEvaluation._count(data['comment_count']),
      nextId: cursor(time is Map<String, dynamic> ? time['next_id'] ?? data['next_id'] : data['next_id']));
  }
  /// One explicit bundle; all entries must validate before replacing a session.
  static QimaoReviewSession bundle(Book current, Map<String, dynamic> root) {
    if (root['bookId']?.toString() != current.bookId) {
      throw const FormatException('导入资料不属于当前书籍');
    }
    var result = const QimaoReviewSession();
    if (root['bookResponse'] != null) {
      result = result.withBook(book(current.bookId, object(root['bookResponse'])));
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
    return result;
  }
}

/// Explicitly imported data, scoped to the selected book. First-page response
/// examples do not prove pagination or complete paragraph coverage.
class QimaoReviewSession {
  const QimaoReviewSession({this.bookReviews, this.paragraphs = const {}});
  final QimaoBookReviews? bookReviews;
  final Map<(String, String), QimaoParagraphReviews> paragraphs;
  QimaoReviewSession withBook(QimaoBookReviews value) => QimaoReviewSession(bookReviews: value, paragraphs: paragraphs);
  QimaoReviewSession withParagraph(String chapterId, String paragraphId, QimaoParagraphReviews value) =>
    QimaoReviewSession(bookReviews: bookReviews, paragraphs: Map.unmodifiable({...paragraphs, (chapterId, paragraphId): value}));
  DownloadReviewData toDownload(Book book) {
    final ids = book.catalog.map((c) => c.id).toSet();
    return DownloadReviewData(
      reviews: List.unmodifiable([
        ...?bookReviews?.reviews,
        for (final entry in paragraphs.entries)
          if (ids.contains(entry.key.$1)) ...entry.value.reviews,
      ]),
      evaluationFields: bookReviews?.evaluation.fields ?? const {},
      bookComplete: false, paragraphComplete: false,
    );
  }
}
), ''), 100),
  );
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
  };
}

class QimaoBookReviews {
  const QimaoBookReviews(this.evaluation, this.reviews, {this.nextId});
  final BookEvaluation evaluation;
  final List<Review> reviews;
  final String? nextId;
}

class QimaoParagraphReviews {
  const QimaoParagraphReviews(this.reviews, this.reportedCount, {this.nextId});
  final List<Review> reviews;
  final int? reportedCount;
  final String? nextId;
}

class QimaoReviewImport {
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
    String? paragraphId, ReviewAnchor? anchor}) {
    final result = <Review>[];
    final ids = <String>{};
    final legacyKeys = <(String?, String)>{};
    for (final raw in rows) {
      final row = object(raw);
      _scope(row, 'book_id', bookId);
      if (chapterId != null) _scope(row, 'chapter_id', chapterId);
      if (paragraphId != null) _scope(row, 'paragraph_id', paragraphId);
      final body = _text(row['content']);
      if (body == null) throw const FormatException('评论正文无效');
      final user = row['user_info'];
      final nickname = _text(row['nickname'], max: 200) ??
        (user is Map<String, dynamic> ? _text(user['nickname'], max: 200) : null);
      final id = _text(row['comment_id']?.toString(), max: 200);
      if (id != null ? !ids.add(id) : !legacyKeys.add((nickname, body))) continue;
      final rating = int.tryParse(row['eval_rating']?.toString() ?? '');
      result.add(Review(type: chapterId == null ? ReviewType.book : ReviewType.paragraph,
        source: 'qimao-response', id: id, bookId: bookId, chapterId: chapterId,
        nickname: nickname, body: body, anchor: anchor,
        likes: BookEvaluation._count(row['like_count']),
        rating: rating != null && rating >= 1 && rating <= 3 ? rating.toDouble() : null));
      // comment_time is a display string. last_reply_time is not creation time.
    }
    return List.unmodifiable(result);
  }

  static String? cursor(Object? value) {
    if (value == null || value == '') return null;
    if (value is! String || value.length > 2048 || value.trim().isEmpty) {
      throw const FormatException('无效分页游标');
    }
    return value;
  }

  static QimaoBookReviews book(String bookId, Map<String, dynamic> root) {
    final data = _data(root);
    _scope(data, 'book_id', bookId);
    final info = data['evaluates_info'] == null ? <String, dynamic>{} : object(data['evaluates_info']);
    final rows = _rows(_list(data['list']), bookId);
    return QimaoBookReviews(BookEvaluation.fromJson(info), rows,
      nextId: cursor(data['next_id']));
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
    if (data['comment_list'] is List) rows.addAll(_list(data['comment_list']));
    for (final key in preferTimeZone ? ['time_zone', 'hot_zone'] : ['hot_zone', 'time_zone']) {
      if (data[key] == null) continue;
      rows.addAll(_list(object(data[key])['comment_list']));
    }
    if (data['hot_zone'] == null && data['time_zone'] == null && data['comment_list'] == null) {
      throw const FormatException('缺少评论分区');
    }
    final time = data['time_zone'];
    final hot = data['hot_zone'];
    final timeCount = time is Map<String, dynamic> ? BookEvaluation._count(time['comment_count']) : null;
    final hotCount = hot is Map<String, dynamic> ? BookEvaluation._count(hot['comment_count']) : null;
    // These zones can overlap. Never add their totals.
    return QimaoParagraphReviews(_rows(rows, book.bookId, chapterId: chapterId,
      paragraphId: paragraphId, anchor: anchor), timeCount ?? hotCount ?? BookEvaluation._count(data['comment_count']),
      nextId: cursor(time is Map<String, dynamic> ? time['next_id'] ?? data['next_id'] : data['next_id']));
  }
  /// One explicit bundle; all entries must validate before replacing a session.
  static QimaoReviewSession bundle(Book current, Map<String, dynamic> root) {
    if (root['bookId']?.toString() != current.bookId) {
      throw const FormatException('导入资料不属于当前书籍');
    }
    var result = const QimaoReviewSession();
    if (root['bookResponse'] != null) {
      result = result.withBook(book(current.bookId, object(root['bookResponse'])));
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
    return result;
  }
}

/// Explicitly imported data, scoped to the selected book. First-page response
/// examples do not prove pagination or complete paragraph coverage.
class QimaoReviewSession {
  const QimaoReviewSession({this.bookReviews, this.paragraphs = const {}});
  final QimaoBookReviews? bookReviews;
  final Map<(String, String), QimaoParagraphReviews> paragraphs;
  QimaoReviewSession withBook(QimaoBookReviews value) => QimaoReviewSession(bookReviews: value, paragraphs: paragraphs);
  QimaoReviewSession withParagraph(String chapterId, String paragraphId, QimaoParagraphReviews value) =>
    QimaoReviewSession(bookReviews: bookReviews, paragraphs: Map.unmodifiable({...paragraphs, (chapterId, paragraphId): value}));
  DownloadReviewData toDownload(Book book) {
    final ids = book.catalog.map((c) => c.id).toSet();
    return DownloadReviewData(
      reviews: List.unmodifiable([
        ...?bookReviews?.reviews,
        for (final entry in paragraphs.entries)
          if (ids.contains(entry.key.$1)) ...entry.value.reviews,
      ]),
      evaluationFields: bookReviews?.evaluation.fields ?? const {},
      bookComplete: false, paragraphComplete: false,
    );
  }
}
