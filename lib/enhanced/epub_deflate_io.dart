import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart'
    show Deflate, OutputMemoryStream, getCrc32;

// Thousands of short-lived native compressors can outpace their finalizers.
// Use managed buffers sized to one short entry. Large documents still benefit
// from the native codec. Both paths produce a raw RFC 1951 stream for ZIP.
List<int> deflateEpubEntry(Uint8List bytes) =>
    deflateEpubPayload(bytes, null).$1;

/// With scratch, the payload is valid only until the next entry. Deflate
/// already computed the uncompressed CRC while filling its sliding window.
(List<int>, int) deflateEpubPayload(
  Uint8List bytes,
  OutputMemoryStream? scratch,
) {
  final n = bytes.length;
  if (n <= 65536) {
    scratch?.clear();
    final stream = Deflate(
      bytes,
      output: scratch ?? OutputMemoryStream(size: n.clamp(256, 8192)),
      level: 3,
      inputSize: n,
      windowBits: n <= 8192 ? 12 : 14,
    );
    return (stream.getBytes(), stream.crc32);
  }
  return (ZLibCodec(raw: true).encode(bytes), getCrc32(bytes));
}
