import 'dart:io';
import 'package:crypto/crypto.dart';

import '../epub3_exporter.dart';
import '../reviews/review.dart';
import 'book_review_images.dart';
import 'download_epub.dart';
import 'file_digest.dart';
import 'file_photo.dart';
import 'publication_progress.dart';

/// Keep the background job small even when the caller owns a large batch.
/// Write new pixels once per object, never the already file-backed old photos.
/// Each async write yields before hashing the next slice on the owner isolate.
Future<EpubRender> stagePhotos(
  EpubRender input,
  File file,
  void Function() onCreated, {
  void Function(String)? onStatus,
}) async {
  final candidates = <EpubIllustration, EpubIllustration?>{};
  // A batch of small distinct thumbnails can be as large as a few photos.
  // Keep tiny batches in memory to avoid a disk transaction per icon.
  final small = <EpubIllustration>{};
  var smallBytes = 0;
  var total = 0;
  for (final group in input.images.values) {
    for (final image in group) {
      final size = image.byteLength;
      if (image.storage != null ||
          size > BookReviewImages.maxImageBytes ||
          candidates.containsKey(image) ||
          !BookReviewImages.supportedBytes(image.bytes)) {
        continue;
      }
      if (size < FilePhoto.threshold) {
        if (small.length < 10000 && small.add(image)) smallBytes += size;
        continue;
      }
      if (total + size > 50 * 1024 * 1024) continue;
      total += size;
      candidates[image] = null;
    }
  }
  if (smallBytes >= 1024 * 1024) {
    for (final image in small) {
      if (total + image.byteLength > 50 * 1024 * 1024) continue;
      total += image.byteLength;
      candidates[image] = null;
    }
  }
  if (total == 0) return input;
  await file.create(exclusive: true);
  onCreated();
  final out = await file.open(mode: FileMode.writeOnly);
  try {
    var offset = 0, count = 0;
    for (final image in candidates.keys) {
      final bytes = image.bytes;
      final sink = DigestSink();
      final hash = sha256.startChunkedConversion(sink);
      for (var start = 0; start < bytes.length; start += 65536) {
        final end = (start + 65536).clamp(0, bytes.length);
        hash.addSlice(bytes, start, end, false);
        await out.writeFrom(bytes, start, end);
      }
      hash.close();
      final ref = FilePhoto.slice(
        file.path,
        total,
        offset,
        bytes.length,
        bytes.first == 137,
        sink.value.toString(),
      );
      candidates[image] = EpubIllustration.stored(
        ref,
        alt: image.alt,
        width: image.width,
        height: image.height,
      );
      offset += bytes.length;
      count++;
      const phase = PublicationProgress.stage;
      if (phase.shouldReport(count, candidates.length)) {
        onStatus?.call(phase.message(count, candidates.length));
      }
    }
    if (offset != total || await out.length() != total) {
      throw StateError('临时配图写入不完整');
    }
  } finally {
    await out.close();
  }
  return input.withImages(<Review, List<EpubIllustration>>{
    for (final e in input.images.entries)
      e.key: [for (final image in e.value) candidates[image] ?? image],
  });
}
