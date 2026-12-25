import 'dart:io';
import 'dart:typed_data';
import 'publication_digest.dart' show photoDigest;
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
  // Metadata variants share exactly the same immutable buffer. Group by
  // identity, never by labels, paths, or an unverified content digest.
  final candidates = Map<List<int>, EpubIllustration?>.identity();
  // A batch of small distinct thumbnails can be as large as a few photos.
  // Keep tiny batches in memory to avoid a disk transaction per icon.
  final small = Set<List<int>>.identity();
  var smallBytes = 0;
  var total = 0;
  for (final group in input.images.values) {
    for (final image in group) {
      final size = image.byteLength;
      if (image.storage != null ||
          size > BookReviewImages.maxImageBytes ||
          candidates.containsKey(image.bytes) ||
          !BookReviewImages.supportedBytes(image.bytes)) {
        continue;
      }
      if (size < FilePhoto.threshold) {
        if (small.length < 10000 && small.add(image.bytes)) smallBytes += size;
        continue;
      }
      if (total + size > 50 * 1024 * 1024) continue;
      total += size;
      candidates[image.bytes] = null;
    }
  }
  if (smallBytes >= 1024 * 1024) {
    for (final bytes in small) {
      if (total + bytes.length > 50 * 1024 * 1024) continue;
      total += bytes.length;
      candidates[bytes] = null;
    }
  }
  if (total == 0) return input;
  await file.create(exclusive: true);
  onCreated();
  final out = await file.open(mode: FileMode.writeOnly);
  try {
    var offset = 0, count = 0;
    for (final bytes in candidates.keys) {
      final String digest;
      // Only hash a single bounded slice on the UI isolate. Keep yielding
      // every 64 KiB for larger images, even on platforms with native SHA.
      if (bytes is Uint8List && bytes.length <= 65536) {
        digest = photoDigest(bytes);
        await out.writeFrom(bytes);
      } else {
        final sink = DigestSink();
        final hash = sha256.startChunkedConversion(sink);
        for (var start = 0; start < bytes.length; start += 65536) {
          final end = (start + 65536).clamp(0, bytes.length);
          hash.addSlice(bytes, start, end, false);
          await out.writeFrom(bytes, start, end);
        }
        hash.close();
        digest = sink.value.toString();
      }
      final ref = FilePhoto.slice(
        file.path,
        total,
        offset,
        bytes.length,
        bytes.first == 137,
        digest,
      );
      candidates[bytes] = EpubIllustration.stored(ref);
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
  final staged = Map<EpubIllustration, EpubIllustration>.identity();
  EpubIllustration resolve(EpubIllustration image) {
    if (image.storage != null) return image;
    final pixels = candidates[image.bytes];
    if (pixels == null) return image;
    return staged.putIfAbsent(
      image,
      () => pixels.withMetadata(image.alt, image.width, image.height),
    );
  }

  return input.withImages(<Review, List<EpubIllustration>>{
    for (final e in input.images.entries)
      e.key: [for (final image in e.value) resolve(image)],
  });
}
