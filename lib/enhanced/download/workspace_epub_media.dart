import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'file_photo.dart';
import 'file_digest.dart';
import 'book_review_images.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../epub3_exporter.dart';
import '../epub_zip.dart';
import 'preserved_epub_media.dart';

/// Private, immutable files inside an existing continuous task. The task
/// commits the manifest digest only after all the blobs have been flushed.
class WorkspaceEpubMedia {
  static const _maxManifest = 4 * 1024 * 1024;
  static final _hash = RegExp(r'^[a-f0-9]{64}$');
  static String _digest(List<int> bytes) => sha256.convert(bytes).toString();

  static Future<String> save(Directory task, PreservedEpubMedia media) =>
      Isolate.run(() => _save(task, media), debugName: 'maofan-save-photos');

  static Future<String> _save(Directory task, PreservedEpubMedia media) async {
    final root = Directory(p.join(task.path, 'original-media'));
    await root.create();
    if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('原图工作区不可用');
    }
    // Preserve the original loose layout for small batches. A larger batch
    // needs a single flush for all pixels and one for its immutable index.
    final packed = media.reviewCount + media.chapterCount >= 32;
    final pending = root.createTempSync('.writing-');
    final buffer = PhotoBuffer();
    final offsets = <String, int>{};
    final records = <Map<String, Object?>>[];
    final pixels = File(p.join(pending.path, 'photos.bin'));
    RandomAccessFile? sink;
    var position = 0;
    void add(String scope, String key, EpubIllustration image) {
      final ref = image.storage;
      final bytes = ref?.read(buffer) ?? image.bytes;
      final digest = ref?.digest ?? _digest(bytes);
      final offset = offsets.putIfAbsent(digest, () {
        final start = position;
        if (packed) {
          sink!.writeFromSync(bytes);
        } else {
          _publish(root, pending, digest, bytes);
        }
        position += bytes.length;
        return start;
      });
      records.add({
        'scope': scope,
        'key': key,
        'sha': digest,
        'bytes': bytes.length,
        if (packed) 'offset': offset,
        'alt': image.alt,
        'width': image.width,
        'height': image.height,
      });
    }

    try {
      if (packed) sink = pixels.openSync(mode: FileMode.writeOnly);
      try {
        if (media.cover != null) add('cover', '', media.cover!);
        for (final group in [
          ('review', media.reviews),
          ('chapter', media.chapters),
        ]) {
          for (final entry in group.$2.entries) {
            for (final image in entry.value) {
              add(group.$1, entry.key, image);
            }
          }
        }
        sink?.flushSync();
      } finally {
        sink?.closeSync();
      }
      final bytes = utf8.encode(jsonEncode(records));
      if (bytes.length > _maxManifest) throw StateError('原图清单超过连续任务容量');
      final digest = _digest(bytes);
      if (packed) {
        if (pixels.lengthSync() != position) throw StateError('原图暂存不完整');
        final target = File(p.join(root.path, 'photos-$digest.bin'));
        final type = FileSystemEntity.typeSync(target.path, followLinks: false);
        if (type == FileSystemEntityType.notFound) {
          pixels.renameSync(target.path);
        } else if (type != FileSystemEntityType.file ||
            target.lengthSync() != position ||
            fileDigestSync(target.path) != fileDigestSync(pixels.path)) {
          throw StateError('已有配图与本轮不符，保留任务与原书');
        }
      }
      // Never rewrite an index named by a previously committed task. Publish
      // the new index last so a partial pack cannot be mistaken for a snapshot.
      final first = File(p.join(root.path, 'index.json'));
      final original = FileSystemEntity.typeSync(
        first.path,
        followLinks: false,
      );
      final legacySlot =
          !packed &&
          (original == FileSystemEntityType.notFound ||
              original == FileSystemEntityType.file &&
                  first.lengthSync() == bytes.length &&
                  fileDigestSync(first.path) == digest);
      _publish(
        root,
        pending,
        legacySlot ? 'index.json' : 'index-$digest.json',
        bytes,
      );
      return digest;
    } finally {
      for (final file in [pixels, File(p.join(pending.path, 'next.tmp'))]) {
        if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
            FileSystemEntityType.file) {
          file.deleteSync();
        }
      }
      pending.deleteSync();
    }
  }

  static void _publish(
    Directory root,
    Directory pending,
    String name,
    List<int> bytes,
  ) {
    final file = File(p.join(root.path, name));
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      final temp = File(p.join(pending.path, 'next.tmp'));
      temp.writeAsBytesSync(bytes, flush: true);
      temp.renameSync(file.path);
    } else if (type != FileSystemEntityType.file ||
        file.lengthSync() != bytes.length ||
        fileDigestSync(file.path) != _digest(bytes)) {
      throw StateError('已有配图资料不一致，保留任务与原书');
    }
  }

  static Future<PreservedEpubMedia> load(Directory task, Object? expected) =>
      Isolate.run(() => _load(task, expected), debugName: 'maofan-read-photos');

  static Future<PreservedEpubMedia> _load(
    Directory task,
    Object? expected,
  ) async {
    final root = Directory(p.join(task.path, 'original-media'));
    if (expected is! String ||
        !_hash.hasMatch(expected) ||
        await FileSystemEntity.type(root.path, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw StateError('原图工作区不可用');
    }
    Future<List<int>> checked(
      String name,
      String digest,
      int max, {
      int? size,
    }) async {
      final file = File(p.join(root.path, name));
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() > max) {
        throw StateError('原图资料缺失或超限');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > max ||
          (size != null && bytes.length != size) ||
          _digest(bytes) != digest) {
        throw StateError('原图资料校验失败，保留任务与原书');
      }
      return bytes;
    }

    final buffer = PhotoBuffer();
    final records = jsonDecode(
      utf8.decode(
        await checked(
          FileSystemEntity.typeSync(
                    p.join(root.path, 'index-$expected.json'),
                    followLinks: false,
                  ) ==
                  FileSystemEntityType.notFound
              ? 'index.json'
              : 'index-$expected.json',
          expected,
          _maxManifest,
        ),
      ),
    );
    if (records is! List ||
        records.isEmpty ||
        records.length > PreservedEpubMedia.maxReferences) {
      throw StateError('原图清单异常');
    }
    final packed =
        records.first is Map && (records.first as Map).containsKey('offset');
    final pack = File(p.join(root.path, 'photos-$expected.bin'));
    final offsets = <String, int>{};
    var position = 0;
    if (packed &&
        FileSystemEntity.typeSync(pack.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw StateError('原图文件缺失，保留任务与原书');
    }
    final packSize = packed ? pack.lengthSync() : 0;
    if (packSize > PreservedEpubMedia.maxBytes) throw StateError('原图文件超限');
    final reviews = <String, List<EpubIllustration>>{};
    final chapters = <String, List<EpubIllustration>>{};
    final cache = <String, EpubIllustration>{};
    EpubIllustration? cover;
    var total = 0;
    final handle = packed ? pack.openSync() : null;
    try {
      for (final record in records) {
        final key = record['key'] as String, digest = record['sha'] as String;
        final size = record['bytes'] as int;
        if (!_hash.hasMatch(digest) ||
            size < 1 ||
            size > PreservedEpubMedia.maxAssetBytes ||
            (total += size) > PreservedEpubMedia.maxBytes) {
          throw StateError('原图清单容量或摘要无效');
        }
        final label = record['alt'] as String;
        final width = record['width'] as int?,
            height = record['height'] as int?;
        if (packed) {
          final offset = offsets.putIfAbsent(digest, () {
            final start = position;
            position += size;
            return start;
          });
          if (record['offset'] != offset || offset + size > packSize) {
            throw StateError('原图分片不完整');
          }
        }
        var pixels = cache[digest];
        // Older sessions may have thousands of loose thumbnails. Keep
        // those file-backed too, using only the checked digest as a name.
        if (pixels == null && !packed && record['scope'] == 'review') {
          final ref = FilePhoto.localReviewImage(
            File(p.join(root.path, digest)),
            buffer,
          );
          if (ref.length != size || ref.digest != digest) {
            throw StateError('原图内容与清单不符，保留任务与原书');
          }
          pixels = cache[digest] = EpubIllustration.stored(ref);
        }
        if (pixels == null) {
          final defer =
              (packed || size >= FilePhoto.threshold) &&
              record['scope'] != 'cover';
          FilePhoto ref(bool png) => packed
              ? FilePhoto.slice(
                  pack.path,
                  packSize,
                  offsets[digest]!,
                  size,
                  png,
                  digest,
                )
              : FilePhoto.workspace(
                  p.join(root.path, digest),
                  size,
                  png,
                  digest,
                );
          final bytes = handle != null
              ? ref(false).readFrom(handle, buffer)
              : defer
              ? ref(false).read(buffer)
              : await checked(
                  digest,
                  digest,
                  PreservedEpubMedia.maxAssetBytes,
                  size: size,
                );
          if (!BookReviewImages.supportedBytes(bytes)) {
            throw StateError('原图格式无效');
          }
          pixels = cache[digest] = defer
              ? EpubIllustration.stored(
                  ref(bytes.first == 137),
                  alt: label,
                  width: width,
                  height: height,
                )
              : EpubIllustration(
                  bytes: bytes,
                  alt: label,
                  width: width,
                  height: height,
                );
        }
        final image = pixels.withMetadata(label, width, height);
        if (image.byteLength != size) throw StateError('图片长度不一致');
        switch (record['scope']) {
          case 'cover' when key.isEmpty && cover == null:
            cover = image;
          case 'review' when _hash.hasMatch(key):
            (reviews[key] ??= []).add(image);
          case 'chapter' when key.isNotEmpty:
            (chapters[key] ??= []).add(image);
          default:
            throw StateError('原图归属无效');
        }
      }
    } finally {
      handle?.closeSync();
    }
    if (packed && position != packSize) throw StateError('原图文件长度不符');
    return PreservedEpubMedia.checked(reviews, chapters, cover);
  }
}
