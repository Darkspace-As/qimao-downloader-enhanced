import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/core/ios_book_transfer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('lingmao/book_transfer');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  test('Files export sends only the file path and distinguishes cancel, missing and failure', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    const path='/Documents/书.epub';
    final outcomes = [true,false];
    messenger.setMockMethodCallHandler(channel,(call) async {
      expect(call.method,'exportCopy');
      expect(call.arguments,{'path':path});
      if (outcomes.isEmpty) throw PlatformException(code:'busy');
      return outcomes.removeAt(0);
    });
    expect(await IosBookTransfer.exportCopy(path),isTrue);
    expect(await IosBookTransfer.exportCopy(path),isFalse);
    await expectLater(IosBookTransfer.exportCopy(path),throwsA(isA<PlatformException>()));
    messenger.setMockMethodCallHandler(channel,null);
    expect(await IosBookTransfer.exportCopy(path),isNull);
  });

  test('iOS transfer uses native bridge and verifies local file before completion', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final dir = await Directory.systemTemp.createTemp('transfer-bridge-test-');
    final path = '${dir.path}/book.zip';
    final nativeDir = await Directory.systemTemp.createTemp('native-transfer-test-');
    final nativePath = '${nativeDir.path}/book.zip';
    final methods = <String>[];
    addTearDown(() async {
      await IosBookTransfer.end();
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      await dir.delete(recursive: true);
      if (await nativeDir.exists()) await nativeDir.delete(recursive: true);
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'download') {
        final args = call.arguments as Map;
        expect(args.containsKey('path'), isFalse);
        await File(nativePath).writeAsBytes([1, 2, 3]);
        return nativePath;
      }
      return null;
    });
    await IosBookTransfer.begin();
    await IosBookTransfer.download('https://example.invalid/book.zip', path, (_, _) {});
    await IosBookTransfer.end();
    expect(methods, ['begin', 'download', 'end']);
    expect(await File(path).length(), 3);
    expect(await nativeDir.exists(), isFalse);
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
