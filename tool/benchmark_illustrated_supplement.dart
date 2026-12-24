// Offline, synthetic 4000-chapter ordinary supplement benchmark.
// Compile once using dart compile exe and run each workload in a fresh
// process. Pass --photos for 800 distinct PNGs (about 40 MiB in total).
import 'dart:io';
import 'export_download_sample.dart' show fixturePng;
import 'dart:convert';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/download/workspace_epub_media.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

import 'dart:typed_data';
import 'dart:math' show Random;
import 'package:archive/archive.dart' show getCrc32;

EpubIllustration picture(int seed) {
  final random = Random(seed);
  const w = 140, h = 124;
  List<int> u32(int x) => (ByteData(4)..setUint32(0, x)).buffer.asUint8List();
  final out = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String key, List<int> bytes) {
    final content = Uint8List.fromList([...ascii.encode(key), ...bytes]);
    out
      ..add(u32(bytes.length))
      ..add(content)
      ..add(u32(getCrc32(content)));
  }

  chunk('IHDR', [...u32(w), ...u32(h), 8, 2, 0, 0, 0]);
  final data = Uint8List((3 * w + 1) * h);
  for (var i = 0; i < data.length; i++) {
    if (i % (3 * w + 1) != 0) data[i] = random.nextInt(256);
  }
  chunk('IDAT', zlib.encode(data));
  chunk('IEND', []);
  return EpubIllustration(bytes: out.takeBytes(), alt: '测试图$seed');
}

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && (args.length != 1 || args.single != '--photos')) {
    throw ArgumentError('Expected no arguments or --photos');
  }
  final dir = await Directory.systemTemp.createTemp('maofan-supplement-');
  try {
    await runTrial(dir, args.isNotEmpty);
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<void> runTrial(Directory dir, bool heavy) async {
  final image = EpubIllustration(bytes: fixturePng(120, 80), alt: '山水');

  const n = 4000;
  final catalog = List.generate(
    n,
    (i) => BookChapter(id: 'c$i', title: '章节$i', sort: i + 1),
  );
  final chapters = {for (final ch in catalog) ch.id: '正文 ${ch.id}'};
  final book = Book(
    bookId: 'synthetic',
    title: '原创测试图书',
    author: '原创',
    intro: '',
    wordsNum: n * 6,
    tags: '',
    imgUrl: '',
    catalog: catalog,
  );
  final art = {
    for (var i = 0; i < n; i += 100) 'c$i': [image],
  };
  final bookReview = Review(
    type: ReviewType.book,
    source: 'qimao-response',
    bookId: book.bookId,
    id: 'same',
    body: '书评',
  );
  final score = Review(
    type: ReviewType.book,
    source: 'qimao-response',
    bookId: book.bookId,
    id: 'score',
    rating: 3,
  );
  final watch = Stopwatch()..start();
  List<Review> prior = [];
  PreservedEpubMedia media = PreservedEpubMedia.empty;
  for (var round = 1; round <= 2; round++) {
    final next = List.generate(
      n,
      (i) => Review(
        type: ReviewType.paragraph,
        source: 'qimao-response',
        bookId: book.bookId,
        chapterId: 'c$i',
        id: 'r$round-$i',
        body: '段评$round-$i',
        anchor: ReviewAnchor.capture([chapters['c$i']!], 0),
      ),
    );
    final b = buildDownloadEpub(
      book,
      chapters,
      options: const DownloadEpubOptions(
        paragraphReviewLimit: 2,
        bookReviewLimit: 2,
      ),
      cover: round == 1 ? image.bytes : null,
      chapterImages: round == 1 ? art : const {},
      reviews: DownloadReviewData(
        bookComplete: true,
        paragraphComplete: true,
        reviews: [score, bookReview, ...next, next.last],
        images: {
          if (round == 1) bookReview: [image],
          for (var i = 0; i < n; i += 10)
            next[i]: [heavy ? picture(n * round + i) : image],
        },
      ),
      preservedReviews: prior,
      preservedMedia: media,
    );
    final recovered = EpubReviewRecovery.read(b.bytes, book);
    EpubReviewRecovery.verifyPreserved(recovered, prior, media: media);
    if (recovered.rows.length != 2 + n * round ||
        recovered.media.chapterCount != 40 ||
        recovered.media.cover == null ||
        b.warnings.isNotEmpty ||
        b.bookImageCount != 1 ||
        b.paragraphImageCount != 400 * round ||
        b.bookRatingOnlyCount != 1 ||
        b.paragraphChapterCount != n) {
      throw StateError('Invalid merge');
    }
    prior = recovered.rows;
    final hash = await WorkspaceEpubMedia.save(dir, recovered.media);
    media = await WorkspaceEpubMedia.load(dir, hash);
    recovered.media.verifyIn(media);
    final path = '${dir.path}/round$round.epub';
    File(path).writeAsBytesSync(b.bytes);
    stdout.writeln(
      jsonEncode({
        'round': round,
        'distinctPhotos': heavy,
        'chapters': n,
        'rows': prior.length,
        'reviewImages': media.reviewCount,
        'bodyImages': media.chapterCount,
        'elapsedMs': watch.elapsedMilliseconds,
        'peakRssBytes': ProcessInfo.maxRss,
        'epubBytes': b.bytes.length,
      }),
    );
  }
}
