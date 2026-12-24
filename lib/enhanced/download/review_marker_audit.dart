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
