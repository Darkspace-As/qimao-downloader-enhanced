// SSLA v1.0 or later; non-commercial.
import '../../models/book.dart';
import '../reviews/review.dart';
import '../epub3_exporter.dart';
import 'download_epub.dart';

/// Contract for a separately verified and authorized source. This is NOT a
/// Qimao network protocol and contains no guessed URLs, tokens or requests.
class AuthorizedReviewPage {
  const AuthorizedReviewPage({required this.reviews, this.nextCursor, this.images = const {}});
  final List<Review> reviews;
  final String? nextCursor;
  final Map<Review, List<EpubIllustration>> images;
}

typedef AuthorizedReviewPageReader = Future<AuthorizedReviewPage> Function({
  required String bookId, required String? chapterId, required String? cursor,
  required DownloadEpubOptions options,
});

/// Bounded sequential pagination. An error, repeated cursor, invalid scope or
/// exhausted budget must never be reported as an empty successful result.
class AuthorizedReviewFeed {
  AuthorizedReviewFeed(this.readPage, {this.maxPages = 500, this.maxRows = 10000,
    this.pageTimeout = const Duration(seconds: 20)}) {
    if (maxPages < 1 || maxPages > 5000 || maxRows < 1 || maxRows > 10000 ||
        pageTimeout <= Duration.zero) {
      throw ArgumentError('Invalid source budget');
    }
  }
  final AuthorizedReviewPageReader readPage;
  final int maxPages, maxRows;
  final Duration pageTimeout;

  Future<DownloadReviewData> collect(Book book, DownloadEpubOptions options) async {
    options.validate();
    final rows = <Review>[];
    final images = <Review, List<EpubIllustration>>{};
    var pages = 0;
    Future<bool> scope(String? chapter) async {
      String? cursor;
      final seen = <String>{};
      do {
        if (pages >= maxPages || rows.length >= maxRows) return false;
        pages++;
        AuthorizedReviewPage page;
        try {
          page = await readPage(bookId: book.bookId, chapterId: chapter,
            cursor: cursor, options: options).timeout(pageTimeout);
        } catch (_) {
          return false;
        }
        if (page.reviews.length > maxRows - rows.length ||
            page.reviews.any((r) => r.bookId != book.bookId ||
              (chapter == null ? r.type != ReviewType.book || r.chapterId != null :
                r.type != ReviewType.paragraph || r.chapterId != chapter))) {
          return false;
        }
        for (final review in page.reviews) {
          rows.add(review);
          if (options.commentImages && page.images.containsKey(review)) {
            images[review] = page.images[review]!;
          }
        }
        cursor = page.nextCursor;
        if (cursor != null && (cursor.isEmpty || cursor.length > 2048 || !seen.add(cursor))) {
          return false;
        }
      } while (cursor != null);
      return true;
    }

    final bookComplete = !options.bookReviews || await scope(null);
    var paragraphComplete = true;
    if (options.paragraphReviews) {
      for (final chapter in book.catalog) {
        if (!await scope(chapter.id)) {
          paragraphComplete = false;
          if (pages >= maxPages || rows.length >= maxRows) break;
        }
      }
    }
    return DownloadReviewData(reviews: List.unmodifiable(rows),
      images: Map.unmodifiable(images), bookComplete: bookComplete,
      paragraphComplete: paragraphComplete);
  }
}
