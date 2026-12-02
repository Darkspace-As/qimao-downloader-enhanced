import 'review.dart';
import 'long_review_platform.dart';
Future<void> archiveCollectedReviews(Iterable<Review> rows) async {
  if (rows.isNotEmpty) await (await openLongReviewStore()).add(rows);
}
