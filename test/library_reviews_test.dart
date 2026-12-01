// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swiftcat_downloader/enhanced/library/library_store.dart';
import 'package:swiftcat_downloader/enhanced/library/library_export.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_epub_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/reader_review_index.dart';
import 'package:swiftcat_downloader/enhanced/txt_exporter.dart';
import 'package:swiftcat_downloader/ui/screens/review_tools_body.dart';

String sample(String id, {List<String> paragraphs = const ['First paragraph', '', 'Second paragraph']}) => jsonEncode({
  'bookId': id, 'title': 'Local sample', 'author': 'Test author',
  'intro': 'Test synopsis', 'copyright': 'Original test content',
  'chapters': [{'id': 'c1', 'title': 'Chapter One', 'paragraphs': paragraphs, 'volume': 'Volume One'}],
});
Review comment(String id, String body) => Review(type: ReviewType.paragraph, id: 'same-id',
  bookId: id, chapterId: 'c1', body: body,
  anchor: ReviewAnchor.capture(['First paragraph', '', 'Second paragraph'], 2));
String envelope(List<Review> rows) => jsonEncode({'version': 1, 'reviews': rows.map((r) => r.toJson()).toList()});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String path;
  late LibraryStore store;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('library-review-test-');
    path = p.join(root.path, 'library.sqlite');
    store = await LibraryStore.open(databaseFactoryFfi, path);
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  test('comments persist, preserve duplicate IDs and are isolated by book', () async {
    await store.importSource(sample('a'));
    await store.importSource(sample('b'));
    expect(await store.replaceReviews('a', envelope([comment('a', 'One'), comment('a', 'Two')])), 2);
    await store.replaceReviews('b', envelope([comment('b', 'Other')]));
    await store.close();
    store = await LibraryStore.open(databaseFactoryFfi, path);
    final reviews = await store.readReviews('a');
    expect(reviews.map((r) => r.body), ['One', 'Two']);
    final body = ReviewToolsBody.parse(await store.readSource('a'));
    final index = ReaderReviewIndex(bookId: 'a', chapters: body.chapters, reviews: reviews);
    expect(index.reviewsAt('c1', 2), hasLength(2));
    expect((await store.readReviews('b')).single.body, 'Other');
  });

  test('malformed and cross-book replacements preserve existing reviews', () async {
    await store.importSource(sample('a'));
    await store.replaceReviews('a', envelope([comment('a', 'Original')]));
    await expectLater(store.replaceReviews('a', envelope([comment('b', 'Wrong book')])), throwsFormatException);
    await expectLater(store.replaceReviews('a', '{"version":1,"reviews":[{}]}'), throwsFormatException);
    await expectLater(store.replaceReviews('a', envelope([])), throwsFormatException);
    expect((await store.readReviews('a')).single.body, 'Original');
  });

  test('clear and cascade delete remove only selected book reviews', () async {
    for (final id in ['a', 'b']) {
      await store.importSource(sample(id));
      await store.replaceReviews(id, envelope([comment(id, 'Local comment')]));
    }
    await store.clearReviews('a');
    expect(await store.readReviews('a'), isEmpty);
    expect(await store.readSource('a'), sample('a'));
    await store.replaceReviews('a', envelope([comment('a', 'New')]));
    await store.remove('a');
    await store.importSource(sample('a'));
    expect(await store.readReviews('a'), isEmpty);
    expect(await store.readReviews('b'), hasLength(1));
  });

  test('v1 to current migration retains source, metadata and favorites', () async {
    await store.importSource(sample('a'));
    await store.setFavorite('a', true);
    await store.close();
    final legacy = await databaseFactoryFfi.openDatabase(path);
    await legacy.execute('DROP TABLE reading_state');
    await legacy.execute('DROP TABLE book_reviews');
    await legacy.execute('PRAGMA user_version = 1');
    await legacy.close();
    store = await LibraryStore.open(databaseFactoryFfi, path);
    expect((await store.get('a')).favorite, isTrue);
    expect(await store.readSource('a'), sample('a'));
    expect(await store.readReviews('a'), isEmpty);
    expect(await store.replaceReviews('a', envelope([comment('a', 'Migrated')])), 1);
  });

  test('book export applies TXT settings and grouped EPUB comments', () async {
    final source = sample('a');
    final book = await store.importSource(source);
    await store.replaceReviews('a', envelope([comment('a', 'First review'), comment('a', 'Second review')]));
    final txt = await exportLibraryBook(book: book, source: source, format: LibraryExportFormat.txt,
      txt: const TxtConfiguration(bom: true, newline: '\r\n'));
    expect(txt.bytes.take(3).toList(), [239, 187, 191]);
    expect(utf8.decode(txt.bytes), contains('Second paragraph'));
    final epub = await exportLibraryBook(book: book, source: source, format: LibraryExportFormat.epub,
      reviews: await store.readReviews('a'), reviewMode: ReviewEpubMode.groupedFootnotes);
    expect(epub.warnings, isEmpty);
    final zip = ZipDecoder().decodeBytes(epub.bytes);
    final chapter = utf8.decode(zip.findFile('EPUB/text/chapter-1.xhtml')!.content);
    expect(chapter, contains('First review'));
    expect(chapter, contains('Second review'));
    expect(chapter, contains('[段评 2]'));
    final noReviews = await exportLibraryBook(book: book, source: source, format: LibraryExportFormat.epub);
    final plain = ZipDecoder().decodeBytes(noReviews.bytes);
    expect(utf8.decode(plain.findFile('EPUB/text/chapter-1.xhtml')!.content), isNot(contains('First review')));
  });

  test('ambiguous multiline paragraph export refuses unsafe anchor remapping', () async {
    final source = sample('a', paragraphs: ['One\nTwo']);
    final book = await store.importSource(source);
    await expectLater(exportLibraryBook(book: book, source: source, format: LibraryExportFormat.epub,
      reviewMode: ReviewEpubMode.groupedFootnotes), throwsFormatException);
  });
}
