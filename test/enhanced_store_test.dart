import 'dart:io';
import 'dart:convert';
import 'package:swiftcat_downloader/enhanced/epub_configuration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/export_store.dart';
import 'package:swiftcat_downloader/enhanced/txt_exporter.dart';
void main() {
  group('存储边界与损坏恢复', () {
    late Directory root;
    late ExportStore store;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('store-boundary-');
      store = ExportStore(root);
    });
    tearDown(() async { await root.delete(recursive: true); });

    test('缺失设置和封面返回默认值，不创建文件', () async {
      expect((await store.loadTxt()).toJson(), const TxtConfiguration().toJson());
      expect((await store.loadEpub()).toJson(), const EpubConfiguration().toJson());
      expect(await store.loadPreferences(), isEmpty);
      expect(await store.loadCover('missing'), isNull);
      expect(await store.loadDefaultCover(), isNull);
      await store.removeCover('missing');
      expect(await root.list().toList(), isEmpty);
    });
    test('重复保存设置以及无效配置不能破坏旧设置', () async {
      await store.saveTxt(const TxtConfiguration(indent: 'old'));
      await store.saveTxt(const TxtConfiguration(indent: 'new', bom: true));
      await expectLater(store.saveTxt(const TxtConfiguration(paragraphGap: -1)), throwsArgumentError);
      final saved = await ExportStore(root).loadTxt();
      expect(saved.indent, 'new');
      expect(saved.bom, isTrue);
      expect((await root.list().toList()).whereType<Directory>(), isEmpty);
    });
    test('配置损坏不静默重置或覆写', () async {
      final file = File('${root.path}/txt-settings-v1.json');
      for (final invalid in ['{', '[]', '{"version":99}']) {
        await file.writeAsString(invalid);
        await expectLater(store.loadTxt(), throwsFormatException);
        expect(await file.readAsString(), invalid);
      }
    });
    test('偏好嵌套数据重启读取和版本校验', () async {
      final values = <String, dynamic>{'mode': 'both', 'flags': [true, false],
        'nested': {'nullable': null, 'count': 3}};
      await store.savePreferences(values);
      expect(await ExportStore(root).loadPreferences(), values);
      await File('${root.path}/export-preferences-v1.json').writeAsString(
        jsonEncode({'version': 2, 'values': values}));
      await expectLater(store.loadPreferences(), throwsFormatException);
    });
    test('导出拒绝空集合和路径逃逸，失败不留下目录', () async {
      await expectLater(store.writeExport({}), throwsArgumentError);
      for (final name in ['../escape.txt', '/absolute.txt', 'nested/a.txt',
        r'nested\a.txt', '.', '..']) {
        await expectLater(store.writeExport({name: [1]}), throwsArgumentError);
      }
      expect(await root.list().toList(), isEmpty);
    });
    test('含NUL文件名在创建目录之前拒绝', () async {
      await expectLater(store.writeExport({'ok.txt': [1], 'bad\u0000.txt': [2]}), throwsArgumentError);
      expect(await root.list().toList(), isEmpty);
    });
    test('并发导出互不覆盖且字节原样保存', () async {
      final dirs = await Future.wait(List.generate(8,
        (i) => store.writeExport({'same.txt': [0, i, 255]})));
      expect(dirs.map((d) => d.path).toSet().length, 8);
      for (var i = 0; i < dirs.length; i++) {
        expect(await File('${dirs[i].path}/same.txt').readAsBytes(), [0, i, 255]);
      }
    });
    test('PNG封面跨实例读取、默认与单书隔离和删除', () async {
      final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==');
      await store.setDefaultCover(png);
      await store.saveCover('../book', png);
      final reopened = ExportStore(root);
      expect(await reopened.loadCover('../book'), png);
      expect(await reopened.loadDefaultCover(), png);
      expect(await reopened.loadCover('other'), isNull);
      await reopened.removeCover('../book');
      expect(await reopened.loadCover('../book'), isNull);
      expect(await reopened.loadDefaultCover(), png);
    });
    test('非法封面、空ID和超限封面拒绝且不写入', () async {
      await expectLater(store.saveCover('book', [1,2,3]), throwsFormatException);
      await expectLater(store.saveCover(' ', [1,2,3]), throwsArgumentError);
      await expectLater(store.setDefaultCover(List.filled(20 * 1024 * 1024 + 1, 0)), throwsArgumentError);
      expect(await root.list().toList(), isEmpty);
    });
    test('EPUB设置持久化包含版本封装且非法保存保留原值', () async {
      await store.saveEpub(EpubConfiguration.compact);
      final file = File('${root.path}/epub-settings-v1.json');
      expect(jsonDecode(await file.readAsString()), {
        'version': 1, 'configuration': EpubConfiguration.compact.toJson(),
      });
      expect((await ExportStore(root).loadEpub()).toJson(), EpubConfiguration.compact.toJson());
      await expectLater(store.saveEpub(const EpubConfiguration(fontSize: 0)), throwsArgumentError);
      expect((await store.loadEpub()).toJson(), EpubConfiguration.compact.toJson());
      await store.saveEpub(EpubConfiguration.loose);
      expect((await store.loadEpub()).toJson(), EpubConfiguration.loose.toJson());
      expect((await root.list().toList()).whereType<Directory>(), isEmpty);
    });
    test('EPUB未知版本、错误封装和损坏JSON拒绝且保留文件', () async {
      final file = File('${root.path}/epub-settings-v1.json');
      for (final text in ['{', '[]', '{}', '{"version":2,"configuration":{}}',
        '{"version":1,"configuration":[]}', '{"version":1,"configuration":null}']) {
        await file.writeAsString(text);
        await expectLater(store.loadEpub(), throwsFormatException);
        expect(await file.readAsString(), text);
      }
      await file.writeAsString('{"version":1,"configuration":{"fontSize":"large"}}');
      await expectLater(store.loadEpub(), throwsArgumentError);
    });
    test('文件名设备名、尾点、首尾空白和字节超限提前拒绝', () async {
      for (final name in ['', ' x.txt', 'x.txt ', 'x.', 'CON', 'nul.txt',
        'LPT9.txt', 'a:b.txt', '${'a' * 241}', '${'章' * 81}']) {
        await expectLater(store.writeExport({name: [1]}), throwsArgumentError);
      }
      expect(await root.list().toList(), isEmpty);
      final boundary = '章' * 80;
      final folder = await store.writeExport({boundary: [0,255]});
      expect(await File('${folder.path}/$boundary').readAsBytes(), [0,255]);
    });
    // This JPEG contract intentionally exposes the remaining signature-only validation.
    test('回归：截断JPEG魔数不能冒充有效图片', () async {
      await expectLater(store.saveCover('book', [255,216,255,0]), throwsFormatException);
      expect(await store.loadCover('book'), isNull);
    });
    test('回归：大小写不敏感文件系统别名必须提前拒绝', () async {
      await expectLater(store.writeExport({'Book.txt': [1], 'book.txt': [2]}), throwsArgumentError);
      expect(await root.list().toList(), isEmpty);
    });
  });
  test('设置重启读取与冲突隔离', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    try {
      final store = ExportStore(dir);
      await store.saveTxt(const TxtConfiguration(indent: '  '));
      expect((await ExportStore(dir).loadTxt()).indent, '  ');
      final first = await store.writeExport({'book.txt':[1,2]});
      final second = await store.writeExport({'book.txt':[3]});
      expect(first.path, isNot(second.path));
      expect(await File('${first.path}/book.txt').readAsBytes(), [1,2]);
      await expectLater(store.writeExport({'../escape.txt':[0]}), throwsArgumentError);
    } finally { await dir.delete(recursive:true); }
  });
}
