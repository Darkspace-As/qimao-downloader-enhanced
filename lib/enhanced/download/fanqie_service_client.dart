// Original adapter to the documented MIT-licensed fysh1010 service.
// No bundled credentials, signing implementation, or access-control bypass.
import 'dart:convert';
import 'dart:io';
import '../../models/book.dart';
import 'fanqie_novel_bundle.dart';

typedef FanqieRead = Future<Map<String, dynamic>> Function(String path, Map<String, String> query);

class FanqieServiceClient {
  FanqieServiceClient(this.read);
  final FanqieRead read;
  static const maxChapters = 60;
  static const maxCalls = 100;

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
    final rows = <SearchResultBook>[];
    final seen = <String>{};
    for (final raw in _list(data['results']).take(100)) {
      final row = _map(raw);
      final id = row['book_id'];
      if (id is! String || !RegExp(r'^[0-9]{1,30}$').hasMatch(id) || !seen.add(id)) continue;
      final title = _text(row['book_name']);
      if (title.trim().isEmpty) continue;
      rows.add(SearchResultBook(id: id, title: title, author: _text(row['author'], '未知作者'), isOver: false));
    }
    return rows;
  }

  Future<Book> detail(String id) async {
    _id(id);
    final data = await read('/api/detail', {'book_id': id});
    if (_id(data['book_id']) != id) throw const FormatException('详情书籍身份不一致');
    final title = _text(data['book_name']);
    if (title.trim().isEmpty) throw const FormatException('书名缺失');
    final chapters = <BookChapter>[];
    final seen = <String>{};
    var offset = 0;
    for (var page = 0; page < 50; page++) {
      final result = await read('/api/book', {'book_id': id, 'offset': '$offset', 'limit': '200'});
      if (_id(result['book_id']) != id) throw const FormatException('目录书籍身份不一致');
      for (final raw in _list(result['chapters'])) {
        final row = _map(raw);
        final chapterId = _id(row['item_id']);
        final label = _text(row['title']);
        if (!seen.add(chapterId) || label.trim().isEmpty) throw const FormatException('章节缺失或重复');
        chapters.add(BookChapter(id: chapterId, title: label, sort: chapters.length + 1,
          volume: _text(row['volume']).isEmpty ? null : _text(row['volume'])));
      }
      if (result['has_more'] == false) {
        if (chapters.isEmpty || result['total'] != chapters.length) throw const FormatException('目录计数不一致');
        return Book(bookId: id, title: title, author: _text(data['author'], '未知作者'),
          intro: _text(data['abstract']), wordsNum: 0, tags: '', imgUrl: '', catalog: chapters);
      }
      final next = result['next_offset'];
      if (result['has_more'] != true || next is! int || next <= offset || next != chapters.length) {
        throw const FormatException('目录分页不完整');
      }
      offset = next;
    }
    throw const FormatException('目录超过安全分页范围');
  }

  /// One explicitly initiated range. No automatic retry, extra tasks, or
  /// access to locked/paid chapters. Website visibility is not App completeness.
  Future<FanqieNovelBundle> download(Book book, int first, int last, {
    required int reviewLimit, void Function(String)? onStatus,
  }) async {
    _id(book.bookId);
    if (first < 1 || last < first || last > book.catalog.length ||
        last - first + 1 > maxChapters || reviewLimit < 0 || reviewLimit > 100) {
      throw const FormatException('每次最多 60 章、100 条书评');
    }
    var calls = 0;
    Future<Map<String, dynamic>> get(String path, Map<String, String> params) async {
      if (++calls > maxCalls) throw StateError('达到本次请求上限');
      if (calls > 1) await Future<void>.delayed(const Duration(milliseconds: 500));
      return read(path, params);
    }
    final selected = book.catalog.sublist(first - 1, last);
    final chapters = <Map<String, dynamic>>[];
    var units = 0;
    for (final chapter in selected) {
      onStatus?.call('正在读取官网可见正文 ${chapters.length + 1}/${selected.length}');
      final row = await get('/api/chapter', {'item_id': chapter.id});
      final text = _text(row['content']);
      if (_id(row['book_id']) != book.bookId || _id(row['item_id']) != chapter.id ||
          row['completeness'] != 'website_visible_content' || text.trim().isEmpty) {
        throw const FormatException('章节身份或正文范围校验失败');
      }
      units += text.length;
      if (units > 6000000) throw const FormatException('正文过大，请缩小章节范围');
      chapters.add({'id': chapter.id, 'title': chapter.title, 'content': text, 'volume': chapter.volume});
    }
    final reviews = <Map<String, dynamic>>[];
    final seen = <String>{}, cursors = <String>{};
    String? cursor;
    var complete = reviewLimit == 0;
    for (var page = 0; reviews.length < reviewLimit && page < 10; page++) {
      onStatus?.call('正在获取书评 ${reviews.length}/$reviewLimit');
      final data = await get('/api/comment', {'book_id': book.bookId, 'count': '$reviewLimit',
        if (cursor != null) 'cursor': cursor});
      if (_id(data['book_id']) != book.bookId || data['scope'] != 'book_reviews') throw const FormatException('书评身份无效');
      for (final raw in _list(data['comments'])) {
        final row = _map(raw);
        final id = row['comment_id'];
        final body = _text(row['text']);
        final score = row['score'];
        if (id is! String || id.isEmpty || !seen.add(id)) continue;
        if (body.trim().isEmpty && (score is! num || !score.isFinite)) continue;
        final likes = row['like_count'];
        reviews.add({'type': 'book', 'id': id, 'source': 'fanqie', 'bookId': book.bookId,
          'body': body.isEmpty ? null : body, 'nickname': _text(row['user_name']),
          'rating': score is num && score.isFinite ? score : null,
          'likes': likes is int && likes >= 0 ? likes : null});
      }
      if (reviews.length >= reviewLimit || data['has_more'] == false) {
        complete = true;
        break;
      }
      final next = data['cursor'];
      if (data['has_more'] != true || next is! String || next.isEmpty || !cursors.add(next)) break;
      cursor = next;
    }
    return FanqieNovelBundle.parse(jsonEncode({'version': 1, 'source': 'fanqie',
      'bookId': book.bookId, 'title': book.title, 'author': book.author,
      if (book.intro.trim().isNotEmpty) 'intro': book.intro,
      'chapters': chapters, 'reviews': reviews})).withSourceResult(complete);
  }
}
