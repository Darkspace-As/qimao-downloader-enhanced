import 'review.dart';

/// A same-book review that cannot safely be attached to the supplied text.
class ReaderUnlocatedReview {
  final Review review;
  final String reason;
  const ReaderUnlocatedReview(this.review, this.reason);
}

/// Immutable snapshot. Never guesses by an old index or deduplicates review IDs.
class ReaderReviewIndex {
  final String bookId;
  final Map<String, Map<int, List<Review>>> groups;
  final List<Review> book;
  final Map<String, List<Review>> chapter;
  final List<ReaderUnlocatedReview> unlocated;
  final int excludedCount;

  ReaderReviewIndex._(this.bookId, this.groups, this.book, this.chapter,
      this.unlocated, this.excludedCount);

  factory ReaderReviewIndex({
    required String bookId,
    required Map<String, List<String>> chapters,
    required Iterable<Review> reviews,
  }) {
    if (bookId.trim().isEmpty) {
      throw ArgumentError.value(bookId, 'bookId', 'Must not be blank');
    }
    final indexes = <String, ReviewAnchorIndex>{};
    final groups = <String, Map<int, List<Review>>>{};
    final book = <Review>[];
    final chapter = <String, List<Review>>{};
    final unlocated = <ReaderUnlocatedReview>[];
    var excluded = 0;
    for (final review in reviews) {
      if (review.bookId != bookId) {
        excluded++;
        continue;
      }
      if (review.type == ReviewType.book) {
        book.add(review);
        continue;
      }
      final chapterId = review.chapterId;
      final paragraphs = chapters[chapterId];
      if (chapterId == null || paragraphs == null) {
        unlocated.add(ReaderUnlocatedReview(review, '章节 ID 缺失或章节不存在'));
        continue;
      }
      if (review.type == ReviewType.chapter) {
        chapter.putIfAbsent(chapterId, () => <Review>[]).add(review);
        continue;
      }
      final anchor = review.anchor;
      if (anchor == null) {
        unlocated.add(ReaderUnlocatedReview(review, '未提供段落锚点'));
        continue;
      }
      final match = anchor.locate(indexes.putIfAbsent(chapterId, () => ReviewAnchorIndex(paragraphs)));
      final i = match.index;
      if ((match.status == AnchorStatus.exact ||
              match.status == AnchorStatus.moved) &&
          i != null && i >= 0 && i < paragraphs.length) {
        groups.putIfAbsent(chapterId, () => <int, List<Review>>{})
            .putIfAbsent(i, () => <Review>[]).add(review);
      } else {
        unlocated.add(ReaderUnlocatedReview(review,
            match.status == AnchorStatus.ambiguous
                ? '段落存在歧义，未猜测位置' : '段落未匹配（缺失、变化或空白）'));
      }
    }
    return ReaderReviewIndex._(
      bookId,
      Map<String, Map<int, List<Review>>>.unmodifiable(groups.map(
        (id, rows) => MapEntry(id, Map<int, List<Review>>.unmodifiable(
          rows.map((i, items) => MapEntry(i, List<Review>.unmodifiable(items))),
        )),
      )),
      List<Review>.unmodifiable(book),
      Map<String, List<Review>>.unmodifiable(chapter.map(
        (id, items) => MapEntry(id, List<Review>.unmodifiable(items)),
      )),
      List<ReaderUnlocatedReview>.unmodifiable(unlocated),
      excluded,
    );
  }

  List<Review> reviewsAt(String chapterId, int paragraphIndex) =>
      groups[chapterId]?[paragraphIndex] ?? const <Review>[];
}
