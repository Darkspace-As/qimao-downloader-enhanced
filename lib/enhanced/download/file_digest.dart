import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

class DigestSink implements Sink<Digest> {
  late final Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// A single buffer for the entire file. The hash converter consumes each
/// slice synchronously before the next read can overwrite the buffer.
String fileDigestSync(String path) {
  final handle = File(path).openSync();
  try {
    final buffer = Uint8List(64 * 1024);
    final result = DigestSink();
    final hash = sha256.startChunkedConversion(result);
    while (true) {
      final size = handle.readIntoSync(buffer);
      if (size == 0) break;
      hash.addSlice(buffer, 0, size, false);
    }
    hash.close();
    return result.value.toString();
  } finally {
    handle.closeSync();
  }
}

Future<String> fileDigest(String path) =>
    Isolate.run(() => fileDigestSync(path), debugName: 'maofan-file-check');
