import 'package:crypto/crypto.dart';
import '../epub3_exporter.dart';
import '../reviews/review.dart';

/// Local, authorized book and paragraph review pictures. No URL fetching, arbitrary files,
/// script execution or cross-source attachment matching.
class BookReviewImages {
  static const maxImageBytes = 5 * 1024 * 1024;
  static const maxTotalBytes = 8 * 1024 * 1024;

  static bool supportedBytes(List<int> bytes) {
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= 4 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 &&
        bytes[bytes.length - 2] == 255 && bytes.last == 217) {
      return true;
    }
    if(bytes.length < png.length)return false;
    for(var i=0;i<png.length;i++){
      if(bytes[i]!=png[i])return false;
    }
    return true;
  }

  /// Existing records bind to book reviews. An explicit chapterId instead
  /// requires a unique anchored paragraph review in that exact chapter.
  static Map<Review, List<EpubIllustration>> parse(Object? raw, Iterable<Review> rows,
      {required String source, required String bookId}) {
    if (raw == null) return const {};
    if (raw is! List || raw.length > 100) {
      throw const FormatException('评论图片资料格式无效或超限');
    }
    final byId = <(String?, String), List<Review>>{};
    for (final row in rows) {
      if (row.source != source || row.bookId != bookId || row.id == null) continue;
      if (row.type == ReviewType.book ||
          (row.type == ReviewType.paragraph && row.chapterId != null && row.anchor != null)) {
        (byId[(row.chapterId, row.id!)] ??= []).add(row);
      }
    }
    final result = <Review, List<EpubIllustration>>{};
    var total = 0;
    for (final value in raw) {
      if (value is! Map<String, dynamic> ||
          value.keys.any((k) => !const {'reviewId', 'images', 'chapterId'}.contains(k)) ||
          (value.containsKey('chapterId') && value['chapterId'] is! String) ||
          value['reviewId'] is! String || value['images'] is! List) {
        throw const FormatException('评论图片记录无效');
      }
      final matches = byId[(value['chapterId'] as String?, value['reviewId'] as String)];
      final images = value['images'] as List;
      if (matches == null || matches.length != 1 || result.containsKey(matches.single) ||
          images.isEmpty || images.length > 20) {
        throw const FormatException('图片必须绑定本书对应范围内唯一且已取得的评论 ID');
      }
      final decoded = <EpubIllustration>[];
      for (final encoded in images) {
        if (encoded is! String || encoded.length > ((maxImageBytes + 2) ~/ 3) * 4 ||
            encoded.isEmpty || encoded.length % 4 != 0 ||
            !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(encoded)) {
          throw const FormatException('图片仅接受有界 PNG/JPEG Base64 字节');
        }
        final image = EpubIllustration.fromBase64(encoded,
            alt: matches.single.type == ReviewType.book ? '书评图片' : '段评图片');
        final bytes = image.bytes;
        if (bytes.length > maxImageBytes || total + bytes.length > maxTotalBytes ||
            !supportedBytes(bytes)) {
          throw const FormatException('图片格式或容量无效');
        }
        total += bytes.length;
        decoded.add(image);
      }
      result[matches.single] = List.unmodifiable(decoded);
    }
    return Map.unmodifiable(result);
  }

  static Object _key(Review row) =>
    (row.source, row.bookId, row.type, row.chapterId, row.anchor?.hash,
      row.anchor?.index, row.id, row.body, row.rating);

  /// Bind to the actual Review objects passed to the renderer. Mutable likes
  /// or nickname do not change identity; changed text or rating does.
  static Map<Review, List<EpubIllustration>> rebind(
      Map<Review, List<EpubIllustration>> images, Iterable<Review> rows) {
    if (images.isEmpty) return const {};
    final indexed = {for (final entry in images.entries) _key(entry.key): entry.value};
    final result = <Review, List<EpubIllustration>>{};
    for (final row in rows) {
      if (row.id == null) continue;
      final matched = indexed[_key(row)];
      if (matched != null) result[row] = matched;
    }
    return Map.unmodifiable(result);
  }

  /// Attachments are ordered. A replay may have different backing storage.
  /// The writer revalidates every stored slice before committing the ZIP.
  static bool samePhotos(List<EpubIllustration> a, List<EpubIllustration> b) {
    if (identical(a,b)) return true;
    if (a.length != b.length) return false;
    String digest(EpubIllustration item) =>
        item.storage?.digest ?? sha256.convert(item.bytes).toString();
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (identical(x,y)) continue;
      if (x.byteLength != y.byteLength || digest(x) != digest(y)) return false;
    }
    return true;
  }

  static int count(Map<Review, List<EpubIllustration>> images) =>
    images.values.fold(0, (n, list) => n + list.length);
}
