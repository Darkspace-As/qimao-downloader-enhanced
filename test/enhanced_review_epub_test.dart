import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';
import '../tool/export_download_sample.dart' show fixturePng;
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_epub_exporter.dart';

final stamp = DateTime.utc(2026, 11, 24);
const special = '中文𠮷 😀 & <script> "引号" ]]> &amp;';
EpubBook makeBook([String content = '第一段\n第二段']) => EpubBook(
  identifier: 'book-a', title: '测试', author: '作者', chapters: [
    EpubChapter(id: 'c1', title: '第一章', content: content),
    const EpubChapter(id: 'c2', title: '第二章', content: '另一章'),
  ],
);
Review paragraph({ReviewAnchor? anchor, String body = '评论', String? id}) =>
    Review(type: ReviewType.paragraph, id: id, bookId: 'book-a',
      chapterId: 'c1', body: body,
      anchor: anchor ?? ReviewAnchor.capture(['第一段', '第二段'], 0));
ReviewEpubResult run(EpubBook book, Iterable<Review> reviews,
    [ReviewEpubMode mode = ReviewEpubMode.linked]) =>
    ReviewEpubExporter().export(book, reviews: reviews, mode: mode, modified: stamp);
Archive unzip(ReviewEpubResult result) => ZipDecoder().decodeBytes(result.bytes, verify: true);
XmlDocument document(Archive zip, String path) =>
    XmlDocument.parse(utf8.decode(zip.findFile(path)!.content));
List<XmlElement> elements(XmlNode node, String name) => node.descendants
    .whereType<XmlElement>().where((e) => e.name.local == name).toList();
XmlDocument chapter(Archive zip) => document(zip, 'EPUB/text/chapter-1.xhtml');
Iterable<Review> brokenReviews() sync* {
  yield paragraph();
  throw StateError('review provider failed');
}

class ThrowingAnchor extends ReviewAnchor {
  ThrowingAnchor() : super(index: 0, text: '第一段');
  @override
  AnchorMatch locate(List<String> paragraphs) => throw StateError('anchor failed');
}

void main() {
  const grouped = ReviewEpubMode.groupedFootnotes;
  const epubNamespace = 'http://www.idpf.org/2007/ops';

  test('compact image storage preserves valid bytes and rejects wrapping integers', () {
    final original = <int>[...fixturePng(9, 12)];
    final photo = EpubIllustration(bytes: original);
    original[0] += 256;
    expect(photo.bytes, fixturePng(9, 12));
    expect(() => photo.bytes[0] = 0, throwsUnsupportedError);
    expect(EpubIllustration(bytes: original).bytes, isEmpty);
    final book = EpubBook(identifier: 'book-a', title: '测试', author: '作者',
      chapters: makeBook().chapters, coverBytes: original);
    expect(book.coverBytes, isNull);
  });

  test('interleaved chapters keep original note numbers, image owners and independent groups', () {
    final a = paragraph(body: '甲');
    final b = Review(type: ReviewType.paragraph, bookId: 'book-a',
      chapterId: 'c2', body: '乙', anchor: ReviewAnchor.capture(['另一章'], 0));
    final c = Review(type: ReviewType.book, bookId: 'book-a', body: '丙');
    final d = paragraph(body: '丁');
    final rows = [a, b, c, d];
    final output = ReviewEpubExporter().export(makeBook(), mode: grouped, modified: stamp,
      downloadMarker: 'bubble', reviews: rows, reviewImages: {
        for (final (i, r) in rows.indexed) r: [
          EpubIllustration(bytes: fixturePng(10 + i, 8), alt: r.body!),
        ],
      });
    expect(output.warnings, isEmpty);
    final zip = unzip(output);
    final first = chapter(zip);
    final second = document(zip, 'EPUB/text/chapter-2.xhtml');
    final book = document(zip, 'EPUB/reviews.xhtml');
    for (final (doc, numbers) in [(first, [1,4]), (second, [2]), (book, [3])]) {
      final articles = elements(doc, 'article');
      expect(articles.map((a) => a.getAttribute('id')), [for (final n in numbers) 'review-note-$n']);
      for (final (i, n) in numbers.indexed) {
        final image = elements(articles[i], 'img').single;
        final prefix = doc == book ? '' : '../';
        final path = 'images/review-$n-1.png';
        expect(image.getAttribute('src'), '$prefix$path');
        expect(image.getAttribute('alt'), rows[n-1].body);
        expect(zip.findFile('EPUB/$path')!.content, fixturePng(9 + n, 8));
      }
      if (doc != book) {
        final note = elements(doc,'aside').single;
        final ref = elements(doc,'a').singleWhere((n) => n.getAttribute('class') == 'review-reference');
        expect(ref.getAttribute('href'), '#${note.getAttribute('id')}');
        expect(elements(note,'a').single.getAttribute('href'), '#${ref.getAttribute('id')}');
        expect(ref.getAttribute('aria-label'), contains('收录的 ${numbers.length} 条'));
      }
    }
  });

  test('grouped: one end reference, duplicate IDs, actual count and safe text', () {
    final result = run(makeBook(), [
      Review(type: ReviewType.paragraph, id: 'same', bookId: 'book-a',
        chapterId: 'c1', body: special, nickname: special, likes: 7,
        anchor: ReviewAnchor.capture(['第一段', '第二段'], 0)),
      paragraph(id: 'same', body: '第二条'),
      paragraph(body: '非法\u0000'),
      Review(type: ReviewType.paragraph, bookId: 'book-b', chapterId: 'c1',
        body: '外书', anchor: ReviewAnchor(index: 0, text: '第一段')),
      Review(type: ReviewType.paragraph, chapterId: 'c1', body: '缺书 ID'),
    ], grouped);
    expect(result.warnings, hasLength(1));
    final doc = chapter(unzip(result));
    final p = elements(doc, 'p').firstWhere(
        (e) => e.getAttribute('id') == 'review-paragraph-1');
    final ref = elements(p, 'a').single;
    expect(p.children.last, same(ref));
    expect(ref.innerText.trim(), '[段评 2]');
    expect(ref.getAttribute('type', namespace: epubNamespace), 'noteref');
    expect(ref.getAttribute('role'), 'doc-noteref');
    expect(ref.getAttribute('aria-label'), contains('2 条'));
    final aside = elements(doc, 'aside').single;
    expect(aside.getAttribute('type', namespace: epubNamespace), 'footnote');
    expect(aside.getAttribute('role'), 'doc-footnote');
    expect(elements(aside, 'article'), hasLength(2));
    expect(aside.innerText, contains('昵称：$special'));
    expect(aside.innerText, contains('点赞：7'));
    expect(elements(aside, 'p').any((p) => p.innerText == special), isTrue);
    expect(doc.innerText, isNot(contains('外书')));
    expect(doc.innerText, isNot(contains('缺书 ID')));
    expect(elements(doc, 'script'), isEmpty);
    expect(ref.getAttribute('href'), '#${aside.getAttribute('id')}');
    expect(elements(aside, 'a').single.getAttribute('href'), '#${ref.getAttribute('id')}');
    final style = elements(doc, 'style').map((e) => e.innerText).join();
    expect(style, contains('color: inherit'));
    expect(style, contains('border: 1px solid rgba'));
    expect(style, isNot(contains('display: none')));
    expect(aside.getAttribute('hidden'), isNull);
  });

  test('grouped: chapter plus paragraph grouping and every fragment resolves', () {
    final book = EpubBook(identifier: 'book-a', title: '测试', author: '作者', chapters: [
      const EpubChapter(id: 'c1', title: '一', content: '第一段\n第二段'),
      const EpubChapter(id: 'c2', title: '二', content: '第一段\n第二段'),
    ]);
    final result = run(book, [paragraph(), paragraph(),
      paragraph(anchor: ReviewAnchor(index: 1, text: '第二段')),
      Review(type: ReviewType.paragraph, bookId: 'book-a', chapterId: 'c2',
        body: '另章', anchor: ReviewAnchor(index: 0, text: '第一段')),
    ], grouped);
    expect(result.warnings, isEmpty);
    final zip = unzip(result);
    expect(elements(chapter(zip), 'aside'), hasLength(2));
    expect(elements(document(zip, 'EPUB/text/chapter-2.xhtml'), 'aside'), hasLength(1));
    for (final file in zip.files.where((f) => f.name.endsWith('.xhtml'))) {
      final doc = document(zip, file.name);
      final ids = doc.descendants.whereType<XmlElement>()
          .map((e) => e.getAttribute('id')).whereType<String>().toList();
      expect(ids.toSet().length, ids.length);
      for (final element in doc.descendants.whereType<XmlElement>()) {
        final label = element.getAttribute('aria-labelledby');
        if (label != null) expect(ids, contains(label));
      }
      for (final link in elements(doc, 'a')) {
        final href = link.getAttribute('href')!;
        final resolved = Uri.parse(file.name).resolve(href);
        final targetFile = resolved.path;
        expect(zip.findFile(targetFile), isNotNull, reason: href);
        if (resolved.hasFragment) {
          final targets = document(zip, targetFile).descendants.whereType<XmlElement>()
              .where((e) => e.getAttribute('id') == resolved.fragment);
          expect(targets, hasLength(1), reason: href);
        }
      }
    }
    expect(elements(chapter(zip), 'aside').map((e) => elements(e, 'article').length), [2, 1]);
  });

  test('grouped: only reliable paragraph reviews become footnotes', () {
    final result = run(makeBook('前文\n重复\n后文\n重复'), [
      paragraph(anchor: ReviewAnchor(index: 0, text: '重复')),
      paragraph(anchor: ReviewAnchor(index: 0, text: '重复', previousText: '前文', nextText: '后文')),
      paragraph(anchor: ReviewAnchor(index: 0, text: '删除')),
      Review(type: ReviewType.paragraph, bookId: 'book-a', chapterId: 'c1', body: '无锚'),
      Review(type: ReviewType.chapter, bookId: 'book-a', chapterId: 'c1', body: '章评'),
      Review(type: ReviewType.book, bookId: 'book-a', body: '书评'),
      Review(type: ReviewType.paragraph, bookId: 'book-a', chapterId: 'missing', body: '孤评'),
    ], grouped);
    expect(result.warnings, hasLength(4));
    final zip = unzip(result);
    final doc = chapter(zip);
    expect(elements(doc, 'aside'), hasLength(1));
    expect(elements(elements(doc, 'aside').single, 'article'), hasLength(1));
    expect(elements(doc, 'a'), hasLength(2));
    expect(elements(elements(doc, 'h1').single, 'a'), isEmpty);
    final target = elements(doc, 'p').firstWhere(
        (e) => e.getAttribute('id') == 'review-paragraph-2');
    expect(elements(target, 'a').single.innerText.trim(), '[段评 1]');
    final appendix = elements(doc, 'section').last;
    expect(appendix.childElements.where((e) => e.name.local == 'article'), hasLength(4));
    expect(elements(document(zip, 'EPUB/reviews.xhtml'), 'article'), hasLength(2));
  });

  test('grouped: failures roll back and mimetype remains first STORE', () {
    final book = makeBook();
    final original = Epub3Exporter().export(book, modified: stamp);
    for (final reviews in [brokenReviews(), [paragraph(), paragraph(anchor: ThrowingAnchor())]]) {
      final result = run(book, reviews, grouped);
      expect(result.bytes, original);
      expect(result.warnings.last, contains('已返回未经修改'));
      expect(result.warnings.join(), isNot(contains('review provider failed')));
      expect(result.warnings.join(), isNot(contains('anchor failed')));
    }
    final result = run(book, [paragraph()], grouped);
    final header = ByteData.sublistView(result.bytes);
    expect(header.getUint32(0, Endian.little), 0x04034b50);
    expect(header.getUint16(8, Endian.little), 0);
    final nameLength = header.getUint16(26, Endian.little);
    expect(utf8.decode(result.bytes.sublist(30, 30 + nameLength)), 'mimetype');
    final zip = unzip(result);
    expect(utf8.decode(zip.files.first.content), 'application/epub+zip');
    final source = ZipDecoder().decodeBytes(original);
    for (final path in ['EPUB/text/chapter-2.xhtml', 'EPUB/styles/book.css', 'META-INF/container.xml']) {
      expect(zip.findFile(path)!.content, source.findFile(path)!.content);
    }
  });

  test('disabled never evaluates reviews and preserves original bytes', () {
    final book = makeBook();
    final result = run(book, brokenReviews(), ReviewEpubMode.disabled);
    expect(result.bytes, Epub3Exporter().export(book, modified: stamp));
    expect(result.warnings, isEmpty);
  });

  test('no comments and foreign/missing book IDs preserve original bytes', () {
    final book = makeBook();
    final original = Epub3Exporter().export(book, modified: stamp);
    for (final mode in ReviewEpubMode.values) {
      expect(run(book, [], mode).bytes, original);
      final result = run(book, [
        Review(type: ReviewType.book, bookId: 'book-b', body: '外书'),
        Review(type: ReviewType.book, body: '无书籍 ID'),
      ], mode);
      expect(result.bytes, original);
      expect(result.warnings, isEmpty);
    }
  });

  test('special characters round-trip as text, not markup', () {
    final result = run(makeBook(), [paragraph(body: special),
      Review(type: ReviewType.book, bookId: 'book-a', body: special,
        nickname: special),
    ]);
    expect(result.warnings, isEmpty);
    final zip = unzip(result);
    for (final path in ['EPUB/text/chapter-1.xhtml', 'EPUB/reviews.xhtml']) {
      final doc = document(zip, path);
      expect(elements(doc, 'script'), isEmpty);
      expect(elements(doc, 'p').any((p) => p.innerText == special), isTrue);
    }
  });

  test('same paragraph multiple comments and duplicate review IDs survive', () {
    final result = run(makeBook(), [
      paragraph(id: 'duplicate', body: '评一'),
      paragraph(id: 'duplicate', body: '评二'),
    ]);
    expect(result.warnings, isEmpty);
    final doc = chapter(unzip(result));
    expect(elements(doc, 'article'), hasLength(2));
    final p = elements(doc, 'p').firstWhere(
        (e) => e.getAttribute('id') == 'review-paragraph-1');
    expect(elements(p, 'a'), hasLength(2));
    final ids = doc.descendants.whereType<XmlElement>()
        .map((e) => e.getAttribute('id')).whereType<String>().toList();
    expect(ids.toSet().length, ids.length);
    final links = elements(doc, 'a');
    expect(links, hasLength(4));
    for (final link in links) {
      final href = link.getAttribute('href')!;
      expect(href.startsWith('#'), isTrue);
      expect(ids, contains(href.substring(1)));
    }
    for (final ref in links.where((e) => e.getAttribute('class') == 'review-reference')) {
      final note = elements(doc, 'article').firstWhere(
          (e) => '#${e.getAttribute('id')}' == ref.getAttribute('href'));
      expect(elements(note, 'a').single.getAttribute('href'), '#${ref.getAttribute('id')}');
    }
  });

  test('ambiguous repeated paragraph is appendix only, never guessed by index', () {
    final result = run(makeBook('重复\n重复'), [paragraph(
      anchor: ReviewAnchor(index: 0, text: '重复'))]);
    final doc = chapter(unzip(result));
    expect(result.warnings, isNotEmpty);
    expect(elements(doc, 'article'), hasLength(1));
    expect(doc.innerText, contains('未定位'));
    expect(elements(doc, 'a'), isEmpty);
  });

  test('context disambiguates repeated paragraphs and moved text still links', () {
    final result = run(makeBook('前文\n重复\n后文\n重复'), [paragraph(
      anchor: ReviewAnchor(index: 0, text: '重复', previousText: '前文', nextText: '后文'))]);
    expect(result.warnings, isEmpty);
    final doc = chapter(unzip(result));
    final p = elements(doc, 'p').firstWhere(
        (e) => e.getAttribute('id') == 'review-paragraph-2');
    expect(elements(p, 'a'), hasLength(1));
  });

  test('missing anchor and changed text remain unlocated at chapter end', () {
    final result = run(makeBook(), [
      Review(type: ReviewType.paragraph, bookId: 'book-a', chapterId: 'c1', body: '无锚'),
      paragraph(anchor: ReviewAnchor(index: 0, text: '已删除')),
    ]);
    final doc = chapter(unzip(result));
    expect(result.warnings, hasLength(2));
    expect(elements(doc, 'a'), isEmpty);
    final section = elements(doc, 'section').first;
    expect(section.childElements.last.getAttribute('class'), 'chapter-reviews');
    expect(elements(section.childElements.last, 'article'), hasLength(2));
  });

  test('appendix mode adds no forward links or backlinks', () {
    final result = run(makeBook(), [paragraph(),
      Review(type: ReviewType.chapter, bookId: 'book-a', chapterId: 'c1', body: '章评'),
    ], ReviewEpubMode.appendix);
    final doc = chapter(unzip(result));
    expect(result.warnings, isEmpty);
    expect(elements(doc, 'article'), hasLength(2));
    expect(elements(doc, 'a'), isEmpty);
  });

  test('chapter review links from chapter heading and back', () {
    final doc = chapter(unzip(run(makeBook(), [
      Review(type: ReviewType.chapter, bookId: 'book-a', chapterId: 'c1', body: '章评'),
    ])));
    expect(elements(elements(doc, 'h1').single, 'a'), hasLength(1));
    expect(elements(elements(doc, 'article').single, 'a').single
        .getAttribute('href'), '#review-ref-1');
  });

  test('book appendix is registered in manifest nav spine; unknown chapter not attached', () {
    final result = run(makeBook(), [
      Review(type: ReviewType.book, bookId: 'book-a', body: '书评'),
      Review(type: ReviewType.chapter, bookId: 'book-a', chapterId: 'missing', body: '孤评'),
    ]);
    final zip = unzip(result);
    final notes = document(zip, 'EPUB/reviews.xhtml');
    expect(elements(notes, 'article'), hasLength(2));
    expect(notes.innerText, contains('未定位'));
    expect(elements(chapter(zip), 'article'), isEmpty);
    final opf = document(zip, 'EPUB/package.opf');
    final item = elements(opf, 'item').singleWhere(
        (e) => e.getAttribute('id') == 'review-appendix');
    expect(item.getAttribute('href'), 'reviews.xhtml');
    expect(item.getAttribute('media-type'), 'application/xhtml+xml');
    expect(item.namespaceUri, 'http://www.idpf.org/2007/opf');
    expect(elements(opf, 'itemref').last.getAttribute('idref'), 'review-appendix');
    expect(elements(document(zip, 'EPUB/nav.xhtml'), 'a')
        .any((e) => e.getAttribute('href') == 'reviews.xhtml'), isTrue);
  });

  test('illegal XML comments skipped individually with warnings', () {
    final result = run(makeBook(), [paragraph(body: '非法\u0000'),
      paragraph(body: '非法\u000b'), paragraph(body: '有效'),
    ]);
    expect(result.warnings, hasLength(2));
    final doc = chapter(unzip(result));
    expect(elements(doc, 'article'), hasLength(1));
    expect(doc.innerText, contains('有效'));
    final book = makeBook();
    expect(run(book, [paragraph(body: '\u0000')]).bytes,
        Epub3Exporter().export(book, modified: stamp));
  });

  test('review iteration failure returns exact original EPUB plus warning', () {
    final book = makeBook();
    final result = run(book, brokenReviews());
    expect(result.bytes, Epub3Exporter().export(book, modified: stamp));
    expect(result.warnings.single, contains('已返回未经修改'));
  });

  test('failure after earlier comment mutation rolls back all changes', () {
    final book = makeBook();
    final result = run(book, [paragraph(), paragraph(anchor: ThrowingAnchor())]);
    expect(result.bytes, Epub3Exporter().export(book, modified: stamp));
    expect(result.warnings.last, contains('已返回未经修改'));
    expect(elements(chapter(unzip(result)), 'article'), isEmpty);
  });

  test('malformed JSON rejected by core importer before EPUB export', () {
    final batch = ReviewBatch.importJson(
      '{"version":1,"reviews":[{"type":"invalid"},{"type":"book","bookId":"book-a","body":"有效"}]}');
    expect(batch.issues, hasLength(1));
    final result = run(makeBook(), batch.reviews);
    expect(elements(document(unzip(result), 'EPUB/reviews.xhtml'), 'article'), hasLength(1));
  });

  test('mimetype is first ZIP local entry and STORE; untouched chapters preserved', () {
    final book = makeBook();
    final result = run(book, [paragraph()]);
    final bytes = result.bytes;
    final header = ByteData.sublistView(bytes);
    expect(header.getUint32(0, Endian.little), 0x04034b50);
    expect(header.getUint16(8, Endian.little), 0);
    final nameLength = header.getUint16(26, Endian.little);
    expect(utf8.decode(bytes.sublist(30, 30 + nameLength)), 'mimetype');
    final zip = unzip(result);
    expect(utf8.decode(zip.files.first.content), 'application/epub+zip');
    final original = ZipDecoder().decodeBytes(Epub3Exporter().export(book, modified: stamp));
    for (final path in ['EPUB/text/chapter-2.xhtml', 'EPUB/styles/book.css', 'META-INF/container.xml']) {
      expect(zip.findFile(path)!.content, original.findFile(path)!.content);
    }
  });

  test('body export errors are not hidden as review warnings', () {
    final invalid = EpubBook(identifier: '', title: '标题', author: '作者', chapters: []);
    expect(() => run(invalid, []), throwsArgumentError);
  });
}
