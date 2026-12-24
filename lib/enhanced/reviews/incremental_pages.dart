import 'dart:async';
import 'dart:isolate';

import 'long_review_store.dart';

typedef _Rows = List<Map<String, Object?>>;
typedef _Request = (SendPort, String, int);

/// Only plain data crosses isolates. The plugin and its read transaction stay
/// on the owner isolate. A worker can have only one SELECT page in flight.
class IncrementalPages {
  IncrementalPages._(this._owner, this.count);
  final SendPort _owner;
  final int count;
  bool _cancelled = false;

  void check() {
    if (_cancelled) throw StateError('合并已取消，原文件与临时评论保留');
  }

  void progress(String label) => _owner.send(label);

  Future<List<Map<String, Object?>>> fetch(String chapter, int cursor) async {
    check();
    final result = ReceivePort();
    try {
      _owner.send((result.sendPort, chapter, cursor));
      final data = await result.first;
      check();
      if (data is! _Rows) throw StateError('读取本地评论失败，原书与任务保留');
      return data;
    } finally {
      result.close();
    }
  }

  static Future<T> _launch<T>(
    SendPort parent,
    int count,
    Future<T> Function(IncrementalPages) build,
  ) => Isolate.run(() async {
    final pages = IncrementalPages._(parent, count);
    final control = ReceivePort();
    control.listen((_) => pages._cancelled = true);
    parent.send(control.sendPort);
    try {
      return await build(pages);
    } finally {
      control.close();
    }
  }, debugName: 'maofan-epub-incremental');

  static Future<T> run<T>(
    LongReviewStore store,
    String book,
    Future<T> Function(IncrementalPages) build, {
    void Function(String)? onProgress,
    bool Function()? cancelled,
  }) => store.readSnapshot((db) async {
    final count =
        (await db.rawQuery('SELECT COUNT(*) AS n FROM records WHERE book=?', [
              book,
            ])).single['n']
            as int;
    final requests = ReceivePort();
    Timer? timer;
    requests.listen((message) async {
      if (message is SendPort) {
        if (cancelled != null) {
          timer = Timer.periodic(const Duration(milliseconds: 100), (tick) {
            if (cancelled()) {
              tick.cancel();
              message.send(true);
            }
          });
        }
      } else if (message is String) {
        onProgress?.call(message);
      } else {
        final (port, chapter, cursor) = message as _Request;
        try {
          final rows = await db.rawQuery(
            'SELECT r.seq,r.payload,a.payload AS anchor_payload FROM records r '
            'LEFT JOIN anchors a ON r.anchor=a.key WHERE r.book=? '
            'AND r.chapter=? AND r.seq>? ORDER BY r.seq LIMIT 250',
            [book, chapter, cursor],
          );
          // sqflite can return lazy, plugin-specific query result views.
          port.send([for (final row in rows) Map<String, Object?>.of(row)]);
        } catch (_) {
          port.send(null);
        }
      }
    });
    try {
      return await _launch(requests.sendPort, count, build);
    } finally {
      timer?.cancel();
      requests.close();
    }
  });
}
