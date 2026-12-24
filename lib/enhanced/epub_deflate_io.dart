import 'dart:io';
import 'dart:typed_data';

// Each entry has its own native compressor. A full zlib window and hash
// table per short chapter can accumulate faster than native finalizers run.
List<int> deflateEpubEntry(Uint8List bytes) {
  final n = bytes.length;
  final codec = n <= 8192
      ? ZLibCodec(raw: true, windowBits: 12, memLevel: 4)
      : n <= 65536
      ? ZLibCodec(raw: true, windowBits: 14, memLevel: 6)
      : ZLibCodec(raw: true);
  return codec.encode(bytes);
}
