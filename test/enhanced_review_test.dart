import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_exporter.dart';

void main() {
  String batch(List<dynamic> rows) => jsonEncode({'version': 1, 'reviews': rows});

  test('missing fields remain null without fake identity or metrics', () {
    final result = ReviewBatch.importJson(batch([{'type': 'book'}]));
    expect(result.issues, isEmpty);
    final r = result.reviews.single;
    expect(r.toJson().entries.where((e) => e.key != 'type').every((e) => e.value == null), isTrue);
    expect(ReviewExporter.toMarkdown([r]), isNot(contains('点赞')));
  });

  test('strict envelope rejects malformed, unknown and noninteger versions', () {
    for (final input in ['{', '[]', '{"version":2,"reviews":[]}',
      '{"version":1.0,"reviews":[]}', '{"version":1,"reviews":[],"extra":0}',
      '{"version":1,"reviews":{}}']) {
      final result = ReviewBatch.importJson(input);
      expect(result.reviews, isEmpty);
      expect(result.issues.single.index, isNull);
    }
  });

  test('bad rows isolated; same paragraph and duplicate IDs retained', () {
    final anchor = ReviewAnchor.capture(['前', '正文', '后'], 1);
    final valid = Review(type: ReviewType.paragraph, id: 'same', anchor: anchor).toJson();
    final result = ReviewBatch.importJson(batch([
      valid, {'type': 'book', 'likes': '1'}, null,
      {'type': 'book', 'surprise': true}, valid,
    ]));
    expect(result.reviews, hasLength(2));
    expect(result.issues.map((e) => e.index), [1, 2, 3]);
    expect(result.reviews.map((e) => e.anchor!.index), [1, 1]);
  });

  test('invalid scalar types, scope and normalized invalid dates isolated', () {
    final invalid = [
      {'type': 'BOOK'}, {'type': 'book', 'body': 1},
      {'type': 'book', 'likes': -1}, {'type': 'book', 'likes': 1.5},
      {'type': 'book', 'rating': '5'}, {'type': 'book', 'time': '2026-02-30T12:00:00Z'},
      {'type': 'book', 'time': '2026-01-01T12:00:00'},
      {'type': 'book', 'time': '2026-01-01T25:00:00Z'},
      {'type': 'book', 'chapterId': 'c'}, {'type': 'paragraph', 'anchor': []},
    ];
    final result = ReviewBatch.importJson(batch(invalid));
    expect(result.reviews, isEmpty);
    expect(result.issues, hasLength(invalid.length));
  });

  test('SHA256 and whitespace normalization are deterministic', () {
    expect(ReviewAnchor.digest('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(ReviewAnchor.normalize(' a\r\n\t b\r c\u3000'), 'a b c');
    final anchor = ReviewAnchor(index: 0, text: 'a\r\nb');
    expect(anchor.locate([' a  b ']).status, AnchorStatus.exact);
    expect(anchor.text, 'a\r\nb');
    final json = anchor.toJson()..['hash'] = 'bad';
    expect(() => ReviewAnchor.fromJson(json), throwsFormatException);
  });

  test('unique exact and moved; changed text never matches index alone', () {
    final a = ReviewAnchor.capture(['前', '正文', '后'], 1);
    expect(a.locate(['前', '正文', '后']).status, AnchorStatus.exact);
    final moved = a.locate(['插入', '前', '正文', '后']);
    expect(moved.status, AnchorStatus.moved);
    expect(moved.index, 2);
    expect(a.locate(['前', '修改后的正文', '后']).status, AnchorStatus.unmatched);
    expect(a.locate([]).index, isNull);
  });

  test('repeated text does not prefer original index', () {
    final a = ReviewAnchor(index: 0, text: '同段');
    final match = a.locate(['同段', '同段']);
    expect(match.status, AnchorStatus.ambiguous);
    expect(match.index, isNull);
    expect(match.candidates, [0, 1]);
  });

  test('context resolves only uniquely; repeating context stays ambiguous', () {
    final a = ReviewAnchor.capture(['甲', '同段', '乙'], 1);
    expect(a.locate(['同段', '甲', '同段', '乙']).index, 2);
    expect(a.locate(['甲', '同段', '乙', '甲', '同段', '乙']).status, AnchorStatus.ambiguous);
    expect(a.locate(['丙', '同段', '丁', '同段']).status, AnchorStatus.ambiguous);
    expect(ReviewAnchor(index: 0, text: ' \n').locate([' ']).status, AnchorStatus.unmatched);
  });

  test('sorting is stable, uses obtained data and keeps null after zero', () {
    final rows = [
      Review(type: ReviewType.chapter, id: 'null', chapterId: 'c'),
      Review(type: ReviewType.chapter, id: 'zero', chapterId: 'c', likes: 0, time: DateTime.utc(1970)),
      Review(type: ReviewType.chapter, id: 'hot', chapterId: 'c', likes: 9, time: DateTime.utc(2026)),
      Review(type: ReviewType.chapter, id: 'tie', chapterId: 'c', likes: 9, time: DateTime.utc(2026)),
      Review(type: ReviewType.chapter, id: 'other', chapterId: 'd', likes: 100),
    ];
    for (final sort in [ReviewSort.hot, ReviewSort.newest]) {
      expect(ReviewExporter.select(rows, chapterId: 'c', sort: sort).map((r) => r.id),
        ['hot', 'tie', 'zero', 'null']);
    }
    expect(rows.first.id, 'null');
    expect(ReviewExporter.select(rows, bookId: 'missing'), isEmpty);
  });

  test('JSON roundtrip preserves user text, null, replies and multiple reviews', () {
    const text = '"\\\n<script>& [x](javascript:alert(1)) 😀';
    final rows = [Review(type: ReviewType.paragraph, body: text, parentId: 'unknown',
      anchor: ReviewAnchor.capture(['x'], 0)), Review(type: ReviewType.book, rating: 4.5)];
    final result = ReviewBatch.importJson(ReviewExporter.toJson(rows));
    expect(result.issues, isEmpty);
    expect(result.reviews.first.body, text);
    expect(result.reviews.first.parentId, 'unknown');
    expect(result.reviews.first.likes, isNull);
    expect(result.reviews.last.rating, 4.5);
  });

  test('Markdown escapes HTML, links, headings, fences and metadata', () {
    const attack = '<img src=x>\n# h\r\n[x](javascript:a)\n```\n|x| &';
    final md = ReviewExporter.toMarkdown([Review(type: ReviewType.book, body: attack, nickname: attack)]);
    expect(md, isNot(contains('<img')));
    expect(md, isNot(contains('[x]')));
    expect(md, isNot(contains('\n# h')));
    expect(md, isNot(contains('```')));
    expect(md, contains('&#60;img'));
    expect(md, contains('<br>'));
    expect(md, contains('&#38;'));
  });

  test('CLI static exports and readable issue report are compatible', () {
    final imported = ReviewBatch.importJson(batch([
      {'type': 'book', 'body': 'ok'}, {'type': 'book', 'likes': -1},
    ]));
    final String json = ReviewExporter.toJson(imported.reviews);
    final String markdown = ReviewExporter.toMarkdown(imported.reviews);
    expect(ReviewBatch.importJson(json).reviews.single.body, 'ok');
    expect(markdown, contains('ok'));
    expect(imported.issues.join('\n'), contains('reviews[1]: Invalid likes'));
    expect(ReviewBatch.importJson('{').issues.single.toString(), startsWith('document:'));
  });

  test('export entry points apply book/chapter filtering and sorting', () {
    final rows = [
      Review(type: ReviewType.chapter, bookId: 'b', chapterId: 'c', id: 'low', likes: 0),
      Review(type: ReviewType.chapter, bookId: 'other', chapterId: 'c', id: 'excluded', likes: 99),
      Review(type: ReviewType.chapter, bookId: 'b', chapterId: 'c', id: 'high', likes: 2),
    ];
    final result = ReviewBatch.importJson(ReviewExporter.toJson(rows,
      bookId: 'b', chapterId: 'c', sort: ReviewSort.hot));
    expect(result.reviews.map((r) => r.id), ['high', 'low']);
    final md = ReviewExporter.toMarkdown(rows, bookId: 'b', chapterId: 'c', sort: ReviewSort.hot);
    expect(md, isNot(contains('excluded')));
    expect(md.indexOf('high'), lessThan(md.indexOf('low')));
  });

  test('timezone and leap dates roundtrip without invented timestamps', () {
    final result = ReviewBatch.importJson(batch([
      {'type': 'book', 'time': '2024-02-29T08:30:00+08:00'},
      {'type': 'book', 'time': '2023-02-29T00:00:00Z'},
      {'type': 'book', 'time': null},
    ]));
    expect(result.issues.single.index, 1);
    expect(result.reviews.first.time, DateTime.utc(2024, 2, 29, 0, 30));
    expect(result.reviews.last.time, isNull);
    expect(ReviewBatch.importJson(ReviewExporter.toJson(result.reviews)).issues, isEmpty);
  });

  test('invalid anchor is isolated and following valid rows survive', () {
    final valid = ReviewAnchor.capture(['text'], 0).toJson();
    final result = ReviewBatch.importJson(batch([
      {'type': 'paragraph', 'anchor': {...valid, 'hash': 'tampered'}},
      {'type': 'paragraph', 'anchor': {...valid, 'index': -1}},
      {'type': 'paragraph', 'anchor': {...valid, 'extra': true}},
      {'type': 'chapter', 'anchor': valid},
      {'type': 'paragraph', 'anchor': valid},
    ]));
    expect(result.issues.map((i) => i.index), [0, 1, 2, 3]);
    expect(result.reviews.single.anchor!.text, 'text');
  });

  test('Markdown whitespace cannot create an indented code block', () {
    expect(ReviewExporter.escapeMarkdown('    <b>'),
      '&#32;&#32;&#32;&#32;&#60;b&#62;');
    expect(ReviewExporter.escapeMarkdown('&lt;'), '&#38;lt&#59;');
  });

  test('unsupported providers cannot carry fake data', () {
    expect(() => ReviewProviderResult(status: ReviewProviderStatus.unsupported,
      reviews: [Review(type: ReviewType.book)]), throwsArgumentError);
  });

  test('default provider is unsupported, never fake successful empty fetch', () async {
    final result = await const UnsupportedReviewProvider().fetch(bookId: 'b');
    expect(result.status, ReviewProviderStatus.unsupported);
    expect(result.reviews, isEmpty);
  });
}
