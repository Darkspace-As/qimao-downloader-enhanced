// Offline, synthetic 4000-chapter ordinary supplement benchmark.
// Compile once using dart compile exe and run each workload in a fresh
// process. Use --body for a long ordinary export without reviews.
// Pass --photos for 800 distinct PNGs (about 40 MiB in total).
// To separate fixture generation from export RSS, first --make-photos DIR,
// then run --read-photos DIR in a fresh process.
import 'dart:io';
import 'package:swiftcat_downloader/enhanced/download/staged_epub.dart';
import 'export_download_sample.dart' show fixturePng;
import 'dart:convert';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/download/workspace_epub_media.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

import 'dart:typed_data';
import 'package:swiftcat_downloader/enhanced/download/file_photo.dart';
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';
import 'dart:math' show Random;
import 'package:archive/archive.dart' show getCrc32;

EpubIllustration picture(int seed) {
  final random = Random(seed);
  const w = 140, h = 124;
  List<int> u32(int x) => (ByteData(4)..setUint32(0, x)).buffer.asUint8List();
  final out = BytesBuilder(copy: false)..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String key, List<int> bytes) {
    // Do not expand a compressed PNG into a list of machine words.
    final content = Uint8List(bytes.length + 4)
      ..setRange(0, 4, ascii.encode(key))
      ..setRange(4, bytes.length + 4, bytes);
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
  if (args.length == 2 && args.first == '--make-photos') {
    final dir = Directory(args.last);
    if (await dir.exists()) throw StateError('Choose a new fixture directory');
    await dir.create();
    for (var seed = 4000; seed < 12000; seed += 10) {
      final file = File('${dir.path}/$seed.png');
      await file.create(exclusive: true);
      await file.writeAsBytes(picture(seed).bytes);
    }
    return;
  }
  final stream = args.length == 2 && args.first == '--stream-photos';
  final fixtures = args.length == 2 && (args.first == '--read-photos' || stream)
      ? Directory(args.last)
      : null;
  if (fixtures == null &&
      args.isNotEmpty &&
      (args.length != 1 ||
          !const ['--photos', '--body'].contains(args.single))) {
    throw ArgumentError(
      'Expected --photos, --body, --make-photos DIR, --stream-photos DIR or --read-photos DIR',
    );
  }
  final dir = await Directory.systemTemp.createTemp('maofan-supplement-');
  try {
    await runTrial(
      dir,
      fixtures != null || args.contains('--photos'),
      args.contains('--body'),
      fixtures: fixtures,
      stream: stream,
    );
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<void> runTrial(
  Directory dir,
  bool heavy,
  bool body, {
  Directory? fixtures,
  bool stream = false,
}) async {
  final buffer = stream ? PhotoBuffer() : null;
  EpubIllustration photo(int seed) {
    if (fixtures == null) return picture(seed);
    final file = File('${fixtures.path}/$seed.png');
    if (file.lengthSync() > 65536) throw StateError('Unexpected fixture size');
    if (buffer != null) {
      return EpubIllustration.stored(
        FilePhoto.localReviewImage(file, buffer), alt: '测试图$seed');
    }
    return EpubIllustration(bytes: file.readAsBytesSync(), alt: '测试图$seed');
  }

  final image = EpubIllustration(bytes: fixturePng(120, 80), alt: '山水');

  const n = 4000;
  final catalog = List.generate(
    n,
    (i) => BookChapter(id: 'c$i', title: '章节$i', sort: i + 1),
  );
  final chapters = {
    for (final ch in catalog)
      ch.id: body
          ? List.generate(
              64,
              (i) => '正文 ${ch.id} 第$i段。山坡的树叶被风轻轻吹动，河对岸有一束微光。',
            ).join('\n')
          : '正文 ${ch.id}',
  };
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
  final phaseMs = <String, int>{};
  var previous = 0;
  void mark(String phase) {
    final now = watch.elapsedMilliseconds;
    phaseMs[phase] = now - previous;
    previous = now;
  }
  if (body) {
    final stage = StagedPublication(dir);
    try {
      final result = await stage.render(
        downloadRender(
          book,
          chapters,
          options: const DownloadEpubOptions(
            bookReviews: false,
            paragraphReviews: false,
          ),
          cover: image.bytes,
          chapterImages: art,
        ),
      );
      mark('render');
      if (result.warnings.isNotEmpty) throw StateError('Invalid book');
      await stage.commit('${dir.path}/body.epub');
      mark('commit');
      stdout.writeln(
        jsonEncode({
          'chapters': n,
          'bodyBytes': chapters.values.fold<int>(
            0,
            (sum, text) => sum + utf8.encode(text).length,
          ),
          'elapsedMs': watch.elapsedMilliseconds,
          'phaseMs': phaseMs,
          'peakRssBytes': ProcessInfo.maxRss,
          'epubBytes': result.length,
        }),
      );
    } finally {
      await stage.dispose();
    }
    return;
  }
  List<Review> prior = [];
  PreservedEpubMedia media = PreservedEpubMedia.empty;
  for (var round = 1; round <= 2; round++) {
    previous = watch.elapsedMilliseconds;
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
    final stage = StagedPublication(dir);
    try {
      final b = await stage.render(
        downloadRender(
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
                next[i]: [heavy ? photo(n * round + i) : image],
            },
          ),
          preservedReviews: prior,
          preservedMedia: media,
        ),
      );
      mark('render');
      final path = '${dir.path}/round$round.epub';
      final digest = await stage.commit(path);
      mark('commit');
      final recovered = await FileEpub.verified(
        File(path),
        digest,
        (data) => EpubReviewRecovery.readData(data, book),
        background: true,
      );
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
      mark('readBack');
      final hash = await WorkspaceEpubMedia.save(dir, recovered.media);
      mark('pack');
      media = await WorkspaceEpubMedia.load(dir, hash);
      recovered.media.verifyIn(media);
      mark('reload');
      stdout.writeln(
        jsonEncode({
          'round': round,
          'distinctPhotos': heavy,
          'prebuiltPhotos': fixtures != null,
          'streamPhotos': stream,
          'chapters': n,
          'rows': prior.length,
          'reviewImages': media.reviewCount,
          'bodyImages': media.chapterCount,
          'elapsedMs': watch.elapsedMilliseconds,
          'phaseMs': phaseMs,
          'peakRssBytes': ProcessInfo.maxRss,
          'epubBytes': b.length,
        }),
      );
    } finally {
      await stage.dispose();
    }
  }
}
