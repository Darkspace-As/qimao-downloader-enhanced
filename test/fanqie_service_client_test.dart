import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/fanqie_service_client.dart';
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';

void main() {
  test('public search uses online metadata without a service and rejects local index fallback', () async {
    final urls = <Uri>[];
    final service = FanqieServiceClient.publicMetadata(fetch: (uri) async {
      urls.add(uri);
      if (uri.host == 'novel.snssdk.com') {
        return '{"code":0,"data":{"ret_data":[{"book_id":"123","book_name":"原创书名","author":"作者"}]}}';
      }
      if (uri.path == '/page/123') {
        return '<script>window.__INITIAL_STATE__={"page":{"bookId":"123","bookName":"原创书名","author":"作者"}};</script>';
      }
      if (uri.path == '/api/reader/directory/detail') {
        return '{"code":0,"data":{"chapterListWithVolume":[[{"itemId":"456","title":"第一章"}]],"volumeNameList":["正文"]}}';
      }
      throw StateError('unexpected URL');
    });
    final results = await service.search('原创');
    expect(results.single.id, '123');
    expect(urls.single.queryParameters['q'], '原创');
    expect((await service.detail('123')).catalog.single.id, '456');
    await expectLater(service.read('/api/chapter', {}), throwsFormatException);
    final local = FanqieServiceClient((_, _) async => {'source':'local_index','results':[]});
    await expectLater(local.search('原创'), throwsFormatException);
  });
  test('only own HTTPS or loopback HTTP service', () {
    expect(FanqieServiceClient.validateBase('http://127.0.0.1:5000').port, 5000);
    expect(() => FanqieServiceClient.validateBase('http://example.com'), throwsFormatException);
    expect(() => FanqieServiceClient.validateBase('https://a:b@example.com'), throwsFormatException);
  });
  test('documented read-only service contract exports genuine book reviews', () async {
    final service = FanqieServiceClient((path, query) async {
      switch (path) {
        case '/api/detail': return {'book_id': '123', 'book_name': '原创', 'author': '作者'};
        case '/api/book': return {'book_id': '123', 'total': 1, 'has_more': false,
          'chapters': [{'item_id': '456', 'title': '第一章'}]};
        case '/api/chapter': return {'book_id': '123', 'item_id': '456', 'content': '原创正文',
          'completeness': 'website_visible_content'};
        case '/api/comment': return {'book_id': '123', 'scope': 'book_reviews', 'has_more': false,
          'comments': [{'comment_id': 'r1', 'text': '原创评价', 'score': 5, 'like_count': 1}]};
        default: throw StateError('unexpected route');
      }
    });
    final book = await service.detail('123');
    final bundle = await service.download(book, 1, 1, reviewLimit: 20);
    expect(bundle.websiteVisible, isTrue);
    expect(bundle.bookReviewsComplete, isTrue);
    final result = bundle.exportEpub(const DownloadEpubOptions(), 1, 1);
    expect(result.bookReviewCount, 1);
  });
}
