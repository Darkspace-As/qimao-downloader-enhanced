import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/download/review_epub_audit.dart';
import 'package:swiftcat_downloader/enhanced/download/chapter_selection.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:xml/xml.dart';

Book sample() => Book(bookId: 'sample', title: '原创测试书', author: '测试作者',
  intro: '原创简介', wordsNum: 12, tags: '测试', imgUrl: '',
  catalog: [BookChapter(id: 'one', title: '第一章', sort: 1)]);
const chapters = {'one': '原创段落一\n原创段落二'};
final data = DownloadReviewData(bookComplete: true, paragraphComplete: true, reviews: [
  Review(type: ReviewType.book, bookId: 'sample', body: '原创测试书评'),
  Review(type: ReviewType.paragraph, bookId: 'sample', chapterId: 'one',
    body: '原创测试段评', anchor: ReviewAnchor.capture(['原创段落一', '原创段落二'], 0)),
  Review(type: ReviewType.book, bookId: 'other', body: 'foreign'),
]);
String read(Archive archive, String path) => utf8.decode(archive.findFile(path)!.content);

void main() {
  test('actual EPUB book-review subtype counts require visible text and rating labels', () {
    final rows = [
      Review(type: ReviewType.book, bookId: 'sample', source: 'qimao-response',
        id: 'text', body: '原创文字书评 <&>'),
      Review(type: ReviewType.book, bookId: 'sample', source: 'qimao-response',
        id: 'rating', rating: 2),
    ];
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(paragraphReviews: false),
      reviews: DownloadReviewData(bookComplete: true, reviews: rows));
    expect(result.bookReviewCount, 2);
    expect(result.bookTextCount, 1);
    expect(result.bookRatingOnlyCount, 1);
    expect(result.bookWriteMetrics['writtenBookUnclassified'], 0);
    expect(result.withWarnings(['example']).bookWriteMetrics, result.bookWriteMetrics);

    final archive = ZipDecoder().decodeBytes(result.bytes, verify: true);
    final modified = Archive();
    for (final file in archive.files) {
      if (file.name != 'EPUB/reviews.xhtml') {
        modified.addFile(file);
        continue;
      }
      final doc = XmlDocument.parse(utf8.decode(file.content));
      for (final element in doc.descendants.whereType<XmlElement>().toList()) {
        if (element.name.local == 'p' && element.innerText == rows.first.body) {
          element.children.clear();
        }
      }
      modified.addFile(ArchiveFile.bytes(file.name, utf8.encode(doc.toXmlString())));
    }
    final audit = ReviewEpubAudit.inspectArchive(modified);
    expect(audit.bookRows, 2);
    expect(audit.bookTextRows, 0);
    expect(audit.bookRatingRows, 1);
    expect(audit.bookUnclassifiedRows, 1);
    expect(audit.warnings, isNotEmpty);
    expect(() => EpubReviewRecovery.read(ZipEncoder().encode(modified), sample()), throwsStateError);
  });

  test('reciprocal links alone cannot authenticate a changed note or a moved reference', () {
    final built = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(), reviews: data);
    for (final change in [('原创测试段评', '错误内容'), ('原创段落一', '错误段落'), ('data-maofan-review="', 'data-maofan-review="!')]) {
      final modified = Archive();
      for (final file in ZipDecoder().decodeBytes(built.bytes).files) {
        if (file.name == 'EPUB/text/chapter-1.xhtml') {
          final chapter = utf8.decode(file.content);
          expect(chapter, contains(change.$1));
          modified.addFile(ArchiveFile.string(file.name, chapter.replaceFirst(change.$1, change.$2)));
        } else {
          modified.addFile(file);
        }
      }
      final audit = ReviewEpubAudit.inspectArchive(modified);
      expect(audit.paragraphRows, 0);
      expect(audit.paragraphChapterCount, 0);
      expect(audit.warnings, isNotEmpty);
      if (change.$1.startsWith('原创')) {
        expect(() => EpubReviewRecovery.read(ZipEncoder().encode(modified), sample()), throwsStateError);
      }
    }
  });


  test('RC15 scoped collection rebuilds full EPUB and retains outside reviews', () async {
    final book = sample().copyWith(catalog: [
      BookChapter(id: 'one', title: '第一章', sort: 1),
      BookChapter(id: 'two', title: '第二章', sort: 2),
      BookChapter(id: 'three', title: '第三章', sort: 3),
    ]);
    final texts = {...chapters, 'two': '原创第二章', 'three': '原创第三章'};
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviewLimit: 2);
    final old = buildDownloadEpub(book, texts, options: options,
      reviews: DownloadReviewData(paragraphComplete: true, reviews: [data.reviews[1]]));
    final baseline = EpubReviewRecovery.read(old.bytes, book);
    final second = Review(type: ReviewType.paragraph, bookId: book.bookId,
      chapterId: 'two', id: 'two', body: '新评论', anchor: ReviewAnchor.capture(['原创第二章'], 0));
    final outside = Review(type: ReviewType.paragraph, bookId: book.bookId,
      chapterId: 'three', id: 'three', body: '不应写入', anchor: ReviewAnchor.capture(['原创第三章'], 0));
    var calls = 0;
    final merged = await prepareDownloadEpub(book, texts, options: options,
      preservedReviews: baseline.rows, collectionRange: (2,2),
      contextSource: (scope, body, settings, status) async {
        calls++;
        expect(scope.catalog.map((c) => c.id), ['two']);
        expect(body.keys, ['two']);
        return DownloadReviewData(paragraphComplete: true, reviews: [second, outside]);
      });
    expect(calls, 1);
    expect(merged.paragraphReviewCount, 2);
    expect(merged.paragraphChapterCount, 2);
    final output = EpubReviewRecovery.read(merged.bytes, book);
    EpubReviewRecovery.verifyPreserved(output, baseline.rows);
    expect(output.rows.map((r) => r.chapterId).toSet(), {'one','two'});
    final zip = ZipDecoder().decodeBytes(merged.bytes, verify: true);
    expect(read(zip, 'EPUB/text/chapter-3.xhtml'), contains('原创第三章'));
    expect(read(zip, 'EPUB/nav.xhtml'), contains('第三章'));
  });


  test('RC15 legacy review detection never guesses missing review identity', () {
    final result = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(), reviews: data);
    final original = ZipDecoder().decodeBytes(result.bytes, verify: true);
    final legacy = Archive();
    for (final file in original.files) {
      if (file.name.endsWith('.xhtml')) {
        final document = XmlDocument.parse(utf8.decode(file.content));
        for (final element in document.descendants.whereType<XmlElement>()) {
          element.removeAttribute('data-maofan-review');
        }
        final bytes = utf8.encode(document.toXmlString());
        legacy.addFile(ArchiveFile.bytes(file.name, bytes));
      } else {
        legacy.addFile(file);
      }
    }
    final recovered = EpubReviewRecovery.read(ZipEncoder().encode(legacy), sample());
    expect(recovered.legacy, isTrue);
    expect(recovered.legacyRows, 2);
    expect(recovered.rows, isEmpty);
    expect(recovered.supportsLosslessMerge, isFalse);
    expect(() => EpubReviewRecovery.verifyPreserved(recovered, []), throwsStateError);
    final clean = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false));
    expect(EpubReviewRecovery.read(clean.bytes, sample()).supportsLosslessMerge, isTrue);
  });


  test('RC15 three rounds preserve actual paragraph chapter coverage and ignore duplicates', () {
    final book = sample().copyWith(catalog: [
      BookChapter(id: 'one', title: '第一章', sort: 1),
      BookChapter(id: 'two', title: '第二章', sort: 2),
      BookChapter(id: 'three', title: '第三章', sort: 3),
    ]);
    final texts = {...chapters, 'two': '原创第二章', 'three': '原创第三章'};
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviewLimit: 2);
    final original = buildDownloadEpub(book, texts, options: options,
      reviews: const DownloadReviewData(paragraphComplete: true));
    expect(original.paragraphChapterCount, 0);
    var baseline = EpubReviewRecovery.read(original.bytes, book);
    final one = data.reviews[1];
    final two = Review(type: ReviewType.paragraph, bookId: 'sample', chapterId: 'two',
      id: 'two', body: '原创第二章评论', anchor: ReviewAnchor.capture(['原创第二章'], 0));
    final extra = Review(type: ReviewType.paragraph, bookId: 'sample', chapterId: 'one',
      id: 'extra', body: '另一条原创评论', anchor: one.anchor);
    for (final round in [[one], [one, two], [one, two, extra]]) {
      final result = buildDownloadEpub(book, texts, options: options,
        reviews: DownloadReviewData(paragraphComplete: true, reviews: [...round, round.last]),
        preservedReviews: baseline.rows);
      final recovered = EpubReviewRecovery.read(result.bytes, book);
      EpubReviewRecovery.verifyPreserved(recovered, baseline.rows);
      expect(result.paragraphReviewCount, round.length);
      expect(result.paragraphChapterCount, round.length == 1 ? 1 : 2);
      baseline = recovered;
    }
    expect(baseline.rows.length, 3);
    final reduced = buildDownloadEpub(book, texts,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
      preservedReviews: baseline.rows);
    EpubReviewRecovery.verifyPreserved(EpubReviewRecovery.read(reduced.bytes, book), baseline.rows);
    expect(reduced.paragraphReviewCount, 3);
    expect(reduced.paragraphChapterCount, 2);
  });

  test('new EPUB preserves old comments after cache loss and lower limits', () {
    final original = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(), reviews: data);
    final baseline = EpubReviewRecovery.read(original.bytes, sample());
    expect(baseline.legacy, isFalse);
    expect(baseline.rows.length, 2);
    final newer = Review(type: ReviewType.paragraph, bookId: 'sample', chapterId: 'one',
      id: 'new', body: '新取得段评', anchor: data.reviews[1].anchor);
    final merged = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviewLimit: 2),
      reviews: DownloadReviewData(paragraphComplete: true, reviews: [data.reviews[1], newer]),
      preservedReviews: baseline.rows);
    final recovered = EpubReviewRecovery.read(merged.bytes, sample());
    EpubReviewRecovery.verifyPreserved(recovered, baseline.rows);
    expect(merged.bookReviewCount, 1);
    expect(merged.paragraphReviewCount, 2);
    final reduced = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
      preservedReviews: recovered.rows);
    EpubReviewRecovery.verifyPreserved(EpubReviewRecovery.read(reduced.bytes, sample()), recovered.rows);
    expect(reduced.paragraphReviewCount, 2);
  });

  test('paragraph marker source total differs from actual exported article count', () {
    final anchor = data.reviews[1].anchor!;
    final supplied = DownloadReviewData(bookComplete: true, paragraphComplete: true,
      reviews: data.reviews, paragraphSourceCounts: {('one', anchor.index, anchor.hash): 17});
    const options = DownloadEpubOptions(paragraphCountMode: ParagraphCountMode.source);
    final restored = DownloadEpubOptions.fromJson(options.toJson());
    expect(restored.paragraphCountMode, ParagraphCountMode.source);
    final result = buildDownloadEpub(sample(), chapters, options: restored, reviews: supplied);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(zip.findFile('EPUB/images/comment-marker-17.svg'), isNotNull);
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('来源 17 条；已导出 1 条'));
    expect(result.paragraphReviewCount, 1);
    final fallback = buildDownloadEpub(sample(), chapters, options: restored, reviews: data);
    final fallbackZip = ZipDecoder().decodeBytes(fallback.bytes, verify: true);
    expect(fallbackZip.findFile('EPUB/images/comment-marker-1.svg'), isNotNull);
    expect(read(fallbackZip, 'EPUB/text/chapter-1.xhtml'), contains('来源总数未知'));
    expect(DownloadEpubOptions.fromJson({...options.toJson()}..remove('paragraphCountMode')).paragraphCountMode,
      ParagraphCountMode.exported);
  });
  test('RC7 no-volume default groups正文 after book review and preserves chapter links', () {
    final result = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(), reviews: data);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    final nav = read(zip, 'EPUB/nav.xhtml');
    expect(nav, contains('正文'));
    expect(nav.indexOf('reviews.xhtml'), lessThan(nav.indexOf('正文')));
    expect(nav, contains('text/chapter-1.xhtml'));
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('原创测试段评'));
  });
  test('RC7 custom grouping preserves original volumes and chapter order', () {
    final book = sample().copyWith(catalog: List.generate(5, (i) =>
      BookChapter(id: '$i', title: '第$i章', sort: i)));
    final text = {for (var i = 0; i < 5; i++) '$i': List.filled(600, '字').join()};
    const byChapter = DownloadEpubOptions(unvolumedMode: UnvolumedBookMode.byChapters, chaptersPerVolume: 2);
    expect(downloadVolumeLabels(book, text, byChapter), ['第 1 卷', '第 1 卷', '第 2 卷', '第 2 卷', '第 3 卷']);
    const byCharacters = DownloadEpubOptions(unvolumedMode: UnvolumedBookMode.byCharacters, charactersPerVolume: 1000);
    expect(downloadVolumeLabels(book, text, byCharacters), ['第 1 卷', '第 2 卷', '第 3 卷', '第 4 卷', '第 5 卷']);
    final spaced = {for (var i = 0; i < 5; i++) '$i': '𠀀 \r\n\t\u3000' * 500};
    expect(downloadVolumeLabels(book, spaced, byCharacters), ['第 1 卷', '第 1 卷', '第 2 卷', '第 2 卷', '第 3 卷']);
    final restored = DownloadEpubOptions.fromJson(byChapter.toJson());
    expect(restored.chaptersPerVolume, 2);
    expect(restored.unvolumedMode, UnvolumedBookMode.byChapters);
    final original = book.copyWith(catalog: [BookChapter(id: '0', title: '第一章', sort: 1, volume: '原卷')]);
    expect(downloadVolumeLabels(original, text, byChapter), ['原卷']);
    expect(downloadVolumeLabels(book, text, const DownloadEpubOptions(preserveVolumes: false)), List.filled(5, null));
  });
  test('RC7 incomplete review collection retains acquired complete body with partial permission', () async {
    final result = await prepareDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(allowWithoutReviews: true),
      contextSource: (_, _, _, _) async => throw StateError('source unavailable'));
    expect(result.warnings, isNotEmpty);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('原创段落二'));
  });

  test('ordinary download bridge makes EPUB3 with front information', () {
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false));
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(read(zip, 'EPUB/info.xhtml'), contains('原创测试书'));
    expect(read(zip, 'EPUB/nav.xhtml'), contains('info.xhtml'));
    expect(read(zip, 'EPUB/styles/book.css'), contains('0.6em'));
    expect(zip.findFile('EPUB/reviews.xhtml'), isNull);
    expect(result.warnings, isEmpty);
  });

  test('book and paragraph reviews appear in ordinary download output', () {
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(), reviews: data);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(result.bookReviewCount, 1);
    expect(result.paragraphReviewCount, 1);
    expect(read(zip, 'EPUB/reviews.xhtml'), contains('原创测试书评'));
    expect(read(zip, 'EPUB/reviews.xhtml'), isNot(contains('foreign')));
    expect(read(zip, 'EPUB/info.xhtml'), contains('reviews.xhtml'));
    final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
    expect(chapter, contains('原创测试段评'));
    expect(chapter, contains('download-review-bubble'));
    final opf = XmlDocument.parse(read(zip, 'EPUB/package.opf'));
    final refs = opf.descendants.whereType<XmlElement>()
      .where((e) => e.name.local == 'itemref').map((e) => e.getAttribute('idref')).toList();
    expect(refs.indexOf('book-info'), lessThan(refs.indexOf('review-appendix')));
    expect(refs.indexOf('review-appendix'), lessThan(refs.indexOf('chapter-1')));
  });

  test('review switches and numeric marker actually change output', () {
    final result = buildDownloadEpub(sample(), chapters, reviews: data,
      options: const DownloadEpubOptions(bookReviews: false,
        marker: DownloadReviewMarker.number, layout: DownloadEpubLayout.compact));
    final zip = ZipDecoder().decodeBytes(result.bytes);
    expect(zip.findFile('EPUB/reviews.xhtml'), isNull);
    final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
    expect(chapter, contains(' [1]'));
    expect(chapter, isNot(contains('class="download-review-bubble"')));
    expect(read(zip, 'EPUB/styles/book.css'), contains('0.25em'));
  });

  test('missing chapters fail and unavailable reviews never silently succeed', () {
    expect(() => buildDownloadEpub(sample(), {}, options: const DownloadEpubOptions()), throwsStateError);
    expect(() => buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions()), throwsStateError);
    final result = buildDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(allowWithoutReviews: true));
    expect(result.warnings, hasLength(2));
    expect(result.bookReviewCount, 0);
    expect(result.paragraphReviewCount, 0);
  });

  test('empty verified review result is distinct from unavailable', () {
    final result = buildDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(),
      reviews: const DownloadReviewData(bookComplete: true, paragraphComplete: true));
    expect(result.warnings, isEmpty);
    expect(result.bookReviewCount, 0);
  });

  test('SVG markers and comment images are registered and use correct relative paths', () {
    final image = EpubIllustration(bytes: base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII='));
    final supplied = DownloadReviewData(bookComplete: true, paragraphComplete: true,
      reviews: data.reviews, images: {data.reviews[0]: [image], data.reviews[1]: [image]});
    for (final marker in DownloadReviewMarker.values) {
      final result = buildDownloadEpub(sample(), chapters, reviews: supplied,
        options: DownloadEpubOptions(marker: marker,
          customMarkerBase64: marker == DownloadReviewMarker.customImage ? base64Encode(image.bytes) : null));
      expect(result.warnings, isEmpty);
      final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
      expect(result.bookImageCount, 1);
      expect(result.paragraphImageCount, 1);
      expect(result.withWarnings([]).bookWriteMetrics['writtenParagraphImages'], 1);
      final damaged = Archive();
      for (final file in zip.files) {
        if (file.name != 'EPUB/images/review-2-1.png') damaged.addFile(file);
      }
      expect(ReviewEpubAudit.inspectArchive(damaged).warnings, isNotEmpty);
      expect(result.bookWriteMetrics['writtenBookImages'], 1);
      expect(zip.findFile('EPUB/images/review-1-1.png')!.content, image.bytes);
      expect(zip.findFile('EPUB/images/review-2-1.png')!.content, image.bytes);
      expect(read(zip, 'EPUB/reviews.xhtml'), contains('src="images/review-1-1.png"'));
      final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
      expect(chapter, contains('src="../images/review-2-1.png"'));
      final opf = read(zip, 'EPUB/package.opf');
      expect(opf, contains('href="images/review-1-1.png"'));
      if (marker == DownloadReviewMarker.bubble) {
        expect(read(zip, 'EPUB/images/comment-marker-1.svg'), contains('>1</text>'));
        expect(opf, contains('media-type="image/svg+xml"'));
      }
      if (marker == DownloadReviewMarker.topRight || marker == DownloadReviewMarker.bottomRight) {
        expect(zip.findFile('EPUB/images/comment-marker-empty.svg'), isNotNull);
        expect(chapter, contains(marker == DownloadReviewMarker.topRight ? '<sup ' : '<sub '));
      }
    }
    final without = buildDownloadEpub(sample(), chapters, reviews: supplied,
      options: const DownloadEpubOptions(commentImages: false));
    final zip = ZipDecoder().decodeBytes(without.bytes);
    expect(zip.files.any((f) => f.name.startsWith('EPUB/images/review-')), isFalse);
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('原创测试段评'));
  });

  test('invalid comment image produces warning, not a false successful export', () {
    final supplied = DownloadReviewData(bookComplete: true, paragraphComplete: true,
      reviews: data.reviews, images: {data.reviews[0]: [EpubIllustration(bytes: [1, 2, 3])]});
    expect(() => buildDownloadEpub(sample(), chapters, reviews: supplied,
      options: const DownloadEpubOptions()), throwsStateError);
    final partial = buildDownloadEpub(sample(), chapters, reviews: supplied,
      options: const DownloadEpubOptions(allowWithoutReviews: true));
    expect(partial.warnings, isNotEmpty);
  });

  test('hot sort preserves accepted book quota and ranks each resolved paragraph', () {
    final texts = ['原创段落一', '原创段落二'];
    Review para(String body, int index, int likes) => Review(type: ReviewType.paragraph,
      bookId: 'sample', chapterId: 'one', body: body, likes: likes,
      anchor: ReviewAnchor.capture(texts, index));
    final supplied = DownloadReviewData(bookComplete: true, paragraphComplete: true, reviews: [
      Review(type: ReviewType.book, bookId: 'sample', body: 'LOW_BOOK', likes: 1),
      Review(type: ReviewType.book, bookId: 'sample', body: 'HIGH_BOOK', likes: 10),
      para('LOW_PARAGRAPH', 0, 1), para('HIGH_PARAGRAPH', 0, 10), para('OTHER_PARAGRAPH', 1, 2),
    ]);
    final result = buildDownloadEpub(sample(), chapters, reviews: supplied,
      options: const DownloadEpubOptions(bookReviewLimit: 1, paragraphReviewLimit: 1));
    final zip = ZipDecoder().decodeBytes(result.bytes);
    final bookPage = read(zip, 'EPUB/reviews.xhtml');
    final chapter = read(zip, 'EPUB/text/chapter-1.xhtml');
    expect(bookPage, contains('LOW_BOOK'));
    expect(bookPage, isNot(contains('HIGH_BOOK')));
    expect(chapter, contains('HIGH_PARAGRAPH'));
    expect(chapter, contains('OTHER_PARAGRAPH'));
    expect(chapter, isNot(contains('LOW_PARAGRAPH')));
    expect(result.bookReviewCount, 1);
    expect(result.paragraphReviewCount, 2);
  });

  test('normal download orchestrator calls supplied source and embeds its reviews', () async {
    var calls = 0;
    final stages = <String>[];
    final output = await prepareDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(), source: (book, options) async {
        calls++;
        expect(book.bookId, 'sample');
        expect(options.bookReviewLimit, 20);
        return data;
      }, onStatus: stages.add);
    expect(calls, 1);
    expect(output.bookReviewCount, 1);
    expect(output.paragraphReviewCount, 1);
    expect(stages, ['正在收录书评和段评...', '正在生成 EPUB3...']);
    expect(read(ZipDecoder().decodeBytes(output.bytes), 'EPUB/reviews.xhtml'), contains('原创测试书评'));
    await prepareDownloadEpub(sample(), chapters, options: const DownloadEpubOptions(
      bookReviews: false, paragraphReviews: false), source: (_, _) async {
        calls++;
        return data;
      });
    expect(calls, 1);
  });

  test('source exceptions require explicit partial-export consent', () async {
    Future<DownloadReviewData> fail(Book book, DownloadEpubOptions options) async => throw StateError('unavailable');
    await expectLater(prepareDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(), source: fail), throwsStateError);
    final partial = await prepareDownloadEpub(sample(), chapters,
      options: const DownloadEpubOptions(allowWithoutReviews: true), source: fail);
    expect(partial.warnings, hasLength(2));
  });

  test('custom layout and marker options roundtrip and affect EPUB bytes', () {
    const settings = DownloadEpubOptions(layout: DownloadEpubLayout.custom,
      customTypography: EpubConfiguration(fontSize: 19, paragraphSpacing: .8,
        textIndent: 1, lineHeight: 2.2), markerColor: '#4b8e87', markerScale: 1.4,
      allowWithoutReviews: true, bookReviewLimit: 50, illustrations: false);
    final restored = DownloadEpubOptions.fromJson(jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>);
    expect(restored.toJson(), settings.toJson());
    expect(restored.allowWithoutReviews, isFalse);
    final result = buildDownloadEpub(sample(), chapters, reviews: data, options: restored);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    expect(read(zip, 'EPUB/styles/book.css'), contains('font-size: 19.0px'));
    expect(read(zip, 'EPUB/styles/book.css'), contains('margin: 0.8em 0'));
    expect(read(zip, 'EPUB/images/comment-marker-1.svg'), contains('#4b8e87'));
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('height: 1.4em'));
  });

  test('PNG marker validation rejects invalid data and consent is never persisted', () {
    expect(() => const DownloadEpubOptions(marker: DownloadReviewMarker.customImage).validate(), throwsArgumentError);
    expect(() => const DownloadEpubOptions(markerColor: 'red').validate(), throwsArgumentError);
    expect(() => const DownloadEpubOptions(markerScale: 9).validate(), throwsArgumentError);
    expect(() => DownloadEpubOptions(marker: DownloadReviewMarker.customImage,
      customMarkerBase64: base64Encode([1, 2, 3])).validate(), throwsArgumentError);
  });

  test('generated EPUB mimetype local and central headers have zero extra fields', () {
    final result = buildDownloadEpub(sample(), chapters, reviews: data, options: const DownloadEpubOptions());
    final bytes = result.bytes;
    final header = ByteData.sublistView(bytes);
    expect(header.getUint32(0, Endian.little), 0x04034b50);
    expect(header.getUint16(8, Endian.little), 0);
    expect(header.getUint16(28, Endian.little), 0);
    final end = bytes.length - 22;
    expect(header.getUint32(end, Endian.little), 0x06054b50);
    final directory = header.getUint32(end + 16, Endian.little);
    expect(header.getUint32(directory, Endian.little), 0x02014b50);
    expect(header.getUint16(directory + 10, Endian.little), 0);
    expect(header.getUint16(directory + 30, Endian.little), 0);
    expect(read(ZipDecoder().decodeBytes(bytes, verify: true), 'mimetype'), 'application/epub+zip');
  });

  test('selected chapter range preserves original identifiers and exports only selected chapters', () {
    final book = Book(bookId: 'range-demo', title: '原创章节测试', author: '作者',
      intro: '', wordsNum: 0, tags: '', imgUrl: '', catalog: [
        BookChapter(id: 'c1', title: '第一章', sort: 10, volume: '第一卷'),
        BookChapter(id: 'c2', title: '第二章', sort: 20, volume: '第二卷'),
        BookChapter(id: 'c3', title: '第三章', sort: 30, volume: '第二卷'),
      ]);
    final selected = selectDownloadChapters(book, 2, 3);
    expect(selected.catalog.map((c) => c.id), ['c2', 'c3']);
    expect(book.catalog.length, 3);
    expect(() => selectDownloadChapters(book, 0, 2), throwsRangeError);
    expect(() => selectDownloadChapters(book, 3, 2), throwsRangeError);
    expect(() => selectDownloadChapters(book, 1, 4), throwsRangeError);
    final output = buildDownloadEpub(selected, {'c1': 'NOT_INCLUDED', 'c2': 'SECOND', 'c3': 'THIRD'},
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false));
    final zip = ZipDecoder().decodeBytes(output.bytes, verify: true);
    expect(read(zip, 'EPUB/text/chapter-1.xhtml'), contains('SECOND'));
    expect(read(zip, 'EPUB/text/chapter-2.xhtml'), contains('THIRD'));
    expect(zip.findFile('EPUB/text/chapter-3.xhtml'), isNull);
    expect(read(zip, 'EPUB/nav.xhtml'), contains('第二卷'));
  });

  test('title page is first, shares cover, uses actual metadata and escaped text', () {
    final book = Book(bookId: 'title-demo', title: '原创 & 书', author: '真实作者',
      intro: '简介', wordsNum: 2730000, tags: '测试标签', imgUrl: '',
      category: '科幻', publishedDate: '2025.07.24', publicationStatus: '连载',
      catalog: [BookChapter(id: 'one', title: '一', sort: 1)]);
    final cover = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=');
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviews: false,
      titlePage: EpubTitlePageOptions(fixedLayout: true, message: '阅读 {title} <测试>', signature: '作者：{author}',
        footer1: '自定义第一行', footer2: '自定义第二行'));
    final result = buildDownloadEpub(book, {'one': '原创正文'}, options: options, cover: cover);
    final zip = ZipDecoder().decodeBytes(result.bytes, verify: true);
    final page = read(zip, 'EPUB/title-page.xhtml');
    expect(page, contains('images/cover.png'));
    final doc = XmlDocument.parse(page);
    expect(doc.rootElement.innerText, contains('阅读 原创 & 书 <测试>'));
    for (final value in ['真实作者', '科幻', '2025.07.24', '273.0', '万字 / 连载', '自定义第一行', '自定义第二行']) {
      expect(doc.rootElement.innerText, contains(value));
    }
    final opf = XmlDocument.parse(read(zip, 'EPUB/package.opf'));
    final spine = opf.descendants.whereType<XmlElement>().where((e) => e.name.local == 'itemref')
      .map((e) => e.getAttribute('idref')).toList();
    expect(spine.take(3), ['title-page', 'cover-page', 'book-info']);
    final firstRef = opf.descendants.whereType<XmlElement>().firstWhere((e) => e.name.local == 'itemref');
    expect(firstRef.getAttribute('properties'), contains('rendition:layout-pre-paginated'));
    expect(page, contains('width=600,height=1300'));
    final style = read(zip, 'EPUB/styles/title-page.css');
    expect(style, contains('display: table-cell'));
    expect(style, isNot(contains('border-radius')));
    expect(opf.descendants.whereType<XmlElement>().where((e) => e.name.local == 'itemref' && (e.getAttribute('properties') ?? '').contains('layout-pre-paginated')).length, 1);
    expect(read(zip, 'EPUB/nav.xhtml'), contains('title-page.xhtml'));
    expect(zip.files.where((f) => f.name == 'EPUB/images/cover.png').length, 1);
  });

  test('title page visibility and original cover are independent; unknown metadata omitted', () {
    final cover = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII=');
    const options = DownloadEpubOptions(bookReviews: false, paragraphReviews: false, cover: false,
      titlePage: EpubTitlePageOptions(showInContents: false, showMessage: false, showFooter: false,
        style: TitlePageStyle.minimal));
    final zip = ZipDecoder().decodeBytes(buildDownloadEpub(sample(), chapters,
      options: options, cover: cover).bytes);
    final page = read(zip, 'EPUB/title-page.xhtml');
    expect(page, contains('title-page minimal'));
    expect(page, contains('images/cover.png'));
    expect(page, contains('上架'));
    expect(page, contains('未知'));
    expect(page, isNot(contains('作者：')));
    expect(page, isNot(contains('个人电子书导出')));
    expect(zip.findFile('EPUB/cover.xhtml'), isNull);
    expect(read(zip, 'EPUB/nav.xhtml'), isNot(contains('title-page.xhtml')));
    final disabled = ZipDecoder().decodeBytes(buildDownloadEpub(sample(), chapters, cover: cover,
      options: const DownloadEpubOptions(bookReviews: false, paragraphReviews: false,
        titlePage: EpubTitlePageOptions(enabled: false))).bytes);
    expect(disabled.findFile('EPUB/title-page.xhtml'), isNull);
    expect(disabled.findFile('EPUB/cover.xhtml'), isNotNull);
  });

  test('title page settings roundtrip and old settings receive defaults', () {
    const options = DownloadEpubOptions(titlePage: EpubTitlePageOptions(
      style: TitlePageStyle.simple, platform: '自定义', footer1: '', showMetadata: false,
      message: '自定义 {title}', signature: ''));
    final restored = DownloadEpubOptions.fromJson(jsonDecode(jsonEncode(options.toJson())) as Map<String, dynamic>);
    expect(restored.titlePage.toJson(), options.titlePage.toJson());
    final legacy = options.toJson()..remove('titlePage');
    expect(DownloadEpubOptions.fromJson(legacy).titlePage.enabled, isTrue);
    expect(() => EpubTitlePageOptions(message: List.filled(501, 'a').join()).validate(), throwsArgumentError);
  });

  test('selected title tags are scoped to the book and actually exported', () {
    final book = sample();
    final options = const DownloadEpubOptions(titlePage:EpubTitlePageOptions(fixedLayout:true),bookReviews: false, paragraphReviews: false)
      .withBookTags(book.bookId, '["恐怖","无限流"]');
    expect(options.bookTagsJson(book.bookId), '["恐怖","无限流"]');
    expect(options.bookTagsJson('other'), isNull);
    expect(downloadTitleMetadata(book, options.titlePage)['标签'], '恐怖、无限流');
    final output = buildDownloadEpub(book, chapters, options: options);
    final zip = ZipDecoder().decodeBytes(output.bytes, verify: true);
    expect(read(zip, 'EPUB/title-page.xhtml'), contains('恐怖、无限流'));
    expect(read(zip, 'EPUB/title-page.xhtml'), contains('width=600,height=1300'));
    expect(read(zip, 'EPUB/styles/title-page.css'), contains('font-size: 22px'));
    expect(options.withBookTags(book.bookId, null).titlePage.tagBookId, isNull);
    expect(() => options.withBookTags(book.bookId, '["重复","重复"]'), throwsArgumentError);
  });

  test('title page typography migration, presets and bounded geometry', () {
    final legacy = const EpubTitlePageOptions().toJson()..remove('layout');
    final layout = EpubTitlePageOptions.fromJson(legacy).layout;
    expect(layout['footerSize'], 17);
    expect(layout['messageSize'], 21);
    expect(layout.coverTop, 153);
    expect(layout.titleTop, 435);
    expect(layout.metadataTop, 605);
    expect(layout.withFontPreset(.85)['footerSize'], lessThan(17));
    expect(layout.withFontPreset(1.15)['footerSize'], greaterThan(17));
    expect(() => layout.withValue('footerSize', 100), throwsArgumentError);
    expect(() => layout.withValue('unknown', 1), throwsArgumentError);
    for (final upper in [-20, 30]) {
      for (final gap in [false, true]) {
        final settings = TitlePageLayout.fromJson({
          for (final e in TitlePageLayout.limits.entries)
            e.key: gap ? e.value.$3 : e.value.$1,
          'upperOffset': upper,
        });
        expect(settings.platformTop + settings['platformSize'] * 2.5, lessThan(settings.coverTop));
        expect(settings.coverTop + 260, lessThan(settings.titleTop));
        expect(settings.titleTop + 80, lessThan(settings.authorTop));
        expect(settings.authorTop + 56, lessThanOrEqualTo(settings.metadataTop + 3));
        expect(settings.metadataTop + settings['valueSize'] * 2.5 + settings['labelSize'] * 2.5 + 7,
          lessThan(settings.messageTop));
        expect(settings.messageTop + settings['messageHeight'], lessThan(settings.footerTop));
        expect(settings.footerTop + 5 * settings['footerSize'] + 12, lessThan(1300));
        expect(settings.messageLines, inInclusiveRange(1, 4));
      }
    }
    expect(layout.fit('短文案', 'footer-line'), '短文案');
    expect(layout.fit(List.filled(1000, '字').join(), 'footer-line'), endsWith('…'));
  });

  test('new publications reflow, retaining the full title text and legacy fixed layouts',(){
    final message='阅读山川与海风。'*12;
    final options=DownloadEpubOptions(titlePage:EpubTitlePageOptions(message:message));
    final output=buildDownloadEpub(sample(),chapters,reviews:data,options:options);
    final zip=ZipDecoder().decodeBytes(output.bytes,verify:true);
    expect(read(zip,'EPUB/package.opf'),isNot(contains('layout-pre-paginated')));
    expect(read(zip,'EPUB/title-page.xhtml'),isNot(contains('viewport')));
    expect(read(zip,'EPUB/title-page.xhtml'),contains(message));
    expect(read(zip,'EPUB/styles/title-page.css'),isNot(contains('position: absolute')));
    expect(read(zip,'EPUB/nav.xhtml'),contains('title-page.xhtml'));
    expect(DownloadEpubOptions.fromJson(options.toJson()).titlePage.fixedLayout,isFalse);
    final old=options.titlePage.toJson()..remove('fixedLayout');
    expect(EpubTitlePageOptions.fromJson(old).fixedLayout,isTrue);
  });

  test('custom title layout changes actual CSS without changing chapter typography', () {
    final initial = const DownloadEpubOptions(titlePage:EpubTitlePageOptions(fixedLayout:true));
    final json = initial.toJson();
    final title = Map<String, dynamic>.from(initial.titlePage.toJson());
    title['layout'] = const TitlePageLayout().withValue('footerSize', 20)
      .withValue('messageSize', 24).withValue('upperOffset', 20)
      .withValue('messageOffset', 10).toJson();
    json['titlePage'] = title;
    final options = DownloadEpubOptions.fromJson(json);
    final restored = DownloadEpubOptions.fromJson(jsonDecode(jsonEncode(options.toJson())) as Map<String, dynamic>);
    expect(restored.titlePage.layout.toJson(), options.titlePage.layout.toJson());
    final normal = ZipDecoder().decodeBytes(buildDownloadEpub(sample(), chapters, reviews: data, options: initial).bytes);
    final modified = ZipDecoder().decodeBytes(buildDownloadEpub(sample(), chapters, reviews: data, options: restored).bytes, verify: true);
    final css = read(modified, 'EPUB/styles/title-page.css');
    expect(css, contains('.footer { position: absolute; top: 1120px;'));
    expect(css, contains('font-size: 20px; line-height: 1.25'));
    expect(css, contains('.message-text { text-align: left; font-size: 24px;'));
    expect(css, contains('.title-cover { position: absolute; top: 173px;'));
    expect(css, contains('.message { position: absolute; top: 820px;'));
    expect(read(modified, 'EPUB/styles/book.css'), read(normal, 'EPUB/styles/book.css'));
    expect(read(modified, 'EPUB/title-page.xhtml'), contains('width=600,height=1300'));
  });

  test('RC5 title decoration roundtrips and updates actual EPUB styles', () {
    final base = const DownloadEpubOptions(titlePage:EpubTitlePageOptions(fixedLayout:true),bookReviews: false, paragraphReviews: false);
    final json = base.toJson();
    final layout = const TitlePageLayout().withValue('footerAlign', 0)
      .withValue('titleBold', 1).withValue('footerBold', 1)
      .withValue('topLineStyle', 2).withValue('topLineColor', 0x527c78)
      .withValue('topLineWidth', 3).withValue('topLineLength', 60)
      .withValue('bottomLineStyle', 1);
    json['titlePage'] = {...base.titlePage.toJson(), 'layout': layout.toJson()};
    final restored = DownloadEpubOptions.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
    expect(restored.titlePage.layout.toJson(), layout.toJson());
    final zip = ZipDecoder().decodeBytes(buildDownloadEpub(sample(), chapters, options: restored).bytes);
    final css = read(zip, 'EPUB/styles/title-page.css');
    expect(css, contains('font-size: 30px; font-weight: 600'));
    expect(css, contains('.footer-line { text-align: left; font-weight: 600'));
    expect(css, contains('width: 60%; border-top: 3px solid #527c78'));
    expect(css, contains('border-top: 1px none #aaaaaa'));
  });

  test('RC5 volume setting flattens only navigation and preserves chapters', () {
    final book = sample().copyWith(catalog: [
      BookChapter(id: 'one', title: '第一章', sort: 1, volume: '卷一'),
      BookChapter(id: 'two', title: '第二章', sort: 2, volume: '卷二'),
    ]);
    Archive export(bool group) => ZipDecoder().decodeBytes(buildDownloadEpub(book,
      {'one': '原文一', 'two': '原文二'}, options: DownloadEpubOptions(
        bookReviews: false, paragraphReviews: false, preserveVolumes: group)).bytes);
    final grouped = export(true), flat = export(false);
    expect(read(grouped, 'EPUB/nav.xhtml'), contains('卷一'));
    expect(read(flat, 'EPUB/nav.xhtml'), isNot(contains('卷一')));
    expect(read(flat, 'EPUB/nav.xhtml'), contains('第一章'));
    expect(read(flat, 'EPUB/text/chapter-1.xhtml'), read(grouped, 'EPUB/text/chapter-1.xhtml'));
    expect(read(flat, 'EPUB/text/chapter-2.xhtml'), read(grouped, 'EPUB/text/chapter-2.xhtml'));
    expect(DownloadEpubOptions.fromJson(const DownloadEpubOptions(preserveVolumes: false).toJson()).preserveVolumes, isFalse);
  });
}
