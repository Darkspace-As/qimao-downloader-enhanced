import 'dart:convert';
import '../../enhanced/cover_optimizer.dart';
import '../../enhanced/epub3_exporter.dart';

String? optionalImportText(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('$key 必须为字符串');
  return value;
}

/// Deliberately accepts only timezone-qualified extended ISO 8601 timestamps.
/// Validate components before DateTime.parse, which otherwise normalizes overflow.
DateTime? strictImportTimestamp(dynamic input) {
  if (input == null) return null;
  if (input is! String) throw const FormatException('updated 必须是 ISO 时间字符串');
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,6}))?(Z|[+-]\d{2}:\d{2})$').firstMatch(input);
  if (match == null) throw const FormatException('updated 格式：2026-11-24T12:30:00Z 或带 ±HH:mm 时区，可含1–6位小数秒');
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final hour = int.parse(match[4]!);
  final minute = int.parse(match[5]!);
  final second = int.parse(match[6]!);
  if (year < 1 || month < 1 || month > 12 || day < 1 ||
      day > DateTime.utc(year, month + 1, 0).day || hour > 23 || minute > 59 || second > 59) {
    throw const FormatException('updated 日期或时分秒超出范围');
  }
  final zone = match[8]!;
  if (zone != 'Z') {
    final h = int.parse(zone.substring(1, 3));
    final m = int.parse(zone.substring(4, 6));
    if (h > 14 || m > 59 || (h == 14 && m != 0)) {
      throw const FormatException('updated 时区范围须在 ±14:00 内');
    }
  }
  return DateTime.parse(input).toUtc();
}

class OfflineEpubExtras {
  final List<EpubChapter> chapters;
  final String? copyright;
  const OfflineEpubExtras(this.chapters, this.copyright);
}

Future<OfflineEpubExtras> parseOfflineEpubExtras(Map<String, dynamic> root) async {
  const perImage = 5 * 1024 * 1024;
  const totalLimit = 20 * 1024 * 1024;
  var sourceTotal = 0;
  var decodedTotal = 0;
  var count = 0;
  final result = <EpubChapter>[];
  for (final raw in root['chapters'] as List) {
    final chapter = raw as Map<String, dynamic>;
    final images = <EpubIllustration>[];
    final illustrations = chapter['illustrations'];
    if (illustrations != null && illustrations is! List) {
      throw const FormatException('illustrations 必须为数组');
    }
    for (final rawImage in (illustrations as List? ?? const [])) {
      if (++count > 100) throw const FormatException('全书插图最多100张');
      if (rawImage is! Map<String, dynamic>) throw const FormatException('插图必须为对象');
      if (rawImage.keys.any((k) => !['base64', 'alt'].contains(k))) {
        throw const FormatException('插图只接受 base64 和 alt 字段，不支持路径或 URL');
      }
      final encoded = rawImage['base64'];
      if (encoded is! String || encoded.isEmpty || encoded.length > ((perImage + 2) ~/ 3) * 4) {
        throw const FormatException('插图 base64 为空或超过单张5MB限制');
      }
      // Canonical, padded base64 only; reject data URLs, whitespace and URL-safe variants.
      if (encoded.length % 4 != 0 || !RegExp(r'^[A-Za-z0-9+/]*={0,2}$').hasMatch(encoded)) {
        throw const FormatException('插图必须为标准带填充 base64，不含 data: 前缀');
      }
      final bytes = base64Decode(encoded);
      if (base64Encode(bytes) != encoded || bytes.length > perImage) {
        throw const FormatException('插图 base64 非规范或超过5MB');
      }
      sourceTotal += bytes.length;
      if (sourceTotal > totalLimit) throw const FormatException('全书插图原始字节总量超过20MB');
      final png = bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71;
      final jpg = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
      if (!png && !jpg) throw const FormatException('插图仅支持PNG/JPEG');
      final optimized = await optimizeCover(bytes, maxDimension: 1600);
      decodedTotal += optimized.length;
      if (optimized.length > perImage || decodedTotal > totalLimit) {
        throw const FormatException('插图优化后超过单张5MB或全书20MB限制');
      }
      images.add(EpubIllustration(bytes: optimized, alt: optionalImportText(rawImage, 'alt') ?? ''));
    }
    result.add(EpubChapter(id: (chapter['id'] as String).trim(),
      title: chapter['title'] as String, content: chapter['content'] as String,
      volume: optionalImportText(chapter, 'volume'),
      updated: strictImportTimestamp(chapter['updated']), illustrations: images));
  }
  return OfflineEpubExtras(result, optionalImportText(root, 'copyright'));
}
