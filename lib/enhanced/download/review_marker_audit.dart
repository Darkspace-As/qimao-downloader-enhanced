import 'dart:convert';
import 'package:xml/xml.dart';
import 'book_review_images.dart';

/// References are relative to EPUB/text. Check each shared asset once,
/// including markers in chapters untouched by the current supplement.
class ReviewMarkerAudit {
  final _references = <String>{};
  final _valid = <String>{};
  static final _name = RegExp(
    r'^images/comment-marker-(?:(\d+|empty)\.svg|custom\.png)$',
  );
  static bool isMarker(String href) => _name.hasMatch(href);

  // Source totals may be larger than the number included. A previous
  // round's total is historical only and never controls the new badge.
  static final _source = RegExp(r'^本段评论（(上次)?来源 (\d+) 条；已导出 (\d+) 条）$');
  static void group(XmlElement foot, XmlElement ref) {
    final rows = foot.childElements.where(
      (e) =>
          e.name.local == 'article' &&
          (e.getAttribute('class') ?? '').split(' ').contains('review'),
    );
    final count = rows.length;
    if (count == 0) throw StateError('段评脚注为空');
    if (rows.every((e) => e.getAttribute('data-maofan-review') == null)) return;
    final headings = foot.childElements.where((e) => e.name.local == 'h3');
    final heading = headings.length == 1 ? headings.single : null;
    if (heading == null ||
        (heading.getAttribute('id') ?? '').isEmpty ||
        heading.getAttribute('id') != foot.getAttribute('aria-labelledby') ||
        foot.getAttribute('epub:type') != 'footnote' ||
        ref.getAttribute('epub:type') != 'noteref' ||
        ref.getAttribute('role') != 'doc-noteref' ||
        foot.getAttribute('role') != 'doc-footnote' ||
        ref.getAttribute('aria-label') != '查看本段已收录的 $count 条段评') {
      throw StateError('段评脚注标题或辅助说明不符');
    }
    final title = heading.innerText;
    final source = _source.firstMatch(title);
    var visible = count;
    if (source != null) {
      final reported = int.tryParse(source[2]!);
      if (reported == null ||
          reported < 1 ||
          (source[1] == null && reported < count) ||
          source[3] != '$count') {
        throw StateError('段评脚注来源或写入数量不符');
      }
      if (source[1] == null) visible = reported;
    } else if (title != '本段评论（$count 条）' &&
        title != '本段评论（已导出 $count 条；来源总数未知）') {
      throw StateError('段评标题与实际写入数量不符');
    }
    final images = ref.childElements.where((e) => e.name.local == 'img');
    final displayed = ref.innerText.trim();
    if (images.isEmpty) {
      if (displayed != '[$visible]' && displayed != '[段评 $visible]') {
        throw StateError('段评文字入口数量不符');
      }
      return;
    }
    if (images.length != 1) throw StateError('段评标记重复');
    final src = images.single.getAttribute('src') ?? '';
    final label = src.startsWith('../')
        ? _name.firstMatch(src.substring(3))?.group(1)
        : null;
    if (label == null || label == 'empty') {
      final badges = ref.childElements.where(
        (e) => e.name.local == 'sup' || e.name.local == 'sub',
      );
      if (badges.length != 1 ||
          displayed != '$visible' ||
          badges.single.innerText != displayed) {
        throw StateError('段评角标数量不符');
      }
    } else if (label != '$visible' || displayed.isNotEmpty) {
      throw StateError('段评气泡数量不符');
    }
  }

  void reference(XmlElement ref) {
    for (final img in ref.findAllElements('img')) {
      final src = img.getAttribute('src') ?? '';
      if (!src.startsWith('../') || !isMarker(src.substring(3))) {
        throw StateError('段评标记图片路径无效');
      }
      final href = src.substring(3);
      final label = _name.firstMatch(href)![1];
      if (label != null &&
          label != 'empty' &&
          img.getAttribute('alt') != '段评 $label 条') {
        throw StateError('段评气泡说明与数字不符');
      }
      _references.add(href);
    }
  }

  void asset(String href, String? mime, List<int> bytes) {
    final label = _name.firstMatch(href)![1];
    if (label == null) {
      if (mime != 'image/png' ||
          bytes.length > 256 * 1024 ||
          !BookReviewImages.supportedBytes(bytes) ||
          bytes.first != 137) {
        throw StateError('自定义段评标记无效');
      }
    } else {
      if (mime != 'image/svg+xml' || bytes.length > 16384) {
        throw StateError('段评气泡类型无效');
      }
      final svg = XmlDocument.parse(utf8.decode(bytes));
      final text = svg.findAllElements('text');
      if (svg.rootElement.name.local != 'svg' ||
          text.length != 1 ||
          text.single.innerText != (label == 'empty' ? '' : label)) {
        throw StateError('段评气泡数字不符');
      }
    }
    _valid.add(href);
  }

  Iterable<String> get missing => _references.difference(_valid);
}
