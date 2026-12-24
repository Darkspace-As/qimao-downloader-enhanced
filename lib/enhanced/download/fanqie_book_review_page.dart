// Original, offline-testable response mapping for explicitly authorized services.
// No source scripts, source hosts, account tokens or access-control logic.
import 'review_source_fields.dart';

class FanqieBookReviewPage {
  FanqieBookReviewPage._(this.rows, this.rejected, this.hasMore, this.cursor,
    this.reportedTotal, this.totalInvalid);
  final List<Map<String, dynamic>> rows;
  final int rejected;
  final bool? hasMore;
  final String? cursor;
  final int? reportedTotal;
  final bool totalInvalid;

  static Map<String, dynamic> _map(Object? value) =>
      value is Map<String, dynamic> ? value : const {};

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
      for (final item in [wrapper, row, common]) {
        if (item['book_id'] != null &&
            ReviewSourceFields.stableId(item['book_id']) != bookId) {
          throw const FormatException('书评记录不属于所选书籍');
        }
        if (item['scope'] != null && item['scope'] != 'book_reviews') {
          throw const FormatException('书评记录范围不一致');
        }
      }
      final id = ReviewSourceFields.stableId(
        row['comment_id'] ?? wrapper['comment_id'] ?? common['comment_id']);
      final rawBody = row['text'] ?? content['text'];
      final body = ReviewSourceFields.text(rawBody, allowEmpty: true);
      final nickname = ReviewSourceFields.text(
        row['user_name'] ?? userBase['user_name'] ?? userBase['name'], max: 500);
      // An authorized service can explicitly attest incomplete preview text.
      // Absence of this optional flag does not prove upstream completeness.
      final truncated = [wrapper, row, common, content].any((item) =>
        item['is_truncated'] == true || item['content_complete'] == false);
      final score = row['score'];
      final rating = score is num && score.isFinite ? score.toDouble() : null;
      final likes = ReviewSourceFields.nonnegativeCount(row['like_count'] ?? common['like_count']);
      final time = ReviewSourceFields.explicitCreationTime(row['created_at'] ?? common['created_at']);
      if (id == null || truncated || (rawBody != null && body == null) ||
          (body?.trim().isNotEmpty != true && !const [1.0, 2.0, 3.0].contains(rating))) {
        rejected++;
        continue;
      }
      rows.add({
        'type': 'book', 'source': 'fanqie', 'bookId': bookId, 'id': id,
        'body': body?.trim().isNotEmpty == true ? body : null,
        'nickname': nickname, 'rating': rating, 'likes': likes,
        'time': time?.toIso8601String(),
      });
    }
    final more = data['has_more'];
    final next = data['cursor'];
    // Optional authorized-service total, not a guess from page size, a UI
    // label, paragraph count, or a nested unverified upstream field.
    final rawTotal = data['total'];
    final total = ReviewSourceFields.nonnegativeCount(rawTotal);
    return FanqieBookReviewPage._(List.unmodifiable(rows), rejected,
      more is bool ? more : null,
      next is String && next.trim().isNotEmpty && next.length <= 2048 ? next : null,
      total, rawTotal != null && total == null);
  }
}
