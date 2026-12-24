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
  static int _dirty=0;
  static const _critical={'http.failure','http.businessError','collect.networkStop','collect.end','continuous.batchEnd',
    'continuous.end','continuous.export','continuous.workspaceFailed','download.failed','task.failed',
    'book.previewEnd','fanqie.book.end','fanqie.book.failure'};
  static Future<void> _writeBuffered() async {
    if(_dirty==0)return;
    try{await storage.writeLog(_lines.join('\n'));_dirty=0;}catch(_){}
  }
  static Future<void> flush() {
    final operation=_pending.then((_) async {await _load();await _writeBuffered();});
    _pending=operation.catchError((Object _){});
    return operation;
  }
  static Future<void> _load() async {
    if (_loaded) return;
    try {
      final saved = await storage.readLog();
      for (final line in saved.split('\n').reversed.take(limit).toList().reversed) {
        try {
          final row = jsonDecode(line);
          if (row is! Map<String, dynamic> || row['event'] is! String) continue;
          final clean = _encode(row['event'] as String, row, saved: true);
          _lines.add(clean);
          if (clean != line) _dirty++;
        } on FormatException { /* Never export unparsed legacy text. */ }
      }
    } catch (_) { /* keep diagnostics available in memory */ }
    _loaded = true;
  }
  // Reapply the same filter to pre-upgrade JSONL before exposing it to
  // the diagnostics screen or exporter. Never accept arbitrary nested data.
  static String _encode(String event, Map<String, Object?> fields, {bool saved = false}) {
    final time = saved ? DateTime.tryParse(fields['time']?.toString() ?? '') : null;
    final row = <String, Object?>{
      'time': (time ?? DateTime.now()).toUtc().toIso8601String(),
      'event': event,
    };
    const labels = {'revision', 'mode', 'entry', 'stage', 'source', 'stopReason',
      'classification', 'bookCompletion', 'schema', 'reason', 'kind', 'label'};
    const sensitive = {'id','bookid','chapterid','paragraphid','reviewid','commentid',
      'userid','itemid','token','authorization','cookie','credentials','signature'};
    final shape = RegExp(r'^(null|object|string|number|boolean|other|missing|list\([0-9]+\))$');
    for (final entry in fields.entries) {
      final key = entry.key, value = entry.value;
      if (sensitive.contains(key.toLowerCase().replaceAll('_', ''))) continue;
      if (key == 'endpoint') {
        if (value is String && RegExp(r'^/api/v[0-9]+/[a-z/-]+$').hasMatch(value)) row[key] = value;
      } else if (key == 'cursor') {
        if (const {'invalid','missing','present'}.contains(value)) row[key] = value;
      } else if (key == 'businessCode') {
        row[key] = value == '44010102' ? value : 'unknown';
      } else if (key == 'kind' && event.endsWith('.formatError')) {
        row[key] = 'invalid_format';
      } else if (value is num || value is bool || value == null) {
        if (key != 'time' && key != 'event') row[key] = value;
      } else if (value is String && labels.contains(key) && value.length <= 80) {
        row[key] = value;
      } else if (event == 'http.shape') {
        if (value is String && shape.hasMatch(value)) row[key] = value;
        if (value is Map && (key.startsWith('pagination.') || key == 'rootPagination')) {
          row[key] = {for (final item in value.entries)
            if (item.value is String && shape.hasMatch(item.value as String)) item.key: item.value};
        }
      }
    }
    return jsonEncode(row);
  }
  static void record(String event, Map<String, Object?> fields) {
    final line = _encode(event, fields);
    _pending = _pending.then((_) async {
      await _load();
      _lines.add(line);
      if (_lines.length > limit) _lines.removeRange(0, _lines.length - limit);
      _dirty++;
      if(_dirty>=20||_critical.contains(event))await _writeBuffered();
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
    // Record only pagination-like field names and types. No raw values,
    // IDs, URLs, response bodies, or arbitrary user-controlled field names.
    Map<String, String> paginationFields(Map value) {
      const known = {'next_id', 'nextId', 'next_cursor', 'nextCursor', 'cursor',
        'next_page', 'nextPage', 'page', 'page_no', 'page_num', 'page_size',
        'pageSize', 'pageNo', 'has_more', 'hasMore', 'is_end', 'isEnd',
        'total', 'total_count', 'totalCount', 'total_pages', 'pagination',
        'page_info', 'pageInfo', 'paging', 'more', 'offset', 'limit'};
      return {for (final key in known)
        if (value.containsKey(key)) key: _shape(value[key])};
    }
    fields['rootPagination'] = paginationFields(root);
    if (data is Map) {
      fields['dataPagination'] = paginationFields(data);
      for (final key in ['head_info', 'fold_data']) {
        final nested = data[key];
        if (nested is Map) fields['pagination.$key'] = paginationFields(nested);
      }
      for (final key in ['pagination', 'page_info', 'pageInfo', 'paging']) {
        final nested = data[key];
        if (nested is Map) fields['pagination.$key'] = paginationFields(nested);
      }
    }
    record('http.shape', fields);
  }
  static Future<String> read() async { await flush(); return _lines.join('\n'); }
  /// A fresh, local UTF-8 text snapshot; JSONL lines remain machine-readable.
  static Future<({String fileName, List<int> bytes})?> exportText({DateTime? now}) async {
    final value = await read();
    if (value.trim().isEmpty) return null;
    final stamp = (now ?? DateTime.now()).toUtc().toIso8601String()
      .replaceAll(':', '-').replaceAll('.', '-');
    return (fileName: 'maofan-diagnostics-$stamp.txt', bytes: utf8.encode('$value\n'));
  }
  static Future<void> clear() async {
    final operation = _pending.then((_) async {
      await _load();
      await storage.writeLog('');
      _lines.clear();
      _dirty=0;
    });
    _pending = operation.catchError((Object _) {});
    await operation;
  }
}
