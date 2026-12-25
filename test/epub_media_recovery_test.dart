import 'package:xml/xml.dart';
import 'dart:convert';
import 'package:swiftcat_downloader/enhanced/download/review_epub_audit.dart';
import 'package:swiftcat_downloader/enhanced/download/preserved_epub_media.dart';
import 'dart:io';
import 'package:swiftcat_downloader/enhanced/download/staged_photos.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_novel_bundle.dart';
import 'dart:isolate';
import 'package:swiftcat_downloader/enhanced/download/publication_cleanup.dart';
import 'dart:typed_data';
import '../tool/benchmark_illustrated_supplement.dart' show picture;
import 'package:swiftcat_downloader/enhanced/download/file_photo.dart';
import 'package:swiftcat_downloader/enhanced/download/file_digest.dart';
import 'package:swiftcat_downloader/enhanced/download/workspace_epub_media.dart';
import 'package:swiftcat_downloader/enhanced/download/staged_epub.dart';
import 'package:swiftcat_downloader/enhanced/epub_zip.dart';
import 'package:crypto/crypto.dart';
import 'package:swiftcat_downloader/enhanced/download/download_history_native.dart';
import 'package:swiftcat_downloader/enhanced/download/continuous_review_workspace_native.dart';
import 'package:swiftcat_downloader/core/api_client.dart';
import 'package:swiftcat_downloader/core/book_downloader.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_source_snapshot.dart';
import 'package:swiftcat_downloader/enhanced/download/review_checkpoint.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/epub_review_recovery.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/models/book.dart';
import '../tool/export_download_sample.dart' show fixturePng;

final book = Book(
  bookId: 'test',
  title: '原创测试',
  author: '测试作者',
  intro: '',
  wordsNum: 16,
  tags: '',
  imgUrl: '',
  catalog: [
    for (final id in ['one', 'two'])
      BookChapter(id: id, title: id, sort: id == 'one' ? 1 : 2),
  ],
);
const text = {'one': '正文', 'two': '开头\n相同段落\n结尾'};
final art = EpubIllustration(
  bytes: fixturePng(18, 12),
  alt: '河岸 & 山坡',
  width: 18,
  height: 12,
);
final a = EpubIllustration(bytes: fixturePng(8, 9));
final b = EpubIllustration(bytes: fixturePng(9, 8));
final cover = fixturePng(13, 17);

Review row(String source, String id, {String? chapter, String? body}) => Review(
  source: source,
  id: id,
  bookId: book.bookId,
  chapterId: chapter,
  body: body ?? '原创内容 $id',
  type: chapter == null ? ReviewType.book : ReviewType.paragraph,
  anchor: chapter == null
      ? null
      : ReviewAnchor.capture(
          text[chapter]!.split('\n'),
          chapter == 'one' ? 0 : 1,
        ),
);
DownloadEpubResult initial(String source) {
  final story = row(source, 'same'), note = row(source, 'same', chapter: 'two');
  final vote = Review(
    type: ReviewType.book,
    source: source,
    bookId: book.bookId,
    id: 'score',
    rating: 2,
  );
  return buildDownloadEpub(
    book,
    text,
    options: const DownloadEpubOptions(),
    cover: cover,
    chapterImages: {
      'one': [b],
      'two': [art],
    },
    reviews: DownloadReviewData(
      bookComplete: true,
      paragraphComplete: true,
      reviews: [story, vote, note],
      images: {
        story: [a, b],
        note: [b, a],
      },
    ),
  );
}

List<int> change(List<int> bytes, String path, String before, String after) {
  final result = Archive();
  for (final entry in ZipDecoder().decodeBytes(bytes).files) {
    if (entry.name != path) {
      result.addFile(entry);
      continue;
    }
    final original = utf8.decode(entry.content);
    expect(original, contains(before));
    result.addFile(
      ArchiveFile.string(path, original.replaceFirst(before, after)),
    );
  }
  return ZipEncoder().encode(result);
}

DownloadEpubResult _background(EpubWriter writer, ReviewPhotos photos) {
  if (Isolate.current.debugName != 'maofan-epub-render') {
    throw StateError('render ran on the caller');
  }
  return buildDownloadEpub(
    book,
    text,
    options: const DownloadEpubOptions(
      bookReviews: false,
      paragraphReviews: false,
    ),
    writer: writer,
  );
}

DownloadEpubResult _interrupted(EpubWriter writer, ReviewPhotos photos) {
  _background(writer, photos);
  throw StateError('interrupted after ZIP');
}

void main() {
  test('photos with increasing byte lengths share bounded scratch space', () {
    final buffer = PhotoBuffer();
    final first = buffer.take(16400);
    expect(first.length, 16400);
    first[0] = 33;
    for (var n = 16401; n <= 65536; n += 31) {
      final next = buffer.take(n);
      expect(next.length, n);
      expect(next[0], 33);
      expect(next.buffer.lengthInBytes, lessThanOrEqualTo(n + 65535));
    }
    expect(buffer.take(65537).length, 65537);
  });

  test(
    'many photos in one document release archive data after each verified owner',
    () {
      final rows = [for (var i = 1; i <= 40; i++) row('fanqie', 'r$i')];
      final pictures = {
        for (var i = 0; i < rows.length; i++) rows[i]: [picture(i)],
      };
      final result = buildDownloadEpub(
        book,
        text,
        options: const DownloadEpubOptions(
          bookReviewLimit: 40,
          paragraphReviews: false,
          cover: false,
        ),
        reviews: DownloadReviewData(
          bookComplete: true,
          reviews: rows,
          images: pictures,
        ),
      );
      expect(result.bookImageCount, 40);
      final archive = ZipDecoder().decodeBytes(result.bytes);
      final files = {for (final f in archive.files) f.name: f};
      final reader = EpubMediaReader(files, data: result.data);
      int count = 0;
      final audit = ReviewEpubAudit.inspectArchive(
        archive,
        releaseContents: true,
        onRecovery: (file, doc, manifest, checks) {
          if (file.name != 'EPUB/reviews.xhtml') return;
          for (final article in doc.findAllElements('article')) {
            final r = checks.record(article)!;
            reader.article(article, r, manifest, checks);
            final src = article
                .findAllElements('img')
                .single
                .getAttribute('src')!;
            final resource = files['EPUB/$src']!;
            expect(resource.rawContent, isNull);
            expect(resource.content, isEmpty);
            count++;
          }
        },
      );
      expect(count, 40);
      expect(audit.warnings, isEmpty);
      expect(audit.bookImageRows, 40);
      expect(EpubReviewRecovery.read(result.bytes, book).media.reviewCount, 40);
    },
  );
  test(
    'chapter illustrations are borrowed one at a time and rechecked after restart',
    () async {
      final task = await Directory.systemTemp.createTemp('chapter-slices-');
      addTearDown(() => task.delete(recursive: true));
      final images = [for (var i = 0; i < 33; i++) picture(200 + i)];
      final stage = StagedPublication(task);
      addTearDown(stage.dispose);
      final file = File('${task.path}/original.epub');
      const opts = DownloadEpubOptions(
        bookReviews: false,
        paragraphReviews: false,
      );
      await stage.render(
        downloadRender(
          book,
          text,
          options: opts,
          chapterImages: {'two': images},
        ),
      );
      final digest = await stage.commit(file.path);
      final recovered = await FileEpub.verified(
        file,
        digest,
        (data) => EpubReviewRecovery.readData(data, book),
        background: true,
      );
      expect(
        recovered.media.chapters['two']!.map((image) => image.storage),
        everyElement(isA<FilePhoto>()),
      );
      final snapshot = await WorkspaceEpubMedia.save(task, recovered.media);
      final media = await WorkspaceEpubMedia.load(task, snapshot);
      recovered.media.verifyIn(media);
      final chapter = media.chapters['two']!;
      expect(
        chapter.map((image) => image.storage),
        everyElement(isA<FilePhoto>()),
      );
      final next = buildDownloadEpub(
        book,
        text,
        options: opts,
        preservedMedia: media,
      );
      final restored = EpubReviewRecovery.read(next.bytes, book);
      for (var i = 0; i < images.length; i++) {
        expect(restored.media.chapters['two']![i].bytes, images[i].bytes);
      }
      final ref = chapter.last.storage! as FilePhoto;
      final pack = File(ref.path);
      final data = await pack.readAsBytes();
      data.last ^= 1;
      await pack.writeAsBytes(data);
      expect(
        () =>
            buildDownloadEpub(book, text, options: opts, preservedMedia: media),
        throwsA(isA<EpubPhotoChanged>()),
      );
      expect(fileDigestSync(file.path), digest);
    },
  );

  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source restores a packed snapshot across two illustrated appends',
      () async {
        final task = await Directory.systemTemp.createTemp('both-sources-');
        addTearDown(() => task.delete(recursive: true));
        var prior = EpubReviewRecovery.read(initial(source).bytes, book);
        String? first;
        for (var i = 0; i < 2; i++) {
          final extra = [
            for (var j = 0; j < 16; j++) row(source, 'new-$i-$j'),
            for (var j = 0; j < 2; j++)
              row(source, 'new-$i-$j', chapter: 'one'),
          ];
          final photos = {
            for (final (j, r) in extra.indexed)
              r: [
                for (var k = 0; k < 2; k++)
                  EpubIllustration(
                    bytes: fixturePng(30 + i * 36 + 2 * j + k, 9),
                    alt: '图 $i-$j-$k',
                  ),
              ],
          };
          final media = first == null
              ? prior.media
              : await WorkspaceEpubMedia.load(task, first);
          prior.media.verifyIn(media);
          final stage = StagedPublication(task, fanqie: source == 'fanqie');
          final file = File('${task.path}/$i.epub');
          try {
            final result = await stage.render(
              downloadRender(
                book,
                text,
                options: const DownloadEpubOptions(
                  bookReviewLimit: 34,
                  paragraphReviewLimit: 4,
                ),
                preservedReviews: prior.rows,
                preservedMedia: media,
                reviews: DownloadReviewData(
                  reviews: [...extra, ...prior.rows, extra.first],
                  images: photos,
                  bookComplete: true,
                  paragraphComplete: true,
                ),
              ),
            );
            expect(result.warnings, isEmpty);
            expect(result.bookRatingOnlyCount, 1);
            expect(result.bookTextCount, 1 + 16 * (i + 1));
            expect(result.bookImageCount, 2 + 32 * (i + 1));
            expect(result.paragraphImageCount, 2 + 4 * (i + 1));
            final digest = await stage.commit(file.path);
            final recovered = await FileEpub.verified(
              file,
              digest,
              (data) => EpubReviewRecovery.readData(data, book),
              background: true,
            );
            EpubReviewRecovery.verifyPreserved(recovered, [
              ...prior.rows,
              ...extra,
            ], media: media);
            expect(recovered.audit.paragraphRows, 1 + 2 * (i + 1));
            expect(recovered.media.reviewCount, 4 + 36 * (i + 1));
            expect(recovered.media.chapterCount, 2);
            expect(recovered.media.cover!.bytes, cover);
            final restored = recovered.media.bind(
              [...prior.rows, ...extra],
              {'one', 'two'},
            );
            for (final e in photos.entries) {
              final actual = restored[e.key]!;
              expect(actual.map((v) => v.alt), e.value.map((v) => v.alt));
              for (var k = 0; k < 2; k++) {
                expect(actual[k].bytes, e.value[k].bytes);
              }
            }
            final saved = await WorkspaceEpubMedia.save(task, recovered.media);
            recovered.media.verifyIn(
              await WorkspaceEpubMedia.load(task, saved),
            );
            if (first != null) {
              prior.media.verifyIn(await WorkspaceEpubMedia.load(task, first));
            }
            first = saved;
            prior = recovered;
          } finally {
            await stage.dispose();
          }
        }
      },
    );
  }

  test(
    'small photos stage together when their distinct total exceeds 1 MiB',
    () async {
      final dir = await Directory.systemTemp.createTemp('small-photos-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/photos.tmp');
      final groups = {
        for (var i = 0; i < 10; i++)
          row('fanqie', 'row-$i'): [
            for (var j = 0; j < 10; j++)
              EpubIllustration(bytes: [...a.bytes, ...Uint8List(11000), i, j]),
          ],
      };
      final job = EpubRender(groups, _background);
      final prepared = await stagePhotos(job, file, () {});
      final saved = prepared.images.values.expand((list) => list);
      expect(saved.length, 100);
      expect(saved.map((e) => e.storage), everyElement(isA<FilePhoto>()));
      expect(saved.last.bytes, groups.values.last.last.bytes);
      expect(await file.length(), saved.first.byteLength * 100);
    },
  );

  for (final source in ['qimao-response', 'fanqie']) {
    test('$source refuses a different valid PNG at the original path', () {
      final base = initial(source);
      final altered = Archive();
      var changed = 0;
      for (final entry in ZipDecoder().decodeBytes(base.bytes).files) {
        if (entry.name.startsWith('EPUB/images/review-') && changed == 0) {
          altered.add(ArchiveFile.bytes(entry.name, cover));
          changed++;
        } else {
          altered.add(entry);
        }
      }
      expect(changed, 1);
      expect(
        () => EpubReviewRecovery.read(encodeEpubZip(altered), book),
        throwsStateError,
      );
    });
  }

  test(
    'metadata variants share one staged slice and disabling new photos skips staging',
    () async {
      final root = await Directory.systemTemp.createTemp('photo-variants-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/incoming.tmp');
      final first = picture(101);
      final note = row('qimao-response', 'one');
      EpubRender render(bool enabled) => downloadRender(
        book,
        text,
        options: DownloadEpubOptions(commentImages: enabled),
        reviews: DownloadReviewData(
          reviews: [note],
          images: {
            note: [first, first.withMetadata('另一处', 123, 456)],
          },
        ),
      );
      final disabled = render(false);
      expect(disabled.images, isEmpty);
      await stagePhotos(disabled, file, () => fail('unexpected write'));
      final prepared = await stagePhotos(render(true), file, () {});
      final images = prepared.images[note]!;
      expect(await file.length(), first.byteLength);
      expect(images.last.storage, same(images.first.storage));
      expect(images.last.alt, '另一处');
      expect(images.last.height, 456);
      expect(images.last.bytes, first.bytes);
    },
  );

  test(
    'new photos stage once, verify every slice and never overwrite an existing file',
    () async {
      final root = await Directory.systemTemp.createTemp('photo-stage-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/incoming.tmp');
      final first = picture(101), second = picture(102);
      final note = row('qimao-response', 'one');
      final job = downloadRender(
        book,
        text,
        options: const DownloadEpubOptions(paragraphReviews: false),
        reviews: DownloadReviewData(
          bookComplete: true,
          reviews: [note],
          images: {
            note: [first, second, first],
          },
        ),
      );
      var created = 0;
      final prepared = await stagePhotos(job, file, () => created++);
      expect(created, 1);
      expect(await file.length(), first.byteLength + second.byteLength);
      final group = prepared.images[note]!;
      expect(group[0].storage, isA<FilePhoto>());
      expect(group.first, same(group.last));
      final memory = prepared(memoryEpub);
      final recovered = EpubReviewRecovery.read(memory.bytes, book);
      expect(
        recovered.media.reviews.values.single.map(
          (e) => sha256.convert(e.bytes).toString(),
        ),
        [first, second, first].map((e) => sha256.convert(e.bytes).toString()),
      );
      await expectLater(
        stagePhotos(job, file, () => created++),
        throwsA(isA<FileSystemException>()),
      );
      expect(created, 1);
      final bytes = await file.readAsBytes();
      bytes.last ^= 1;
      await file.writeAsBytes(bytes);
      expect(group.first.bytes, first.bytes);
      expect(() => prepared(memoryEpub), throwsA(isA<EpubPhotoChanged>()));
    },
  );

  test(
    'Fanqie background export rebinds new photos and drops the temporary input before commit',
    () async {
      final root = await Directory.systemTemp.createTemp('fanqie-stage-');
      addTearDown(() => root.delete(recursive: true));
      final photo = picture(16);
      FanqieNovelBundle input(int grade) => FanqieNovelBundle.parse(
        jsonEncode({
          'version': 1,
          'source': 'fanqie',
          'bookId': '123',
          'title': '离线',
          'author': '测试',
          'chapters': [
            {'id': '1', 'title': '第一章', 'content': '原创正文'},
          ],
          'reviews': [
            {
              'type': 'book',
              'id': 'story',
              'bookId': '123',
              'source': 'fanqie',
              'body': '文字书评',
            },
            {
              'type': 'book',
              'id': 'vote',
              'bookId': '123',
              'source': 'fanqie',
              'rating': grade,
            },
          ],
          'reviewImages': [
            {
              'reviewId': 'story',
              'images': [base64Encode(photo.bytes)],
            },
          ],
        }),
      );
      expect(() => input(4), throwsFormatException);
      final bundle = input(3);
      final stage = StagedPublication(root, fanqie: true);
      try {
        final events = <String>[];
        final output = await stage.render(
          bundle.renderEpub(const DownloadEpubOptions(), 1, 1),
          onStatus: events.add,
        );
        expect(
          events,
          containsAllInOrder([
            '正在整理配图，已暂存 1/1 张',
            '正在写入 EPUB，已压缩 1/1 章',
            '正在核验 EPUB 内容与评论',
            '正在核验 EPUB，已检查 1/1 章',
            '正在核验目录、配图与收录数量',
          ]),
        );
        expect(output.bookRatingOnlyCount, 1);
        expect(output.bookReviewCount, 2);
        expect(output.bookImageCount, 1);
        expect(
          await root.list(recursive: true).any((f) => f.path.endsWith('.tmp')),
          isFalse,
        );
        final old = EpubReviewRecovery.read(output.bytes, bundle.book);
        expect(old.media.reviews.values.single.single.bytes, photo.bytes);
      } finally {
        await stage.dispose();
      }
    },
  );

  test(
    'background rendering isolates progress listeners, rejects concurrent writes and cleans up an interrupted ZIP',
    () async {
      final root = await Directory.systemTemp.createTemp('render-');
      addTearDown(() => root.delete(recursive: true));
      final port = ReceivePort();
      addTearDown(port.close);
      final messages = <String>[];
      final stage = StagedPublication(root);
      final result = stage.render(
        const EpubRender({}, _background),
        onStatus: (status) {
          // A ReceivePort cannot be sent to a worker.
          port.sendPort.send(status);
          messages.add(status);
        },
      );
      expect(() => stage.writeBytes(Uint8List(1)), throwsStateError);
      await expectLater(
        stage.render(const EpubRender({}, _background)),
        throwsStateError,
      );
      final rendered = await result;
      expect(messages, contains('正在写入 EPUB，已压缩 1 章'));
      expect(messages.last, contains('核验'));
      expect(
        messages,
        containsAllInOrder([
          '正在核验 EPUB，已检查 1/2 章',
          '正在核验 EPUB，已检查 2/2 章',
          '正在核验目录、配图与收录数量',
        ]),
      );
      expect(rendered.data.onChapterChecked, isNull);
      final path = '${root.path}/published.epub';
      await stage.commit(path);
      await stage.dispose();
      expect(rendered.bytes, await File(path).readAsBytes());
      for (final isFanqie in [true, false]) {
        final failed = StagedPublication(root, fanqie: isFanqie);
        await expectLater(
          failed.render(
            EpubRender({
              row('fanqie', 'retry'): [picture(9)],
            }, _interrupted),
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'interrupted after ZIP',
            ),
          ),
        );
        await expectLater(
          failed.commit('${root.path}/unexpected.epub'),
          throwsStateError,
        );
        await failed.dispose();
      }
      expect(
        await FileSystemEntity.identical((await root.list().single).path, path),
        isTrue,
      );
    },
  );

  test(
    'ordinary cleanup preserves active exports, recovery tasks and unrelated files',
    () async {
      final root = await Directory.systemTemp.createTemp('purge-');
      addTearDown(() => root.delete(recursive: true));
      final tmp = await root.createTemp('.epub-write-');
      await File('${tmp.path}/book.epub').writeAsString('pending');
      await File('${tmp.path}/review-photos.tmp').writeAsString('aborted');
      final mixed = await root.createTemp('.epub-write-');
      final user = await File('${mixed.path}/book.epub').writeAsString('user');
      await File('${mixed.path}/keep').writeAsString('');
      final task = await root.createTemp('.rc17-merge-');
      await File('${task.path}/book.epub').writeAsString('recoverable');
      expect(await purgeEpubStaging(root), 0);
      expect(
        await purgeEpubStaging(
          root,
          now: DateTime.now().add(const Duration(hours: 25)),
        ),
        1,
      );
      expect(await tmp.exists(), isFalse);
      expect(await user.readAsString(), 'user');
      expect(await task.exists(), isTrue);
    },
  );

  test(
    'bounded file hash handles empty, partial and repeated buffers',
    () async {
      final root = await Directory.systemTemp.createTemp('hash-check-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/hash');
      for (final size in [0, 1, 65535, 65536, 65537, 327817]) {
        final bytes = Uint8List.fromList(
          List.generate(size, (i) => (i * 37 + i ~/ 65536) % 251),
        );
        await file.writeAsBytes(bytes);
        expect(await fileDigest(file.path), sha256.convert(bytes).toString());
      }
    },
  );
  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source lazy ZIP and workspace photos reject equal-length substitution',
      () async {
        final root = await Directory.systemTemp.createTemp('lazy-photos-');
        addTearDown(() => root.delete(recursive: true));
        final story = row(source, 'one'),
            note = row(source, 'two', chapter: 'one');
        final images = [picture(1), picture(2), picture(3)];
        final result = buildDownloadEpub(
          book,
          text,
          options: const DownloadEpubOptions(),
          reviews: DownloadReviewData(
            reviews: [story, note],
            images: {
              story: images.take(2).toList(),
              note: [images.last],
            },
            paragraphComplete: true,
            bookComplete: true,
          ),
        );
        final file = await File(
          '${root.path}/source.epub',
        ).writeAsBytes(result.bytes);
        final old = await FileEpub.verified(
          file,
          await fileDigest(file.path),
          (data) => EpubReviewRecovery.readData(data, book),
        );
        final assets = old.media.reviews.values
            .expand((group) => group)
            .toList();
        expect(assets, hasLength(3));
        expect(assets.every((image) => image.storage is FilePhoto), isTrue);
        final ref = assets.first.storage! as FilePhoto;
        expect(sha256.convert(assets.first.bytes).toString(), ref.digest);
        final manifest = await WorkspaceEpubMedia.save(root, old.media);
        final reloaded = await WorkspaceEpubMedia.load(root, manifest);
        final stored = reloaded.reviews.values.first.first;
        expect(stored.storage, isA<FilePhoto>());
        final stage = StagedPublication(root);
        final job = downloadRender(
          book,
          text,
          options: const DownloadEpubOptions(
            bookReviews: false,
            paragraphReviews: false,
          ),
          modified: DateTime.utc(2026, 1, 1),
          preservedReviews: old.rows,
          preservedMedia: reloaded,
          verifyRecovery: true,
        );
        final compact = await stage.render(job);
        final memory = job(memoryEpub);
        expect(compact.bytes, memory.bytes);
        final reread = EpubReviewRecovery.read(compact.bytes, book);
        expect(
          reread.media.reviews.values
              .expand((e) => e)
              .map((e) => sha256.convert(e.bytes).toString()),
          unorderedEquals(
            images.map((e) => sha256.convert(e.bytes).toString()),
          ),
        );
        await stage.dispose();
        final damaged = Uint8List.fromList(result.bytes);
        damaged[ref.offset + 20] ^= 1;
        await file.writeAsBytes(damaged);
        expect(() => assets.first.bytes, throwsStateError);
        expect(
          () => buildDownloadEpub(
            book,
            text,
            options: const DownloadEpubOptions(allowWithoutReviews: true),
            preservedReviews: old.rows,
            preservedMedia: old.media,
          ),
          throwsStateError,
        );
        expect(stored.bytes, isNotEmpty);
        final blob = File((stored.storage! as FilePhoto).path);
        final changed = await blob.readAsBytes();
        changed.last ^= 1;
        await blob.writeAsBytes(changed);
        expect(() => stored.bytes, throwsStateError);
        await expectLater(
          WorkspaceEpubMedia.load(root, manifest),
          throwsStateError,
        );
      },
    );
  }

  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source streams three rounds with pictures, footnotes and a rating',
      () async {
        final root = await Directory.systemTemp.createTemp('ordinary-rounds-');
        addTearDown(() => root.delete(recursive: true));
        var prior = EpubReviewRecovery.read(initial(source).bytes, book);
        for (var round = 1; round <= 3; round++) {
          final stage = StagedPublication(root, fanqie: source == 'fanqie');
          final file = File('${root.path}/$round.epub');
          final extra = row(source, 'more-$round', chapter: 'one');
          DownloadEpubResult render(EpubWriter writer) => buildDownloadEpub(
            book,
            text,
            writer: writer,
            modified: DateTime.utc(2026, 1, 2),
            options: const DownloadEpubOptions(),
            preservedReviews: prior.rows,
            preservedMedia: prior.media,
            reviews: DownloadReviewData(
              reviews: [extra, extra, ...prior.rows],
              images: {
                extra: [a],
              },
              bookComplete: true,
              paragraphComplete: true,
            ),
          );
          try {
            final result = render(stage.write);
            expect(result.data, isA<FileEpub>());
            expect(result.warnings, isEmpty);
            expect(result.bookRatingOnlyCount, 1);
            expect(result.paragraphImageCount, 2 + round);
            final digest = await stage.commit(
              file.path,
              onPrepared: (_) async {
                expect(await file.exists(), isFalse);
                expect(result.length, render(memoryEpub).length);
              },
            );
            expect(await file.readAsBytes(), render(memoryEpub).bytes);
            final next = await FileEpub.verified(
              file,
              digest,
              (data) => EpubReviewRecovery.readData(data, book),
            );
            EpubReviewRecovery.verifyPreserved(
              next,
              prior.rows,
              media: prior.media,
            );
            expect(next.rows.length, 3 + round);
            expect(next.media.reviewCount, 4 + round);
            expect(next.audit.paragraphRows, 1 + round);
            prior = next;
          } finally {
            await stage.dispose();
          }
        }
        expect(await root.list().length, 3);
      },
    );
  }

  test(
    'pending EPUB replacement during receipt write prevents rename',
    () async {
      final root = await Directory.systemTemp.createTemp('staged-');
      addTearDown(() => root.delete(recursive: true));
      final stage = StagedPublication(root);
      final output = File('${root.path}/new.epub');
      try {
        stage.writeBytes(initial('fanqie').bytes);
        await expectLater(
          stage.commit(
            output.path,
            onPrepared: (_) async {
              final temp = await root.list().single as Directory;
              final file = await temp.list().single as File;
              final content = await file.readAsBytes();
              content.last ^= 1;
              await file.writeAsBytes(content);
            },
          ),
          throwsStateError,
        );
        expect(stage.saved, isFalse);
        expect(await output.exists(), isFalse);
      } finally {
        await stage.dispose();
      }
      expect(await root.list().isEmpty, isTrue);
    },
  );

  for (final source in ['fanqie', 'qimao-response']) {
    test('$source duplicate owners cannot replace the first accepted photo', () {
      final first = row(source, 'same'), again = row(source, 'same');
      final copy = buildDownloadEpub(book, text,
        options: const DownloadEpubOptions(allowWithoutReviews:true),
        verifyRecovery:true,
        reviews: DownloadReviewData(bookComplete:true,paragraphComplete:true,
          reviews:[first,again], images:{again:[a],first:[b]}));
      expect(copy.warnings, contains(contains('配图冲突')));
      final saved=EpubReviewRecovery.read(copy.bytes,book);
      expect(saved.media.reviews.values.single.single.bytes, orderedEquals(b.bytes));
      final altered=Review.fromJson({...first.toJson(),'nickname':'另一名读者'});
      expect(()=>EpubReviewRecovery.verifyPreserved(saved,[altered]),throwsStateError);
      expect(()=>EpubReviewRecovery.verifyPreserved(saved,[first,first]),throwsStateError);
    });

    test(
      '$source reports changed photo order without replacing accepted photos',
      () {
        final old = EpubReviewRecovery.read(initial(source).bytes, book);
        final again = row(source, 'same');
        final copy = buildDownloadEpub(
          book,
          text,
          options: const DownloadEpubOptions(allowWithoutReviews: true),
          preservedReviews: old.rows,
          preservedMedia: old.media,
          reviews: DownloadReviewData(
            bookComplete: true,
            paragraphComplete: true,
            reviews: [again],
            images: {
              again: [b, a],
            },
          ),
        );
        expect(copy.warnings, contains(contains('配图冲突')));
        final saved = EpubReviewRecovery.read(copy.bytes, book);
        EpubReviewRecovery.verifyPreserved(saved, old.rows, media: old.media);
        expect(saved.media.reviewCount, 4);
      },
    );
    test(
      '$source rejects visible attribution inconsistent with the saved review',
      () {
        final review = Review(
          type: ReviewType.book,
          source: source,
          bookId: book.bookId,
          id: 'a',
          nickname: '测试用户',
          likes: 7,
          body: '测试评论',
        );
        final output = buildDownloadEpub(
          book,
          text,
          options: const DownloadEpubOptions(paragraphReviews: false),
          reviews: DownloadReviewData(bookComplete: true, reviews: [review]),
        );
        final changed = change(
          output.bytes,
          'EPUB/reviews.xhtml',
          '昵称：测试用户',
          '昵称：不同用户',
        );
        expect(() => EpubReviewRecovery.read(changed, book), throwsStateError);
      },
    );
  }

  test('disk failure cannot downgrade the publication to a bare book', () {
    var writes = 0;
    expect(
      () => buildDownloadEpub(
        book,
        text,
        writer: (entries) {
          writes++;
          entries.take(2).toList();
          throw const EpubWriteFailure();
        },
        options: const DownloadEpubOptions(allowWithoutReviews: true),
        reviews: DownloadReviewData(reviews: [row('fanqie', 'first')]),
      ),
      throwsA(isA<EpubWriteFailure>()),
    );
    expect(writes, 1);
  });

  test(
    'single pass commits a recoverable image-bearing copy before history completion',
    () async {
      final root = await Directory.systemTemp.createTemp('media-commit-');
      EpubSourceSnapshot.configureDirectory(root.path);
      addTearDown(() => root.delete(recursive: true));
      final source = initial('qimao-response');
      final original = EpubReviewRecovery.read(source.bytes, book);
      const settings = DownloadEpubOptions(allowWithoutReviews: true);
      final out = File('${root.path}/copy.epub');
      final id = await DownloadHistory.begin({
        'status': '进行中',
      }, supportDirectory: root);
      final downloader = BookDownloader(
        ApiClient(),
        contextReviewSource: (_, _, _, _) async => DownloadReviewData(
          reviews: [row('qimao-response', 'next', chapter: 'two')],
        ),
      );
      final result = await downloader.supplementEpub(
        EpubSourceSnapshot(book, text, settings, cover),
        out.path,
        settings,
        (_) {},
        finalize: false,
        preservedReviews: original.rows,
        preservedMedia: original.media,
        onPrepared: (output, metrics) async {
          expect(await out.exists(), isFalse);
          expect(metrics['preservedReviewImages'], 4);
          expect(
            metrics['outputEpubSha256'],
            sha256.convert(output.bytes).toString(),
          );
          await DownloadHistory.update(id, {
            'source': 'qimao',
            'outputCommitVersion': 2,
            'format': 'epub',
            'status': '待确认文件',
            'path': out.path,
            'preparedStatus': '部分完成',
            'outputSha256': metrics['outputEpubSha256'],
            'metrics': metrics,
            'bytes': output.bytes.length,
          }, supportDirectory: root);
        },
      );
      expect(result.paragraphReviewCount, 2);
      expect(
        await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root),
        isTrue,
      );
      expect(
        await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root),
        isTrue,
      );
      final next = await (await EpubSourceSnapshot.open(
        out.path,
      )).readReviews();
      EpubReviewRecovery.verifyPreserved(
        next,
        original.rows,
        media: original.media,
      );
      expect(next.rows.length, 4);
    },
  );

  test(
    'reopen validates immutable media before requests, then replays an already committed output',
    () async {
      final root = await Directory.systemTemp.createTemp('media-resume-');
      ContinuousReviewWorkspace.configureDirectory(root.path);
      EpubSourceSnapshot.configureDirectory(root.path);
      ReviewCheckpoint.configureDirectory(root.path, useFfi: true);
      addTearDown(() async {
        await ReviewCheckpoint.clearAll();
        await root.delete(recursive: true);
      });
      const id = 'task-media';
      final source = initial('qimao-response');
      final original = EpubReviewRecovery.read(source.bytes, book);
      const settings = DownloadEpubOptions(
        continuousRequests: 100,
        allowWithoutReviews: true,
        authorizedOnlineReviews: true,
        paragraphReviewLimit: 3,
      );
      final task = await ContinuousReviewWorkspace.create(
        id,
        EpubSourceSnapshot(book, text, settings, cover),
        preservedReviews: original.rows,
        preservedMedia: original.media,
      );
      await task.persist([row('qimao-response', 'new', chapter: 'two')]);
      final dir = Directory('${task.directory.path}/original-media');
      final blobs = await dir
          .list()
          .where((f) => !f.path.endsWith('index.json'))
          .toList();
      // Four unique blobs across the cover, two illustrations and four pictures.
      expect(blobs, hasLength(4));
      final damaged = File(blobs.first.path);
      final saved = await damaged.readAsBytes();
      await damaged.writeAsBytes([...saved]..last = saved.last ^ 1);
      var calls = 0;
      final metrics = <String, Object?>{};
      final downloader = BookDownloader(
        ApiClient(),
        onMetrics: metrics.addAll,
        continuousSource: (_, _, _) async {
          calls++;
        },
      );
      final out = File('${root.path}/book.epub');
      Future<void> resume(bool exportOnly) => downloader.resumeContinuous(
        id,
        out.path,
        (_) {},
        null,
        exportOnly: exportOnly,
      );
      await expectLater(resume(false), throwsStateError);
      expect(calls, 0);
      expect(await out.exists(), isFalse);
      await damaged.delete();
      await expectLater(resume(true), throwsStateError);
      await damaged.writeAsBytes(saved);
      await resume(true);
      final bytes = await out.readAsBytes();
      final actual = EpubReviewRecovery.read(bytes, book);
      expect(actual.rows, hasLength(4));
      EpubReviewRecovery.verifyPreserved(
        actual,
        original.rows,
        media: original.media,
      );
      expect(metrics['preservedReviewImages'], 4);
      expect(metrics['preservedChapterImages'], 2);
      await resume(false);
      expect(calls, 0);
      expect(await out.readAsBytes(), bytes);
      await out.writeAsBytes([...bytes]..last = bytes.last ^ 1);
      await expectLater(resume(false), throwsStateError);
      await expectLater(
        downloader.finalizeContinuous(id, out.path),
        throwsStateError,
      );
      expect(await dir.exists(), isTrue);
      await out.writeAsBytes(bytes);
      await downloader.finalizeContinuous(id, out.path);
      expect(await dir.exists(), isFalse);
      expect(await out.readAsBytes(), bytes);
    },
  );

  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source rejects empty rows and resolves conflicts before sorting or spending quota',
      () {
        final first = row(source, 'p', chapter: 'one', body: '首条有效段评');
        final collision = Review(
          type: ReviewType.paragraph,
          id: 'p',
          source: source,
          bookId: book.bookId,
          chapterId: 'one',
          anchor: first.anchor,
          likes: 500,
          body: '同身份冲突内容',
        );
        final vote = Review(
          type: ReviewType.book,
          id: 'v',
          source: source,
          bookId: book.bookId,
          rating: 2,
        );
        final invalid = Review(
          type: ReviewType.book,
          id: 'bad',
          source: source,
          bookId: book.bookId,
          rating: 5,
        );
        final result = buildDownloadEpub(
          book,
          text,
          options: const DownloadEpubOptions(
            bookReviewLimit: 2,
            paragraphReviewLimit: 1,
            allowWithoutReviews: true,
          ),
          reviews: DownloadReviewData(
            bookComplete: true,
            paragraphComplete: true,
            reviews: [
              invalid,
              vote,
              row(source, 'v', body: '冲突书评'),
              row(source, 'good'),
              first,
              collision,
            ],
            images: {
              first: [a],
              collision: [b],
            },
          ),
        );
        expect(result.warnings.join(), contains('冲突'));
        expect(result.warnings.join(), contains('无效'));
        final actual = EpubReviewRecovery.read(result.bytes, book);
        expect(
          actual.rows.map((r) => r.id),
          unorderedEquals(['v', 'good', 'p']),
        );
        expect(actual.audit.bookRatingRows, 1);
        expect(actual.audit.bookTextRows, 1);
        final kept = actual.rows.singleWhere(
          (r) => r.type == ReviewType.paragraph,
        );
        expect(kept.body, first.body);
        expect(actual.media.reviews.values.single.single.bytes, a.bytes);
      },
    );
    test(
      '$source preserves bytes, per-scope order, body art and return links across three supplements',
      () async {
        final first = initial(source);
        final baseline = EpubReviewRecovery.read(first.bytes, book);
        expect(baseline.media.reviewCount, 4);
        expect(baseline.media.chapterCount, 2);
        var old = baseline;
        for (var round = 1; round <= 3; round++) {
          final fresh = row(source, 'new$round', chapter: 'two');
          final duplicate = row(source, 'same', body: '冲突内容');
          final settings = DownloadEpubOptions(
            bookReviewLimit: 1,
            paragraphReviewLimit: round + 1,
            commentImages: round != 2,
            allowWithoutReviews: true,
          );
          final result = await prepareDownloadEpub(
            book,
            text,
            options: settings,
            preservedReviews: old.rows,
            preservedMedia: old.media,
            collectionRange: (2, 2),
            contextSource: (_, _, _, _) async => DownloadReviewData(
              bookComplete: true,
              paragraphComplete: true,
              reviews: [duplicate, fresh],
              images: {
                duplicate: [a],
                fresh: [art],
              },
            ),
          );
          expect(result.warnings.join(), contains('冲突'));
          expect(result.bookImageCount, 2);
          expect(result.bookRatingOnlyCount, 1);
          expect(result.paragraphImageCount, [3, 3, 4][round - 1]);
          final next = EpubReviewRecovery.read(
            result.bytes,
            book,
            reuse: old.media,
          );
          expect(next.media.cover, same(old.media.cover));
          for (final key in old.media.reviews.keys) {
            final original = old.media.reviews[key]!;
            for (var i = 0; i < original.length; i++) {
              expect(next.media.reviews[key]![i], same(original[i]));
            }
          }
          expect(next.audit.warnings, isEmpty);
          expect(next.rows.length, 3 + round);
          EpubReviewRecovery.verifyPreserved(next, old.rows, media: old.media);
          expect(next.media.cover!.bytes, cover);
          expect(next.media.chapters['two']!.single.alt, art.alt);
          expect(next.media.chapters['two']!.single.width, 18);
          expect(next.media.chapters['two']!.single.height, 12);
          expect(next.media.chapters['two']!.single.bytes, art.bytes);
          old = next;
        }
        EpubReviewRecovery.verifyPreserved(
          old,
          baseline.rows,
          media: baseline.media,
        );
      },
    );
  }

  test(
    'renumbered range preserves just the selected chapter and book images',
    () {
      final all = EpubReviewRecovery.read(
        initial('qimao-response').bytes,
        book,
      );
      final range = book.copyWith(catalog: [book.catalog.last]);
      final media = all.media.subset(all.rows, {'two'});
      final output = buildDownloadEpub(
        range,
        text,
        options: const DownloadEpubOptions(
          paragraphReviews: false,
          bookReviews: false,
          commentImages: false,
          illustrations: false,
        ),
        preservedReviews: all.rows,
        preservedMedia: media,
      );
      final actual = EpubReviewRecovery.read(output.bytes, range);
      expect(actual.media.chapters.keys, ['two']);
      expect(actual.media.reviewCount, 4);
      expect(actual.media.chapterCount, 1);
      expect(actual.audit.paragraphRows, 1);
      expect(() => all.media.verifyIn(actual.media), throwsStateError);
    },
  );

  for (final source in ['qimao-response', 'fanqie']) {
    test(
      '$source rejects mismatched labels, marker counts and footnote semantics',
      () {
        final input = initial(source).bytes;
        const page = 'EPUB/text/chapter-2.xhtml';
        for (final (from, to) in [
          ('查看本段已收录的 1 条段评', '查看本段已收录的 2 条段评'),
          ('本段评论（1 条）', '本段评论（2 条）'),
          (
            'aria-labelledby="review-group-1-heading"',
            'aria-labelledby="missing"',
          ),
          ('epub:type="noteref"', 'epub:type="other"'),
          ('role="doc-footnote"', 'role="doc-endnote"'),
        ]) {
          final bytes = change(input, page, from, to);
          expect(
            () => EpubReviewRecovery.read(bytes, book),
            throwsStateError,
            reason: from,
          );
        }
        final note = row(source, 'two', chapter: 'one');
        final second = row(source, 'three', chapter: 'one');
        final anchor = note.anchor!;
        for (final count in [0, 1, 5]) {
          final result = buildDownloadEpub(
            book,
            text,
            options: const DownloadEpubOptions(
              bookReviews: false,
              paragraphCountMode: ParagraphCountMode.source,
              allowWithoutReviews: true,
            ),
            reviews: DownloadReviewData(
              paragraphComplete: true,
              reviews: [note, second],
              paragraphSourceCounts: {
                ('one', anchor.index, anchor.hash): count,
              },
            ),
          );
          final recovered = EpubReviewRecovery.read(result.bytes, book);
          expect(recovered.rows, hasLength(2));
          expect(
            result.warnings.join(),
            count < 2 ? contains('总数矛盾') : isEmpty,
          );
          final zip = ZipDecoder().decodeBytes(result.bytes);
          expect(
            zip.findFile(
              'EPUB/images/comment-marker-${count < 2 ? 2 : count}.svg',
            ),
            isNotNull,
          );
          if (count == 5) {
            final bytes = change(
              result.bytes,
              'EPUB/text/chapter-1.xhtml',
              '来源 5 条',
              '来源 6 条',
            );
            expect(
              () => EpubReviewRecovery.read(bytes, book),
              throwsStateError,
            );
          }
        }
      },
    );
  }
  test(
    'invalid image ownership, manifest, dimensions and return paths reject a merge',
    () {
      final source = initial('fanqie').bytes;
      for (final (file, from, to) in [
        (
          'EPUB/nav.xhtml',
          'href="text/chapter-1.xhtml"',
          'href="text/chapter-2.xhtml"',
        ),
        ('EPUB/nav.xhtml', 'href="reviews.xhtml"', 'href="info.xhtml"'),
        ('EPUB/package.opf', 'idref="chapter-1"', 'idref="chapter-2"'),
        ('EPUB/package.opf', 'idref="review-appendix"', 'idref="book-info"'),
        ('EPUB/package.opf', 'id="chapter-2"', 'id="chapter-1"'),
        (
          'EPUB/reviews.xhtml',
          'images/review-1-1.png',
          'images/review-1-2.png',
        ),
        (
          'EPUB/text/chapter-2.xhtml',
          '../images/illustration-2-1.png',
          '../images/illustration-1-1.png',
        ),
        ('EPUB/text/chapter-2.xhtml', 'width="18"', 'width="x"'),
        (
          'EPUB/text/chapter-2.xhtml',
          'class="review-backlink"',
          'class="missing"',
        ),
        (
          'EPUB/package.opf',
          'href="images/illustration-2-1.png"',
          'href="images/invalid.png"',
        ),
      ]) {
        final changed = change(source, file, from, to);
        expect(
          () => EpubReviewRecovery.read(changed, book),
          throwsStateError,
          reason: from,
        );
      }
      final before = EpubReviewRecovery.read(source, book);
      final changed = EpubReviewRecovery.read(
        change(source, 'EPUB/text/chapter-2.xhtml', 'width="18"', 'width="19"'),
        book,
      );
      expect(() => before.media.verifyIn(changed.media), throwsStateError);
      expect(() => before.media.bind([], text.keys), throwsStateError);
    },
  );
}
