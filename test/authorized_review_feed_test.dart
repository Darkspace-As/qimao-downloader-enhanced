import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/authorized_review_feed.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';

final book = Book(bookId: 'own', title: '原创', author: '作者', intro: '', wordsNum: 2,
  tags: '', imgUrl: '', catalog: [BookChapter(id: 'c1', title: '一', sort: 1)]);
Review bookReview(String id, {String bookId = 'own'}) =>
  Review(type: ReviewType.book, id: id, bookId: bookId, body: id);

void main() {
  test('verified adapter follows cursors and honors independent switches', () async {
    final calls = <(String?, String?)>[];
    final feed = AuthorizedReviewFeed(({required bookId, required chapterId, required cursor, required options}) async {
      calls.add((chapterId, cursor));
      expect(bookId, 'own');
      return AuthorizedReviewPage(reviews: [bookReview(cursor ?? 'first')],
        nextCursor: cursor == null ? 'next' : null);
    });
    final result = await feed.collect(book, const DownloadEpubOptions(paragraphReviews: false));
    expect(calls, [(null, null), (null, 'next')]);
    expect(result.bookComplete, isTrue);
    expect(result.reviews.length, 2);
  });

  test('repeat cursor and failed chapter do not claim completeness', () async {
    final feed = AuthorizedReviewFeed(({required bookId, required chapterId, required cursor, required options}) async {
      if (chapterId != null) throw StateError('unavailable');
      return AuthorizedReviewPage(reviews: [bookReview(cursor ?? 'first')], nextCursor: 'repeat');
    });
    final result = await feed.collect(book, const DownloadEpubOptions());
    expect(result.bookComplete, isFalse);
    expect(result.paragraphComplete, isFalse);
    expect(result.reviews.length, 2);
  });

  test('wrong book page is rejected and is not silently called empty', () async {
    final feed = AuthorizedReviewFeed(({required bookId, required chapterId, required cursor, required options}) async =>
      AuthorizedReviewPage(reviews: [bookReview('foreign', bookId: 'other')]));
    final result = await feed.collect(book, const DownloadEpubOptions(paragraphReviews: false));
    expect(result.bookComplete, isFalse);
    expect(result.reviews, isEmpty);
  });

  test('page budget limits calls and distinguishes incomplete from verified empty', () async {
    var calls = 0;
    final feed = AuthorizedReviewFeed(({required bookId, required chapterId, required cursor, required options}) async {
      calls++;
      return const AuthorizedReviewPage(reviews: []);
    }, maxPages: 1);
    final result = await feed.collect(book, const DownloadEpubOptions());
    expect(result.bookComplete, isTrue);
    expect(result.paragraphComplete, isFalse);
    expect(calls, 1);
  });
}
