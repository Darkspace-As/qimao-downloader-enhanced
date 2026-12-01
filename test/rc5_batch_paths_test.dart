import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:swiftcat_downloader/enhanced/download/batch_input.dart';
import 'package:swiftcat_downloader/enhanced/download/download_paths.dart';

void main() {
  test('batch input deduplicates supported links and rejects arbitrary hosts', () {
    final input = BatchInput.parse('123\nhttps://www.qimao.com/shuku/123/\nhttps://app-share.wtzw.com/article-detail/456/\nhttps://example.org/shuku/999\ninvalid');
    expect(input.ids, ['123', '456']);
    expect(input.duplicates, 1);
    expect(input.invalid.length, 2);
    expect(parseBookIdInput('https://www.qimao.com@evil.example/shuku/123'), isNull);
    expect(() => BatchInput.parse(List.generate(31, (i) => '$i').join('\n')), throwsArgumentError);
  });

  test('documents folder paths and collision-free filenames', () async {
    final root = await Directory.systemTemp.createTemp('rc5-path-');
    addTearDown(() async { await root.delete(recursive: true); });
    final epub = await bookDownloadDirectory(epub: true, documents: root);
    final txt = await bookDownloadDirectory(epub: false, documents: root);
    expect(epub.path, p.join(root.path, '下载书籍', 'EPUB'));
    expect(txt.path, p.join(root.path, '下载书籍', 'TXT'));
    final path = p.join(epub.path, '${safeBookFileName('测试/小说', '123')}.epub');
    expect(p.basename(path), '测试_小说.epub');
    expect(await unusedBookPath(path), path);
    await File(path).writeAsString('old');
    expect(await unusedBookPath(path), p.join(epub.path, '测试_小说 (1).epub'));
    expect(await File(path).readAsString(), 'old');
  });
}
