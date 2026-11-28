import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/reader_review_index.dart';

Review row(String text, {String? bookId = 'b', String? chapterId = 'c', ReviewAnchor? anchor}) => Review(
  type: ReviewType.paragraph, id: 'duplicate-id', bookId: bookId,
  chapterId: chapterId, body: text, anchor: anchor,
);

void main() {
  test('same paragraph has one group with actual count, preserving duplicate IDs and order', () {
    final a = ReviewAnchor(index: 0, text: 'unique');
    final rows = [row('first', anchor: a), row('second', anchor: a)];
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['unique']}, reviews: rows);
    expect(index.groups['c']!.keys, [0]);
    expect(index.reviewsAt('c', 0), orderedEquals(rows));
    expect(index.reviewsAt('c', 0), hasLength(2));
    expect(() => index.reviewsAt('c', 0).clear(), throwsUnsupportedError);
    expect(() => index.groups['c']!.clear(), throwsUnsupportedError);
    expect(() => index.groups.clear(), throwsUnsupportedError);
    rows.clear();
    expect(index.reviewsAt('c', 0), hasLength(2));
  });

  test('moved paragraph attaches to resolved index instead of old index', () {
    final review = row('moved', anchor: ReviewAnchor(index: 0, text: 'target'));
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['inserted', 'target']}, reviews: [review]);
    expect(index.reviewsAt('c', 0), isEmpty);
    expect(index.reviewsAt('c', 1), [review]);
  });

  test('missing anchor, missing chapter, empty, changed and ambiguous text never attach', () {
    final rows = [
      row('no anchor'),
      row('no chapter', chapterId: null, anchor: ReviewAnchor(index: 0, text: 'unique')),
      row('unknown chapter', chapterId: 'absent', anchor: ReviewAnchor(index: 0, text: 'unique')),
      row('blank', anchor: ReviewAnchor(index: 3, text: '  ')),
      row('changed', anchor: ReviewAnchor(index: 0, text: 'removed')),
      row('ambiguous', anchor: ReviewAnchor(index: 1, text: 'repeat')),
    ];
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['unique', 'repeat', 'repeat', '']}, reviews: rows);
    expect(index.groups, isEmpty);
    expect(index.unlocated.map((r) => r.review), orderedEquals(rows));
    expect(index.unlocated.every((r) => r.reason.isNotEmpty), isTrue);
  });

  test('other or missing book IDs excluded even when chapter and anchor match', () {
    final a = ReviewAnchor(index: 0, text: 'same');
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['same']}, reviews: [
      row('own', anchor: a),
      for (final bookId in <String?>['other', null, '']) row('foreign', bookId: bookId, anchor: a),
      Review(type: ReviewType.book, bookId: 'other', body: 'foreign book review'),
    ]);
    expect(index.reviewsAt('c', 0).map((r) => r.body), ['own']);
    expect(index.excludedCount, 4);
    expect(index.unlocated, isEmpty);
    expect(index.book, isEmpty);
  });

  test('chapters with identical text stay separate; book/chapter comments are not paragraph counts', () {
    final a = ReviewAnchor(index: 0, text: 'same');
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['same'], 'd': ['same']}, reviews: [
      row('one', anchor: a), row('two', chapterId: 'd', anchor: a),
      Review(type: ReviewType.book, bookId: 'b', body: 'book'),
      Review(type: ReviewType.chapter, bookId: 'b', chapterId: 'c', body: 'chapter'),
    ]);
    expect(index.reviewsAt('c', 0).single.body, 'one');
    expect(index.reviewsAt('d', 0).single.body, 'two');
    expect(index.book.single.body, 'book');
    expect(index.chapter['c']!.single.body, 'chapter');
    expect(index.reviewsAt('absent', 0), isEmpty);
  });

  test('empty comments produce an empty readable index', () {
    final index = ReaderReviewIndex(bookId: 'b', chapters: {'c': ['text']}, reviews: []);
    expect(index.reviewsAt('c', 0), isEmpty);
    expect(index.groups, isEmpty);
    expect(index.unlocated, isEmpty);
    expect(index.excludedCount, 0);
  });
}
