import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'review_checkpoint_storage_stub.dart' if (dart.library.io) 'review_checkpoint_storage_native.dart' as storage;

/// One task's bounded, locally stored, validated response pages. Never stores
/// headers, request parameters, credentials, or arbitrary source fields.
class ReviewCheckpoint {
  ReviewCheckpoint(this.key, this.pages, this.createdAt);
  final DateTime createdAt;
  final String key;
  final Map<String, dynamic> pages;
  static const maxBytes = 8 * 1024 * 1024;
  static const maxPages = 2000;
  static const ttl = Duration(hours: 24);
  static void configureDirectory(String path) => storage.configureDirectory(path);
  static Future<void> clearAll() => storage.clearAll();
  static Future<ReviewCheckpoint> open(String key) async {
    try {
      final raw = await storage.read(key);
      if (raw != null && utf8.encode(raw).length <= maxBytes) {
        final root = jsonDecode(raw);
        if (root is Map<String, dynamic> && root['version'] == 1 && root['key'] == key &&
            root['pages'] is Map<String, dynamic>) {
          final stamp = DateTime.tryParse(root['createdAt']?.toString() ?? '');
          final age = stamp == null ? null : DateTime.now().toUtc().difference(stamp);
          final pages = root['pages'] as Map<String, dynamic>;
          if (age != null && !age.isNegative && age < ttl && pages.length <= maxPages) {
            return ReviewCheckpoint(key, pages, stamp!);
          }
        }
      }
    } catch (_) { /* invalid/unavailable cache is not trusted */ }
    return ReviewCheckpoint(key, {}, DateTime.now().toUtc());
  }
  static String pageKey(List<Object?> parts) =>
    sha256.convert(utf8.encode(jsonEncode(parts))).toString();
  Map<String, dynamic>? readPage(String id) {
    final value = pages[id];
    return value is Map<String, dynamic> ? value : null;
  }
  void discard(String id) => pages.remove(id);
  // Only fields consumed by existing verified parsers are persisted.
  // The pagination cursor is needed for resumption, but is never logged.
  static const _fields = {
    '_qimao_book_source', 'fold_data', 'is_have',
    'data', 'book_id', 'chapter_id', 'paragraph_id', 'evaluates_info',
    'score', 'eval_people_count', 'eval_comment_count', 'positive_percent',
    'normal_percent', 'negative_percent', 'list', 'next_id', 'comment_list',
    'hot_zone', 'time_zone', 'comment_count', 'chapters', 'bubbles', 'p', 'c',
    'content', 'nickname', 'user_info', 'comment_id', 'like_count', 'eval_rating',
  };
  static Object? _project(Object? value, [int depth = 0]) {
    if (depth > 10) return null;
    if (value == null || value is num || value is bool || value is String) return value;
    if (value is List) return value.map((v) => _project(v, depth + 1)).toList();
    if (value is Map<String, dynamic>) {
      return <String, dynamic>{for (final e in value.entries)
        if (_fields.contains(e.key)) e.key: _project(e.value, depth + 1)};
    }
    return null;
  }
  Future<bool> savePage(String id, Map<String, dynamic> root) async {
    if (!pages.containsKey(id) && pages.length >= maxPages) return false;
    final projected = _project(root);
    final previous = pages[id];
    pages[id] = projected;
    try {
      final encoded = jsonEncode({'version': 1, 'key': key,
        'createdAt': createdAt.toIso8601String(), 'savedAt': DateTime.now().toUtc().toIso8601String(), 'pages': pages});
      if (utf8.encode(encoded).length > maxBytes) throw StateError('checkpoint capacity');
      await storage.write(key, encoded);
      return true;
    } catch (_) {
      if (previous == null) { pages.remove(id); } else { pages[id] = previous; }
      return false;
    }
  }
}
