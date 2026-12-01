import 'dart:convert';
import 'package:dio/dio.dart';
import 'qimao_review_data.dart';

/// Explicit, user-initiated public requests only. No token, app impersonation,
/// signature recreation, redirects, access-control workarounds or auto retries.
class QimaoReviewClient {
  QimaoReviewClient({Dio? transport}) : _dio = transport ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
  final Dio _dio;
  static const _origin = 'https://api-cmnt.wtzw.com';
  static const _maxBytes = 5 * 1024 * 1024;

  Future<Map<String, dynamic>> _request(String path, {required String method,
    Map<String, String>? query, Map<String, String>? data}) async {
    try {
      final result = await _dio.request<ResponseBody>('$_origin$path',
        queryParameters: query, data: data,
        options: Options(method: method, responseType: ResponseType.stream,
          followRedirects: false, validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 15),
          headers: {'Accept': 'application/json'},
          contentType: 'application/x-www-form-urlencoded'));
      if (result.statusCode != 200) {
        // Consume no denied response; never retry or reconstruct credentials.
        final stream = result.data?.stream;
        if (stream != null) { await stream.listen((_) {}).cancel(); }
        throw StateError('来源返回 HTTP ${result.statusCode}，停止请求；可导入有权使用的 JSON');
      }
      final body = result.data;
      if (body == null) throw const FormatException('响应为空');
      final bytes = <int>[];
      await for (final chunk in body.stream.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('响应超过 5 MiB');
        }
        bytes.addAll(chunk);
      }
      return QimaoReviewImport.decode(utf8.decode(bytes));
    } on DioException {
      throw StateError('评论来源请求失败；未重试或更换身份，可使用合法 JSON 导入');
    }
  }

  static String _bookId(String value) {
    if (!RegExp(r'^\d{1,30}$').hasMatch(value)) throw ArgumentError('无效书籍 ID');
    return value;
  }

  Future<Map<String, dynamic>> fetchBook(String bookId) => _request('/api/v2/community/book-evaluates',
    method: 'GET', query: {'book_id': _bookId(bookId), 'circle_id': bookId,
      'need_common': '0', 'tag_id': '1', 'sort': '1'});

  Future<Map<String, dynamic>> fetchParagraph(String bookId, String chapterId, String paragraphId) {
    if (chapterId.trim().isEmpty || paragraphId.trim().isEmpty ||
        chapterId.length > 200 || paragraphId.length > 200) {
      throw ArgumentError('需要实际章节与段落 ID');
    }
    return _request('/api/v2/paragraph/first', method: 'POST', data: {
      'book_id': _bookId(bookId), 'chapter_id': chapterId, 'paragraph_id': paragraphId,
      'hot': '0', 'exposed_ids': '', 'need_common': '0', 'check_cmt_id': '',
    });
  }
}
