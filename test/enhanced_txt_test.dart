import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/models/book.dart';
import 'package:swiftcat_downloader/enhanced/txt_exporter.dart';

Book book(List<BookChapter> chapters) => Book(bookId: 'fixture', title: '测试&书',
  author: '测试作者', intro: '自有测试文本', wordsNum: 0, tags: '', imgUrl: '', catalog: chapters);
void main() {
  final a = BookChapter(id: 'a', title: '同名', sort: 1);
  final b = BookChapter(id: 'b', title: '同名', sort: 2);
  test('章节顺序、标题清洗、特殊字符与段落保留', () {
    final result = utf8.decode(const TxtExporter().merged(book([a,b]),
      {'b':'第二正文', 'a':'同名\r\n同名\r\n甲&乙<丙>\r\n\r\n下一段'}));
    expect(result.indexOf('甲&乙<丙>'), lessThan(result.indexOf('第二正文')));
    expect(result, contains('　　甲&乙<丙>\n\n　　下一段'));
    expect('同名'.allMatches(result).length, 2);
  });
  test('分章同名不会覆盖', () {
    final files = const TxtExporter().separate(book([a,b]), {'a':'正文甲','b':'正文乙'});
    expect(files.length, 2);
    expect(files.keys.first, '000001-同名.txt');
  });
  test('缺失、空章与重复稳定ID必须报错', () {
    expect(() => const TxtExporter().merged(book([a]), {}), throwsFormatException);
    expect(() => const TxtExporter().merged(book([a]), {'a':' '}), throwsFormatException);
    expect(() => const TxtExporter().merged(book([a,a]), {'a':'正文'}), throwsFormatException);
    expect(() => const TxtExporter().merged(book([a]), {'a':'同名'}), throwsFormatException);
  });
  test('CRLF和UTF8 BOM', () {
    final bytes = const TxtExporter(TxtConfiguration(newline: '\r\n', bom: true))
      .merged(book([a]), {'a':'甲\n乙'});
    expect(bytes.take(3), [239,187,191]);
    expect(utf8.decode(bytes.skip(3).toList()).replaceAll('\r\n',''), isNot(contains('\n')));
  });
  test('配置序列化和版本拒绝', () {
    final config = TxtConfiguration.fromJson(jsonDecode(jsonEncode(const TxtConfiguration().toJson())) as Map<String,dynamic>);
    expect(config.indent, '　　');
    expect(() => TxtConfiguration.fromJson({'version': 2}), throwsFormatException);
  });
  test('文件名模板与路径安全', () {
    expect(renderFilename('{书名} - {作者}', {'书名':'../甲:乙','作者':'丙'}), '.._甲_乙 - 丙');
    expect(safeExportName('CON'), '_CON');
    expect(safeExportName('..'), '未命名');
    expect(() => renderFilename('{无效}', {}), throwsFormatException);
  });
  test('完整配置往返保留所有选项', () {
    const original = TxtConfiguration(titleTemplate: '{章节序号}:{章节ID}:{章节标题}',
      separator: '\r\n===\r\n', indent: '--', newline: '\r\n', paragraphGap: 0,
      metadata: false, removeRepeatedTitle: false, bom: true);
    expect(TxtConfiguration.fromJson(original.toJson()).toJson(), original.toJson());
  });
  test('非法换行和间距在合并与分章入口均拒绝', () {
    for (final config in [const TxtConfiguration(newline: '\r'),
      const TxtConfiguration(paragraphGap: -1), const TxtConfiguration(paragraphGap: 9)]) {
      final exporter = TxtExporter(config);
      expect(() => exporter.merged(book([a]), {'a': '正文'}), throwsArgumentError);
      expect(() => exporter.separate(book([a]), {'a': '正文'}), throwsArgumentError);
    }
  });
  test('空目录、空ID和仅标题的分章输入拒绝', () {
    expect(() => const TxtExporter().separate(book([]), {}), throwsFormatException);
    expect(() => const TxtExporter().separate(book([
      BookChapter(id: '', title: '空ID', sort: 0)]), {'': '正文'}), throwsFormatException);
    expect(() => const TxtExporter().separate(book([a]), {'a': '同名\r同名'}), throwsFormatException);
  });
  test('关闭元数据与去重、零间距、更新时间和目录序号', () {
    const exporter = TxtExporter(TxtConfiguration(metadata: false,
      removeRepeatedTitle: false, paragraphGap: 0, indent: '',
      titleTemplate: '{章节序号}|{章节ID}|{章节标题}', separator: '\nEND\n'));
    final text = utf8.decode(exporter.merged(book([b,a]),
      {'a': '甲', 'b': '同名\r乙'}, updated: {'b': '2026-11-24'}));
    expect(text, '1|b|同名\n2026-11-24\n\n同名\n乙\nEND\n2|a|同名\n\n甲');
  });
  test('分章BOM各一份且正文CRLF不含孤立换行', () {
    final files = const TxtExporter(TxtConfiguration(bom: true, newline: '\r\n'))
      .separate(book([a,b]), {'a': '甲\r乙', 'b': '丙\n丁'});
    for (final bytes in files.values) {
      expect(bytes.take(3), [239,187,191]);
      final text = utf8.decode(bytes.skip(3).toList());
      expect(text, isNot(contains('\uFEFF')));
      expect(text.replaceAll('\r\n', ''), isNot(contains(RegExp(r'[\r\n]'))));
    }
  });
  test('可选空字段、设备名和Unicode标量保持', () {
    expect(renderFilename('{书名}{原名}', {'书名': '书', '原名': null}), '书');
    expect(safeExportName('nul.txt'), '_nul.txt');
    expect(safeExportName('LPT9'), '_LPT9');
    final emoji = safeExportName('😀' * 101);
    expect(emoji, '😀' * 45);
    expect(utf8.encode(emoji).length, 180);
    expect(safeExportName('${'a' * 179}😀'), 'a' * 179);
    expect(safeExportName('章' * 100), '章' * 60);
  });
  test('未知章节模板字段在导出前拒绝', () {
    const exporter = TxtExporter(TxtConfiguration(titleTemplate: '{unknown}'));
    expect(() => exporter.merged(book([a]), {'a': '正文'}), throwsArgumentError);
    expect(() => exporter.separate(book([a]), {'a': '正文'}), throwsArgumentError);
  });
  // The title substitution and trailing-dot contracts expose remaining defects.
  test('回归：标题字段值不得再次作为模板展开', () {
    final chapter = BookChapter(id: 'real-id', title: '原文{章节ID}', sort: 0);
    final text = utf8.decode(const TxtExporter(TxtConfiguration(metadata: false))
      .merged(book([chapter]), {'real-id': '正文'}));
    expect(text, startsWith('原文{章节ID}\n'));
  });
  test('回归：截断后仍不得以点结尾', () {
    expect(safeExportName('${'a' * 179}.z'), isNot(endsWith('.')));
  });
  test('回归：实际分章文件名符合255字节文件系统限制', () {
    final chapter = BookChapter(id: 'long', title: '章' * 120, sort: 0);
    final name = const TxtExporter().separate(book([chapter]), {'long': '正文'}).keys.single;
    expect(utf8.encode(name).length, lessThanOrEqualTo(255));
  });
  test('大型目录5000章不丢失', () {
    final chapters = List.generate(5000, (i) => BookChapter(id:'$i',title:'章节$i',sort:i));
    final files = const TxtExporter().separate(book(chapters), {for(final c in chapters) c.id:'正文${c.id}'});
    expect(files.length, 5000);
  });
}
