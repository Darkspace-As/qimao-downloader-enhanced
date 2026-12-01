// Synthetic, original fixture only. No network or proprietary novel data.
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

void main(List<String> args) {
  if (args.length != 1) throw ArgumentError('Usage: dart run tool/export_download_sample.dart OUTPUT_DIRECTORY');
  final dir = Directory(args.single)..createSync(recursive: true);
  final book = Book(bookId: 'original-demo', title: '星光下的旅行 · 原创测试',
    author: 'EPUB First 测试', intro: '这是用于验收电子书排版和评论链接的原创测试文本。\n不包含真实平台评论。',
    wordsNum: 68, tags: '原创测试', imgUrl: '', category: '原创示例',
    publishedDate: '2026.12.01', publicationStatus: '完结', catalog: [
      BookChapter(id: '1', title: '第一章 清晨', sort: 1, volume: '第一卷'),
      BookChapter(id: '2', title: '第二章 星光', sort: 2, volume: '第二卷'),
    ]);
  const text = ['清晨，阳光落在窗前。', '他打开地图，沿着河岸走向远方。'];
  final first = Review(type: ReviewType.book, bookId: book.bookId, nickname: '测试读者',
    body: '这是书评样例。', likes: 2);
  final second = Review(type: ReviewType.paragraph, bookId: book.bookId, chapterId: '1',
    nickname: '测试读者 A', body: '这是段评样例及图片。', anchor: ReviewAnchor.capture(text, 0));
  final third = Review(type: ReviewType.paragraph, bookId: book.bookId, chapterId: '1',
    nickname: '测试读者 B', body: '同段第二条评论。', anchor: ReviewAnchor.capture(text, 0));
  final pixel = EpubIllustration(bytes: base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a5XkAAAAASUVORK5CYII='));
  final reviews = DownloadReviewData(bookComplete: true, paragraphComplete: true,
    reviews: [first, second, third], images: {second: [pixel]});
  for (final marker in DownloadReviewMarker.values) {
    final result = buildDownloadEpub(book, {'1': text.join('\n'), '2': '夜空中，星光闪烁。'},
      options: DownloadEpubOptions(marker: marker,
        titlePage: EpubTitlePageOptions(style: TitlePageStyle.values[marker.index % 3],
          platform: '原创测试样本', message: '这是扉页导语示例。', footer1: 'EPUB First · 原创测试导出'),
        customMarkerBase64: marker == DownloadReviewMarker.customImage ? base64Encode(pixel.bytes) : null), reviews: reviews,
      cover: pixel.bytes, chapterImages: {'2': [pixel]}, modified: DateTime.utc(2026, 12, 1));
    if (result.warnings.isNotEmpty || result.bookReviewCount != 1 || result.paragraphReviewCount != 2) {
      throw StateError('Unexpected fixture output: ${result.warnings}');
    }
    File(p.join(dir.path, 'sample-${marker.name}.epub')).writeAsBytesSync(result.bytes);
  }
}
