// ZIP32 entries, streamed to disk. EPUB mimetype is first and uncompressed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart' show OutputMemoryStream, getCrc32;
import '../epub_deflate_io.dart';

class StreamingEpubZip {
  StreamingEpubZip(this._file);
  final RandomAccessFile _file;
  final _central = BytesBuilder();
  final _scratch = OutputMemoryStream(size: 8192);
  final _names = <String>{};
  bool _finished = false;
  static ByteData _header(int size, int signature) =>
      ByteData(size)..setUint32(0, signature, Endian.little);
  static void _u16(ByteData h, int pos, int value) =>
      h.setUint16(pos, value, Endian.little);
  static void _u32(ByteData h, int pos, int value) =>
      h.setUint32(pos, value, Endian.little);
  Future<void> text(String name, String value) =>
      entry(name, Stream.value(utf8.encode(value)));
  Future<void> entry(String name, Stream<List<int>> chunks) =>
      _entry(name, chunks);

  // Called only by the background incremental writer. For large XHTML,
  // feed zlib bounded views instead of retaining a second complete document.
  Future<void> document(String name, Uint8List bytes) async {
    if (!name.endsWith('.xhtml') && !name.endsWith('.opf')) {
      throw ArgumentError('Expected an EPUB document');
    }
    if (bytes.length <= 65536) {
      final (payload, crc) = deflateEpubPayload(bytes, _scratch);
      await _entry(
        name,
        null,
        prepared: payload,
        originalSize: bytes.length,
        originalCrc: crc,
      );
      return;
    }
    Iterable<List<int>> chunks() sync* {
      for (var start = 0; start < bytes.length; start += 65536) {
        yield Uint8List.sublistView(
          bytes,
          start,
          (start + 65536).clamp(0, bytes.length),
        );
      }
    }

    await _entry(
      name,
      Stream.fromIterable(chunks()).transform(ZLibEncoder(raw: true, level: 3)),
      originalSize: bytes.length,
      originalCrc: getCrc32(bytes),
    );
  }

  Future<void> _entry(
    String name,
    Stream<List<int>>? chunks, {
    List<int>? prepared,
    int? originalSize,
    int? originalCrc,
  }) async {
    if (_finished ||
        _names.length >= 65534 ||
        !_names.add(name) ||
        name.startsWith('/') ||
        name.split('/').contains('..') ||
        (_names.length == 1 && name != 'mimetype')) {
      throw StateError('Invalid EPUB entry');
    }
    final encoded = utf8.encode(name);
    final offset = prepared == null
        ? await _file.position()
        : _file.positionSync();
    if (encoded.length > 65535 || offset >= 0xffffffff) {
      throw StateError('ZIP32 capacity');
    }
    final method = originalSize == null ? 0 : 8;
    final local = _header(30 + encoded.length, 0x04034b50);
    _u16(local, 8, method);
    local.buffer.asUint8List(30).setAll(0, encoded);
    _u16(local, 4, 20);
    _u16(local, 6, 0x800);
    _u16(local, 12, 33);
    _u16(local, 26, encoded.length);
    var length = 0, crc = 0;
    void accept(int n) {
      length += n;
      if (length >= 0xffffffff ||
          offset + local.lengthInBytes + length >= 0xffffffff) {
        throw StateError('ZIP32 capacity');
      }
    }

    if (prepared != null) {
      accept(prepared.length);
    } else {
      await _file.writeFrom(local.buffer.asUint8List());
      final pending = BytesBuilder(copy: false);
      await for (final chunk in chunks!) {
        accept(chunk.length);
        if (originalCrc == null) crc = getCrc32(chunk, crc);
        pending.add(chunk);
        if (pending.length >= 64 * 1024) {
          await _file.writeFrom(pending.takeBytes());
        }
      }
      if (pending.isNotEmpty) await _file.writeFrom(pending.takeBytes());
    }
    crc = originalCrc ?? crc;
    final size = originalSize ?? length;
    _u32(local, 14, crc);
    _u32(local, 18, length);
    _u32(local, 22, size);
    if (prepared != null) {
      // Worker only. The next compression may overwrite the scratch view.
      _file.writeFromSync(local.buffer.asUint8List());
      _file.writeFromSync(prepared);
    } else {
      await _file.setPosition(offset);
      await _file.writeFrom(local.buffer.asUint8List());
      await _file.setPosition(offset + local.lengthInBytes + length);
    }
    final central = _header(46, 0x02014b50);
    _u16(central, 10, method);
    _u16(central, 4, 20);
    _u16(central, 6, 20);
    _u16(central, 8, 0x800);
    _u16(central, 14, 33);
    _u32(central, 16, crc);
    _u32(central, 20, length);
    _u32(central, 24, size);
    _u16(central, 28, encoded.length);
    _u32(central, 42, offset);
    _central
      ..add(central.buffer.asUint8List())
      ..add(encoded);
  }

  Future<void> finish() async {
    if (_finished || _names.isEmpty) throw StateError('Invalid ZIP state');
    _finished = true;
    final offset = await _file.position();
    final size = _central.length;
    if (offset + size + 22 >= 0xffffffff) throw StateError('ZIP32 capacity');
    await _file.writeFrom(_central.takeBytes());
    final end = _header(22, 0x06054b50);
    _u16(end, 8, _names.length);
    _u16(end, 10, _names.length);
    _u32(end, 12, size);
    _u32(end, 16, offset);
    await _file.writeFrom(end.buffer.asUint8List());
    await _file.flush();
  }
}
