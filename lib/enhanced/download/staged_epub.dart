import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'file_digest.dart';
import 'file_photo.dart';
import 'package:path/path.dart' as p;
import '../epub_zip.dart';
import 'review_diagnostics.dart';

/// File-backed ordinary EPUB. The byte getter is only for legacy consumers.
class FileEpub extends EpubData {
  FileEpub(this._file, this.length, {this.deferPhotos = false});
  final bool deferPhotos;
  @override
  EpubImageRef? retainPhoto(ArchiveFile file, Uint8List bytes) =>
      deferPhotos ? FilePhoto.fromZip(_file.path, length, file, bytes) : null;
  File _file;
  @override
  final int length;
  @override
  Uint8List get bytes => _file.readAsBytesSync();
  @override
  InputStream open() => InputFileStream(_file.path, bufferSize: 64 * 1024);

  static Future<T> verified<T>(
    File file,
    String expected,
    T Function(FileEpub) read,
  ) async {
    final source = FileEpub(file, await file.length(), deferPhotos: true);
    await source._check(expected);
    final result = read(source);
    // The path may be changed by another app while the reader is open.
    await source._check(expected);
    return result;
  }

  Future<void> _check(String expected) async {
    if (await FileSystemEntity.type(_file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _file.length() != length ||
        await fileDigest(_file.path) != expected) {
      throw StateError('EPUB 文件已变化或校验失败');
    }
  }
}

/// A private sibling directory keeps rename on one filesystem. Only the file
/// written by this transaction is eligible for cleanup, never the final path.
class StagedPublication {
  StagedPublication(this.parent, {this.fanqie = false, this.txt = false});
  final Directory parent;
  final bool fanqie, txt;
  Directory? _temp;
  File? _pending;
  FileEpub? _output;
  String? _digest;
  bool get saved => _saved;
  bool _saved = false;

  EpubData write(Iterable<ArchiveFile> entries) =>
      _stage((add) => writeEpubZip(entries, add));

  void writeBytes(Uint8List bytes) => _stage((add) => add(bytes));

  FileEpub _stage(void Function(void Function(Uint8List)) produce) {
    if (_saved || _output != null) throw StateError('文件已生成');
    try {
      final temp = _temp ??= parent.createTempSync(
        fanqie ? '.fanqie-export-' : '.epub-write-',
      );
      final name = fanqie ? (txt ? 'output.txt' : 'output.epub') : 'book.epub';
      final file = _pending ??= File(p.join(temp.path, name));
      final handle = file.openSync(mode: FileMode.write);
      final sink = DigestSink();
      final hash = sha256.startChunkedConversion(sink);
      var length = 0;
      try {
        produce((bytes) {
          handle.writeFromSync(bytes);
          hash.add(bytes);
          length += bytes.length;
        });
        hash.close();
        handle.flushSync();
        _digest = sink.value.toString();
        return _output = FileEpub(file, length);
      } finally {
        handle.closeSync();
      }
    } on FileSystemException {
      throw const EpubWriteFailure();
    }
  }

  Future<String> commit(
    String path, {
    Future<void> Function(String digest)? onPrepared,
  }) async {
    final output = _output;
    final digest = _digest;
    if (output == null || digest == null || _saved) throw StateError('无待保存文件');
    Future<void> requireUnused() async {
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('目标文件已存在，请使用新的文件名');
      }
    }

    await output._check(digest);
    await requireUnused();
    if (onPrepared != null) {
      await onPrepared(digest);
      // A slow snapshot or journal callback is an interruption boundary.
      await output._check(digest);
      await requireUnused();
    }
    output._file = await output._file.rename(path);
    _saved = true;
    await output._check(digest);
    return digest;
  }

  Future<void> dispose() async {
    final pending = _pending;
    final temp = _temp;
    if (temp == null) return;
    try {
      if (await FileSystemEntity.type(temp.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      if (!_saved &&
          pending != null &&
          await FileSystemEntity.type(pending.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await pending.delete();
      }
      await temp.delete();
    } on FileSystemException {
      ReviewDiagnostics.record('epub.cleanupFailed', {});
    }
  }
}
