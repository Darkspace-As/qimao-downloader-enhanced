import 'dart:convert';
import 'review.dart';

enum ReviewSort { original, hot, newest }

class ReviewExporter {
  static List<Review> select(Iterable<Review> reviews, {
    String? bookId, String? chapterId, ReviewSort sort = ReviewSort.original,
  }) {
    final rows = reviews.where((r) => (bookId == null || r.bookId == bookId) &&
      (chapterId == null || r.chapterId == chapterId)).toList();
    final indexed = rows.asMap().entries.toList();
    indexed.sort((a, b) {
      int order;
      switch (sort) {
        case ReviewSort.original: order = 0;
        case ReviewSort.hot: order = _descending(a.value.likes, b.value.likes);
        case ReviewSort.newest: order = _descending(a.value.time, b.value.time);
      }
      return order == 0 ? a.key.compareTo(b.key) : order;
    });
    return List.unmodifiable(indexed.map((e) => e.value));
  }

  static int _descending(Comparable<dynamic>? a, Comparable<dynamic>? b) {
    if (a == null) return b == null ? 0 : 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  static String toJson(Iterable<Review> reviews, {
    String? bookId, String? chapterId, ReviewSort sort = ReviewSort.original,
  }) => const JsonEncoder.withIndent('  ').convert({
    'version': 1,
    'reviews': select(reviews, bookId: bookId, chapterId: chapterId, sort: sort)
      .map((r) => r.toJson()).toList(),
  });

  /// 先逐字符编码，避免 HTML/链接/标题/表格/代码块注入及二次转义。
  static String escapeMarkdown(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final out = StringBuffer();
    for (final rune in normalized.runes) {
      if (rune == 10) {
        out.write('<br>');
      } else if (rune <= 32 || rune == 127 ||
          (rune >= 33 && rune <= 47) || (rune >= 58 && rune <= 64) ||
          (rune >= 91 && rune <= 96) || (rune >= 123 && rune <= 126)) {
        out.write('&#$rune;');
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString();
  }

  static String toMarkdown(Iterable<Review> reviews, {
    String? bookId, String? chapterId, ReviewSort sort = ReviewSort.original,
  }) {
    final out = StringBuffer('# 评论\n\n');
    final selected = select(reviews, bookId: bookId, chapterId: chapterId, sort: sort);
    for (var i = 0; i < selected.length; i++) {
      final r = selected[i];
      out.writeln('## ${i + 1} · ${r.type.name}\n');
      void field(String label, Object? value) {
        if (value != null) out.writeln('- $label：${escapeMarkdown(value.toString())}');
      }
      field('ID', r.id);
      field('来源', r.source);
      field('书籍', r.bookId);
      field('章节', r.chapterId);
      field('昵称', r.nickname);
      field('评分', r.rating);
      field('点赞', r.likes);
      field('时间', r.time?.toUtc().toIso8601String());
      field('父评论', r.parentId);
      if (r.anchor != null) {
        field('原段落下标', r.anchor!.index);
        field('原段落', r.anchor!.text);
        field('SHA256', r.anchor!.hash);
        field('前文', r.anchor!.previousText);
        field('后文', r.anchor!.nextText);
      }
      out.writeln();
      if (r.body != null) out.writeln('${escapeMarkdown(r.body!)}\n');
    }
    return out.toString();
  }
}
