import 'dart:io';
import 'dart:isolate';
import 'download_epub.dart';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'publication_digest.dart';
import 'file_digest.dart';
import 'publication_cleanup.dart';
import 'publication_progress.dart';
import 'file_photo.dart';
import 'staged_photos.dart';
import 'package:path/path.dart' as p;
import '../epub_zip.dart';
import 'review_diagnostics.dart';

/// File-backed ordinary EPUB. The byte getter is only for legacy consumers.
class FileEpub extends EpubData {
  FileEpub(this._file, this.length, {this.deferPhotos = false});
  final bool deferPhotos;
  void Function(int, int)? _report;
  @override
  void Function(int, int)? get onChapterChecked => _report;
  @override
  EpubImageRef? retainPhoto(
    ArchiveFile file,
    Uint8List bytes, {
    String? digest,
  }) => deferPhotos
      ? FilePhoto.fromZip(_file.path, length, file, bytes, digest: digest)
      : null;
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
    T Function(FileEpub) read, {
    bool background = false,
  }) async {
    final source = FileEpub(file, await file.length(), deferPhotos: true);
    await source._check(expected);
    final result = background
        ? await Isolate.run(() => read(source), debugName: 'maofan-epub-read')
        : read(source);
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
  File? _pending, _photos;
  FileEpub? _output;
  String? _digest;
  bool get saved => _saved;
  bool _saved = false;

  File _reserve() {
    final temp = _temp ??= parent.createTempSync(
      fanqie ? '.fanqie-export-' : '.epub-write-',
    );
    final name = fanqie ? (txt ? 'output.txt' : 'output.epub') : 'book.epub';
    return _pending ??= File(p.join(temp.path, name));
  }

  bool _rendering = false;

  /// The owner reserves the path before spawning, so it can always clean up
  /// even if the worker fails after writing the very last byte.
  Future<DownloadEpubResult> render(
    EpubRender job, {
    void Function(String)? onStatus,
  }) async {
    if (_rendering || _pending != null || _saved || txt) {
      throw StateError('文件已生成或正在写入');
    }
    _rendering = true;
    final events = onStatus == null ? null : ReceivePort();
    events?.listen((message) => onStatus!(message as String));
    try {
      try {
        if (fanqie) {
          await purgeFanqieExportStaging(parent);
        } else {
          await purgeEpubStaging(parent);
        }
      } on FileSystemException {
        ReviewDiagnostics.record('epub.cleanupFailed', {});
      }
      final path = _reserve().path;
      final photos = File(p.join(_temp!.path, 'review-photos.tmp'));
      if (job.images.isNotEmpty) onStatus?.call('正在整理本轮评论配图');
      // Release the original eager batch before the long worker await.
      job = await stagePhotos(
        job,
        photos,
        () => _photos = photos,
        onStatus: onStatus,
      );
      onStatus?.call('正在准备 EPUB 正文与目录');
      final (output, digest) = await _worker(this, job, events?.sendPort);
      final data = output.data;
      if (data is! FileEpub || data._file.path != path) {
        throw StateError('后台生成的 EPUB 文件不匹配');
      }
      _output = data;
      _digest = digest;
      return output;
    } on FileSystemException {
      throw const EpubWriteFailure();
    } finally {
      events?.close();
      await _removePhotos();
      _rendering = false;
    }
  }

  static Future<(DownloadEpubResult, String)> _worker(
    StagedPublication stage,
    EpubRender job,
    SendPort? progress,
  ) => Isolate.run(() {
    // This copy belongs to the worker. The caller stays locked until exit.
    stage._rendering = false;
    var chapters = 0;
    Iterable<ArchiveFile> track(Iterable<ArchiveFile> entries) sync* {
      for (final file in entries) {
        yield file;
        if (file.name.startsWith('EPUB/text/chapter-') &&
            file.name.endsWith('.xhtml')) {
          chapters++;
          final total = job.chapterCount;
          const phase = PublicationProgress.compress;
          if (total != null && total >= chapters) {
            if (phase.shouldReport(chapters, total)) {
              progress?.send(phase.message(chapters, total));
            }
          } else if (chapters == 1 || chapters % 100 == 0) {
            progress?.send('正在写入 EPUB，已压缩 $chapters 章');
          }
        }
      }
    }

    final result = job((entries) {
      final file = stage.write(progress == null ? entries : track(entries));
      progress?.send('正在核验 EPUB 内容与评论');
      if (progress != null) {
        stage._output!._report = (checked, total) {
          const phase = PublicationProgress.verify;
          if (phase.shouldReport(checked, total)) {
            progress.send(phase.message(checked, total));
          }
          if (checked == total) progress.send('正在核验目录、配图与收录数量');
        };
      }
      return file;
    });
    // The result can outlive its worker and be reopened by history.
    stage._output?._report = null;
    return (result, stage._digest!);
  }, debugName: 'maofan-epub-render');

  EpubData write(Iterable<ArchiveFile> entries) =>
      _stage((add) => writeEpubZip(entries, add, photoBuffer: PhotoBuffer()));

  void writeBytes(Uint8List bytes) => _stage((add) => add(bytes));

  FileEpub _stage(void Function(void Function(Uint8List)) produce) {
    if (_saved || _rendering || _output != null) throw StateError('文件已生成');
    try {
      final file = _reserve();
      final handle = file.openSync(mode: FileMode.write);
      var length = 0;
      try {
        final digest = publicationDigest((hash) {
          // Combine short headers and compressed chapters. Never retain the
          // writer's scratch views, which may change on the very next call.
          final block = Uint8List(64 * 1024);
          var used = 0;
          void flushBlock() {
            if (used == 0) return;
            handle.writeFromSync(block, 0, used);
            hash(block, used);
            used = 0;
          }

          produce((bytes) {
            if (bytes.length > block.length - used) flushBlock();
            if (bytes.length >= block.length) {
              handle.writeFromSync(bytes);
              hash(bytes, bytes.length);
            } else {
              block.setRange(used, used + bytes.length, bytes);
              used += bytes.length;
            }
            length += bytes.length;
          });
          flushBlock();
        });
        handle.flushSync();
        _digest = digest;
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

  Future<void> _removePhotos() async {
    final file = _photos;
    if (file == null) return;
    try {
      if (await FileSystemEntity.type(file.parent.path, followLinks: false) ==
              FileSystemEntityType.directory &&
          await FileSystemEntity.type(file.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await file.delete();
      }
      _photos = null;
    } on FileSystemException {
      ReviewDiagnostics.record('epub.cleanupFailed', {});
    }
  }

  Future<void> dispose() async {
    if (_rendering) throw StateError('EPUB 仍在生成');
    await _removePhotos();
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
