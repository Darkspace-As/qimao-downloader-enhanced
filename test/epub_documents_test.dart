import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_documents.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_package_index.dart';
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';

void main() {
  test(
    'directory pages and one-pass document handles keep exact names and content',
    () {
      final data = memoryEpub([
        ArchiveFile.string('mimetype', 'application/epub+zip'),
        ArchiveFile.string('EPUB/reviews.xhtml', '评分'),
        for (var i = 1; i <= 1024; i++)
          ArchiveFile.string('EPUB/text/chapter-$i.xhtml', '正文 $i'),
        ArchiveFile.string('EPUB/info.xhtml', '简介'),
      ]);
      EpubDocuments inspect({int capacity = 100000, int document = 40}) =>
          EpubDocuments(
            data.open(),
            maxExpanded: capacity,
            maxDocument: document,
          );
      expect(() => inspect(capacity: 800), throwsStateError);
      expect(() => inspect(document: 8), throwsStateError);
      final stream = inspect();
      expect(stream.resources.length, 3);
      expect(stream.chapters, 1024);
      expect(stream.contains('EPUB/text/chapter-0001.xhtml'), isFalse);
      expect(stream.contains('EPUB/text/chapter-1024.xhtml'), isTrue);
      var index = 0;
      for (final doc in stream.consume()) {
        expect(utf8.decode(doc.content), index == 0 ? '评分' : '正文 $index');
        index++;
      }
      expect(index, 1025);
      expect(() => stream.consume().toList(), throwsStateError);
      expect(
        utf8.decode(stream.resources.findFile('EPUB/info.xhtml')!.content),
        '简介',
      );
      data.inspect((archive) => expect(archive.length, 1027));
    },
  );

  test('compact manifest validates exact identifiers across irregular items', () {
    const x = 'application/xhtml+xml';
    const xml =
        '<package unique-identifier="book-id"><metadata><identifier id="book-id">作品</identifier></metadata>'
        '<manifest><item id="nav" href="nav.xhtml" media-type="$x"/>'
        '<item id="chapter-1" href="text/chapter-1.xhtml" media-type="$x"/>'
        '<item id="chapter-01" href="images/a.jpg" media-type="image/jpeg"/>'
        '<item id="chapter-2" href="text/chapter-2.xhtml" media-type="$x"/>'
        '</manifest><spine><itemref idref="chapter-1"/><itemref idref="chapter-2"/></spine></package>';
    final manifest = EpubPackageIndex.parse(xml).media;
    expect(manifest.keys.toSet(), {
      'text/chapter-1.xhtml',
      'text/chapter-2.xhtml',
      'images/a.jpg',
      'nav.xhtml',
    });
    expect(manifest['images/a.jpg'], 'image/jpeg');
    for (final invalid in [
      xml.replaceFirst('chapter-01', 'chapter-1'),
      xml.replaceFirst('chapter-01', 'chapter-2'),
      xml.replaceFirst('images/a.jpg', 'text/chapter-2.xhtml'),
      xml.replaceFirst('idref="chapter-2"', 'idref="chapter-01"'),
      xml.replaceFirst('idref="chapter-2"', 'idref="chapter-1"'),
      xml.replaceFirst('idref="chapter-1"', 'idref="chapter-2"'),
    ]) {
      expect(
        () => EpubPackageIndex.fromBytes(utf8.encode(invalid)),
        throwsStateError,
      );
    }
  });

  test(
    'directory changed after indexing cannot silently replace a chapter',
    () {
      final data = memoryEpub([
        ArchiveFile.string('mimetype', 'application/epub+zip'),
        ArchiveFile.string('EPUB/text/chapter-1.xhtml', '原文'),
      ]);
      final stream = EpubDocuments(
        data.open(),
        maxExpanded: 4096,
        maxDocument: 50,
      );
      final start = latin1.decode(data.bytes).lastIndexOf('1.xhtml');
      expect(start, isPositive);
      data.bytes[start] = 50;
      expect(() => stream.consume().toList(), throwsStateError);
    },
  );
}
