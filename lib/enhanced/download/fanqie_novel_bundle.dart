// SSLA v1.0 or later. Original offline interchange adapter.
import 'dart:convert';
import '../epub_zip.dart';
import '../../models/book.dart';
import '../reviews/review.dart';
import '../epub3_exporter.dart' show EpubIllustration;
import 'book_review_images.dart';
import 'download_epub.dart';
import 'review_source_fields.dart';
import 'epub_review_recovery.dart';

/// Explicitly authorized local data, not an upstream API response.
class FanqieNovelBundle {
  FanqieNovelBundle._(this.book, this.chapters, this.reviews, {this.bookReviewsComplete = false, this.paragraphsComplete=false,
    this.reviewMetrics = const {}, this.websiteVisible = false, this.sourceWarnings = const [], this.reviewImages = const {}});
  final bool paragraphsComplete, bookReviewsComplete, websiteVisible;
  final Map<String, Object?> reviewMetrics;
  final List<String> sourceWarnings;
  final Map<Review, List<EpubIllustration>> reviewImages;
  FanqieNovelBundle withSourceResult(bool complete, {List<String> warnings = const [], Map<String, Object?> metrics = const {}}) =>
      FanqieNovelBundle._(book, chapters, reviews, bookReviewsComplete: complete, paragraphsComplete:paragraphsComplete,
        reviewMetrics: Map.unmodifiable(metrics), websiteVisible: true, sourceWarnings: List.unmodifiable(warnings), reviewImages: reviewImages);
  final Book book;
  final Map<String, String> chapters;
  final List<Review> reviews;
  static const maxBytes = 20 * 1024 * 1024;

  // The transport has validated chapter identity and scope already. Avoid a
  // second whole-book JSON encoding and keep the actual detail metadata.
  static FanqieNovelBundle fromVerified(Book source, Map<String,String> chapters,
      int units,List<Map<String,dynamic>> rows) {
    final book=Book(bookId:'fanqie:${source.bookId}',title:source.title,author:source.author,
        intro:source.intro,wordsNum:source.wordsNum>0?source.wordsNum:units,
        imgUrl:source.imgUrl,tags:source.tags,category:source.category,
        publicationStatus:source.publicationStatus, scoreText:source.scoreText,
        evaluationCount:source.evaluationCount, catalog:List.unmodifiable(source.catalog));
    return FanqieNovelBundle._(book,Map.unmodifiable(chapters),
        List.unmodifiable(_mergeReviews(source.bookId,chapters,const [],rows.map(Review.fromJson))));
  }

  static FanqieNovelBundle parse(String input) {
    if (utf8.encode(input).length > maxBytes) throw const FormatException('小说资料超过 20 MiB');
    final root = jsonDecode(input);
    if (root is! Map<String, dynamic> || root['version'] != 1 || root['source'] != 'fanqie') {
      throw const FormatException('需要 version:1、source:fanqie 的授权本地资料');
    }
    String field(Map<String, dynamic> object, String key, int limit) {
      final value = object[key];
      if (value is! String || value.trim().isEmpty || value.length > limit) {
        throw FormatException('$key 缺失或超限');
      }
      return value;
    }
    final id = field(root, 'bookId', 100);
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) throw const FormatException('书籍 ID 无效');
    final bookId = 'fanqie:$id';
    final rawChapters = root['chapters'];
    if (rawChapters is! List || rawChapters.isEmpty || rawChapters.length > 10000) {
      throw const FormatException('章节数量无效');
    }
    final chapters = <String, String>{};
    final catalog = <BookChapter>[];
    var words = 0;
    for (final row in rawChapters) {
      if (row is! Map<String, dynamic>) throw const FormatException('章节格式无效');
      final chapterId = field(row, 'id', 100);
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(chapterId) || chapters.containsKey(chapterId)) {
        throw const FormatException('章节 ID 无效或重复');
      }
      final content = field(row, 'content', 2000000);
      words += content.length;
      if (words > 6000000) throw const FormatException('正文超过本地导出内存保护上限');
      chapters[chapterId] = content;
      catalog.add(BookChapter(id: chapterId, title: field(row, 'title', 500), sort: catalog.length + 1,
        volume: row['volume'] == null ? null : field(row, 'volume', 500)));
    }
    final rawReviews = root['reviews'] ?? const [];
    if (rawReviews is! List || rawReviews.length > 10000) throw const FormatException('书评数量无效');
    final reviews = _mergeReviews(id, chapters, const [], rawReviews.map((raw) {
      if (raw is! Map<String, dynamic>) throw const FormatException('评论格式无效');
      return Review.fromJson(raw);
    }));
    final book = Book(bookId: bookId, title: field(root, 'title', 500), author: field(root, 'author', 500),
      intro: root['intro'] == null ? '' : field(root, 'intro', 10000), wordsNum: words, tags: '', imgUrl: '',
      catalog: List.unmodifiable(catalog));
    final images = BookReviewImages.parse(root['reviewImages'], reviews, source: 'fanqie', bookId: bookId);
    return FanqieNovelBundle._(book, Map.unmodifiable(chapters), List.unmodifiable(reviews), reviewImages: images);
  }

  /// Import an existing UTF-8 novel export. Keep the original text, including
  /// any preface; detected chapter boundaries are only a local heuristic.
  static FanqieNovelBundle fromTxt(String text, {required String id,
      required String title, required String author}) {
    if (utf8.encode(text).length > maxBytes || text.contains('\u0000')) {
      throw const FormatException('TXT 文件无效或过大');
    }
    final lines = text.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final heading = RegExp(r'^[ \t　]*(第[0-9零〇一二三四五六七八九十百千万两]+[章节回卷][^\n]{0,100}|番外[^\n]{0,80})[ \t　]*$');
    final parts = <Map<String, dynamic>>[];
    var label = '正文';
    var body = <String>[];
    void flush() {
      final content = body.join('\n');
      if (content.trim().isNotEmpty) {
        parts.add({'id': 'local-${parts.length + 1}', 'title': label, 'content': content});
      }
      body = [];
    }
    for (final line in lines) {
      if (heading.hasMatch(line)) {
        flush();
        label = line.trim();
      }
      body.add(line);
    }
    flush();
    return parse(jsonEncode({'version': 1, 'source': 'fanqie', 'bookId': id,
      'title': title, 'author': author, 'chapters': parts}));
  }

  /// Accept normalized book/paragraph records only for this book and selected
  /// chapter identity. Full original anchor text (not a preview) is required.
  static List<Review> _mergeReviews(String id, Map<String, String> chapters,
      Iterable<Review> existing, Iterable<Review> incoming) {
    final merged = <(ReviewType, String?, String), Review>{
      for (final row in existing) (row.type, row.chapterId, row.id!): row,
    };
    final indexes = <String, ReviewAnchorIndex>{};
    for (final row in incoming) {
      final rid = row.id;
      if (row.source != 'fanqie' || row.bookId != id || rid == null ||
          ReviewSourceFields.stableId(rid) == null ||
          (row.body?.length ?? 0) > 20000 || (row.nickname?.length ?? 0) > 500 ||
          (row.body?.trim().isNotEmpty != true && !row.isRatingOnly)) {
        throw const FormatException('评论必须属于当前番茄书籍且具有真实身份及内容');
      }
      ReviewAnchor? anchor;
      if (row.type == ReviewType.paragraph) {
        final chapterId = row.chapterId;
        final sourceAnchor = row.anchor;
        if (chapterId == null || !chapters.containsKey(chapterId) ||
            sourceAnchor == null || sourceAnchor.text.trim().isEmpty ||
            sourceAnchor.text.length > 20000 ||
            (sourceAnchor.previousText?.length ?? 0) > 20000 ||
            (sourceAnchor.nextText?.length ?? 0) > 20000) {
          throw const FormatException('段评缺少当前范围内的章节或完整原文锚点');
        }
        final body = indexes.putIfAbsent(chapterId, () => ReviewAnchorIndex(chapters[chapterId]!
            .replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')));
        final match = sourceAnchor.locate(body);
        if (match.index == null) throw const FormatException('段评原文不匹配或重复，拒绝猜测位置');
        anchor = ReviewAnchor.capture(body, match.index!);
      } else if (row.type != ReviewType.book) {
        throw const FormatException('当前 EPUB 仅支持书评与准确定位的段评，章评不混入段评');
      }
      final normalized = Review(type: row.type, source: 'fanqie', bookId: 'fanqie:$id',
        id: rid, chapterId: row.chapterId, anchor: anchor, body: row.body, nickname: row.nickname,
        rating: row.rating, likes: row.likes, time: row.time, parentId: row.parentId);
      final key = (row.type, row.chapterId, rid);
      final previous = merged[key];
      if (previous != null) {
        // Popularity may have changed since the last checkpoint. Keep the
        // original attribution and likes. Never move a note to another anchor.
        if (previous.body != normalized.body || previous.rating != normalized.rating ||
            previous.parentId != normalized.parentId || previous.nickname != normalized.nickname ||
            previous.time?.microsecondsSinceEpoch != normalized.time?.microsecondsSinceEpoch ||
            previous.anchor?.index != normalized.anchor?.index ||
            previous.anchor?.text != normalized.anchor?.text ||
            previous.anchor?.previousText != normalized.anchor?.previousText ||
            previous.anchor?.nextText != normalized.anchor?.nextText) {
          throw const FormatException('同一评论身份内容冲突');
        }
      } else {
        merged[key] = normalized;
      }
      if (merged.length > 10000) throw const FormatException('评论数量超限');
    }
    return List.unmodifiable(merged.values);
  }

  FanqieNovelBundle withSourceNotes(DownloadReviewData data){
    final id=book.bookId.substring('fanqie:'.length);
    if(data.reviews.any((r)=>r.type!=ReviewType.paragraph)){
      throw const FormatException('段评数据类型错误');
    }
    final rows=_mergeReviews(id,chapters,reviews,data.reviews);
    final byId={for(final row in rows)(row.type,row.chapterId,row.id):row};
    final images=Map<Review,List<EpubIllustration>>.of(BookReviewImages.rebind(reviewImages,rows));
    final owners=data.reviews.toSet();
    for(final entry in data.images.entries){
      final r=entry.key;
      final row=byId[(r.type,r.chapterId,r.id)];
      if (!owners.contains(r) || row == null) {
        throw const FormatException('段评图片归属冲突');
      }
      final previous = images[row];
      if (previous != null) {
        if (!BookReviewImages.samePhotos(previous, entry.value)) {
          throw const FormatException('同一段评图片内容或顺序冲突');
        }
        continue;
      }
      images[row]=List.unmodifiable(entry.value);
    }
    if(images.length>100 || images.values.expand((i)=>i).fold<int>(0,(n,i)=>n+i.byteLength)>BookReviewImages.maxTotalBytes){
      throw const FormatException('段评图片超限');
    }
    return FanqieNovelBundle._(book,chapters,rows,bookReviewsComplete:bookReviewsComplete,
      paragraphsComplete:data.paragraphComplete,websiteVisible:websiteVisible,reviewImages:Map.unmodifiable(images),
      reviewMetrics:{...reviewMetrics,'paragraphCollected':rows.where((r)=>r.type==ReviewType.paragraph).length},
      sourceWarnings:[...sourceWarnings,...data.sourceWarnings]);
  }

  /// A manually supplied authorized capture is temporary; it cannot prove
  /// that every chapter/source page has been queried.
  FanqieNovelBundle withReviewFile(String input) {
    if (utf8.encode(input).length > maxBytes) throw const FormatException('评论文件过大');
    final root = jsonDecode(input);
    if (root is! Map<String, dynamic> || root.keys.any((k) => !const {'version', 'reviews', 'reviewImages'}.contains(k))) {
      throw const FormatException('评论 JSON 格式无效');
    }
    final raw = root['reviews'];
    if (root['version'] is! int || root['version'] != 1 || raw is! List || raw.length > 10000) {
      throw const FormatException('评论 JSON 不完整或超限');
    }
    final originalId = book.bookId.substring('fanqie:'.length);
    final merged = _mergeReviews(originalId, chapters, reviews, raw.map((item) {
      if (item is! Map<String, dynamic>) throw const FormatException('评论格式无效');
      try {
        return Review.fromJson(item);
      } on ArgumentError {
        throw const FormatException('评论字段无效');
      }
    }));
    // A later attachment replaces pictures only for its own exact matches.
    final images = {
      ...BookReviewImages.rebind(reviewImages, merged),
      ...BookReviewImages.parse(root['reviewImages'], merged, source: 'fanqie', bookId: book.bookId),
    };
    if (images.length > 100 || images.values.expand((v) => v)
        .fold<int>(0, (n, image) => n + image.byteLength) > BookReviewImages.maxTotalBytes) {
      throw const FormatException('合并评论图片超限');
    }
    return FanqieNovelBundle._(book, chapters, merged,
      reviewMetrics: reviewMetrics, paragraphsComplete:paragraphsComplete,bookReviewsComplete: bookReviewsComplete, websiteVisible: websiteVisible, sourceWarnings: sourceWarnings,
      reviewImages: Map.unmodifiable(images));
  }

  /// Store only a bounded catalog, never a second copy of the body.
  static List<Map<String, String>> historyCatalog(Book book) => [
    for (final c in book.catalog) {'id':c.id, 'title':c.title, 'volume':?c.volume},
  ];

  /// A verified history item supplies chapter identity. For older history
  /// require the authorized source bundle and compare every original paragraph.
  static (FanqieNovelBundle, EpubReviewRecovery) supplementInput({
    required Map<String,dynamic> history, List<int>? bytes, EpubData? source, required String input,
  }) {
    final bookId = history['bookId'], catalog = history['fanqieCatalog'];
    if (history['source'] != 'fanqie' || history['format'] != 'epub' ||
        bookId is! String || !RegExp(r'^fanqie:[a-zA-Z0-9_-]{1,100}$').hasMatch(bookId)) {
      throw const FormatException('番茄历史身份无效');
    }
    final FanqieNovelBundle? supplied = catalog == null ? parse(input) : null;
    final Book book;
    if (supplied != null) {
      book = supplied.book;
    } else {
      if (catalog is! List || catalog.isEmpty || catalog.length > 10000) {
        throw const FormatException('番茄章节目录无效');
      }
      final seen = <String>{};
      final chapters = <BookChapter>[];
      for (final item in catalog) {
        final id = item['id'] as String;
        if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id) || !seen.add(id)) {
          throw const FormatException('番茄章节身份无效');
        }
        chapters.add(BookChapter(id:id,title:item['title'] as String,sort:chapters.length+1,volume:item['volume'] as String?));
      }
      book = Book(bookId:bookId,title:history['title'] as String,author:history['author'] as String,
          wordsNum:history['wordsNum'] as int? ?? 0, intro:'',tags:'',imgUrl:'',catalog:chapters);
    }
    if (book.bookId != bookId || book.catalog.length != history['requestedChapters'] ||
        book.title != history['title'] || book.author != history['author']) {
      throw const FormatException('番茄书籍或章节范围不一致');
    }
    final chapters = <String,String>{};
    var units = 0;
    if ((source == null) == (bytes == null)) throw ArgumentError('请选择一个 EPUB 来源');
    void collect(String id, String body) {
      units += body.length;
      if (units > 6000000 || body.length > 2000000) throw StateError('原书超过番茄普通补评容量');
      if (supplied != null && supplied.chapters[id]?.replaceAll('\r\n','\n').replaceAll('\r','\n') != body) {
        throw const FormatException('所选资料与原书正文不一致');
      }
      chapters[id] = body;
    }
    final baseline = source == null
        ? EpubReviewRecovery.read(bytes!,book,onChapter:collect)
        : EpubReviewRecovery.readData(source,book,onChapter:collect);
    if (!baseline.supportsLosslessMerge || baseline.rows.any((r) => r.source != 'fanqie')) {
      throw StateError('原书缺少番茄评论恢复身份');
    }
    final originalBook = Book(bookId:bookId,title:book.title,author:book.author,wordsNum:book.wordsNum,
        intro:baseline.description,tags:book.tags,imgUrl:'',catalog:book.catalog);
    final bundle = FanqieNovelBundle._(originalBook,Map.unmodifiable(chapters),
      supplied?.reviews ?? baseline.rows,reviewImages:supplied?.reviewImages ?? const {});
    return (supplied == null ? bundle.withReviewFile(input) : bundle,baseline);
  }

  FanqieNovelBundle _withImages(ReviewPhotos images) =>
      FanqieNovelBundle._(book,chapters,reviews,reviewImages:images,paragraphsComplete:paragraphsComplete,bookReviewsComplete:bookReviewsComplete,
        websiteVisible:websiteVisible,reviewMetrics:reviewMetrics,sourceWarnings:sourceWarnings);

  EpubRender renderEpub(DownloadEpubOptions defaults, int first, int last,
      {EpubReviewRecovery? baseline,List<int>? cover}) {
    final input = _withImages(const {});
    return EpubRender(defaults.commentImages ? reviewImages : const {}, (writer,images) =>
        input._withImages(images).exportEpub(defaults, first, last, baseline: baseline,cover:cover, writer: writer),
        chapterCount: last - first + 1);
  }

  DownloadEpubResult exportEpub(DownloadEpubOptions defaults, int first, int last,
      {EpubReviewRecovery? baseline,List<int>? cover, EpubWriter writer = memoryEpub}) {
    final selected = selectBook(first, last);
    final settings = defaults.toJson();
    final title = Map<String, dynamic>.from(defaults.titlePage.toJson());
    title['platform'] = '番茄小说';
    if(title['tagBookId']!=selected.bookId){title['tagBookId']=null;title['selectedTags']=<String>[];}
    settings['titlePage'] = title;
    final ids = selected.catalog.map((chapter) => chapter.id).toSet();
    final selectedReviews = reviews.where((row) =>
      row.type == ReviewType.book || ids.contains(row.chapterId)).toList();
    final result = buildDownloadEpub(selected, chapters,cover:cover, writer: writer,
      options: DownloadEpubOptions.fromJson(settings, allowWithoutReviews: true),
      preservedReviews: baseline?.rows ?? const [],
      preservedMedia: baseline?.media ?? PreservedEpubMedia.empty, verifyRecovery: baseline != null,
      reviews: DownloadReviewData(reviews: selectedReviews,paragraphComplete:paragraphsComplete, bookComplete: bookReviewsComplete,
        evaluationFields: {...?baseline?.evaluationFields,
          '评分':?book.scoreText,'评价人数':?book.evaluationCount},
        images: BookReviewImages.rebind(reviewImages, selectedReviews)));
    return result.withWarnings({
      ...result.warnings, ...sourceWarnings,
      if (websiteVisible) '正文仅为官网可见范围，不保证与 App 全文一致',
    });
  }

  Book selectBook(int first, int last) {
    if (first < 1 || last < first || last > book.catalog.length) throw RangeError('章节范围无效');
    return book.copyWith(catalog: book.catalog.sublist(first - 1, last));
  }
}
