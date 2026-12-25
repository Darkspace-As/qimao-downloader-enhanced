import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show Archive, ArchiveFile, ZipDecoder, ZipFile;
import 'package:swiftcat_downloader/enhanced/download/file_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/reviews/bounded_epub_zip.dart';
import 'package:swiftcat_downloader/enhanced/reviews/streaming_epub_zip.dart';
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
    'loose review thumbnails stay file-backed after restart and detect replacement',
    () async {
      final dir = await Directory.systemTemp.createTemp('loose-review-');
      addTearDown(() => dir.delete(recursive: true));
      final src = PreservedEpubMedia.checked(
        {
          'a' * 64: [
            EpubIllustration(bytes: fixturePng(1, 2), alt: '一'),
            EpubIllustration(bytes: fixturePng(1, 3), alt: '二'),
          ],
        },
        {},
        null,
      );
      final hash = await WorkspaceEpubMedia.save(dir, src);
      final data = await WorkspaceEpubMedia.load(dir, hash);
      src.verifyIn(data);
      final photos = data.reviews.values.single;
      expect(photos.every((e) => e.storage != null), isTrue);
      final file = File((photos.first.storage as FilePhoto).path);
      await file.writeAsBytes((await file.readAsBytes())..last ^= 1);
      expect(() => photos.first.bytes, throwsA(isA<EpubPhotoChanged>()));
      await expectLater(WorkspaceEpubMedia.load(dir, hash), throwsStateError);
    },
  );
  test(
    'physical ZIP names distinguish aliases and duplicate chapters across bit boundaries',
    () {
      final names = EpubZipNames();
      final paths = [
        for (final number in [
          '0',
          '1',
          '01',
          '31',
          '32',
          '33',
          '4000',
          '65535',
          '65536',
          '-1',
          '1a',
        ])
          'EPUB/text/chapter-$number.xhtml',
        'EPUB/text/chapter-1.xhtml\n',
        'EPUB/package.opf',
      ];
      for (final path in paths) {
        expect(names.add(path), isTrue);
        expect(names.add(path), isFalse);
      }
      expect(names.length, paths.length);
      for (final path in paths.reversed) {
        expect(names.contains(path), isTrue);
        expect(names.remove(path), isTrue);
        expect(names.contains(path), isFalse);
        expect(names.remove(path), isFalse);
      }
      expect(names.isEmpty, isTrue);
    },
  );

  test(
    'a borrowed photo cannot change a retained illustration or bypass either ZIP CRC',
    () {
      final buffer = PhotoBuffer();
      final a = Uint8List(52000)..setAll(0, fixturePng(1, 1));
      final b = Uint8List.fromList(a)..last = 42;
      final epub = memoryEpub([
        ArchiveFile.string('mimetype', 'application/epub+zip'),
        ArchiveFile.bytes('EPUB/images/review-1-1.png', a),
        ArchiveFile.bytes('EPUB/images/review-2-1.png', b),
      ]);
      epub.inspect((archive) {
        final first = archive.files[1];
        final one = buffer.verifiedImage(first);
        final retained = EpubIllustration(bytes: one);
        final two = buffer.verifiedImage(archive.files[2]);
        expect(one.buffer, equals(two.buffer));
        expect(two, orderedEquals(b));
        expect(retained.bytes, orderedEquals(a));
        expect(buffer.verifiedImage(first), orderedEquals(a));
        final raw = first.rawContent as ZipFile;
        raw.crc32 ^= 1;
        expect(
          () => buffer.verifiedImage(first),
          throwsA(isA<EpubPhotoChanged>()),
        );
        raw.crc32 ^= 1;
        raw.header!.crc32 ^= 1;
        expect(
          () => buffer.verifiedImage(first),
          throwsA(isA<EpubPhotoChanged>()),
        );
      });
    },
  );

  test(
    'local review images are bounded and rechecked on replay even at equal size',
    () async {
      final dir = await Directory.systemTemp.createTemp('photo-ref-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/local.png');
      final buffer = PhotoBuffer();
      final pixels = fixturePng(8, 9);
      await file.writeAsBytes(pixels);
      final ref = FilePhoto.localReviewImage(file, buffer);
      buffer.take(pixels.length).last = 1;
      expect(ref.read(buffer), orderedEquals(pixels));
      await file.writeAsBytes(Uint8List.fromList(pixels)..last ^= 1);
      expect(() => ref.read(buffer), throwsA(isA<EpubPhotoChanged>()));
      for (final n in [3, 50, 5 * 1024 * 1024 + 1]) {
        await file.writeAsBytes(Uint8List(n));
        expect(
          () => FilePhoto.localReviewImage(file, buffer),
          throwsA(isA<EpubPhotoChanged>()),
        );
      }
    },
  );

  test(
    'incremental ZIP preserves exact raw DEFLATE and CRC at the scratch boundary',
    () async {
      final dir = await Directory.systemTemp.createTemp('deflate-boundary-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.epub');
      final handle = await file.open(mode: FileMode.write);
      final writer = StreamingEpubZip(handle);
      final raw = <String, Uint8List>{};
      final random = Random(228);
      try {
        await writer.text('mimetype', 'application/epub+zip');
        for (final size in [65535, 65536, 65537, 410113, 52]) {
          final name = 'EPUB/$size.xhtml';
          final bytes = Uint8List.fromList(
            List.generate(size, (_) => 32 + random.nextInt(93)),
          );
          raw[name] = bytes;
          await writer.document(name, bytes);
        }
        final opf = utf8.encode('<package>${'长文档' * 32000}</package>');
        raw['EPUB/package.opf'] = opf;
        await writer.document('EPUB/package.opf', opf);
        await writer.entry(
          'EPUB/images/fixture.png',
          Stream.value(fixturePng(8, 10)),
        );
        await writer.finish();
      } finally {
        await handle.close();
      }
      final zip = await BoundedEpubZip.open(file);
      expect(zip.require('mimetype').method, 0);
      expect(zip.require('EPUB/images/fixture.png').method, 0);
      final other = ZipDecoder().decodeBytes(
        await file.readAsBytes(),
        verify: true,
      );
      for (final pair in raw.entries) {
        final entry = zip.require(pair.key);
        expect(entry.method, 8);
        expect(entry.size, pair.value.length);
        expect(await zip.bytes(entry), orderedEquals(pair.value));
        expect(other.findFile(pair.key)!.content, orderedEquals(pair.value));
      }
      await zip.verify();
    },
  );

  test(
    'packed recovery keeps the last index across incomplete and repeated saves',
    () async {
      final task = await Directory.systemTemp.createTemp('photo-pack-');
      addTearDown(() => task.delete(recursive: true));
      final originals = List.generate(
        40,
        (i) => EpubIllustration(bytes: fixturePng(i + 8, 11), alt: '图$i'),
      );
      PreservedEpubMedia snapshot(int n) => PreservedEpubMedia.checked(
        {
          for (var i = 0; i < n; i++)
            i.toRadixString(16).padLeft(64, '0'): [originals[i]],
          'f' * 64: [originals.first.withMetadata('重复', null, null)],
        },
        {},
        null,
      );
      final loose = await WorkspaceEpubMedia.save(task, snapshot(2));
      final a = await WorkspaceEpubMedia.save(task, snapshot(32));
      final dir = Directory('${task.path}/original-media');
      final first = File('${dir.path}/photos-$a.bin');
      expect(
        await first.length(),
        originals.take(32).fold<int>(0, (n, e) => n + e.byteLength),
      );
      final oldTime = DateTime.utc(2021);
      await first.setLastModified(oldTime);
      final time = await first.lastModified();
      expect(await WorkspaceEpubMedia.save(task, snapshot(32)), a);
      expect(await first.lastModified(), time);
      final saved = await WorkspaceEpubMedia.load(task, a);
      snapshot(32).verifyIn(saved);
      expect(saved.reviews.values.last.single.alt, '重复');
      final second = await WorkspaceEpubMedia.save(task, snapshot(40));
      snapshot(40).verifyIn(await WorkspaceEpubMedia.load(task, second));
      final pack = File('${dir.path}/photos-$second.bin');
      final data = await pack.readAsBytes();
      data.last ^= 1;
      await pack.writeAsBytes(data);
      await expectLater(
        WorkspaceEpubMedia.load(task, second),
        throwsStateError,
      );
      await expectLater(
        WorkspaceEpubMedia.save(task, snapshot(40)),
        throwsStateError,
      );
      expect(await pack.readAsBytes(), data);
      await pack.writeAsBytes(data.take(data.length - 1).toList());
      await expectLater(
        WorkspaceEpubMedia.load(task, second),
        throwsStateError,
      );
      snapshot(2).verifyIn(await WorkspaceEpubMedia.load(task, loose));
      snapshot(32).verifyIn(await WorkspaceEpubMedia.load(task, a));
      expect(dir.listSync().whereType<Directory>(), isEmpty);
    },
  );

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
    'streaming audit verifies every chapter and defers annotated books to full inspection',
    () {
      const path = 'EPUB/text/chapter-257.xhtml';
      final book = EpubBook(
        identifier: 'plain',
        title: '样书',
        author: '作者',
        chapters: [
          for (var i = 1; i <= 257; i++)
            EpubChapter(id: '$i', title: '第$i章', content: '正文 & 章节 $i'),
        ],
      );
      final files = Epub3Exporter()
          .entries(book, modified: DateTime.utc(2026))
          .toList();
      EpubData build({
        String? omit,
        String? change,
        String? content,
        bool reviews = false,
      }) => memoryEpub([
        for (final file in files)
          if (file.name != omit)
            file.name == change
                ? ArchiveFile.string(file.name, content!)
                : file,
        if (reviews) ArchiveFile.string('EPUB/reviews.xhtml', '<html/>'),
      ]);
      final plain = build();
      final audit = ReviewEpubAudit.inspectPlain(plain, 257);
      expect(audit, isNotNull);
      expect(audit!.warnings, isEmpty);
      expect(audit.paragraphRows, 0);
      expect(() => ReviewEpubAudit.inspectPlain(plain, 256), throwsStateError);
      for (final name in [
        path,
        'EPUB/package.opf',
        'EPUB/nav.xhtml',
        'EPUB/styles/book.css',
      ]) {
        expect(
          () => ReviewEpubAudit.inspectPlain(build(omit: name), 257),
          throwsStateError,
          reason: name,
        );
      }
      expect(
        () => ReviewEpubAudit.inspectPlain(
          build(change: path, content: '<html><p></html>'),
          257,
        ),
        throwsA(anything),
      );
      expect(
        ReviewEpubAudit.inspectPlain(
          build(change: path, content: '<html><aside id="note"/></html>'),
          257,
        ),
        isNull,
      );
      expect(ReviewEpubAudit.inspectPlain(build(reviews: true), 257), isNull);
      final bytes = Uint8List.fromList(plain.bytes);
      final offset = latin1.decode(bytes).lastIndexOf(path) - 46;
      final header = ByteData.sublistView(bytes);
      final local = header.getUint32(offset + 42, Endian.little);
      bytes[offset + 16] ^= 1;
      bytes[local + 14] ^= 1;
      expect(
        () => ReviewEpubAudit.inspectPlain(MemoryEpub(bytes), 257),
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

  test(
    'ordinary text keeps the XML encoder rules for C1, markup and line breaks',
    () {
      final document = EpubBook(
        identifier: 'escaped',
        title: '书',
        author: '作者',
        description: '',
        chapters: [
          EpubChapter(
            id: '1',
            title: '一',
            content: '短句\r\n&<]]>\n\u0081\n\n尾声',
          ),
        ],
      );
      final archive = Epub3Exporter().buildArchive(
        document,
        modified: DateTime.utc(2026),
      );
      final chapter = utf8.decode(
        archive.findFile('EPUB/text/chapter-1.xhtml')!.content,
      );
      expect(
        chapter,
        contains(
          '<p>短句</p><p>&amp;&lt;]]&gt;</p><p>&#x81;</p><p></p><p>尾声</p>',
        ),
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
