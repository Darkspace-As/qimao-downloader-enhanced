// Original, offline-testable response mapping for explicitly authorized services.
// No source scripts, source hosts, account tokens or access-control logic.
class FanqieBookReviewPage {
  FanqieBookReviewPage._(this.rows, this.rejected, this.hasMore, this.cursor);
  final List<Map<String, dynamic>> rows;
  final int rejected;
  final bool? hasMore;
  final String? cursor;

  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : const {};
  static String? _text(Object? value) => value is String ? value : null;

  /// The service must attest book identity and scope in its own envelope.
  /// The nested preview layout was observed in a user-supplied reader rule;
  /// it is not evidence of a complete page, valid cursor or live permission.
  static FanqieBookReviewPage parse(Map<String, dynamic> data, String bookId) {
    if (data['book_id'] != bookId || data['scope'] != 'book_reviews') {
      throw const FormatException('书评身份或范围无效');
    }
    final inner = _map(data['data']);
    final list = data['comments'] ?? data['data_list'] ??
        inner['data_list'] ?? inner['comments'] ?? inner['comment'];
    if (list is! List || list.length > 1000) {
      throw const FormatException('书评列表无效或超限');
    }
    final rows = <Map<String, dynamic>>[];
    var rejected = 0;
    for (final raw in list) {
      final wrapper = _map(raw);
      final row = _map(wrapper['comment'] ?? raw);
      final common = _map(row['common']);
      final content = _map(common['content'] ?? row['content']);
      final user = _map(common['user_info'] ?? row['user_info']);
      final userBase = _map(user['base_info'] ?? user);
      // The normalized service supplies a stable ID. Never hash a truncated
      // preview, nickname or array offset to pretend it is an upstream ID.
      final id = _text(row['comment_id'] ?? wrapper['comment_id'] ?? common['comment_id']);
      final body = _text(row['text'] ?? content['text']);
      final nickname = _text(row['user_name'] ?? userBase['user_name'] ?? userBase['name']);
      final score = row['score'];
      final rating = score is num && score.isFinite ? score.toDouble() : null;
      final likes = row['like_count'];
      if (id == null || id.trim().isEmpty || id.length > 200 ||
          (body?.length ?? 0) > 20000 || (nickname?.length ?? 0) > 500 ||
          (body?.trim().isNotEmpty != true && !const [1.0, 2.0, 3.0].contains(rating))) {
        rejected++;
        continue;
      }
      rows.add({
        'type': 'book', 'source': 'fanqie', 'bookId': bookId, 'id': id,
        'body': body, 'nickname': nickname, 'rating': rating,
        'likes': likes is int && likes >= 0 ? likes : null,
      });
    }
    final more = data['has_more'];
    final next = data['cursor'];
    return FanqieBookReviewPage._(List.unmodifiable(rows), rejected,
      more is bool ? more : null,
      next is String && next.isNotEmpty && next.length <= 2048 ? next : null);
  }
}
