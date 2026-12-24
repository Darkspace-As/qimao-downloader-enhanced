import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';

const special = '中文𠮷 😀 & <标签> "双引号" \'单引号\' ]]> &amp;';
const chapters = [
  EpubChapter(id: '../第二&章', title: '第二章 $special', content: '$special\r\n下一行\r最后一行'),
  EpubChapter(id: '第一章', title: '第一章', content: '不按 ID 排序'),
];

EpubBook book({List<EpubChapter> entries = chapters, List<int>? cover}) =>
    EpubBook(identifier: 'urn:test:$special', title: special, author: special,
        chapters: entries, coverBytes: cover);

Archive unpack(EpubBook value) => ZipDecoder().decodeBytes(
    Epub3Exporter().export(value, modified: DateTime.utc(2026, 11, 24)),
    verify: true);

String text(Archive zip, String name) => utf8.decode(zip.findFile(name)!.content);
XmlDocument xml(Archive zip, String name) => XmlDocument.parse(text(zip, name));
List<XmlElement> elements(XmlNode node, String local) => node.descendants
    .whereType<XmlElement>().where((e) => e.name.local == local).toList();

void main() {
  test('deferred paragraphs and nested navigation escape only user text', () {
    final value = EpubBook(identifier: 'i', title: special, author: special,
        groupVolumes: true, chapters: [
      for (final (i, volume) in [special, special, null, special].indexed)
        EpubChapter(id: 'c$i', volume: volume, title: '标题$i $special',
            content: '\r\n$special\r\r最后$i\n'),
    ]);
    final zip = unpack(value);
    final nav = elements(xml(zip, 'EPUB/nav.xhtml'), 'ol');
    expect(nav.map((list) => list.childElements.length), [3, 2, 1]);
    for (var i = 0; i < 4; i++) {
      final page = xml(zip, 'EPUB/text/chapter-${i + 1}.xhtml');
      expect(elements(page, 'h1').single.innerText, '标题$i $special');
      expect(elements(page, 'p').map((p) => p.innerText),
          ['', special, '', '最后$i', '']);
    }
    expect(elements(xml(zip, 'EPUB/package.opf'), 'itemref')
        .map((e) => e.getAttribute('idref')),
        ['chapter-1', 'chapter-2', 'chapter-3', 'chapter-4']);
  });

  test('custom CSS replaces defaults verbatim; old modified call still works', () {
    final exporter = Epub3Exporter();
    final legacy = ZipDecoder().decodeBytes(
        exporter.export(book(), modified: DateTime.utc(2026)), verify: true);
    expect(text(legacy, 'EPUB/styles/book.css'), Epub3Exporter.stylesheet);
    for (final css in ['', '/* 中文 & < > */\np { line-height: 2; }',
        '${Epub3Exporter.stylesheet}\np { color: navy; }']) {
      final zip = ZipDecoder().decodeBytes(exporter.export(book(),
          modified: DateTime.utc(2026), css: css), verify: true);
      expect(text(zip, 'EPUB/styles/book.css'), css);
      expect(elements(xml(zip, 'EPUB/text/chapter-1.xhtml'), 'link')
          .single.getAttribute('href'), '../styles/book.css');
    }
    expect(text(unpack(book()), 'EPUB/styles/book.css'), Epub3Exporter.stylesheet);
  });

  test('optional description is escaped plain text in Dublin Core namespace', () {
    for (final description in <String?>[null, '', ' \n\t ', special]) {
      final value = EpubBook(identifier: 'id', title: '标题', author: '作者',
          chapters: chapters, description: description);
      final zip = unpack(value);
      final opf = xml(zip, 'EPUB/package.opf');
      final descriptions = elements(opf, 'description');
      if (description == null || description.trim().isEmpty) {
        expect(descriptions, isEmpty);
        expect(zip.findFile('EPUB/description.xhtml'), isNull);
      } else {
        expect(descriptions.single.innerText, description);
        expect(descriptions.single.namespaceUri,
            'http://purl.org/dc/elements/1.1/');
        expect(elements(descriptions.single, '标签'), isEmpty);
      }
    }
    expect(() => Epub3Exporter().export(EpubBook(
      identifier: 'id', title: '标题', author: '作者', chapters: chapters,
      description: '非法\u0000字符',
    )), throwsArgumentError);
  });

  test('blank optional copyright does not create empty rights metadata or page', () {
    for (final copyright in <String?>[null, '', ' \t\n', special]) {
      final value = EpubBook(identifier: 'id', title: '标题', author: '作者',
          chapters: chapters, copyright: copyright);
      final zip = unpack(value);
      final rights = elements(xml(zip, 'EPUB/package.opf'), 'rights');
      if (copyright == null || copyright.trim().isEmpty) {
        expect(rights, isEmpty);
        expect(zip.findFile('EPUB/copyright.xhtml'), isNull);
      } else {
        expect(rights.single.innerText, copyright);
      }
    }
  });

  test('mimetype is first local entry, STORE, no extra field/BOM/newline', () {
    final bytes = Epub3Exporter().export(book());
    final header = ByteData.sublistView(bytes);
    expect(header.getUint32(0, Endian.little), 0x04034b50);
    expect(header.getUint16(6, Endian.little) & 9, 0,
        reason: 'No encryption or data descriptor');
    expect(header.getUint16(8, Endian.little), 0);
    expect(header.getUint32(18, Endian.little), 20);
    expect(header.getUint32(22, Endian.little), 20);
    expect(header.getUint16(26, Endian.little), 8);
    expect(header.getUint16(28, Endian.little), 0);
    expect(ascii.decode(bytes.sublist(30, 38)), 'mimetype');
    expect(ascii.decode(bytes.sublist(38, 58)), 'application/epub+zip');
    expect(header.getUint32(58, Endian.little), 0x04034b50);
    final zip = ZipDecoder().decodeBytes(bytes, verify: true);
    expect(zip.first.name, 'mimetype');
    expect(zip.first.compression, CompressionType.none);
    // Central directory must agree with the local header.
    final eocd = bytes.length - 22;
    expect(header.getUint32(eocd, Endian.little), 0x06054b50);
    final central = header.getUint32(eocd + 16, Endian.little);
    expect(header.getUint32(central, Endian.little), 0x02014b50);
    expect(header.getUint16(central + 10, Endian.little), 0);
    expect(header.getUint32(central + 42, Endian.little), 0);
    expect(ascii.decode(bytes.sublist(central + 46, central + 54)), 'mimetype');
  });

  test('all XML parses; EPUB3 namespaces and required metadata are correct', () {
    final zip = unpack(book());
    for (final file in zip) {
      if (RegExp(r'\.(xml|opf|xhtml)$').hasMatch(file.name)) {
        expect(() => XmlDocument.parse(utf8.decode(file.content)), returnsNormally);
      }
    }
    final container = xml(zip, 'META-INF/container.xml');
    expect(container.rootElement.namespaceUri,
        'urn:oasis:names:tc:opendocument:xmlns:container');
    expect(elements(container, 'rootfile').single.getAttribute('full-path'),
        'EPUB/package.opf');
    final opf = xml(zip, 'EPUB/package.opf');
    expect(opf.rootElement.namespaceUri, 'http://www.idpf.org/2007/opf');
    expect(opf.rootElement.getAttribute('version'), '3.0');
    expect(opf.rootElement.getAttribute('unique-identifier'), 'book-id');
    expect(elements(opf, 'identifier').single.getAttribute('id'), 'book-id');
    expect(elements(opf, 'title').single.namespaceUri,
        'http://purl.org/dc/elements/1.1/');
    expect(elements(opf, 'language').single.innerText, 'zh-CN');
    expect(elements(opf, 'meta').single.getAttribute('property'), 'dcterms:modified');
    expect(elements(opf, 'meta').single.innerText, '2026-11-24T00:00:00Z');
    final nav = xml(zip, 'EPUB/nav.xhtml');
    expect(nav.rootElement.namespaceUri, 'http://www.w3.org/1999/xhtml');
    expect(elements(nav, 'nav').single.getAttribute('type',
        namespace: 'http://www.idpf.org/2007/ops'), 'toc');
    final items = elements(opf, 'item');
    expect(items.where((e) => e.getAttribute('properties') == 'nav').length, 1);
    final ids = items.map((e) => e.getAttribute('id')).toSet();
    expect(ids.length, items.length);
    for (final item in items) {
      expect(zip.findFile('EPUB/${item.getAttribute('href')}'), isNotNull);
    }
    for (final ref in elements(opf, 'itemref')) {
      expect(ids, contains(ref.getAttribute('idref')));
    }
  });

  test('special characters round-trip as text, never injected markup', () {
    final zip = unpack(book());
    final opf = xml(zip, 'EPUB/package.opf');
    expect(elements(opf, 'title').single.innerText, special);
    expect(elements(opf, 'creator').single.innerText, special);
    expect(elements(opf, 'identifier').single.innerText, 'urn:test:$special');
    final page = xml(zip, 'EPUB/text/chapter-1.xhtml');
    expect(elements(page, 'title').single.innerText, chapters.first.title);
    expect(elements(page, 'h1').single.innerText, chapters.first.title);
    expect(elements(page, 'p').map((e) => e.innerText).toList(),
        [special, '下一行', '最后一行']);
    expect(elements(page, '标签'), isEmpty);
    expect(elements(xml(zip, 'EPUB/nav.xhtml'), 'a').first.innerText,
        chapters.first.title);
    expect(zip.files.any((f) => f.name.contains('..')), isFalse);
  });

  test('input chapter order is retained in ZIP, nav, manifest and spine', () {
    final zip = unpack(book());
    expect(zip.files.where((f) => f.name.startsWith('EPUB/text/'))
        .map((f) => f.name).toList(),
        ['EPUB/text/chapter-1.xhtml', 'EPUB/text/chapter-2.xhtml']);
    final opf = xml(zip, 'EPUB/package.opf');
    expect(elements(opf, 'itemref').map((e) => e.getAttribute('idref')).toList(),
        ['chapter-1', 'chapter-2']);
    expect(elements(opf, 'item').where((e) =>
        e.getAttribute('id')!.startsWith('chapter-'))
        .map((e) => e.getAttribute('href')).toList(),
        ['text/chapter-1.xhtml', 'text/chapter-2.xhtml']);
    final links = elements(xml(zip, 'EPUB/nav.xhtml'), 'a');
    expect(links.map((e) => e.innerText).toList(), chapters.map((e) => e.title).toList());
    expect(links.map((e) => e.getAttribute('href')).toList(),
        ['text/chapter-1.xhtml', 'text/chapter-2.xhtml']);
  });

  test('every content page links to existing CSS with readable typography', () {
    final zip = unpack(book());
    for (final file in zip.files.where((f) => f.name.endsWith('.xhtml'))) {
      final page = xml(zip, file.name);
      final link = elements(page, 'link').single;
      final path = Uri.parse(file.name).resolve(link.getAttribute('href')!).path;
      expect(zip.findFile(path), isNotNull);
      expect(link.getAttribute('rel'), 'stylesheet');
    }
    final css = text(zip, 'EPUB/styles/book.css');
    expect(css, contains('line-height: 1.8'));
    expect(css, contains('text-indent: 2em'));
    expect(css, contains('white-space: pre-wrap'));
  });

  for (final entry in <String, List<int>>{
    'png': base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII='),
    // Signature fixture: sniffing is not a full image decoder.
    'jpg': [0xff, 0xd8, 0xff, 0xe0, 0, 2, 0xff, 0xd9],
  }.entries) {
    test('${entry.key} cover detected from bytes and referenced consistently', () {
      final zip = unpack(book(cover: entry.value));
      final opf = xml(zip, 'EPUB/package.opf');
      final image = elements(opf, 'item').singleWhere(
          (e) => e.getAttribute('properties') == 'cover-image');
      expect(image.getAttribute('media-type'),
          entry.key == 'png' ? 'image/png' : 'image/jpeg');
      expect(image.getAttribute('href'), 'images/cover.${entry.key}');
      expect(zip.findFile('EPUB/images/cover.${entry.key}')!.content, entry.value);
      expect(elements(opf, 'itemref').first.getAttribute('idref'), 'cover-page');
      final page = xml(zip, 'EPUB/cover.xhtml');
      expect(elements(page, 'img').single.getAttribute('src'), image.getAttribute('href'));
      expect(elements(page, 'img').single.getAttribute('alt'), special);
      expect(elements(page, 'link').single.getAttribute('href'), 'styles/book.css');
    });
  }

  for (final cover in <List<int>?>[
    null, [], [0xff], [0xff, 0xd8], [137, 80, 78, 71],
    utf8.encode('<html>download error.jpg</html>'),
    utf8.encode('GIF89a'), [-1, 256],
  ]) {
    test('missing/empty/unknown/truncated cover degrades gracefully: $cover', () {
      final zip = unpack(book(cover: cover));
      expect(zip.files.any((f) => f.name.contains('cover')), isFalse);
      final opf = xml(zip, 'EPUB/package.opf');
      expect(elements(opf, 'item').any((e) =>
          e.getAttribute('properties') == 'cover-image'), isFalse);
      expect(elements(opf, 'itemref').length, chapters.length);
      expect(elements(xml(zip, 'EPUB/nav.xhtml'), 'a').length, chapters.length);
    });
  }

  test('empty chapter list and blank chapter fields are rejected', () {
    expect(() => Epub3Exporter().export(book(entries: [])), throwsArgumentError);
    for (final chapter in [
      const EpubChapter(id: '1', title: '标题', content: ''),
      const EpubChapter(id: '1', title: '标题', content: ' \r\n\t　'),
      const EpubChapter(id: '', title: '标题', content: '正文'),
      const EpubChapter(id: '1', title: ' ', content: '正文'),
    ]) {
      expect(() => Epub3Exporter().export(book(entries: [chapter])), throwsArgumentError);
    }
  });

  test('duplicate IDs are rejected, including surrounding whitespace', () {
    for (final id in ['same', ' same ']) {
      expect(() => Epub3Exporter().export(book(entries: [
        const EpubChapter(id: 'same', title: '一', content: '一'),
        EpubChapter(id: id, title: '二', content: '二'),
      ])), throwsArgumentError);
    }
  });

  test('invalid XML controls and empty book metadata are rejected', () {
    expect(() => Epub3Exporter().export(book(entries: [
      const EpubChapter(id: '1', title: '标题', content: '正文\u0000'),
    ])), throwsArgumentError);
    for (var i = 0; i < 4; i++) {
      expect(() => Epub3Exporter().export(EpubBook(
        identifier: i == 0 ? '' : 'id', title: i == 1 ? '' : '标题',
        author: i == 2 ? '' : '作者', language: i == 3 ? '' : 'zh-CN',
        chapters: chapters,
      )), throwsArgumentError);
    }
  });

  test('DTO snapshots mutable caller lists', () {
    final source = [...chapters];
    final cover = [137, 80, 78, 71, 13, 10, 26, 10];
    final value = book(entries: source, cover: cover);
    source.clear();
    cover.clear();
    expect(value.chapters.length, 2);
    expect(value.coverBytes!.length, 8);
    expect(() => value.chapters.clear(), throwsUnsupportedError);
    expect(unpack(value).findFile('EPUB/images/cover.png'), isNotNull);
  });
}
