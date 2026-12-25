import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/file_digest.dart';
import 'package:swiftcat_downloader/enhanced/download/publication_digest.dart';

void main() {
  test(
    'platform provider and portable checks agree across short and reused buffers',
    () async {
      if (Platform.isWindows || Platform.isMacOS) {
        expect(usesSystemDigest, isTrue);
      }
      final dir = await Directory.systemTemp.createTemp('publication-digest-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/candidate.epub');
      final data = Uint8List.fromList(
        List.generate(262167, (i) => i * 13 & 255),
      );
      for (final size in [
        0,
        1,
        63,
        64,
        65,
        16383,
        16384,
        65535,
        65536,
        65537,
        262164,
      ]) {
        final bytes = Uint8List.sublistView(data, 3, 3 + size);
        final expected = sha256.convert(bytes).toString();
        expect(photoDigest(bytes), expected);
        expect(
          publicationDigest((add) {
            final scratch = Uint8List(8185);
            for (var start = 0; start < size; start += scratch.length) {
              final n = (size - start).clamp(0, scratch.length);
              scratch.setRange(0, n, bytes, start);
              add(scratch, n);
              scratch.fillRange(0, n, 0);
            }
          }),
          expected,
        );
        await file.writeAsBytes(bytes);
        expect(fileDigestSync(file.path), expected);
        expect(await fileDigest(file.path), expected);
      }
    },
  );
  test(
    'input callback is never replayed and expired buffers cannot be used',
    () {
      late DigestWrite expired;
      var calls = 0;
      expect(
        () => publicationDigest((add) {
          calls++;
          expired = add;
          throw const FileSystemException();
        }),
        throwsA(isA<FileSystemException>()),
      );
      expect(calls, 1);
      if (usesSystemDigest) {
        expect(() => expired(Uint8List(8), 8), throwsStateError);
      }
      expect(
        () => publicationDigest((add) => add(Uint8List(1), 2)),
        throwsRangeError,
      );
      expect(
        publicationDigest((add) => add(Uint8List(3), 3)),
        sha256.convert([0, 0, 0]).toString(),
      );
    },
  );
}
