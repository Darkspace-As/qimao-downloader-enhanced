// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../enhanced/tasks/local_task_queue.dart';
import '../../enhanced/library/library_platform.dart';
import '../../enhanced/txt_exporter.dart';

class OfflineTaskPanel extends StatefulWidget {
  const OfflineTaskPanel({super.key});
  @override
  State<OfflineTaskPanel> createState() => _OfflineTaskPanelState();
}

class _OfflineTaskPanelState extends State<OfflineTaskPanel> {
  LocalTaskQueue? _queue;
  bool _busy = false;
  String? _error;
  LocalTaskStatus? _filter;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    final root = await getApplicationSupportDirectory();
    if (!mounted) return;
    final queue = LocalTaskQueue(Directory(p.join(root.path, 'local-task-queue-v1')));
    try {
      await queue.load();
      if (!mounted) { queue.dispose(); return; }
      setState(() => _queue = queue);
    } catch (_) {
      queue.dispose();
      rethrow;
    }
  }

  @override
  void dispose() {
    _queue?.dispose();
    super.dispose();
  }

  Future<void> _add(LocalTaskFormat format) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['json'], withData: false,
    );
    if (!mounted || result == null) return;
    final selected = result.files.single;
    if (selected.size > localTaskInputLimit || selected.path == null) {
      throw const FormatException('请选择可读取的 10 MB 以内 JSON 文件');
    }
    final file = File(selected.path!);
    if (await file.length() > localTaskInputLimit) throw const FormatException('文件超过 10 MB');
    final bytes = await file.readAsBytes();
    if (bytes.length > localTaskInputLimit) throw const FormatException('文件超过 10 MB');
    if (!mounted) return;
    await _queue!.enqueue(utf8.decode(bytes), format);
  }

  Future<void> _save(LocalTask task) async {
    final source = _queue!.output(task);
    final bytes = await source.readAsBytes();
    if (!mounted) return;
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '保存导出文件',
      fileName: '${safeExportName(task.title)}.${task.format.name}',
      bytes: bytes, type: FileType.custom, allowedExtensions: [task.format.name],
    );
    if (path != null && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
  }

  Future<void> _addToLibrary(LocalTask task) async {
    final source = await _queue!.readSource(task.id);
    final store = await openLocalLibrary();
    try {
      await store.importSource(source);
    } finally {
      await store.close();
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已加入本地书库')));
    }
  }

  Future<void> _remove(LocalTask task) async {
    final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('删除任务？'),
      content: const Text('将删除任务记录、本地正文副本及任务内生成的文件。已经另存的文件不受影响。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
      ],
    ));
    if (confirm == true && mounted) await _queue!.remove(task.id);
  }

  String _label(LocalTaskStatus status) => switch (status) {
    LocalTaskStatus.queued => '等待执行',
    LocalTaskStatus.running => '处理中',
    LocalTaskStatus.paused => '已暂停',
    LocalTaskStatus.completed => '已完成',
    LocalTaskStatus.failed => '失败',
    LocalTaskStatus.canceled => '已取消',
    LocalTaskStatus.interrupted => '已中断',
  };

  Widget _taskCard(LocalTaskQueue queue, LocalTask task) {
    final status = task.status;
    final active = queue.activeId == task.id;
    final history = [LocalTaskStatus.completed, LocalTaskStatus.failed,
      LocalTaskStatus.canceled, LocalTaskStatus.interrupted].contains(status);
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(task.title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('${task.format.name.toUpperCase()} · ${_label(status)} · 尝试 ${task.attempts} 次'),
        Text(task.createdAt.toLocal().toString().split('.').first),
        if (status == LocalTaskStatus.running || active) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
          if (status != LocalTaskStatus.running) const Text('等待当前处理步骤结束'),
        ],
        if (task.error != null) Text(task.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        Wrap(spacing: 8, children: [
          if ([LocalTaskStatus.queued, LocalTaskStatus.running].contains(status))
            TextButton(onPressed: _busy ? null : () => _run(() => queue.pause(task.id)), child: const Text('暂停')),
          if (status == LocalTaskStatus.paused)
            TextButton(onPressed: _busy ? null : () => _run(() => queue.resume(task.id)), child: const Text('恢复')),
          if ([LocalTaskStatus.queued, LocalTaskStatus.running, LocalTaskStatus.paused, LocalTaskStatus.interrupted].contains(status))
            TextButton(onPressed: _busy ? null : () => _run(() => queue.cancel(task.id)), child: const Text('取消任务')),
          if ([LocalTaskStatus.failed, LocalTaskStatus.interrupted, LocalTaskStatus.canceled].contains(status))
            TextButton(onPressed: _busy || active ? null : () => _run(() => queue.retry(task.id)), child: const Text('重试')),
          if (status == LocalTaskStatus.completed) ...[
            TextButton(onPressed: _busy ? null : () => _run(() => _addToLibrary(task)), child: const Text('加入书库')),
            TextButton(onPressed: _busy ? null : () => _run(() => _save(task)), child: const Text('另存')),
            TextButton(onPressed: _busy ? null : () => _run(() async {
              final result = await OpenFile.open(queue.output(task).path);
              if (result.type != ResultType.done) throw StateError(result.message);
            }), child: const Text('打开')),
          ],
          if (history)
            TextButton(onPressed: _busy || active ? null : () => _run(() => _remove(task)), child: const Text('删除记录')),
        ]),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final queue = _queue;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      Text('本地导出队列', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('仅导入自有或获授权的正文 JSON；默认 TXT / EPUB3 排版，单任务最多 10 MB、5000 章。任务保存在应用私有目录。'),
      if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (queue == null)
        FilledButton(onPressed: _busy ? null : () => _run(_load), child: const Text('加载任务中心'))
      else
        ListenableBuilder(listenable: queue, builder: (context, _) {
          final tasks = queue.tasks;
          final visible = tasks.where((t) => _filter == null || t.status == _filter).toList().reversed;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (queue.error != null) Text(queue.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(onPressed: _busy ? null : () => _run(() => _add(LocalTaskFormat.txt)),
                icon: const Icon(Icons.add), label: const Text('添加 TXT 任务')),
              FilledButton.tonalIcon(onPressed: _busy ? null : () => _run(() => _add(LocalTaskFormat.epub)),
                icon: const Icon(Icons.add), label: const Text('添加 EPUB 任务')),
              FilledButton(onPressed: queue.enabled ? queue.stopAfterCurrent : queue.start,
                child: Text(queue.enabled ? '停止接单' : '启动队列')),
            ]),
            const SizedBox(height: 12),
            Text('总计 ${tasks.length} · 等待 ${tasks.where((t) => t.status == LocalTaskStatus.queued).length} · 完成 ${tasks.where((t) => t.status == LocalTaskStatus.completed).length}'),
            const Text('暂停/取消在生成结束、写入文件前生效；停止接单不打断当前任务。退出 App 后不会自动继续。'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('全部'), selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null)),
              for (final status in LocalTaskStatus.values)
                ChoiceChip(label: Text(_label(status)), selected: _filter == status,
                  onSelected: (_) => setState(() => _filter = status)),
            ]),
            const SizedBox(height: 12),
            if (visible.isEmpty) const Text('暂无符合条件的任务'),
            for (final task in visible) Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _taskCard(queue, task),
            ),
          ]);
        }),
    ]);
  }
}
