import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

/// Detect lost, reordered or reassigned photos across ordinary and incremental
/// rounds. These are consistency checks, not signatures. Older EPUBs still
/// use their original path, owner, manifest and file checks.
abstract final class ReviewPhotoBinding {
  static const digestKey = 'data-maofan-sha256';
  static const _orderKey = 'data-maofan-photos';

  static String _fingerprint(XmlElement article) {
    final value = [
      article.getAttribute('data-maofan-review'),
      for (final image in article.findAllElements('img'))
        [
          image.getAttribute('src'),
          image.getAttribute('alt'),
          image.getAttribute(digestKey),
        ],
    ];
    return sha256.convert(utf8.encode(jsonEncode(value))).toString();
  }

  static void bind(XmlElement article) {
    article.setAttribute(_orderKey, _fingerprint(article));
  }

  static bool matches(XmlElement article) {
    final expected = article.getAttribute(_orderKey);
    if (expected == null) {
      return !article
          .findAllElements('img')
          .any((e) => e.getAttribute(digestKey) != null);
    }
    return expected == _fingerprint(article);
  }
}
