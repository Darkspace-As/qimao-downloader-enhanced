import 'dart:convert';
import '../tool/export_download_sample.dart' show fixturePng;
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_novel_bundle.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart' show EpubIllustration;

void main() {
  final data = <String, dynamic>{'version': 1, 'source': 'fanqie', 'bookId': '123', 'title': '原创小说', 'author': '原创作者',
    'chapters': [{'id': '1', 'title': '第一章', 'content': '原创第一段'}, {'id': '2', 'title': '第二章', 'content': '原创第二段'}],
    'reviews': [{'type': 'book', 'source': 'fanqie', 'bookId': '123', 'id': 'r1', 'body': '原创书评'}]};
  test('a retried paragraph keeps its first likes and ordered photos across export', () {
    final base = FanqieNovelBundle.parse(jsonEncode(data));
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    DownloadReviewData batch(int likes, {String text = '新段评', bool swap = false}) {
      final row = Review(type: ReviewType.paragraph, source: 'fanqie', bookId: '123', id: 'p',
        chapterId: '1', body: text, likes: likes, anchor: ReviewAnchor(index: 0, text: '原创第一段'));
      final photos = [EpubIllustration.fromBase64(png), EpubIllustration(bytes: fixturePng(24, 24))];
      return DownloadReviewData(reviews: [row], paragraphComplete: true,
        images: {row: swap ? photos.reversed.toList() : photos});
    }
    final once = base.withSourceNotes(batch(1));
    final twice = once.withSourceNotes(batch(9));
    expect(twice.reviews, hasLength(2));
    expect(twice.reviews.last.likes, 1);
    expect(twice.reviewImages.values.single, hasLength(2));
    expect(() => twice.withSourceNotes(batch(10, swap: true)), throwsFormatException);
    expect(() => twice.withSourceNotes(batch(11, text: '其他正文')), throwsFormatException);
    final output = twice.exportEpub(const DownloadEpubOptions(), 1, 2);
    final verified = EpubReviewRecovery.read(output.bytes, twice.book);
    expect(verified.audit.paragraphRows, 1);
    expect(verified.audit.paragraphImageRows, 2);
    expect(verified.rows.singleWhere((r) => r.id == 'p').likes, 1);
  });

  test('history supplement reads original paragraphs only, keeps images and never mixes sources', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    final first = FanqieNovelBundle.parse(jsonEncode({...data, 'intro':'原书简介', 'reviewImages': [
      {'reviewId':'r1','images':[png]},
    ]}));
    const settings = DownloadEpubOptions();
    final start = first.exportEpub(settings,1,2);
    final metadata = <String,dynamic>{'source':'fanqie','format':'epub','bookId':'fanqie:123',
      'requestedChapters':2,'title':first.book.title,'author':first.book.author};
    final note = {'type':'paragraph','bookId':'123','id':'p','chapterId':'2','source':'fanqie',
      'body':'补入段评', 'anchor':ReviewAnchor(index:0,text:'原创第二段').toJson()};
    final extra = {'reviews':[note], 'reviewImages':[{'reviewId':'p','chapterId':'2','images':[png]}]};
    final (old,baseline) = FanqieNovelBundle.supplementInput(history:metadata,bytes:start.bytes,
      input:jsonEncode({...data,...extra}));
    final copy=old.exportEpub(settings,1,2,baseline:baseline);
    expect(copy.bookImageCount,1);
    expect(copy.paragraphImageCount,1);
    expect(copy.paragraphReviewCount,1);
    final current={...metadata,'fanqieCatalog':FanqieNovelBundle.historyCatalog(old.book)};
    expect(jsonEncode(current),isNot(contains('原创第二段')));
    final (again,merged)=FanqieNovelBundle.supplementInput(history:current,bytes:copy.bytes,
      input:jsonEncode({'version':1,'reviews':[{...note,'id':'p2','body':'再次补评'}]}));
    expect(again.chapters,first.chapters);
    expect(again.book.intro,'原书简介');
    final result=again.exportEpub(settings,1,2,baseline:merged);
    expect(result.paragraphReviewCount,2);
    final verified=EpubReviewRecovery.read(result.bytes,first.book);
    EpubReviewRecovery.verifyPreserved(verified,merged.rows,media:merged.media);
    expect(verified.media.reviewCount,2);
    expect(() => FanqieNovelBundle.supplementInput(history:metadata,bytes:start.bytes,
      input:jsonEncode(data).replaceFirst('原创第一段','更改第一段')), throwsFormatException);
    expect(() => FanqieNovelBundle.supplementInput(history:{...current,'source':'qimao'},
      bytes:start.bytes,input:jsonEncode({'version':1,...extra})), throwsFormatException);
    expect(() => FanqieNovelBundle.supplementInput(history:{...current,'bookId':'fanqie:456'},
      bytes:start.bytes,input:jsonEncode({'version':1,'reviews':[]})), throwsStateError);
  });

  test('authorized offline novel uses independent identity and shared EPUB engine', () {
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    expect(bundle.book.bookId, 'fanqie:123');
    expect(bundle.reviews.single.bookId, bundle.book.bookId);
    expect(bundle.selectBook(2, 2).catalog.single.id, '2');
    final result = bundle.exportEpub(const DownloadEpubOptions(bookReviews: true, paragraphReviews: true), 1, 2);
    expect(result.bookReviewCount, 1);
    expect(result.paragraphReviewCount, 0);
    expect(result.bytes, isNotEmpty);
    expect(result.warnings, isNotEmpty);
  });
  test('TXT handoff preserves preface and supports same-book reviews', () {
    final bundle = FanqieNovelBundle.fromTxt('前言\n第一章 原创\n正文一\n第二章 原创\n正文二',
      id: '123', title: '原创小说', author: '作者');
    expect(bundle.book.catalog.length, 3);
    expect(bundle.chapters.values.join('\n'), contains('前言'));
    expect(bundle.chapters.values.join('\n'), contains('正文二'));
    final merged = bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {'type':'book','source':'fanqie','bookId':'123','id':'r1','body':'原创评价'},
    ]}));
    expect(merged.reviews.single.bookId, 'fanqie:123');
    final result = merged.exportEpub(const DownloadEpubOptions(bookReviews:true), 1, 3);
    expect(result.bookReviewCount, 1);
    expect(() => bundle.withReviewFile(jsonEncode({'version':1,'reviews':[
      {'type':'book','source':'fanqie','bookId':'other','id':'r1','body':'原创评价'},
    ]})), throwsFormatException);
  });
  test('authorized paragraph records export actual anchored comments without claiming completeness', () {
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    final row = {'type': 'paragraph', 'source': 'fanqie', 'bookId': '123', 'id': 'p1',
      'chapterId': '1', 'body': '原创段评', 'anchor': ReviewAnchor(index: 0, text: '原创第一段').toJson()};
    final merged = bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [row]}));
    expect(merged.reviews.length, 2);
    final first = merged.exportEpub(const DownloadEpubOptions(), 1, 1);
    expect(first.bookReviewCount, 1);
    expect(first.paragraphReviewCount, 1);
    expect(first.paragraphChapterCount, 1);
    expect(first.warnings, isNotEmpty);
    final second = merged.exportEpub(const DownloadEpubOptions(), 2, 2);
    expect(second.paragraphReviewCount, 0);
    expect(() => bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {...row, 'anchor': ReviewAnchor(index: 0, text: '原创第一').toJson()},
    ]})), throwsFormatException);
    expect(() => bundle.withReviewFile(jsonEncode({'version': 1, 'reviews': [
      {...row, 'source': 'moyue'},
    ]})), throwsFormatException);
    final ambiguous = FanqieNovelBundle.parse(jsonEncode({...data,
      'chapters': [{'id': '1', 'title': '第一章', 'content': '原创第一段\n原创第一段'}]}));
    expect(() => ambiguous.withReviewFile(jsonEncode({'version': 1, 'reviews': [row]})),
      throwsFormatException);
  });

  test('local review pictures survive shared EPUB and respect the image switch', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=';
    final bundle = FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'r1', 'images': [png]},
    ]}));
    expect(bundle.reviewImages.length, 1);
    final row = {'type': 'paragraph', 'source': 'fanqie', 'bookId': '123', 'id': 'r1',
      'chapterId': '2', 'body': '原创段评', 'anchor': ReviewAnchor(index: 0, text: '原创第二段').toJson()};
    String attachment(String chapter) => jsonEncode({'version': 1, 'reviews': [row], 'reviewImages': [
      {'chapterId': chapter, 'reviewId': 'r1', 'images': [png]},
    ]});
    expect(() => bundle.withReviewFile(attachment('1')), throwsFormatException);
    final added = bundle.withReviewFile(attachment('2'));
    final all = added.exportEpub(const DownloadEpubOptions(), 1, 2);
    expect(all.bookImageCount, 1);
    expect(all.paragraphImageCount, 1);
    expect(added.exportEpub(const DownloadEpubOptions(), 1, 1).paragraphImageCount, 0);
    expect(added.exportEpub(const DownloadEpubOptions(commentImages: false), 1, 2).paragraphImageCount, 0);
    expect(bundle.exportEpub(const DownloadEpubOptions(paragraphReviews: false), 1, 2).bookImageCount, 1);
    expect(bundle.exportEpub(const DownloadEpubOptions(commentImages: false), 1, 2).bookImageCount, 0);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'other', 'images': [png]},
    ]})), throwsFormatException);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviewImages': [
      {'reviewId': 'r1', 'images': ['https://example.org/picture.png']},
    ]})), throwsFormatException);
  });

  test('reject wrong source, mixed book and invalid chapter range', () {
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'source': 'qimao'})), throwsFormatException);
    expect(() => FanqieNovelBundle.parse(jsonEncode({...data, 'reviews': [
      {'type': 'book', 'source': 'fanqie', 'bookId': 'other', 'id': 'r', 'body': '原创'},
    ]})), throwsFormatException);
    final bundle = FanqieNovelBundle.parse(jsonEncode(data));
    expect(() => bundle.selectBook(1, 3), throwsRangeError);
  });
}
