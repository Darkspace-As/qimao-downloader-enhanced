import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'publication_digest.dart';
export 'publication_digest.dart' show DigestSink;

/// A single buffer for the entire file. The hash converter consumes each
/// slice synchronously before the next read can overwrite the buffer.
String fileDigestSync(String path) {
  final handle = File(path).openSync();
  try {
    final buffer = Uint8List(64 * 1024);
    return publicationDigest((add) {
      while (true) {
        final size = handle.readIntoSync(buffer);
        if (size == 0) break;
        add(buffer, size);
      }
    });
  } finally {
    handle.closeSync();
  }
}

Future<String> fileDigest(String path) =>
    Isolate.run(() => fileDigestSync(path), debugName: 'maofan-file-check');
