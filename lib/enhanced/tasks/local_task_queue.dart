// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier, compute;
import 'package:path/path.dart' as p;

import '../../models/book.dart';
import '../../ui/screens/review_tools_body.dart';
import '../epub3_exporter.dart';
import '../txt_exporter.dart';

enum LocalTaskFormat { txt, epub }
enum LocalTaskStatus { queued, running, paused, completed, failed, canceled, interrupted }

class LocalTask {
  const LocalTask({
    required this.id, required this.title, required this.format,
    required this.createdAt, this.status = LocalTaskStatus.queued,
    this.attempts = 0, this.error,
  });
  final String id, title;
  final LocalTaskFormat format;
  final DateTime createdAt;
  final LocalTaskStatus status;
  final int attempts;
  final String? error;

  LocalTask change(LocalTaskStatus next, {int? attempts, String? error}) =>
      LocalTask(id: id, title: title, format: format, createdAt: createdAt,
        status: next, attempts: attempts ?? this.attempts, error: error);

  Map<String, dynamic> toJson() => {
    'version': 1, 'id': id, 'title': title, 'format': format.name,
    'createdAt': createdAt.toIso8601String(), 'status': status.name,
    'attempts': attempts, 'error': error,
  };

  factory LocalTask.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) throw const FormatException('不支持的任务版本');
    final id = json['id'] as String;
    if (!RegExp(r'^task-[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw const FormatException('任务 ID 非法');
    }
    final attempts = json['attempts'] as int;
    if (attempts < 0) throw const FormatException('任务次数非法');
    return LocalTask(id: id, title: json['title'] as String,
      format: LocalTaskFormat.values.byName(json['format'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String),
      status: LocalTaskStatus.values.byName(json['status'] as String),
      attempts: attempts, error: json['error'] as String?);
  }
}

const localTaskInputLimit = 10 * 1024 * 1024;
typedef LocalTaskGenerator = Future<Uint8List> Function(String source, LocalTaskFormat format);

ReviewToolsBody _parseBody(String source) {
  if (utf8.encode(source).length > localTaskInputLimit) {
    throw const FormatException('正文文件超过 10 MB');
  }
  final body = ReviewToolsBody.parse(source);
  if (body.chapters.length > 5000) {
    throw const FormatException('单个任务最多 5000 章');
  }
  if (body.title == null || body.title!.trim().isEmpty) {
    throw const FormatException('正文 title 必须为非空字符串');
  }
  for (final entry in body.chapters.entries) {
    if (entry.value.every((line) => line.trim().isEmpty)) {
      throw FormatException('章节缺少正文：${entry.key}');
    }
  }
  return body;
}

Uint8List generateLocalTask((String, LocalTaskFormat) input) {
  final body = _parseBody(input.$1);
  final title = body.title!;
  final author = body.author?.trim().isNotEmpty == true ? body.author! : '未提供作者';
  final ids = body.chapters.keys.toList();
  final contents = {for (final id in ids) id: body.chapters[id]!.join('\n')};
  final book = Book(bookId: body.bookId, title: title, author: author,
    intro: '', wordsNum: 0, tags: '', imgUrl: '',
    catalog: [for (var i = 0; i < ids.length; i++)
      BookChapter(id: ids[i], title: body.titles[ids[i]]?.trim().isNotEmpty == true ? body.titles[ids[i]]! : ids[i], sort: i)]);
  if (input.$2 == LocalTaskFormat.txt) {
    return Uint8List.fromList(const TxtExporter().merged(book, contents));
  }
  return Epub3Exporter().export(EpubBook(identifier: book.bookId,
    title: title, author: author, description: '',
    chapters: [for (final chapter in book.catalog)
      EpubChapter(id: chapter.id, title: chapter.title, content: contents[chapter.id]!)]));
}

Future<Uint8List> _generate(String source, LocalTaskFormat format) =>
    compute(generateLocalTask, (source, format));

/// One foreground worker. Pause/cancel are cooperative at the generation
/// boundary, before committing output. Restart never silently resumes work.
class LocalTaskQueue extends ChangeNotifier {
  LocalTaskQueue(this.root, {LocalTaskGenerator? generator})
      : _generator = generator ?? _generate;

  final Directory root;
  final LocalTaskGenerator _generator;
  final List<LocalTask> _tasks = [];
  Future<void> _tail = Future.value();
  bool _loaded = false, _enabled = false, _working = false, _closed = false;
  String? _activeId;
  String? _error;

  List<LocalTask> get tasks => List.unmodifiable(_tasks);
  bool get loaded => _loaded;
  bool get enabled => _enabled;
  bool get working => _working;
  String? get activeId => _activeId;
  String? get error => _error;

  void _notify() { if (!_closed) notifyListeners(); }
  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) {
      if (_closed) throw StateError('任务中心已关闭');
      return action();
    });
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Directory _dir(String id) => Directory(p.join(root.path, id));
  File _input(String id) => File(p.join(_dir(id).path, 'source.json'));
  File _meta(String id) => File(p.join(_dir(id).path, 'task.json'));
  File output(LocalTask task) => File(p.join(_dir(task.id).path, 'result.${task.format.name}'));
  LocalTask _find(String id) => _tasks.firstWhere((task) => task.id == id);

  Future<void> _writeMeta(LocalTask task) async {
    final file = _meta(task.id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(task.toJson()), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> _replace(LocalTask task) async {
    await _writeMeta(task);
    final index = _tasks.indexWhere((entry) => entry.id == task.id);
    _tasks[index] = task;
    _notify();
  }

  Future<void> load() => _serial(() async {
    if (_loaded) return;
    await root.create(recursive: true);
    final restored = <LocalTask>[];
    final dirs = await root.list(followLinks: false).toList();
    for (final entity in dirs) {
      if (entity is! Directory || !p.basename(entity.path).startsWith('task-')) continue;
      final file = File(p.join(entity.path, 'task.json'));
      if (!await file.exists()) {
        // An interrupted enqueue may leave a private orphan; never delete silently.
        _error = '存在未完成写入的任务目录，请保留并检查：${p.basename(entity.path)}';
        continue;
      }
      try {
        if (await file.length() > 64 * 1024) throw const FormatException('任务记录过大');
        var task = LocalTask.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
        if (task.id != p.basename(entity.path)) throw const FormatException('任务目录不匹配');
        final result = output(task);
        final exists = await result.exists() && await result.length() > 0;
        if (task.status == LocalTaskStatus.running) {
          task = task.change(exists ? LocalTaskStatus.completed : LocalTaskStatus.interrupted,
            error: exists ? null : '应用上次退出时任务未完成，请重试');
          await _writeMeta(task);
        } else if (task.status == LocalTaskStatus.completed && !exists) {
          task = task.change(LocalTaskStatus.failed, error: '导出文件缺失，请重试');
          await _writeMeta(task);
        }
        restored.add(task);
      } catch (e) {
        _error = '部分任务记录无法读取：${p.basename(entity.path)}：$e';
      }
    }
    restored.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    _tasks.addAll(restored);
    _loaded = true;
    _notify();
  });

  Future<void> enqueue(String source, LocalTaskFormat format) => _serial(() async {
    if (!_loaded) throw StateError('任务中心尚未加载');
    if (_tasks.length >= 100) throw StateError('最多保存 100 条任务，请先清理历史');
    final body = _parseBody(source);
    final directory = await root.createTemp('task-');
    final task = LocalTask(id: p.basename(directory.path), title: body.title!,
      format: format, createdAt: DateTime.now().toUtc());
    try {
      await _input(task.id).writeAsString(source, flush: true);
      await _writeMeta(task);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
    _tasks.add(task);
    _notify();
    _kick();
  });

  void start() {
    if (!_loaded || _closed) return;
    _enabled = true;
    _notify();
    _kick();
  }

  void stopAfterCurrent() {
    _enabled = false;
    _notify();
  }

  Future<void> pause(String id) => _serial(() async {
    final task = _find(id);
    if (task.status == LocalTaskStatus.queued || task.status == LocalTaskStatus.running) {
      await _replace(task.change(LocalTaskStatus.paused));
    }
  });

  Future<void> resume(String id) => _serial(() async {
    final task = _find(id);
    if (task.status == LocalTaskStatus.paused) {
      await _replace(task.change(LocalTaskStatus.queued));
      _kick();
    }
  });

  Future<void> cancel(String id) => _serial(() async {
    final task = _find(id);
    if ([LocalTaskStatus.queued, LocalTaskStatus.running, LocalTaskStatus.paused,
      LocalTaskStatus.interrupted].contains(task.status)) {
      await _replace(task.change(LocalTaskStatus.canceled));
    }
  });

  Future<String> readSource(String id) => _serial(() async {
    _find(id);
    final source = _input(id);
    if (await source.length() > localTaskInputLimit) throw const FormatException('正文过大');
    return source.readAsString();
  });

  Future<void> retry(String id) => _serial(() async {
    final task = _find(id);
    if ([LocalTaskStatus.failed, LocalTaskStatus.interrupted, LocalTaskStatus.canceled].contains(task.status)) {
      if (await output(task).exists()) throw StateError('已有输出文件，请先检查该任务');
      await _replace(task.change(LocalTaskStatus.queued));
      _kick();
    }
  });

  Future<void> remove(String id) => _serial(() async {
    final task = _find(id);
    if (_activeId == id || ![LocalTaskStatus.completed, LocalTaskStatus.failed,
      LocalTaskStatus.canceled, LocalTaskStatus.interrupted].contains(task.status)) {
      throw StateError('仅可清理非运行的历史任务');
    }
    await _dir(id).delete(recursive: true);
    _tasks.remove(task);
    _notify();
  });

  void _kick() {
    if (_closed || !_enabled || _working || !_loaded) return;
    _working = true;
    _notify();
    unawaited(_drain());
  }

  Future<void> _drain() async {
    try {
      while (!_closed && _enabled) {
        final task = await _serial<LocalTask?>(() async {
          if (!_enabled) return null;
          final next = _tasks.where((t) => t.status == LocalTaskStatus.queued).firstOrNull;
          if (next == null) return null;
          final running = next.change(LocalTaskStatus.running, attempts: next.attempts + 1);
          _activeId = next.id;
          await _replace(running);
          return running;
        });
        if (task == null) break;
        try {
          final sourceFile = _input(task.id);
          if (await sourceFile.length() > localTaskInputLimit) throw const FormatException('正文过大');
          final bytes = await _generator(await sourceFile.readAsString(), task.format);
          if (bytes.isEmpty) throw StateError('导出内容为空');
          if (_closed) break;
          await _serial(() async {
            final current = _find(task.id);
            if (current.status != LocalTaskStatus.running) return;
            final target = output(current);
            if (await target.exists()) throw StateError('输出文件已存在，不覆盖');
            final temp = File('${target.path}.tmp');
            await temp.writeAsBytes(bytes, flush: true);
            await temp.rename(target.path);
            await _replace(current.change(LocalTaskStatus.completed));
          });
        } catch (e) {
          if (_closed) break;
          await _serial(() async {
            final current = _find(task.id);
            if (current.status == LocalTaskStatus.running) {
              // If output was committed but metadata failed, leave recovery to load.
              if (await output(current).exists()) throw StateError('输出已保存但状态未更新：$e');
              await _replace(current.change(LocalTaskStatus.failed, error: e.toString()));
            }
          });
        } finally {
          _activeId = null;
          _notify();
        }
      }
    } catch (e) {
      _error = e.toString();
      _enabled = false;
    } finally {
      _activeId = null;
      _working = false;
      _notify();
      if (!_closed && _enabled && _tasks.any((t) => t.status == LocalTaskStatus.queued)) _kick();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _enabled = false;
    super.dispose();
  }
}
