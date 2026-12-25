import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:xml/xml.dart';

void main() {
  test('chunked multilingual indexes preserve order, insertion and rollback', () {
    final chapters = List.generate(
      513,
      (i) => EpubChapter(
        id: 'remote/$i',
        title: '第$i章 & <猫> 📚' * 3,
        volume: '卷 ${i ~/ 29} 📚',
        content: '段落$i',
      ),
    );
    final book = EpubBook(
      identifier: 'demo',
      title: '目录',
      author: '作者',
      infoFields: const {'分类': '文学'},
      chapters: chapters,
    );
    final time = DateTime.utc(2026);
    final streamed = {
      for (final file in Epub3Exporter().entries(book, modified: time))
        if (file.name.endsWith('nav.xhtml') ||
            file.name.endsWith('package.opf'))
          file.name: file.content,
    };
    final indexes = Epub3Exporter()
        .buildArchive(book, modified: time, deferChapters: true)
        .files
        .whereType<EpubIndexEntry>()
        .toList();
    expect(indexes, hasLength(2));
    final nav = indexes.singleWhere((e) => e.name.endsWith('nav.xhtml'));
    final opf = indexes.singleWhere((e) => e.name.endsWith('package.opf'));
    final originalNav = nav.content;
    final originalOpf = opf.content;
    expect(streamed[nav.name], orderedEquals(originalNav));
    expect(streamed[opf.name], orderedEquals(originalOpf));
    final ids = List.generate(chapters.length, (i) => 'chapter-${i + 1}');
    XmlElement node(String xml) => XmlDocument.parse(xml).rootElement;
    for (final before in [true, false]) {
      final package = opf.withReviews(
        [
          node(
            '<item id="reviews" href="reviews.xhtml" media-type="application/xhtml+xml"/>',
          ),
        ],
        node('<itemref idref="reviews"/>'),
        beforeChapters: before,
      );
      final toc = nav.withReviews(
        const [],
        node('<li><a href="reviews.xhtml">书评</a></li>'),
        beforeChapters: before,
      );
      final doc = XmlDocument.parse(utf8.decode(package.content));
      final files = {
        for (final item in doc.findAllElements('item'))
          item.getAttribute('id'): item.getAttribute('href'),
      };
      expect(files['css'], 'styles/book.css');
      final order = [
        'book-info',
        if (before) 'reviews',
        ...ids,
        if (!before) 'reviews',
      ];
      expect(
        doc.findAllElements('itemref').map((e) => e.getAttribute('idref')),
        order,
      );
      final links = XmlDocument.parse(
        utf8.decode(toc.content),
      ).findAllElements('a');
      final pages = links.where((e) => !e.innerText.startsWith('卷 '));
      expect(
        pages.map((a) => a.getAttribute('href')),
        order.map((id) => files[id]),
      );
      expect(
        pages.where((a) => a.innerText.startsWith('第')).map((a) => a.innerText),
        chapters.map((c) => c.title),
      );
      expect(
        links
            .where((a) => a.innerText.startsWith('卷 '))
            .map((a) => a.innerText),
        chapters.map((c) => c.volume).toSet(),
      );
      expect(nav.content, orderedEquals(originalNav));
      expect(opf.content, orderedEquals(originalOpf));
    }
  });
}
