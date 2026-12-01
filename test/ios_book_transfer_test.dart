import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/core/ios_book_transfer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('lingmao/book_transfer');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  test('iOS transfer uses native bridge and verifies local file before completion', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final dir = await Directory.systemTemp.createTemp('transfer-bridge-test-');
    final path = '${dir.path}/book.zip';
    final methods = <String>[];
    addTearDown(() async {
      await IosBookTransfer.end();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      await dir.delete(recursive: true);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'download') {
        final args = call.arguments as Map;
        expect(args['path'], path);
        await File(path).writeAsBytes([1, 2, 3]);
        return path;
      }
      return null;
    });
    await IosBookTransfer.begin();
    await IosBookTransfer.download('https://example.invalid/book.zip', path, (_, _) {});
    await IosBookTransfer.end();
    expect(methods, ['begin', 'download', 'end']);
    expect(await File(path).length(), 3);
  });
  test('native completion without a file cannot report success', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final dir = await Directory.systemTemp.createTemp('transfer-missing-test-');
    addTearDown(() async {
      await IosBookTransfer.end();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      await dir.delete(recursive: true);
    });
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'download' ? 'missing' : null);
    await IosBookTransfer.begin();
    await expectLater(IosBookTransfer.download('https://example.invalid/book.zip', '${dir.path}/missing.zip', (_, _) {}), throwsStateError);
  });
}
