import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart' show Deflate;

// Thousands of short-lived native compressors can outpace their finalizers.
// Use managed buffers sized to one short entry. Large documents still benefit
// from the native codec. Both paths produce a raw RFC 1951 stream for ZIP.
List<int> deflateEpubEntry(Uint8List bytes) {
  final n = bytes.length;
  if (n <= 65536) {
    return Deflate(
      bytes,
      inputSize: n,
      windowBits: n <= 8192 ? 12 : 14,
    ).getBytes();
  }
  return ZLibCodec(raw: true).encode(bytes);
}
