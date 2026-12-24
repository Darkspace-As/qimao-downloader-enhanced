import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:archive/archive.dart' show Archive, ArchiveFile, ZipDecoder;
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/preserved_epub_media.dart';
import 'package:swiftcat_downloader/enhanced/download/workspace_epub_media.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/epub_deflate.dart' as portable;
import 'package:swiftcat_downloader/enhanced/epub_deflate_io.dart' as native;
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';
import 'package:swiftcat_downloader/enhanced/download/review_epub_audit.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_package_index.dart';
import 'package:xml/xml.dart';
import '../tool/export_download_sample.dart' show fixturePng;

void main() {
  test(
    'streamed chapters keep escaped identity, volume links and exact text',
    () {
      final book = EpubBook(
        identifier: 'id&<书>',
        title: '书',
        author: '作者',
        description: '一 & 二 <简介>',
        groupVolumes: true,
        chapters: [
          for (var i = 0; i < 9; i++)
            EpubChapter(
              id: '$i',
              title: '章$i',
              volume: i < 5 ? '卷一' : '卷二',
              content: '正文$i\n${'段落 & <正文>\n' * (i * 170)}尾声',
            ),
        ],
      );
      final engine = Epub3Exporter();
      final time = DateTime.utc(2026);
      final writer = BytesBuilder();
      writeEpubZip(
        engine.entries(book, modified: time),
        writer.add,
        photoBuffer: PhotoBuffer(),
      );
      final bytes = writer.takeBytes();
      expect(bytes, encodeEpubZip(engine.buildArchive(book, modified: time)));
      final zip = ZipDecoder().decodeBytes(bytes, verify: true);
      var indexed = false;
      final audit = ReviewEpubAudit.inspectArchive(
        zip,
        onIndex: (index) {
          indexed = true;
          expect(index.identifier, book.identifier);
          expect(index.description, book.description);
          expect(index.chapterCount, 9);
        },
        onDocument: (file, doc, resources) {
          final i =
              int.parse(RegExp(r'chapter-(\d+)').firstMatch(file.name)![1]!) -
              1;
          expect(
            doc.findAllElements('p').map((e) => e.innerText).join('\n'),
            book.chapters[i].content,
          );
        },
      );
      expect(indexed, isTrue);
      expect(audit.warnings, isEmpty);
      expect(ReviewEpubAudit.inspect(bytes).warnings, isEmpty);
      final opf = utf8.decode(zip.findFile('EPUB/package.opf')!.content);
      final nav = utf8.decode(zip.findFile('EPUB/nav.xhtml')!.content);
      expect(
        () => EpubPackageIndex.parse(opf).verifyNavigation(
          nav.replaceFirst(
            'href="text/chapter-2.xhtml"',
            'href="text/chapter-1.xhtml"',
          ),
        ),
        throwsStateError,
      );
    },
  );

  test(
    'chapter decoder rejects a false CRC, undersized output and malformed plain XML',
    () {
      final raw = encodeEpubZip(
        Archive()
          ..add(ArchiveFile.string('mimetype', 'application/epub+zip'))
          ..add(
            ArchiveFile.string(
              'EPUB/text/chapter-1.xhtml',
              '<html>${'a' * 1024}</html>',
            ),
          ),
      );
      expect(ReviewEpubAudit.inspect(raw).warnings, isEmpty);
      for (final field in [14, 22]) {
        final zip = Uint8List.fromList(raw);
        final header = ByteData.sublistView(zip);
        final central =
            header.getUint32(zip.length - 6, Endian.little) + 46 + 8;
        final local = header.getUint32(central + 42, Endian.little);
        header.setUint32(local + field, 10, Endian.little);
        header.setUint32(central + field + 2, 10, Endian.little);
        expect(() => ReviewEpubAudit.inspect(zip), throwsStateError);
      }
      final xml = Archive()
        ..add(
          ArchiveFile.string('EPUB/text/chapter-1.xhtml', '<html><p>正文</html>'),
        );
      expect(
        () => ReviewEpubAudit.inspectArchive(xml),
        throwsA(isA<XmlTagException>()),
      );
    },
  );

  test('raw DEFLATE accepts incompressible input across window boundaries', () {
    final rng = Random(734);
    for (final n in [
      0,
      1,
      249,
      250,
      251,
      3834,
      8191,
      8192,
      8193,
      65535,
      65536,
      65537,
    ]) {
      final bytes = Uint8List(n);
      for (var i = 0; i < n; i++) {
        bytes[i] = rng.nextInt(256);
      }
      expect(
        ZLibCodec(raw: true).decode(native.deflateEpubEntry(bytes)),
        bytes,
        reason: 'raw length $n',
      );
    }
  });

  test(
    'ZIP compression boundaries, portable fallback and stored photos round-trip',
    () {
      final mime = utf8.encode('application/epub+zip');
      final zip = Archive()
        ..add(ArchiveFile.noCompress('mimetype', mime.length, mime));
      for (final n in [0, 1, 8192, 8193, 65536, 65537]) {
        final bytes = Uint8List.fromList(List.generate(n, (i) => i % 251));
        zip.add(ArchiveFile.bytes('text/$n.xhtml', bytes));
        expect(
          ZLibCodec(raw: true).decode(portable.deflateEpubEntry(bytes)),
          bytes,
        );
      }
      final photo = fixturePng(80, 62);
      zip.add(ArchiveFile.bytes('images/photo.png', photo));
      final encoded = encodeEpubZip(zip);
      final decoded = ZipDecoder().decodeBytes(encoded, verify: true);
      expect(decoded.files.length, zip.files.length);
      for (final entry in zip.files) {
        final actual = decoded.findFile(entry.name)!;
        expect(actual.content, entry.content);
        expect(actual.isCompressed, entry.name.endsWith('.xhtml'));
      }
    },
  );

  test(
    'different captions and sizes reuse one verified workspace image',
    () async {
      final dir = await Directory.systemTemp.createTemp('media-identity-');
      addTearDown(() => dir.delete(recursive: true));
      final image = EpubIllustration(bytes: fixturePng(12, 9), alt: '图 A');
      final other = image.withMetadata('图 B', 12, 9);
      final source = PreservedEpubMedia.checked(
        {
          'a' * 64: [image],
        },
        {
          'ch': [other],
        },
        image,
      );
      final id = await WorkspaceEpubMedia.save(dir, source);
      final restored = await WorkspaceEpubMedia.load(dir, id);
      source.verifyIn(restored);
      expect(restored.chapters['ch']!.single.alt, '图 B');
      expect(
        restored.chapters['ch']!.single.bytes,
        same(restored.cover!.bytes),
      );
      expect(
        restored.reviews.values.single.single.bytes,
        same(restored.cover!.bytes),
      );
      expect(Directory('${dir.path}/original-media').listSync(), hasLength(2));
    },
  );
}
