import 'dart:convert';

/// Optional local text used only by the independent review page.
/// Explicit paragraph arrays preserve anchor indexes; content is split on
/// normalized line endings, including empty lines (never silently reindexed).
class ReviewToolsBody {
  final String bookId;
  final String? title, author;
  final Map<String, String> titles;
  final Map<String, List<String>> chapters;
  ReviewToolsBody._(this.bookId, this.chapters, this.title, this.author, this.titles);

  factory ReviewToolsBody.parse(String source) {
    final value = jsonDecode(source.replaceFirst(RegExp('^\uFEFF'), ''));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('正文 JSON 根节点须为对象');
    }
    if (value['bookId'] != null && value['id'] != null && value['bookId'] != value['id']) {
      throw const FormatException('正文 bookId 与 id 不一致');
    }
    final bookId = value['bookId'] ?? value['id'];
    if (bookId is! String || bookId.trim().isEmpty) {
      throw const FormatException('正文 bookId（或 id）必须为非空字符串');
    }
    final rows = value['chapters'];
    if (rows is! List || rows.isEmpty) {
      throw const FormatException('正文 chapters 必须为非空数组');
    }
    for (final key in ['title', 'author']) {
      if (value[key] != null && value[key] is! String) {
        throw FormatException('$key 必须是字符串');
      }
    }
    final chapters = <String, List<String>>{};
    final titles = <String, String>{};
    for (final row in rows) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('正文章节必须为对象');
      }
      final id = row['id'];
      if (id is! String || id.trim().isEmpty || chapters.containsKey(id)) {
        throw const FormatException('正文章节 id 须非空且唯一');
      }
      if (row['title'] != null && row['title'] is! String) {
        throw const FormatException('章节 title 必须是字符串');
      }
      if (row['title'] is String) titles[id] = row['title'] as String;
      final paragraphs = row['paragraphs'];
      final content = row['content'];
      if (paragraphs != null && content != null) {
        throw const FormatException('每章 paragraphs 与 content 只能提供一种');
      }
      if (paragraphs is List && paragraphs.every((p) => p is String)) {
        chapters[id] = List<String>.unmodifiable(paragraphs.cast<String>());
      } else if (paragraphs == null && content is String) {
        chapters[id] = List<String>.unmodifiable(
          content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n'),
        );
      } else {
        throw const FormatException('每章须提供字符串数组 paragraphs 或字符串 content');
      }
    }
    return ReviewToolsBody._(bookId, Map.unmodifiable(chapters),
      value['title'] as String?, value['author'] as String?, Map.unmodifiable(titles));
  }
}
