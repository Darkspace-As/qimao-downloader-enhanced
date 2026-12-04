import 'dart:convert';
import 'dart:async';
import 'review_network_error.dart';
import 'package:dio/dio.dart';
import '../../core/api_client.dart';
import 'qimao_review_data.dart';
import 'review_diagnostics.dart';

/// Bounded, user-initiated reads using the existing ApiClient signing protocol.
class QimaoReviewClient {
  QimaoReviewClient({Dio? transport}) : _dio = transport ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15)));
  final Dio _dio;
  CancelToken? _activeToken;
  void cancelActive(){_activeToken?.cancel('collection stopped');}
  final _api = ApiClient();
  static const _origin = 'https://api-cmnt.wtzw.com';
  static const _maxBytes = 5 * 1024 * 1024;

  Future<Map<String, dynamic>> _request(String path, {required String method,
    Map<String, String>? query, Map<String, String>? data,
    String appVersion = '73720'}) async {
    final watch = Stopwatch()..start();
    if(_activeToken!=null)throw const ReviewNetworkException(ReviewNetworkKind.cancelled);
    final token=CancelToken();
    _activeToken=token;
    var deadline=false;
    final timer=Timer(const Duration(seconds:35),(){deadline=true;token.cancel('deadline');});
    try {
      final result = await _dio.request<ResponseBody>('$_origin$path',
        cancelToken:token,
        queryParameters: query == null ? null : _api.signParameters(query),
        data: data == null ? null : _api.signParameters(data),
        options: Options(method: method, responseType: ResponseType.stream,
          followRedirects: false, validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30),
          headers: {..._api.reviewHeaders(appVersion), 'Accept': 'application/json'},
          contentType: 'application/x-www-form-urlencoded'));
      ReviewDiagnostics.record('http.status', {'endpoint': path, 'status': result.statusCode, 'elapsedMs': watch.elapsedMilliseconds});
      if (result.statusCode != 200) {
        // Consume no denied response; never retry or reconstruct credentials.
        final stream = result.data?.stream;
        if (stream != null) { await stream.listen((_) {}).cancel(); }
        final code=result.statusCode;
        final retry=int.tryParse(result.headers.value('retry-after')??'');
        throw ReviewNetworkException(code==429?ReviewNetworkKind.rateLimited:
          code==401||code==403?ReviewNetworkKind.httpDenied:ReviewNetworkKind.sourceRejected,
          statusCode:code,retryAfter:retry!=null&&retry>=0?Duration(seconds:retry):null);
      }
      final body = result.data;
      if (body == null) throw const FormatException('响应为空');
      final bytes = <int>[];
      await for (final chunk in body.stream.timeout(const Duration(seconds: 30))) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const FormatException('响应超过 5 MiB');
        }
        bytes.addAll(chunk);
      }
      final root = QimaoReviewImport.decode(utf8.decode(bytes));
      ReviewDiagnostics.responseShape(path, root, bytes.length);
      final errors = root['errors'];
      if (errors != null || (root['code'] != null && root['code'].toString() != '0')) {
        final rawCode = (errors is Map ? errors['code'] : root['code'])?.toString();
        final code = rawCode != null && RegExp(r'^\d{1,10}$').hasMatch(rawCode) ? rawCode : 'unknown';
        final localParameterError = path == '/api/v2/book-comment/fold-list' &&
          code == FoldedReviewParameterException.code && errors is Map &&
          (root['code'] == null || root['code'].toString() == '0' || root['code'].toString() == code);
        ReviewDiagnostics.record('http.businessError', {
          'endpoint': path, 'businessCode': code, 'classification': localParameterError ? 'folded_parameter' : 'unclassified',
        });
        if (localParameterError) throw const FoldedReviewParameterException();
        throw const ReviewNetworkException(ReviewNetworkKind.sourceRejected);
      }
      if (root['data'] is! Map<String, dynamic>) throw const FormatException('评论响应缺少 data');
      return root;
    } on DioException catch (error) {
      ReviewDiagnostics.record('http.failure', {'endpoint': path, 'kind': error.type.name});
      final kind=deadline?ReviewNetworkKind.totalTimeout:switch(error.type){
        DioExceptionType.connectionTimeout=>ReviewNetworkKind.connectTimeout,
        DioExceptionType.sendTimeout=>ReviewNetworkKind.sendTimeout,
        DioExceptionType.receiveTimeout=>ReviewNetworkKind.receiveTimeout,
        DioExceptionType.cancel=>ReviewNetworkKind.cancelled,
        DioExceptionType.connectionError=>ReviewNetworkKind.transport,
        _=>ReviewNetworkKind.unknown,
      };
      throw ReviewNetworkException(kind);
    } on TimeoutException {
      throw ReviewNetworkException(deadline?ReviewNetworkKind.totalTimeout:ReviewNetworkKind.streamTimeout);
    } catch (error) {
      ReviewDiagnostics.record('http.failure', {'endpoint': path, 'kind': error.runtimeType.toString()});
      rethrow;
    } finally {
      timer.cancel();
      if(!token.isCancelled)token.cancel('request finished');
      _activeToken=null;
    }
  }

  static String _bookId(String value) {
    if (!RegExp(r'^\d{1,30}$').hasMatch(value)) throw ArgumentError('无效书籍 ID');
    return value;
  }

  Future<Map<String, dynamic>> fetchBook(String bookId, {String? nextId,
    String tagId = '1', String sort = '1'}) async {
    if (!['1', '3', '4', '5', '6'].contains(tagId) || !['0', '1'].contains(sort)) {
      throw ArgumentError('无效的书评标签或排序');
    }
    if (nextId != null && nextId.startsWith(QimaoBookPaging.foldPrefix)) {
      final cursor = QimaoBookPaging.sourceCursor(nextId);
      final root = await _request('/api/v2/book-comment/fold-list', method: 'GET', query: {
        'book_id': _bookId(bookId), 'circle_id': bookId,
        // The folded endpoint only accepts the independently verified order.
        'tag_id': tagId, 'sort': '1', 'need_common': '0', 'next_id': ?cursor,
      }, appVersion: '80400');
      return {...root, '_qimao_book_source': 'folded'};
    }
    return _request('/api/v2/community/book-evaluates', method: 'GET', query: {
      'book_id': _bookId(bookId), 'circle_id': bookId,
      'need_common': nextId == null ? '1' : '0', 'tag_id': tagId, 'sort': sort,
      'next_id': ?nextId,
    });
  }

  /// Read the supplied chapter identity via the existing transport; no fallback
  /// credentials or retries are attempted on denial.
  Future<Map<String, dynamic>> fetchBubbles(String bookId, String chapterId, String contentMd5) {
    if (chapterId.isEmpty || chapterId.length > 200 || !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(contentMd5)) {
      throw ArgumentError('缺少来源目录的章节校验值');
    }
    return _request('/api/v1/paragraph/bubbles', method: 'POST', data: {
      'book_id': _bookId(bookId),
      'chapters': jsonEncode([{'chapter_id': chapterId, 'chapter_md5': contentMd5}]),
    }, appVersion: '80400');
  }

  Future<Map<String, dynamic>> fetchParagraph(String bookId, String chapterId, String paragraphId,
    {String? nextId, String hot = '0'}) {
    if (chapterId.trim().isEmpty || paragraphId.trim().isEmpty ||
        chapterId.length > 200 || paragraphId.length > 200) {
      throw ArgumentError('需要实际章节与段落 ID');
    }
    if (!['0', '1'].contains(hot)) throw ArgumentError('无效的段评排序');
    final params = {
      'book_id': _bookId(bookId), 'chapter_id': chapterId, 'paragraph_id': paragraphId,
      'hot': hot, 'exposed_ids': '', 'need_common': '0', 'check_cmt_id': '',
      'next_id': ?nextId,
    };
    return nextId == null
      ? _request('/api/v2/paragraph/first', method: 'POST', data: params, appVersion: '80400')
      : _request('/api/v2/paragraph/more', method: 'GET', query: params, appVersion: '80400');
  }
}
