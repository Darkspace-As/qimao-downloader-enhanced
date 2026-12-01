import 'dart:convert';
import '../models/book.dart';

/// Offline-only: callers supply lawfully obtained text. No network requests.
class TxtConfiguration {
  final String titleTemplate, separator, indent, newline;
  final int paragraphGap;
  final bool metadata, removeRepeatedTitle, bom;
  const TxtConfiguration({this.titleTemplate = '{章节标题}',
    this.separator = '\n\n---\n\n', this.indent = '　　',
    this.newline = '\n', this.paragraphGap = 1, this.metadata = true,
    this.removeRepeatedTitle = true, this.bom = false});

  Map<String, dynamic> toJson() => {'version': 1, 'titleTemplate': titleTemplate,
    'separator': separator, 'indent': indent, 'newline': newline,
    'paragraphGap': paragraphGap, 'metadata': metadata,
    'removeRepeatedTitle': removeRepeatedTitle, 'bom': bom};
  factory TxtConfiguration.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) throw const FormatException('不支持的 TXT 设置版本');
    final c = TxtConfiguration(titleTemplate: j['titleTemplate'] as String,
      separator: j['separator'] as String, indent: j['indent'] as String,
      newline: j['newline'] as String, paragraphGap: j['paragraphGap'] as int,
      metadata: j['metadata'] as bool,
      removeRepeatedTitle: j['removeRepeatedTitle'] as bool, bom: j['bom'] as bool);
    c.validate();
    return c;
  }
  void validate() {
    for (final match in RegExp(r'\{([^{}]+)\}').allMatches(titleTemplate)) {
      if (!{'章节标题', '章节序号', '章节ID'}.contains(match[1])) {
        throw ArgumentError('未知章节标题字段: ${match[1]}');
      }
    }
    if (newline != '\n' && newline != '\r\n') throw ArgumentError('换行符仅支持 LF/CRLF');
    if (paragraphGap < 0 || paragraphGap > 8) throw ArgumentError('段落间距须为 0–8');
  }
}

String safeExportName(String value) {
  var s = value.replaceAll(RegExp(r'[\x00-\x1f\x7f/\\:*?"<>|]'), '_')
      .trim().replaceAll(RegExp(r'[. ]+$'), '');
  if (s.isEmpty || s == '.' || s == '..') s = '未命名';
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)', caseSensitive: false).hasMatch(s)) s = '_$s';
  final result = StringBuffer();
  var byteCount = 0;
  for (final rune in s.runes) {
    final character = String.fromCharCode(rune);
    final size = utf8.encode(character).length;
    if (byteCount + size > 180) break;
    result.write(character);
    byteCount += size;
  }
  final cleaned = result.toString().replaceAll(RegExp(r'[. ]+$'), '');
  return cleaned.isEmpty ? '未命名' : cleaned;
}

String renderFilename(String template, Map<String, String?> fields) =>
    safeExportName(template.replaceAllMapped(RegExp(r'\{([^{}]+)\}'), (m) {
      if (!fields.containsKey(m[1])) throw FormatException('未知文件名字段: ${m[1]}');
      return fields[m[1]] ?? '';
    }));

class TxtExporter {
  final TxtConfiguration config;
  const TxtExporter([this.config = const TxtConfiguration()]);

  List<BookChapter> _validate(Book book, Map<String, String> contents) {
    config.validate();
    if (book.catalog.isEmpty) throw const FormatException('没有待导出章节');
    final seen = <String>{};
    for (final c in book.catalog) {
      if (c.id.isEmpty || !seen.add(c.id)) throw FormatException('章节 ID 为空或重复: ${c.id}');
      if (!contents.containsKey(c.id) || contents[c.id]!.trim().isEmpty) {
        throw FormatException('章节缺失或为空: ${c.title} (${c.id})');
      }
    }
    // Preserve supplied catalog order, never map iteration order.
    return book.catalog;
  }

  String _chapter(BookChapter c, String text, int index, Map<String, String> updated) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n')
      .split('\n').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    if (config.removeRepeatedTitle) {
      while (lines.isNotEmpty && lines.first == c.title.trim()) { lines.removeAt(0); }
    }
    if (lines.isEmpty) throw FormatException('章节没有正文: ${c.id}');
    final title = config.titleTemplate.replaceAllMapped(
      RegExp(r'\{(章节标题|章节序号|章节ID)\}'),
      (m) => {'章节标题': c.title, '章节序号': '$index', '章节ID': c.id}[m[1]]!);
    final time = updated[c.id];
    final body = lines.map((p) => '${config.indent}$p').join('\n' * (config.paragraphGap + 1));
    return '$title\n${time == null ? '' : '$time\n'}\n$body';
  }
  List<int> _encode(String text) => [if (config.bom) ...[239,187,191],
    ...utf8.encode(text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll('\n', config.newline))];

  List<int> merged(Book book, Map<String, String> contents,
      {Map<String, String> updated = const {}}) {
    final chapters = _validate(book, contents);
    final header = config.metadata ? '书名: ${book.title}\n作者: ${book.author}\n书籍 ID: ${book.bookId}\n简介: ${book.intro}\n\n' : '';
    return _encode(header + [for (var i=0;i<chapters.length;i++)
      _chapter(chapters[i], contents[chapters[i].id]!, i+1, updated)].join(config.separator));
  }

  Map<String, List<int>> separate(Book book, Map<String, String> contents,
      {Map<String, String> updated = const {}}) {
    final chapters = _validate(book, contents);
    return {for (var i=0;i<chapters.length;i++)
      '${(i+1).toString().padLeft(6, '0')}-${safeExportName(chapters[i].title)}.txt':
        _encode(_chapter(chapters[i], contents[chapters[i].id]!, i+1, updated))};
  }
}
