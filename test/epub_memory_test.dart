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
import '../tool/export_download_sample.dart' show fixturePng;

void main() {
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
