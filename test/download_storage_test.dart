import 'dart:io';
import 'dart:typed_data';
import 'package:swiftcat_downloader/core/book_downloader.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:swiftcat_downloader/enhanced/download/download_paths.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:swiftcat_downloader/enhanced/download/download_epub.dart';
import 'package:swiftcat_downloader/enhanced/download/download_settings_native.dart';
import 'package:swiftcat_downloader/enhanced/download/download_history_native.dart';

void main() {
  late Directory root;
  setUp(() async { root = await Directory.systemTemp.createTemp('epub-settings-test-'); });
  tearDown(() async { await root.delete(recursive: true); });

  test('native defaults, saved options, replacement and per-download consent', () async {
    final defaults = await DownloadSettings.load(supportDirectory: root);
    expect(defaults.marker, DownloadReviewMarker.bubble);
    const saved = DownloadEpubOptions(layout: DownloadEpubLayout.loose,
      marker: DownloadReviewMarker.topRight, markerColor: '#4b8e87',
      bookReviewLimit: 50, bookReviews: false, allowWithoutReviews: true);
    await DownloadSettings.save(saved, supportDirectory: root);
    final restored = await DownloadSettings.load(supportDirectory: root);
    expect(restored.toJson(), saved.toJson());
    expect(restored.allowWithoutReviews, isFalse);
    await DownloadSettings.save(defaults, supportDirectory: root);
    expect((await DownloadSettings.load(supportDirectory: root)).toJson(), defaults.toJson());
    expect(await File(p.join(root.path, 'download-epub-settings-v1.json.tmp')).exists(), isFalse);
  });

  test('review authorization is persistent, revocable, and independent of book options', () async {
    expect(await DownloadSettings.loadReviewConsent(supportDirectory: root), isFalse);
    await DownloadSettings.saveReviewConsent(true, supportDirectory: root);
    expect(await DownloadSettings.loadReviewConsent(supportDirectory: root), isTrue);
    await DownloadSettings.save(const DownloadEpubOptions(), supportDirectory: root);
    expect(await DownloadSettings.loadReviewConsent(supportDirectory: root), isTrue);
    await DownloadSettings.saveReviewConsent(false, supportDirectory: root);
    expect(await DownloadSettings.loadReviewConsent(supportDirectory: root), isFalse);
    await File(p.join(root.path, 'review-consent-v1.json')).writeAsString('broken');
    expect(await DownloadSettings.loadReviewConsent(supportDirectory: root), isFalse);
  });

  test('corrupt settings do not silently claim valid saved settings', () async {
    final file = File(p.join(root.path, 'download-epub-settings-v1.json'));
    await file.writeAsString('not JSON');
    await expectLater(DownloadSettings.load(supportDirectory: root), throwsFormatException);
    await DownloadSettings.save(const DownloadEpubOptions(), supportDirectory: root);
    expect((await DownloadSettings.load(supportDirectory: root)).bookReviews, isTrue);
  });

  test('history checkpoints and final state persist independently for each task', () async {
    final first = await DownloadHistory.begin({
      'title': '原创 A', 'startedAt': '2026-12-01T00:00:00Z',
      'progress': 0.0, 'status': '进行中'}, supportDirectory: root);
    final second = await DownloadHistory.begin({
      'title': '原创 B', 'startedAt': '2026-12-01T01:00:00Z',
      'progress': 0.0, 'status': '进行中'}, supportDirectory: root);
    expect(first, isNot(second));
    await DownloadHistory.update(first, {
      'title': '原创 A', 'startedAt': '2026-12-01T00:00:00Z',
      'progress': .6, 'status': '进行中'}, supportDirectory: root);
    await DownloadHistory.update(second, {
      'title': '原创 B', 'startedAt': '2026-12-01T01:00:00Z',
      'progress': 1.0, 'status': '完成'}, supportDirectory: root);
    final items = await DownloadHistory.list(supportDirectory: root);
    expect(items.map((r) => r['title']), ['原创 B', '原创 A']);
    expect(items.first['status'], '完成');
    expect(items.last['progress'], .6);
    expect(items.last['status'], '进行中');
  });

  test('history deletion preserves output; file deletion preserves history and rejects changed files', () async {
    final file = File(p.join(root.path, 'test.epub'));
    await file.writeAsString('original');
    final record = <String, dynamic>{
      'title': 'test', 'path': file.path, 'format': 'epub', 'status': '完成',
      'bytes': await file.length(), 'outputModified': await DownloadHistory.outputModified(file.path),
    };
    final first = await DownloadHistory.begin(record, supportDirectory: root);
    expect(await DownloadHistory.existingPath(first, supportDirectory: root), file.path);
    await DownloadHistory.removeRecord(first, supportDirectory: root);
    expect(await file.exists(), isTrue);
    final second = await DownloadHistory.begin(record, supportDirectory: root);
    await DownloadHistory.deleteOutput(second, supportDirectory: root);
    expect(await file.exists(), isFalse);
    expect((await DownloadHistory.list(supportDirectory: root)).single['recordId'], second);
    await file.writeAsString('changed content');
    expect(await DownloadHistory.existingPath(second, supportDirectory: root), isNull);
    await expectLater(DownloadHistory.deleteOutput(second, supportDirectory: root), throwsStateError);
    expect(await file.exists(), isTrue);
  });

  test('verified digest rejects same-size replacement even with original modification time', () async {
    final file = File(p.join(root.path, 'original.epub'));
    await file.writeAsString('original');
    final stamp = await file.lastModified();
    final id = await DownloadHistory.begin({
      'path': file.path, 'format': 'epub', 'status': '完成',
      'bytes': await file.length(), 'outputModified': await DownloadHistory.outputModified(file.path),
      'metrics': {'outputEpubSha256': sha256.convert(utf8.encode('original')).toString()},
    }, supportDirectory: root);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), file.path);
    await file.writeAsString('modified');
    await file.setLastModified(stamp);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), isNull);
    await expectLater(DownloadHistory.deleteOutput(id, supportDirectory: root), throwsStateError);
    expect(await file.readAsString(), 'modified');
  });

  test('expired export staging cleanup leaves fresh staging, unknown files and finished books', () async {
    final now = DateTime.now();
    final expired = await root.createTemp('.fanqie-export-');
    await File(p.join(expired.path, 'output.epub')).writeAsString('pending');
    final fresh = await root.createTemp('.fanqie-export-');
    await File(p.join(fresh.path, 'output.epub')).writeAsString('active');
    final unknown = await root.createTemp('.fanqie-export-');
    final unrelated = File(p.join(unknown.path, 'user-file.epub'));
    await unrelated.writeAsString('user');
    final finished = File(p.join(root.path, 'final.epub'));
    await finished.writeAsString('finished');
    // An injected clock avoids platform-specific directory mtime setters.
    expect(await purgeFanqieExportStaging(root, now: now.add(const Duration(hours: 25))), 2);
    expect(await expired.exists(), isFalse);
    expect(await fresh.exists(), isFalse);
    expect(await unrelated.exists(), isTrue);
    expect(await finished.readAsString(), 'finished');
    final active = await root.createTemp('.fanqie-export-');
    expect(await purgeFanqieExportStaging(root), 0);
    expect(await active.exists(), isTrue);
  });

  test('verified Qimao save recovers after rename, retaining partial metrics exactly once', () async {
    final file = File(p.join(root.path, 'review.epub'));
    final bytes = Uint8List.fromList(utf8.encode('original'));
    final id = await DownloadHistory.begin({'status': '进行中'}, supportDirectory: root);
    late Map<String, dynamic> intent;
    final digest = await BookDownloader.writeVerifiedEpub(file.path, bytes, onPrepared: (digest) async {
      expect(await file.exists(), isFalse);
      intent = {
        'source': 'qimao', 'format': 'epub', 'path': file.path,
        'status': '待确认文件', 'outputCommitVersion': 2, 'preparedStatus': '部分完成',
        'bytes': bytes.length, 'outputSha256': digest, 'reviewFinalized': false,
        'metrics': {'writtenParagraph': 2, 'writtenParagraphImages': 1, 'outputEpubSha256': digest},
      };
      await DownloadHistory.update(id, intent, supportDirectory: root);
      expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    });
    expect(digest, sha256.convert(bytes).toString());
    for (final change in [
      {'metrics': {}}, {'metrics': {'outputEpubSha256': 'bad'}}, {'rc19Continuous': true},
      {'format': 'singleTxt'}, {'source': 'fanqie'}, {'outputCommitVersion': 1},
    ]) {
      await DownloadHistory.update(id, {...intent, ...change}, supportDirectory: root);
      expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    }
    await DownloadHistory.update(id, intent, supportDirectory: root);
    await file.writeAsString('modified');
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    expect(await file.readAsString(), 'modified');
    await file.writeAsBytes(bytes);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isTrue);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isTrue);
    final record = (await DownloadHistory.list(supportDirectory: root)).single;
    expect(record['status'], '部分完成');
    expect(record['metrics'], intent['metrics']);
    expect((await DownloadHistory.list(supportDirectory: root, includeOutput: true)).single['existingPath'], file.path);
    expect(record['reviewFinalized'], isFalse);
    expect(record.containsKey('preparedStatus'), isFalse);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), file.path);
    await file.writeAsString('modified');
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    await file.delete();
    expect((await DownloadHistory.list(supportDirectory: root, includeOutput: true)).single['existingPath'], isNull);
  });

  test('failed intent and a concurrent save never promote staging over a user file', () async {
    final file = File(p.join(root.path, 'reserved.epub'));
    final bytes = Uint8List.fromList([1, 2, 3]);
    await expectLater(BookDownloader.writeVerifiedEpub(file.path, bytes,
      onPrepared: (_) async => throw StateError('history unavailable')), throwsStateError);
    expect(await root.list().toList(), isEmpty);
    await expectLater(BookDownloader.writeVerifiedEpub(file.path, bytes, onPrepared: (_) async {
      await file.writeAsString('user');
    }), throwsStateError);
    expect(await file.readAsString(), 'user');
    expect(await root.list().toList(), hasLength(1));
  });

  test('prepared Fanqie output recovers exactly matching final bytes and is idempotent', () async {
    final file = File(p.join(root.path, 'prepared.epub'));
    final digest = sha256.convert(utf8.encode('original')).toString();
    final id = await DownloadHistory.begin({
      'source': 'fanqie', 'format': 'epub', 'path': file.path,
      'status': '待确认文件', 'outputCommitVersion': 1, 'preparedStatus': '部分完成',
      'bytes': 8, 'outputSha256': digest, 'reviewFinalized': true,
      'metrics': {'writtenBook': 5, 'outputEpubSha256': digest},
    }, supportDirectory: root);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    await file.writeAsString('modified');
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    expect((await DownloadHistory.list(supportDirectory: root)).single['status'], '待确认文件');
    expect(await file.readAsString(), 'modified');
    await file.writeAsString('original');
    expect(await DownloadHistory.existingPath(id, supportDirectory: root), isNull);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isTrue);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isTrue);
    final record = (await DownloadHistory.list(supportDirectory: root)).single;
    expect(record['status'], '部分完成');
    expect(record['progress'], 1.0);
    expect(record['metrics']['writtenBook'], 5);
    expect(record.containsKey('preparedStatus'), isFalse);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), file.path);
    expect(await file.readAsString(), 'original');
  });

  test('inconsistent digest copies block recovery and deletion while retaining the file', () async {
    final file = File(p.join(root.path, 'mismatch.epub'));
    await file.writeAsString('original');
    final record = {
      'source': 'fanqie', 'format': 'epub', 'path': file.path,
      'status': '待确认文件', 'outputCommitVersion': 1, 'preparedStatus': '完成',
      'bytes': 8, 'outputSha256': sha256.convert(utf8.encode('original')).toString(),
      'metrics': {'outputEpubSha256': sha256.convert(utf8.encode('modified')).toString()},
      'outputModified': await DownloadHistory.outputModified(file.path),
    };
    final id = await DownloadHistory.begin(record, supportDirectory: root);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isFalse);
    await DownloadHistory.update(id, {...record, 'status': '完成'}, supportDirectory: root);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), isNull);
    await expectLater(DownloadHistory.deleteOutput(id, supportDirectory: root), throwsStateError);
    expect(await file.readAsString(), 'original');
  });

  test('prepared TXT uses the same digest protection and does not recover other sources', () async {
    final file = File(p.join(root.path, 'prepared.txt'));
    await file.writeAsString('original');
    final prepared = <String, dynamic>{
      'source': 'fanqie', 'format': 'singleTxt', 'path': file.path,
      'status': '待确认文件', 'outputCommitVersion': 1, 'preparedStatus': '完成',
      'bytes': 8, 'outputSha256': sha256.convert(utf8.encode('original')).toString(),
    };
    final foreign = await DownloadHistory.begin({...prepared, 'source': 'qimao'}, supportDirectory: root);
    expect(await DownloadHistory.recoverPreparedOutput(foreign, supportDirectory: root), isFalse);
    final id = await DownloadHistory.begin(prepared, supportDirectory: root);
    expect(await DownloadHistory.recoverPreparedOutput(id, supportDirectory: root), isTrue);
    final stamp = await file.lastModified();
    await file.writeAsString('modified');
    await file.setLastModified(stamp);
    expect(await DownloadHistory.verifiedPath(id, supportDirectory: root), isNull);
    await expectLater(DownloadHistory.deleteOutput(id, supportDirectory: root), throwsStateError);
    expect(await file.readAsString(), 'modified');
  });

  test('legacy history permits file presence checks but not unverified destructive deletion', () async {
    final file = File(p.join(root.path, 'legacy.txt'));
    await file.writeAsString('data');
    final id = await DownloadHistory.begin({'path': file.path, 'format': 'singleTxt', 'status': '完成',
      'bytes': await file.length()}, supportDirectory: root);
    expect(await DownloadHistory.existingPath(id, supportDirectory: root), file.path);
    await expectLater(DownloadHistory.deleteOutput(id, supportDirectory: root), throwsStateError);
    expect(await file.exists(), isTrue);
    await expectLater(DownloadHistory.removeRecord('../outside', supportDirectory: root), throwsArgumentError);
  });

  test('long task metadata is visible and oversized updates preserve the previous record', () async {
    final record = <String, dynamic>{'title': '原创长书', 'status': '进行中', 'metrics': {
      'paragraphCoverageV1': List.filled(10000, 'P').join(),
      'rc24ChapterErrors': {for (var i = 0; i < 4000; i++) 'chapter-$i': 'verified_source_error'},
    }};
    final id = await DownloadHistory.begin(record, supportDirectory: root);
    final path = p.join(root.path, 'download-history-v1', id, 'record.json');
    expect(await File(path).length(), greaterThan(65536));
    expect((await DownloadHistory.list(supportDirectory: root)).single['title'], '原创长书');
    await expectLater(DownloadHistory.update(id, {'tooLarge': List.filled(DownloadHistory.maxRecordBytes, 'x').join()},
      supportDirectory: root), throwsStateError);
    expect((await DownloadHistory.list(supportDirectory: root)).single['title'], '原创长书');
    expect(await File(p.join(p.dirname(path), 'record.tmp')).exists(), isFalse);
  });

  test('invalid and missing metadata appears as a damaged record instead of disappearing', () async {
    final id = await DownloadHistory.begin({'title': '原创'}, supportDirectory: root);
    final file = File(p.join(root.path, 'download-history-v1', id, 'record.json'));
    for (final invalid in ['[]', 'broken']) {
      await file.writeAsString(invalid);
      final row = (await DownloadHistory.list(supportDirectory: root)).single;
      expect(row['recordId'], id);
      expect(row['status'], '记录损坏');
    }
    await file.delete();
    expect((await DownloadHistory.list(supportDirectory: root)).single['status'], '记录损坏');
  });

  test('book defaults are isolated and cleared by empty overrides', () async {
    await DownloadSettings.saveBookMetadata('one', {'category': '科幻', 'publishedDate': '2025.07.24'}, supportDirectory: root);
    expect((await DownloadSettings.loadBookMetadata('one', supportDirectory: root))['category'], '科幻');
    expect(await DownloadSettings.loadBookMetadata('two', supportDirectory: root), isEmpty);
    await DownloadSettings.saveBookMetadata('one', {'category': ''}, supportDirectory: root);
    expect(await DownloadSettings.loadBookMetadata('one', supportDirectory: root), isEmpty);
  });

  test('selected tags persist independently for multiple books', () async {
    await DownloadSettings.saveBookMetadata('one', {'titleTags': '["科幻","脑洞"]'}, supportDirectory: root);
    await DownloadSettings.saveBookMetadata('two', {'titleTags': '["恐怖"]'}, supportDirectory: root);
    expect((await DownloadSettings.loadBookMetadata('one', supportDirectory: root))['titleTags'], '["科幻","脑洞"]');
    expect((await DownloadSettings.loadBookMetadata('two', supportDirectory: root))['titleTags'], '["恐怖"]');
    expect(await DownloadSettings.loadBookMetadata('three', supportDirectory: root), isEmpty);
  });

  test('native title layout survives storage and leaves body settings intact', () async {
    final defaults = const DownloadEpubOptions();
    final json = defaults.toJson();
    json['titlePage'] = {...defaults.titlePage.toJson(),
      'layout': const TitlePageLayout().withValue('footerSize', 20).withValue('upperOffset', 25).toJson()};
    final options = DownloadEpubOptions.fromJson(json);
    await DownloadSettings.save(options, supportDirectory: root);
    final loaded = await DownloadSettings.load(supportDirectory: root);
    expect(loaded.titlePage.layout.toJson(), options.titlePage.layout.toJson());
    expect(loaded.typography.toJson(), defaults.typography.toJson());
  });

  test('combined deletion removes verified file and record, refuses changed file', () async {
    final file = File(p.join(root.path, 'combined.epub'));
    await file.writeAsString('original');
    final record = <String, dynamic>{'path': file.path, 'format': 'epub', 'status': '完成',
      'bytes': await file.length(), 'outputModified': await DownloadHistory.outputModified(file.path)};
    final first = await DownloadHistory.begin(record, supportDirectory: root);
    await DownloadHistory.deleteOutputAndRecord(first, supportDirectory: root);
    expect(await file.exists(), isFalse);
    expect(await DownloadHistory.list(supportDirectory: root), isEmpty);
    await file.writeAsString('different size content');
    final second = await DownloadHistory.begin(record, supportDirectory: root);
    await expectLater(DownloadHistory.deleteOutputAndRecord(second, supportDirectory: root), throwsStateError);
    expect(await file.exists(), isTrue);
    expect((await DownloadHistory.list(supportDirectory: root)).single['recordId'], second);
  });
}
