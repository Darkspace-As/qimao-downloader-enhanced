// Original adapter to the documented MIT-licensed fysh1010 service.
// No bundled credentials, signing implementation, or access-control bypass.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../models/book.dart';
import 'download_epub.dart';
import 'fanqie_novel_bundle.dart';
import 'fanqie_book_review_page.dart';
import 'review_diagnostics.dart';

typedef FanqieRead = Future<Map<String, dynamic>> Function(String path, Map<String, String> query);

class FanqieBookReviewResult {
  const FanqieBookReviewResult(this.rows, this.requested, this.pages, this.rejected, this.stopReason,
    {this.duplicates = 0, this.reportedTotal, this.received = 0});
  final List<Map<String, dynamic>> rows;
  final int requested, pages, rejected, duplicates, received;
  final int? reportedTotal;
  int get knownLikes => rows.where((row) => row['likes'] != null).length;
  int get knownTimes => rows.where((row) => row['time'] != null).length;
  final String stopReason;
  bool get complete => stopReason == 'target' || stopReason == 'source_end' || stopReason == 'disabled';
  int get textCount => rows.where((row) => (row['body'] as String?)?.trim().isNotEmpty == true).length;
  int get ratingCount => rows.length - textCount;
  String get statusLabel => switch (stopReason) {
    'target' => '达到本次收录目标',
    'source_end' => '来源明确结束',
    'disabled' => '未开启书评',
    'invalid_rows' => '来源记录不完整',
    'source_count_conflict' => '来源报告总数存在矛盾，已保留有效评价',
    'source_count_gap' => '来源结束但仍有未取得评价',
    'missing_cursor' => '缺少有效续页信息',
    'repeated_cursor' => '重复分页游标，已停止',
    'page_limit' => '达到本次分页上限',
    'identity_conflict' => '同一书评 ID 正文或评分冲突，保留首次记录',
    'source_error' => '来源请求或解析失败，已停止',
    _ => '部分取得',
  };
  List<String> get warnings => [
    if (!complete) statusLabel,
    if (rejected > 0) '书评中有 $rejected 条缺少稳定身份或有效内容，未收录',
  ];
}

class FanqieServiceClient {
  FanqieServiceClient(this.read, {this.paragraphSource, this.interval = const Duration(milliseconds: 500)});
  final FanqieRead read;
  final Future<DownloadReviewData> Function(Book, Map<String,String>)? paragraphSource;
  final Duration interval;

  /// Public metadata only, no credentials, signatures, verification bypass,
  /// local index or fabricated search results. The HTTP contract was observed
  /// in the upstream MIT project's public client; live availability can vary.
  static FanqieServiceClient publicMetadata({Future<String> Function(Uri)? fetch}) {
    final load = fetch ?? _publicGet;
    String? catalogBook;
    List<Map<String, dynamic>>? catalog;
    return FanqieServiceClient((path, query) async {
      if (path == '/api/search') {
        final response = _publicData(await load(Uri.https('novel.snssdk.com',
          '/api/novel/channel/homepage/search/search/v1/',
          {'aid': '1967', 'q': query['key']!, 'offset': '0'})));
        final results = _list(response['ret_data']);
        return {'source': 'official_search', 'results': results};
      }
      if (path == '/api/detail') {
        final id = _id(query['book_id']);
        final state = _initialState(await load(Uri.https('fanqienovel.com', '/page/$id')));
        final page = _map(state['page']);
        if (_id(page['bookId']?.toString()) != id) throw const FormatException('官网书籍身份不一致');
        catalogBook = null;
        catalog = null;
        return {'book_id': id, 'book_name': page['bookName'],
          'author': page['authorName'] ?? page['author'], 'abstract': page['abstract'],
          'cover':page['thumbUrl'], 'word_count':page['wordNumber'],
          'category':page['category'], 'tags':page['tags'],
          'score':page['score'], 'score_count':page['scoreCount'],
          'chapter_total':page['chapterTotal'], 'status_text':page['statusText']};
      }
      if (path == '/api/book') {
        final id = _id(query['book_id']);
        if (catalogBook != id || catalog == null) {
          final data = _publicData(await load(Uri.https('fanqienovel.com',
            '/api/reader/directory/detail', {'bookId': id})));
          final volumes = _list(data['chapterListWithVolume']);
          final names = data['volumeNameList'] is List ? _list(data['volumeNameList']) : const [];
          final rows = <Map<String, dynamic>>[];
          for (var i = 0; i < volumes.length; i++) {
            for (final raw in _list(volumes[i])) {
              final chapter = _map(raw);
              rows.add({'item_id': _id(chapter['itemId']?.toString()), 'title': chapter['title'],
                'volume': i < names.length ? names[i] : ''});
              if (rows.length > 10000) throw const FormatException('目录过大');
            }
          }
          catalog = rows;
          catalogBook = id;
        }
        final rows = catalog!;
        final offset = int.parse(query['offset']!);
        final end = offset + 200 < rows.length ? offset + 200 : rows.length;
        return {'book_id': id, 'chapters': rows.sublist(offset, end), 'total': rows.length,
          'has_more': end < rows.length, 'next_offset': end < rows.length ? end : null};
      }
      throw const FormatException('官网公开元数据模式不提供正文或书评下载');
    });
  }

  static Future<String> _publicGet(Uri uri) async {
    if (uri.scheme != 'https' || !const ['fanqienovel.com', 'novel.snssdk.com'].contains(uri.host)) {
      throw const FormatException('不支持的公开来源');
    }
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await http.getUrl(uri).timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json, text/html');
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw HttpException('官网响应异常（${response.statusCode}）');
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > 8000000) throw const FormatException('官网响应过大');
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    } finally {
      http.close(force: true);
    }
  }

  static Map<String, dynamic> _publicData(String text) {
    final root = _map(jsonDecode(text));
    if (root['code'] != 0) throw const FormatException('官网业务请求失败');
    return _map(root['data']);
  }

  /// Extract a balanced JSON object; never execute returned JavaScript.
  static Map<String, dynamic> _initialState(String text) {
    final marker = RegExp(r'window\.__INITIAL_STATE__\s*=\s*').firstMatch(text);
    if (marker == null || marker.end >= text.length || text.codeUnitAt(marker.end) != 123) {
      throw const FormatException('官网未提供公开页面数据');
    }
    var depth = 0, quoted = false, escaped = false;
    for (var i = marker.end; i < text.length; i++) {
      final code = text.codeUnitAt(i);
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (code == 92) {
          escaped = true;
        } else if (code == 34) {
          quoted = false;
        }
      } else if (code == 34) {
        quoted = true;
      } else if (code == 123 || code == 91) {
        depth++;
      } else if (code == 125 || code == 93) {
        depth--;
        if (depth == 0) return _map(jsonDecode(text.substring(marker.end, i + 1)));
      }
    }
    throw const FormatException('官网页面数据不完整');
  }

  static Uri validateBase(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasQuery || uri.hasFragment || (uri.path.isNotEmpty && uri.path != '/') ||
        (uri.scheme != 'https' && !(uri.scheme == 'http' &&
          const ['127.0.0.1', '::1', 'localhost'].contains(uri.host)))) {
      throw const FormatException('仅支持自有 HTTPS 服务或本机 HTTP 服务根地址');
    }
    return uri;
  }

  static FanqieServiceClient connect(String address, String token) {
    final base = validateBase(address);
    if (token.trim().isEmpty || token.length > 512 || token.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('请输入自有服务访问令牌');
    }
    return FanqieServiceClient((path, query) async {
      final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final uri = base.replace(path: path, queryParameters: query.isEmpty ? null : query);
        final req = await http.getUrl(uri).timeout(const Duration(seconds: 15));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await req.close().timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) throw HttpException('服务拒绝或失败（${response.statusCode}），已停止');
        final bytes = <int>[];
        await for (final chunk in response.timeout(const Duration(seconds: 20))) {
          if (bytes.length + chunk.length > 8000000) throw const FormatException('响应过大');
          bytes.addAll(chunk);
        }
        final envelope = _map(jsonDecode(utf8.decode(bytes)));
        if (envelope['code'] != 200) throw const FormatException('服务业务响应失败');
        return _map(envelope['data']);
      } finally {
        http.close(force: true);
      }
    });
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<String, dynamic>) throw const FormatException('服务响应结构不兼容');
    return value;
  }
  static List<dynamic> _list(Object? value) {
    if (value is! List) throw const FormatException('服务响应列表无效');
    return value;
  }
  static String _id(Object? value) {
    if (value is! String || !RegExp(r'^[0-9]{1,30}$').hasMatch(value)) {
      throw const FormatException('来源书籍或章节 ID 无效');
    }
    return value;
  }
  static String _text(Object? value, [String fallback = '']) => value is String ? value : fallback;

  Future<List<SearchResultBook>> search(String keyword) async {
    if (keyword.trim().isEmpty || keyword.length > 100) throw const FormatException('请输入有效关键词');
    final data = await read('/api/search', {'key': keyword.trim(), 'tab_type': '3', 'offset': '0'});
    if (data['source'] == 'local_index' || data['local_index'] == true) {
      throw const FormatException('在线搜索不可用；不使用本地索引替代');
    }
    final rows = <SearchResultBook>[];
    final seen = <String>{};
    final records = _list(data['results']);
    for (final raw in records.take(100)) {
      final row = _map(raw);
      final rawId = row['book_id'];
      final id = rawId is int || rawId is String ? rawId.toString() : '';
      if (!RegExp(r'^[0-9]{1,30}$').hasMatch(id) || !seen.add(id)) continue;
      final title = _text(row['book_name'], _text(row['title']));
      if (title.trim().isEmpty) continue;
      rows.add(SearchResultBook(id: id, title: title, author: _text(row['author'], _text(row['author_name'], '未知作者')), isOver: false));
    }
    if (records.isNotEmpty && rows.isEmpty) throw const FormatException('在线搜索结果格式不兼容');
    return rows;
  }

  Future<Book> detail(String id, {bool includeCatalog = true}) async {
    _id(id);
    final data = await read('/api/detail', {'book_id': id});
    if (_id(data['book_id']) != id) throw const FormatException('详情书籍身份不一致');
    final title = _text(data['book_name']);
    if (title.trim().isEmpty) throw const FormatException('书名缺失');
    final chapters = <BookChapter>[];
    Book resolved() {
      final rawTags=data['tags'];
      final tags=rawTags is List ? rawTags.whereType<String>().take(80).join('、'):_text(rawTags);
      final url=Uri.tryParse(_text(data['cover']));
      return Book(bookId: id, title: title, author: _text(data['author'], '未知作者'),
        intro: _text(data['abstract']), wordsNum: int.tryParse('${data['word_count']}') ?? 0,
        tags:tags, category:Book.displayField(data['category']),
        publicationStatus:Book.displayField(data['status_text']), scoreText:Book.displayField(data['score']),
        evaluationCount:Book.displayField(data['score_count']),
        imgUrl:url!=null && url.scheme=='https' && url.host.isNotEmpty && url.userInfo.isEmpty ? url.toString():'',
        catalog: List.unmodifiable(chapters));
    }
    // A standalone review retry checks identity only. A failed or
    // inaccessible table of contents cannot affect this publication.
    if (!includeCatalog) return resolved();
    final seen = <String>{};
    var offset = 0;
    int? declared;
    for (var page = 0; page < 50; page++) {
      final result = await read('/api/book', {'book_id': id, 'offset': '$offset', 'limit': '200'});
      if (_id(result['book_id']) != id) throw const FormatException('目录书籍身份不一致');
      final total = result['total'];
      if(total!=null) {
        if (total is! int || total<1 || total>10000 || declared!=null && declared!=total) {
          throw const FormatException('目录报告数量异常或中途变化');
        }
        declared=total;
      }
      for (final raw in _list(result['chapters'])) {
        if (chapters.length>=10000 || declared!=null && chapters.length>=declared) {
          throw const FormatException('来源返回的目录超过报告数量或容量');
        }
        final row = _map(raw);
        final chapterId = _id(row['item_id']);
        final label = _text(row['title']);
        if (!seen.add(chapterId) || label.trim().isEmpty) throw const FormatException('章节缺失或重复');
        chapters.add(BookChapter(id: chapterId, title: label, sort: chapters.length + 1,
          volume: _text(row['volume']).isEmpty ? null : _text(row['volume'])));
      }
      if (result['has_more'] == false) {
        if (chapters.isEmpty || result['total'] != chapters.length) throw const FormatException('目录计数不一致');
        final expected=data['chapter_total'];
        if(expected!=null && int.tryParse('$expected')!=chapters.length) {
          throw const FormatException('详情与实际目录数量不一致，请刷新后重试');
        }
        return resolved();
      }
      final next = result['next_offset'];
      if (result['has_more'] != true || next is! int || next <= offset || next != chapters.length) {
        throw const FormatException('目录分页不完整');
      }
      offset = next;
    }
    throw const FormatException('目录超过安全分页范围');
  }

  /// A preview never requests body chapters. Stop between pages on revocation.
  Future<FanqieBookReviewResult> previewBookReviews(String bookId, int limit, {
    Duration interval = const Duration(milliseconds: 500), bool Function()? cancelled,
    bool forPublication = false,
  }) async {
    _id(bookId);
    if (limit < 1 || limit > 100 || interval.isNegative) throw const FormatException('书评参数无效');
    var calls = 0;
    return _collectBookReviews(bookId, limit, (path, query) async {
      if (calls++ > 0) await Future<void>.delayed(interval);
      if(cancelled?.call()==true)throw const FanqiePaused();
      final Map<String,dynamic> data;
      try {
        data = await read(path, query);
      } catch (_) {
        if (cancelled?.call() == true) throw const FanqiePaused();
        rethrow;
      }
      if (cancelled?.call() == true) throw const FanqiePaused();
      return data;
    }, preview: !forPublication);
  }

  /// Shared preview/download pagination; only source-provided continuation.
  Future<FanqieBookReviewResult> _collectBookReviews(String bookId, int limit, FanqieRead get, {
    void Function(String)? onStatus, bool preview = false,
  }) async {
    final accepted = <Map<String, dynamic>>[];
    final seen = <String, String>{}, cursors = <String>{};
    String? cursor;
    var pages = 0, rejected = 0, duplicates = 0, received = 0;
    int? reportedTotal;
    var stopReason = limit == 0 ? 'disabled' : 'page_limit';
    for (var page = 0; seen.length < limit && page < 10; page++) {
      onStatus?.call('正在获取书评 ${seen.length}/$limit');
      try {
        pages++;
        final data = await get('/api/comment', {'book_id': bookId,
          'count': '${limit - seen.length}', 'cursor': ?cursor});
        final response = FanqieBookReviewPage.parse(data, bookId);
        received += response.rows.length + response.rejected;
        rejected += response.rejected;
        final inconsistentTotal = response.totalInvalid ||
          (reportedTotal != null && response.reportedTotal != null && reportedTotal != response.reportedTotal);
        reportedTotal ??= response.reportedTotal;
        var conflict = false;
        final overflow = <String, Map<String, dynamic>>{};
        for (final row in response.rows) {
          final id = row['id'] as String;
          if (seen.length == limit && !seen.containsKey(id)) {
            // Count unique observations, including a server's surplus,
            // without admitting them to the quota or retaining another page.
            final first = overflow.putIfAbsent(id, () => row);
            if (first['body'] != row['body'] || first['rating'] != row['rating']) {
              conflict = true;
              rejected++;
            } else if (!identical(first, row)) {
              duplicates++;
            }
            continue;
          }
          // Mutable likes, nickname and optional timestamp are not identity.
          // Keep the first observation. Compact digests bound replay memory.
          final signature = sha256.convert(utf8.encode(jsonEncode([row['body'], row['rating']]))).toString();
          final previous = seen[id];
          if (previous != null) {
            if (previous != signature) {
              conflict = true;
              rejected++;
              continue;
            }
            duplicates++;
            continue;
          }
          seen[id] = signature;
          accepted.add(row);
        }
        // Reaching a configured cap does not prove source completeness;
        // contradictory counts are always visible, even at that cap.
        if (inconsistentTotal || (reportedTotal != null && seen.length + overflow.length > reportedTotal)) {
          stopReason = 'source_count_conflict';
          break;
        }
        if (conflict) {
          stopReason = 'identity_conflict';
          break;
        }
        if (response.hasMore == false && reportedTotal != null &&
            seen.length < reportedTotal && seen.length < limit) {
          stopReason = 'source_count_gap';
          break;
        }
        if (response.hasMore == true && response.cursor != null && cursors.contains(response.cursor)) {
          stopReason = 'repeated_cursor';
          break;
        }
        if (seen.length >= limit) {
          // Explicit end is evidence only if no valid row was cut off
          // and the declared total, when present, has been met.
          stopReason = response.hasMore == false && overflow.isEmpty &&
              (reportedTotal == null || reportedTotal == seen.length)
              ? 'source_end' : 'target';
          break;
        }
        if (response.hasMore == false) {
          stopReason = rejected == 0 ? 'source_end' : 'invalid_rows';
          break;
        }
        final next = response.cursor;
        if (response.hasMore != true || next == null) {
          stopReason = 'missing_cursor';
          break;
        }
        cursors.add(next);
        cursor = next;
      } on FanqiePaused {
        rethrow;
      } catch (_) {
        if (page == 0) {
          ReviewDiagnostics.record('fanqie.book.failure', {'source': 'fanqie', 'pages': pages,
            'target': limit, 'mode': preview ? 'preview' : 'download',
            'stopReason': 'source_error'});
          rethrow;
        }
        stopReason = 'source_error';
        break;
      }
    }
    // Only the preview is grouped. A later export can have a lower cap.
    bool hasText(Map<String, dynamic> row) => (row['body'] as String?)?.trim().isNotEmpty == true;
    final rows = preview
        ? [...accepted.where(hasText), ...accepted.where((row) => !hasText(row))]
        : accepted;
    if (limit > 0) onStatus?.call('已接受书评 ${rows.length}/$limit');
    if (rejected > 0 && (stopReason == 'target' || stopReason == 'source_end')) stopReason = 'invalid_rows';
    final report = FanqieBookReviewResult(List.unmodifiable(rows), limit, pages, rejected, stopReason,
      received: received, duplicates: duplicates, reportedTotal: reportedTotal);
    if (limit > 0) {
      ReviewDiagnostics.record('fanqie.book.end', {
      'source': 'fanqie', 'mode': preview ? 'preview' : 'download',
      'target': limit, 'pages': pages, 'rows': rows.length, 'rejected': rejected,
      'duplicates': duplicates, 'reportedTotal': reportedTotal,
      'textRows': report.textCount, 'ratingRows': report.ratingCount,
      'knownLikes': report.knownLikes, 'knownTimes': report.knownTimes,
        'complete': report.complete, 'stopReason': stopReason,
      });
    }
    return report;
  }

  /// Stream one authorized chapter per request. A scoped checkpoint may
  /// supply an already verified prefix after interruption.
  Future<FanqieNovelBundle> download(Book book,int first,int last,{
    required int reviewLimit,void Function(String)? onStatus,
    Future<String?> Function(BookChapter)? restore,
    Future<void> Function(BookChapter,String)? checkpoint,
    Future<void> Function(int count)? onVerified,
    bool Function()? cancelled, bool includeParagraphs=false,
  }) async {
    _id(book.bookId);
    if(first<1 || last<first || last>book.catalog.length || reviewLimit<0 || reviewLimit>100 ||
       interval.isNegative || book.catalog.length>10000){
      throw const FormatException('章节范围或书评数量无效');
    }
    void check() {
      if(cancelled?.call()==true) throw const FanqiePaused();
    }
    var calls=0;
    Future<Map<String,dynamic>> get(String path,Map<String,String> params) async {
      if(calls++>0 && interval>Duration.zero) await Future<void>.delayed(interval);
      check();
      try {
        final response=await read(path,params);
        // A successful in-flight body belongs to the durable prefix once
        // validated. Never consume a late review page after revocation.
        if(path!='/api/chapter')check();
        return response;
      } catch (_) {
        check();
        rethrow;
      }
    }
    final selected=book.catalog.sublist(first-1,last);
    final chapters=<String,String>{};
    var units=0;
    for(final chapter in selected) {
      check();
      final id=_id(chapter.id);
      if(chapters.containsKey(id)) throw const FormatException('目录含重复章节');
      var text=await restore?.call(chapter);
      check();
      final cached=text!=null;
      if(!cached) {
        final row=await get('/api/chapter',{'item_id':id});
        if(_id(row['book_id'])!=book.bookId || _id(row['item_id'])!=id ||
          row['completeness']!='website_visible_content') {
          throw const FormatException('章节身份或正文范围校验失败');
        }
        text=_text(row['content']);
      }
      if(text.trim().isEmpty || text.length>2000000 || (units+=text.length)>6000000) {
        throw const FormatException('正文为空或超过移动端容量，请缩小范围');
      }
      if(!cached)await checkpoint?.call(chapter,text);
      chapters[id]=text;
      if (onVerified != null) await onVerified(chapters.length);
      check();
      onStatus?.call('已核对正文 ${chapters.length}/${selected.length} 章');
    }
    check();
    FanqieBookReviewResult report;
    try{
      report=await _collectBookReviews(book.bookId,reviewLimit,get,onStatus:onStatus);
    } on FanqiePaused {
      rethrow;
    } catch (_) {
      report=FanqieBookReviewResult(const [],reviewLimit,1,0,'source_error');
    }
    check();
    var bundle=FanqieNovelBundle.fromVerified(book.copyWith(catalog:selected),chapters,units,report.rows)
      .withSourceResult(report.complete,warnings:report.warnings,metrics:{
        'bookReceived':report.received,'bookCollected':report.rows.length,
        'bookPages':report.pages,'bookRejected':report.rejected,'bookDuplicates':report.duplicates,
        'bookTarget':reviewLimit,'bookCompletion':report.stopReason,
        if(!report.complete)'bookStopReason':report.statusLabel,
        'bookReportedTotal':?report.reportedTotal,
      });
    if(includeParagraphs){
      final source=paragraphSource;
      FanqieNovelBundle incomplete(String reason,String message) => bundle.withSourceResult(
        report.complete,warnings:[...report.warnings,message],
        metrics:{...bundle.reviewMetrics,'paragraphCollected':0,'paragraphCompletion':reason});
      if(source==null){
        return incomplete('unavailable','当前来源未提供获准的段评，已保留正文和已有书评');
      }
      final DownloadReviewData notes;
      try {
        notes=await source(book.copyWith(catalog:selected),bundle.chapters);
      } on FanqiePaused {
        rethrow;
      } on Exception {
        check();
        return incomplete('source_error','段评请求失败，已保留正文和已有书评，可稍后重试');
      }
      check();
      // Never downgrade invalid ownership or anchoring into a successful merge.
      bundle=bundle.withSourceNotes(notes);
    }
    return bundle;
  }
}

class FanqiePaused implements Exception {const FanqiePaused();}
