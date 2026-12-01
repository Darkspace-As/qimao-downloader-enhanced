import 'dart:io';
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
}
