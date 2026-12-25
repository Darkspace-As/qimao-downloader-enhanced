import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:xml/xml.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_package_index.dart';

void main() {
  test('UTF-8 chunks retain parent links, entities, CDATA and embedded BOM', () {
    const start =
        '<package unique-identifier="book-id"><metadata>'
        '<identifier id="book-id">原&amp;书</identifier><description>';
    final body = '树🌳' * 3000;
    final xml =
        '$start$body&amp;<![CDATA[>\ufeff$body<]]></description></metadata>'
        '<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml"/>'
        '<item id="c" href="text/chapter-1.xhtml" media-type="application/xhtml+xml"/>'
        '</manifest><spine><itemref idref="c"/></spine></package>';
    final index = EpubPackageIndex.fromBytes(utf8.encode(xml));
    expect(index.description, '$body&>\ufeff$body<');
    expect(index.identifier, '原&书');
    final nav =
        '<html xmlns:epub="http://www.idpf.org/2007/ops"><nav epub:type="toc">'
        '<ol><li><a href="text/chapter-1.xhtml">卷$body</a>'
        '<ol><li><a href="text/chapter-1.xhtml">首章</a></li></ol></li></ol></nav></html>';
    index.verifyNavigationBytes(utf8.encode(nav));
    expect(
      () => index.verifyNavigationBytes(
        utf8.encode(nav.replaceFirst('chapter-1', 'chapter-2')),
      ),
      throwsStateError,
    );
    expect(
      () => EpubPackageIndex.fromBytes(
        utf8.encode(xml.substring(0, xml.length - 1)),
      ),
      throwsA(anything),
    );
    expect(
      () => EpubPackageIndex.fromBytes([...utf8.encode(xml), 255]),
      throwsFormatException,
    );
  });

  test('ZIP central directory spans blocks and oversized individual names', () {
    final long = 'a' * 17000;
    final data = memoryEpub([
      ArchiveFile.bytes('mimetype', utf8.encode('application/epub+zip')),
      for (var i = 0; i < 500; i++)
        ArchiveFile.bytes('EPUB/text/$i.xhtml', [i % 256]),
      ArchiveFile.bytes(long, [1, 2, 3]),
    ]);
    data.inspect((zip) {
      expect(zip.length, 502);
      expect(zip.findFile(long)!.content, [1, 2, 3]);
      for (var i = 0; i < 500; i++) {
        expect(zip.findFile('EPUB/text/$i.xhtml')!.content, [i % 256]);
      }
    });
  });

  test('duplicate local and central names fail before readback', () {
    final data = memoryEpub([
      ArchiveFile.bytes('mimetype', utf8.encode('application/epub+zip')),
      ArchiveFile.bytes('xyz-a.xhtml', [1]),
      ArchiveFile.bytes('xyz-b.xhtml', [2]),
    ]);
    final bytes = data.bytes;
    final raw = latin1.decode(bytes);
    final locations = 'xyz-b.xhtml'.allMatches(raw);
    expect(locations, hasLength(2));
    for (final match in locations) {
      bytes[match.start + 4] = 'a'.codeUnitAt(0);
    }
    expect(
      () => data.inspect((_) => fail('duplicate exposed')),
      throwsStateError,
    );
  });

  test('spine and manifest detect aliases, missing ids, duplicates and reordering', () {
    const data =
        '<package unique-identifier="book-id">'
        '<metadata><identifier id="book-id">abc</identifier></metadata>'
        '<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml"/>'
        '<item id="chapter-1" href="text/chapter-1.xhtml" media-type="application/xhtml+xml"/>'
        '<item id="c2" href="text/chapter-2.xhtml" media-type="application/xhtml+xml"/>'
        '<item id="chapter-3" href="text/chapter-3.xhtml" media-type="application/xhtml+xml"/>'
        '</manifest><spine><itemref idref="chapter-1"/><itemref idref="c2"/>'
        '<itemref idref="chapter-3"/></spine></package>';
    final index = EpubPackageIndex.parse(data);
    expect(index.chapterCount, 3);
    expect(index.media.length, 4);
    for (var i = 1; i <= 3; i++) {
      expect(index.media['text/chapter-$i.xhtml'], 'application/xhtml+xml');
    }
    for (final key in [
      'text/chapter-0.xhtml',
      'text/chapter-01.xhtml',
      'text/chapter-4.xhtml',
      'text/chapter-+1.xhtml',
    ]) {
      expect(index.media.containsKey(key), isFalse);
    }
    for (final broken in [
      data.replaceFirst('id="c2"', 'id="chapter-1"'),
      data.replaceFirst('text/chapter-2.xhtml', 'text/chapter-1.xhtml'),
      data.replaceFirst('idref="c2"', 'idref="chapter-1"'),
      data.replaceFirst('idref="chapter-1"', 'idref="chapter-01"'),
      data.replaceFirst('idref="chapter-3"', 'idref="c2"'),
      data.replaceFirst('idref="chapter-1"', 'idref="c2"'),
      data.replaceFirst(
        'chapter-1.xhtml" media-type="application/xhtml+xml"',
        'chapter-1.xhtml" media-type="image/png"',
      ),
    ]) {
      expect(() => EpubPackageIndex.parse(broken), throwsStateError);
    }
  });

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
