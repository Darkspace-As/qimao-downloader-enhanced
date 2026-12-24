import 'dart:typed_data';
import 'package:archive/archive.dart';

(List<int>, int) deflateEpubPayload(
  Uint8List bytes,
  OutputMemoryStream? scratch,
) => (deflateEpubEntry(bytes), getCrc32(bytes));

// The portable encoder emits RFC 1950. ZIP entries use raw DEFLATE.
List<int> deflateEpubEntry(Uint8List bytes) {
  final compressed = const ZLibEncoder().encodeBytes(bytes);
  if (compressed.length < 6 || (compressed[1] & 32) != 0) {
    throw StateError('Unexpected zlib wrapper');
  }
  return Uint8List.sublistView(compressed, 2, compressed.length - 4);
}
