import 'dart:convert';
import 'review_diagnostics_storage_stub.dart' if (dart.library.io) 'review_diagnostics_storage_native.dart' as storage;

/// Bounded local structural diagnostics; callers pass only fixed metadata.
/// No raw response values, text, credentials, query strings or cursor values.
class ReviewDiagnostics {
  static const limit = 400;
  static void configureDirectory(String path) => storage.configureDirectory(path);
  static final _lines = <String>[];
  static Future<void> _pending = Future<void>.value();
  static bool _loaded = false;
  static Future<void> _load() async {
    if (_loaded) return;
    try {
      final saved = await storage.readLog();
      _lines.addAll(saved.split('\n').where((line) => line.isNotEmpty).toList().reversed.take(limit).toList().reversed);
    } catch (_) { /* keep diagnostics available in memory */ }
    _loaded = true;
  }
  static void record(String event, Map<String, Object?> fields) {
    final line = jsonEncode({'time': DateTime.now().toUtc().toIso8601String(), 'event': event, ...fields});
    _pending = _pending.then((_) async {
      await _load();
      _lines.add(line);
      if (_lines.length > limit) _lines.removeRange(0, _lines.length - limit);
      try { await storage.writeLog(_lines.join('\n')); } catch (_) { /* no impact on download */ }
    });
  }
  static String _shape(Object? value) {
    if (value == null) return 'null';
    if (value is List) return 'list(${value.length})';
    if (value is Map) return 'object';
    if (value is String) return 'string';
    if (value is num) return 'number';
    if (value is bool) return 'boolean';
    return 'other';
  }
  static void responseShape(String endpoint, Map<String, dynamic> root, int bytes) {
    final fields = <String, Object?>{'endpoint': endpoint, 'bytes': bytes, 'data': _shape(root['data']), 'errors': _shape(root['errors']), 'code': _shape(root['code'])};
    final data = root['data'];
    if (data is Map) {
      for (final key in ['list', 'next_id', 'evaluates_info', 'comment_list', 'hot_zone', 'time_zone', 'chapters']) {
        fields[key] = data.containsKey(key) ? _shape(data[key]) : 'missing';
      }
      for (final zone in ['hot_zone', 'time_zone']) {
        final value = data[zone];
        if (value is Map) {
          fields['$zone.list'] = _shape(value['comment_list']);
          fields['$zone.cursor'] = _shape(value['next_id']);
        }
      }
    }
    record('http.shape', fields);
  }
  static Future<String> read() async { await _pending; await _load(); return _lines.join('\n'); }
  static Future<void> clear() async {
    final operation = _pending.then((_) async {
      await _load();
      await storage.writeLog('');
      _lines.clear();
    });
    _pending = operation.catchError((Object _) {});
    await operation;
  }
}
