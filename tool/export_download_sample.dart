// Synthetic, original fixture only. No network or proprietary novel data.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart' show getCrc32;
import 'package:path/path.dart' as p;
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/epub3_exporter.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';

/// Original synthetic artwork for visual acceptance, not a platform cover.
List<int> fixturePng(int width, int height, {bool marker = false}) {
  List<int> u32(int value) => (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
  final result = BytesBuilder();
  result.add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String name, List<int> data) {
    final payload = [...ascii.encode(name), ...data];
    result.add(u32(data.length));
    result.add(payload);
    result.add(u32(getCrc32(payload)));
  }
  chunk('IHDR', [...u32(width), ...u32(height), 8, 2, 0, 0, 0]);
  final pixels = <int>[];
  for (var y = 0; y < height; y++) {
    pixels.add(0);
    for (var x = 0; x < width; x++) {
      final nx = x / width, ny = y / height;
      final sun = (nx - .7) * (nx - .7) + (ny - .24) * (ny - .24) < .018;
      final ridge = ny > .55 + .12 * (nx - .5).abs();
      final outline = marker && (x == 1 || x == width - 2 || y == 1 || y == height - 2);
      pixels.addAll(marker ? (outline ? [86, 130, 122] : [243, 248, 246])
        : sun ? [243, 210, 155] : ridge ? [42, 89, 86] : [30 + (ny * 30).round(), 58 + (ny * 45).round(), 84 + (ny * 35).round()]);
    }
  }
  chunk('IDAT', zlib.encode(pixels));
  chunk('IEND', const []);
  return result.takeBytes();
}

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
  final cover = fixturePng(160, 224);
  final pixel = EpubIllustration(bytes: fixturePng(120, 80), alt: '原创山水测试插图');
  final customMarker = fixturePng(28, 24, marker: true);
  final reviews = DownloadReviewData(bookComplete: true, paragraphComplete: true,
    reviews: [first, second, third], images: {second: [pixel]},
    evaluationFields: const {'评分': '9.5', '评价人数': '1.3万人评价', '评价评论数': '12590',
      '好评率（来源值）': '86', '中评率（来源值）': '11', '差评率（来源值）': '3'});
  for (final marker in DownloadReviewMarker.values) {
    final result = buildDownloadEpub(book, {'1': text.join('\n'), '2': '夜空中，星光闪烁。'},
      options: DownloadEpubOptions(marker: marker, preserveVolumes: marker.index.isEven,
        titlePage: EpubTitlePageOptions(style: TitlePageStyle.values[marker.index % 3],
          layout: switch (marker.index % 3) {
            0 => const TitlePageLayout(),
            1 => const TitlePageLayout().withFontPreset(.85).withValue('footerAlign', 0).withValue('topLineStyle', 2).withValue('bottomLineStyle', 4),
            _ => const TitlePageLayout().withFontPreset(1.15).withValue('upperOffset', 20).withValue('titleBold', 1).withValue('footerBold', 1).withValue('footerAlign', 2).withValue('bottomLineStyle', 1),
          },
          platform: '原创测试样本', message: '这是扉页导语示例。', footer1: 'EPUB First · 原创测试导出'),
        customMarkerBase64: marker == DownloadReviewMarker.customImage ? base64Encode(customMarker) : null), reviews: reviews,
      cover: cover, chapterImages: {'2': [pixel]}, modified: DateTime.utc(2026, 12, 1));
    if (result.warnings.isNotEmpty || result.bookReviewCount != 1 || result.paragraphReviewCount != 2) {
      throw StateError('Unexpected fixture output: ${result.warnings}');
    }
    File(p.join(dir.path, 'sample-${marker.name}.epub')).writeAsBytesSync(result.bytes);
  }
}
