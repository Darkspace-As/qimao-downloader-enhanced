import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'file_photo.dart';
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
    final buffer = PhotoBuffer();
    final written = <String>{};
    final records = <Map<String, Object?>>[];
    void add(String scope, String key, EpubIllustration image) {
      final ref = image.storage;
      final bytes = ref?.read(buffer) ?? image.bytes;
      final digest = ref?.digest ?? _digest(bytes);
      if (written.add(digest)) {
        final file = File(p.join(root.path, digest));
        final type = FileSystemEntity.typeSync(file.path, followLinks: false);
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.file) {
          throw StateError('原图存储路径异常');
        }
        // Consume the buffer before another photo can reuse it.
        file.writeAsBytesSync(bytes, flush: true);
      }
      records.add({
        'scope': scope,
        'key': key,
        'sha': digest,
        'bytes': bytes.length,
        'alt': image.alt,
        'width': image.width,
        'height': image.height,
      });
    }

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
    final bytes = utf8.encode(jsonEncode(records));
    if (bytes.length > _maxManifest) throw StateError('原图清单超过连续任务容量');
    await File(
      p.join(root.path, 'index.json'),
    ).writeAsBytes(bytes, flush: true);
    return _digest(bytes);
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
      utf8.decode(await checked('index.json', expected, _maxManifest)),
    );
    if (records is! List ||
        records.isEmpty ||
        records.length > PreservedEpubMedia.maxReferences) {
      throw StateError('原图清单异常');
    }
    final reviews = <String, List<EpubIllustration>>{};
    final chapters = <String, List<EpubIllustration>>{};
    final cache = <String, EpubIllustration>{};
    EpubIllustration? cover;
    var total = 0;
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
      final width = record['width'] as int?, height = record['height'] as int?;
      var pixels = cache[digest];
      if (pixels == null) {
        final defer =
            size >= FilePhoto.threshold && record['scope'] == 'review';
        final path = p.join(root.path, digest);
        final bytes = defer
            ? FilePhoto.workspace(path, size, false, digest).read(buffer)
            : await checked(
                digest,
                digest,
                PreservedEpubMedia.maxAssetBytes,
                size: size,
              );
        if (!BookReviewImages.supportedBytes(bytes)) throw StateError('原图格式无效');
        pixels = cache[digest] = defer
            ? EpubIllustration.stored(
                FilePhoto.workspace(path, size, bytes.first == 137, digest),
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
    return PreservedEpubMedia.checked(reviews, chapters, cover);
  }
}
