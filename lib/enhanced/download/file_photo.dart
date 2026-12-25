import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'publication_digest.dart';
import 'book_review_images.dart';
import '../epub_zip.dart';

/// Only plain STORE entries from the app's own canonical image paths are
/// eligible. Older compressed entries retain the in-memory recovery path.
class FilePhoto implements EpubImageRef {
  FilePhoto._(
    this.path,
    this._size,
    this.offset,
    this.length,
    this.png,
    this.digest,
  );
  final String path;
  final int _size, offset;
  @override
  final int length;
  @override
  final bool png;
  @override
  final String digest;
  static const threshold = 16 * 1024;

  /// Only for files already selected by a trusted local adapter. Do not
  /// resolve a path from a review, manifest, remote response or URL here.
  /// No borrowed bytes survive the call. Every replay checks the digest.
  static FilePhoto localReviewImage(File file, PhotoBuffer scratch) {
    try {
      final path = file.absolute.path;
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw EpubPhotoChanged();
      }
      final handle = File(path).openSync();
      try {
        final length = handle.lengthSync();
        if (length < 4 || length > BookReviewImages.maxImageBytes) {
          throw EpubPhotoChanged();
        }
        final bytes = _readRange(handle, length, 0, length, scratch);
        if (!BookReviewImages.supportedBytes(bytes)) throw EpubPhotoChanged();
        return FilePhoto.workspace(
          path,
          length,
          bytes.first == 137,
          photoDigest(bytes),
        );
      } finally {
        handle.closeSync();
      }
    } on FileSystemException {
      throw EpubPhotoChanged();
    }
  }

  static FilePhoto? fromZip(
    String path,
    int size,
    ArchiveFile file,
    Uint8List bytes, {
    String? digest,
  }) {
    final raw = file.rawContent;
    if (bytes.length < threshold ||
        raw is! ZipFile ||
        raw.header == null ||
        raw.compressionMethod != CompressionType.none ||
        raw.flags & 1 != 0 ||
        raw.compressedSize != bytes.length ||
        file.size != bytes.length ||
        !RegExp(
          r'^EPUB/images/(?:(?:review|illustration)-\d+-\d+|rc18-[0-9a-f]{64})\.(png|jpg)$',
        ).hasMatch(file.name)) {
      return null;
    }
    final offset =
        raw.header!.localHeaderOffset +
        30 +
        file.name.length +
        (raw.extraField?.length ?? 0);
    if (offset < 30 || offset + bytes.length > size) return null;
    return FilePhoto._(
      path,
      size,
      offset,
      bytes.length,
      bytes.first == 137,
      digest ?? photoDigest(bytes),
    );
  }

  factory FilePhoto.slice(
    String path,
    int size,
    int offset,
    int length,
    bool png,
    String digest,
  ) {
    if (offset < 0 || length <= 0 || offset + length > size) {
      throw ArgumentError('图片范围无效');
    }
    return FilePhoto._(path, size, offset, length, png, digest);
  }

  factory FilePhoto.workspace(
    String path,
    int length,
    bool png,
    String digest,
  ) => FilePhoto._(path, length, 0, length, png, digest);

  @override
  Uint8List read([PhotoBuffer? buffer]) {
    try {
      return _checked(buffer);
    } on FileSystemException {
      throw EpubPhotoChanged();
    }
  }

  Uint8List _checked(PhotoBuffer? buffer) {
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw EpubPhotoChanged();
    }
    final handle = File(path).openSync();
    try {
      return readFrom(handle, buffer);
    } finally {
      handle.closeSync();
    }
  }

  // Reuse a single private pack handle during a sequential restore. Never
  // retain the handle or borrowed bytes in a FilePhoto.
  Uint8List readFrom(RandomAccessFile handle, PhotoBuffer? buffer) {
    try {
      final bytes = _readRange(handle, _size, offset, length, buffer);
      if (photoDigest(bytes) != digest) throw EpubPhotoChanged();
      return bytes.asUnmodifiableView();
    } on FileSystemException {
      throw EpubPhotoChanged();
    }
  }

  static Uint8List _readRange(
    RandomAccessFile handle,
    int size,
    int offset,
    int length,
    PhotoBuffer? buffer,
  ) {
    if (handle.lengthSync() != size) throw EpubPhotoChanged();
    handle.setPositionSync(offset);
    final bytes = buffer?.take(length) ?? Uint8List(length);
    var position = 0;
    while (position < length) {
      final n = handle.readIntoSync(bytes, position, length);
      if (n <= 0) throw EpubPhotoChanged();
      position += n;
    }
    if (handle.lengthSync() != size) throw EpubPhotoChanged();
    return bytes;
  }
}
