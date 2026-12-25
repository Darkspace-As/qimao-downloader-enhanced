import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'epub_deflate.dart' if (dart.library.io) 'epub_deflate_io.dart';

/// The archive package may insert ZIP extra fields even on stored mimetype.
/// Write a deterministic ZIP32 container using its compression and CRC engine.
/// EPUB resources are bounded to ZIP32; ZIP64 is intentionally rejected.
Uint8List encodeEpubZip(Archive archive) {
  return memoryEpub(archive.files).bytes;
}

typedef EpubWriter = EpubData Function(Iterable<ArchiveFile> entries);

/// A validated local image. The storage adapter rechecks its digest before
/// returning any bytes. It must not retain the original archive or a handle.
abstract class EpubImageRef {
  int get length;
  bool get png;
  String get digest;
  Uint8List read([PhotoBuffer? buffer]);
}

/// For synchronous consumers only. A view expires on the next read. Never
/// pass these views to the in-memory ZIP builder, which retains its input.
class PhotoBuffer {
  Uint8List _bytes = Uint8List(0);

  Uint8List take(int length) {
    if (_bytes.length < length) {
      // A sequence of slightly larger photos otherwise reallocates this
      // buffer for every image. Keep at most 64 KiB of unused capacity.
      final size = length < 16384 ? length : (length + 65535) & ~65535;
      _bytes = Uint8List(size);
    }
    return Uint8List.sublistView(_bytes, 0, length);
  }
}

/// Magic-byte sniffing only, not a complete image decoder or CRC validator.
String? epubImageExtension(List<int>? bytes) {
  if (bytes == null ||
      (bytes is! Uint8List && bytes.any((b) => b < 0 || b > 255))) {
    return null;
  }
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  if (bytes.length >= png.length &&
      List.generate(png.length, (i) => bytes[i] == png[i]).every((v) => v)) {
    return 'png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'jpg';
  }
  return null;
}

class StoredPhotoEntry extends ArchiveFile {
  StoredPhotoEntry(String path, this.ref) : super(path, ref.length, const []);
  final EpubImageRef ref;

  @override
  Uint8List get content => ref.read();
}

/// Native exports can be inspected and committed without materializing bytes.
abstract class EpubData {
  int get length;
  Uint8List get bytes;
  InputStream open();

  /// Available during the background readback only. The denominator comes
  /// from the serialized spine, not from the original download request.
  void Function(int, int)? get onChapterChecked => null;

  EpubImageRef? retainPhoto(
    ArchiveFile file,
    Uint8List bytes, {
    String? digest,
  }) => null;

  T inspect<T>(T Function(Archive archive) visit) {
    final input = open();
    try {
      // Archive indexes by name and replaces duplicates. Compare the
      // physical entry count before exposing the archive to any consumer.
      var entries = 0;
      final archive = ZipDecoder().decodeStream(
        input,
        verify: true,
        callback: (_) => entries++,
      );
      if (entries != archive.length) throw StateError('原 EPUB 资源重名');
      return visit(archive);
    } finally {
      input.closeSync();
    }
  }
}

class MemoryEpub extends EpubData {
  MemoryEpub(this.bytes);
  @override
  final Uint8List bytes;
  @override
  int get length => bytes.length;
  @override
  InputStream open() => InputMemoryStream(bytes);
}

EpubData memoryEpub(Iterable<ArchiveFile> entries) {
  final buffer = BytesBuilder(copy: false);
  writeEpubZip(entries, buffer.add);
  return MemoryEpub(buffer.takeBytes());
}

/// The sink consumes each chunk before requesting another chapter. Only
/// central directory records survive between entries on disk.
void writeEpubZip(
  Iterable<ArchiveFile> files,
  void Function(Uint8List) write, {
  PhotoBuffer? photoBuffer,
}) {
  var length = 0;
  void append(Uint8List bytes) {
    length += bytes.length;
    if (length >= 0xffffffff) throw StateError('EPUB exceeds ZIP32 limits');
    write(bytes);
  }

  // Compact central records as we go. The file-backed sink consumes both
  // temporary photo and DEFLATE buffers synchronously.
  final central = BytesBuilder();
  final scratch = photoBuffer == null ? null : OutputMemoryStream(size: 8192);
  final names = <String>{};
  for (final file in files) {
    if ((names.isEmpty && file.name != 'mimetype') || names.length >= 65534) {
      throw StateError('Invalid EPUB entry order or count');
    }
    if (!file.isFile ||
        !names.add(file.name) ||
        file.name.startsWith('/') ||
        file.name.split('/').contains('..')) {
      throw StateError('Invalid EPUB resource path');
    }
    final name = utf8.encode(file.name);
    final bytes = file is StoredPhotoEntry && photoBuffer != null
        ? file.ref.read(photoBuffer)
        : file.content;
    if (file is StoredPhotoEntry &&
        (bytes.length != file.ref.length ||
            epubImageExtension(bytes) != (file.ref.png ? 'png' : 'jpg'))) {
      throw EpubPhotoChanged();
    }
    final mime = file.name == 'mimetype';
    if (mime && utf8.decode(bytes) != 'application/epub+zip') {
      throw StateError('Invalid EPUB mimetype');
    }
    // Already compressed images can be appended without a second full
    // compressed copy. Keep the CRC and both ZIP headers for every asset.
    final stored =
        mime ||
        file.name.endsWith('.png') ||
        file.name.endsWith('.jpg') ||
        file.name.endsWith('.jpeg');
    final (payload, crc) = stored
        ? (bytes, getCrc32(bytes))
        : deflateEpubPayload(bytes, scratch);
    final offset = length;
    if (name.length > 65535 ||
        bytes.length >= 0xffffffff ||
        payload.length >= 0xffffffff ||
        offset >= 0xffffffff) {
      throw StateError('EPUB exceeds ZIP32 limits');
    }
    final time = DateTime.fromMillisecondsSinceEpoch(
      file.lastModTime * 1000,
      isUtc: true,
    );
    final year = time.year.clamp(1980, 2107).toInt();
    final dosDate = ((year - 1980) << 9) | (time.month << 5) | time.day;
    final dosTime = (time.hour << 11) | (time.minute << 5) | (time.second ~/ 2);
    void common(ByteData h, int i) {
      h.setUint16(i, 20, Endian.little);
      h.setUint16(i + 2, 0x800, Endian.little);
      h.setUint16(i + 4, stored ? 0 : 8, Endian.little);
      h.setUint16(i + 6, dosTime, Endian.little);
      h.setUint16(i + 8, dosDate, Endian.little);
      h.setUint32(i + 10, crc, Endian.little);
      h.setUint32(i + 14, payload.length, Endian.little);
      h.setUint32(i + 18, bytes.length, Endian.little);
      h.setUint16(i + 22, name.length, Endian.little);
      // extra length = 0, including mimetype's local and central headers.
    }

    final lh = ByteData(30 + name.length)
      ..setUint32(0, 0x04034b50, Endian.little);
    common(lh, 4);
    lh.buffer.asUint8List(30).setAll(0, name);
    append(lh.buffer.asUint8List());
    append(payload is Uint8List ? payload : Uint8List.fromList(payload));
    final ch = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little);
    common(ch, 6);
    ch.setUint32(42, offset, Endian.little);
    central.add(ch.buffer.asUint8List());
    central.add(name);
  }
  if (names.isEmpty) throw StateError('Missing EPUB mimetype');
  if (length + central.length >= 0xffffffff) {
    throw StateError('EPUB exceeds ZIP32 limits');
  }
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, names.length, Endian.little)
    ..setUint16(10, names.length, Endian.little)
    ..setUint32(12, central.length, Endian.little)
    ..setUint32(16, length, Endian.little);
  append(central.takeBytes());
  append(end.buffer.asUint8List());
}

/// I/O errors must never be treated as permission to drop annotations.
class EpubPhotoChanged extends StateError {
  EpubPhotoChanged() : super('原评论图片文件已变化或校验失败，请检查原书或恢复资料');
}

class EpubWriteFailure implements Exception {
  const EpubWriteFailure();
  @override
  String toString() => 'EPUB 临时文件写入失败，请检查可用存储空间';
}
