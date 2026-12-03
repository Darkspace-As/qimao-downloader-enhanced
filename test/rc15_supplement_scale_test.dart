// Offline regression for ordinary EPUB supplement/recovery, not a network benchmark.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';

void main() {
  const count = int.fromEnvironment('RC15_CHAPTERS', defaultValue: 1000);
  test('RC15 offline long novel, multi-round recovery and duplicates', () {
    if (count != 1000 && count != 4000) {
      throw ArgumentError('RC15_CHAPTERS must be 1000 or 4000');
    }
    final catalog = List.generate(count,
      (i) => BookChapter(id: 'c$i', title: '原创章节$i', sort: i + 1));
    final book = Book(bookId: 'rc15-synthetic', title: '原创压力测试',
      author: '原创', intro: '', wordsNum: count * 20, tags: '', imgUrl: '',
      catalog: catalog);
    final chapters = {for (final c in catalog) c.id: '原创正文 ${c.id}'};
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviewLimit: 2,
      commentImages: false, cover: false);
    Review row(int i, int batch) => Review(type: ReviewType.paragraph,
      bookId: book.bookId, chapterId: catalog[i].id, id: '$batch-$i',
      source: 'synthetic', body: '原创离线段评 $batch-$i',
      anchor: ReviewAnchor.capture([chapters[catalog[i].id]!], 0));
    final watch = Stopwatch()..start();
    final first = buildDownloadEpub(book, chapters, options: options,
      reviews: DownloadReviewData(paragraphComplete: true,
        reviews: List.generate(count ~/ 2, (i) => row(i, 0))));
    final baseline = EpubReviewRecovery.read(first.bytes, book);
    expect(first.paragraphReviewCount, count ~/ 2);
    expect(first.paragraphChapterCount, count ~/ 2);
    final all = List.generate(count, (i) => row(i, 0));
    final second = buildDownloadEpub(book, chapters, options: options,
      reviews: DownloadReviewData(paragraphComplete: true,
        reviews: [...all, all.last]), preservedReviews: baseline.rows);
    final recovered = EpubReviewRecovery.read(second.bytes, book);
    EpubReviewRecovery.verifyPreserved(recovered, baseline.rows);
    expect(second.paragraphReviewCount, count);
    expect(second.paragraphChapterCount, count);
    final third = buildDownloadEpub(book, chapters, options: options,
      reviews: DownloadReviewData(paragraphComplete: true,
        reviews: [...List.generate(count, (i) => row(i, 1)), all.first]),
      preservedReviews: recovered.rows);
    final finalRows = EpubReviewRecovery.read(third.bytes, book);
    EpubReviewRecovery.verifyPreserved(finalRows, recovered.rows);
    expect(third.paragraphReviewCount, count * 2);
    expect(third.paragraphChapterCount, count);
    expect(finalRows.rows.length, count * 2);
    expect(finalRows.legacy, isFalse);
    // ignore: avoid_print
    print(jsonEncode({'chapters': count, 'rows': finalRows.rows.length,
      'elapsedMs': watch.elapsedMilliseconds, 'epubBytes': third.bytes.length,
      'peakRssBytes': ProcessInfo.maxRss}));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
