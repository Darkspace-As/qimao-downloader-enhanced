// SSLA v1.0 or later; non-commercial. Added 2026-12-01.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/tasks/local_task_queue.dart';

String sample(String title) => jsonEncode({
  'bookId': 'local-test', 'title': title, 'author': 'Test author',
  'chapters': [{'id': 'c1', 'title': 'One', 'content': 'Original sample text.'}],
});

Future<void> until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Queue did not reach expected state');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory root;
  setUp(() async { root = await Directory.systemTemp.createTemp('local-queue-test-'); });
  tearDown(() async { await root.delete(recursive: true); });

  test('real export generation produces TXT and EPUB bytes', () {
    final txt = generateLocalTask((sample('Sample'), LocalTaskFormat.txt));
    expect(utf8.decode(txt), contains('Original sample text.'));
    final epub = generateLocalTask((sample('Sample'), LocalTaskFormat.epub));
    expect(epub.take(2).toList(), [80, 75]);
  });

  test('queue persists input, processes in order and restores completed history', () async {
    final calls = <String>[];
    final queue = LocalTaskQueue(root, generator: (source, format) async {
      calls.add(jsonDecode(source)['title'] as String);
      return generateLocalTask((source, format));
    });
    await queue.load();
    await queue.enqueue(sample('First'), LocalTaskFormat.txt);
    await queue.enqueue(sample('Second'), LocalTaskFormat.epub);
    expect(calls, isEmpty);
    queue.start();
    await until(() => !queue.working);
    expect(calls, ['First', 'Second']);
    expect(queue.tasks.every((t) => t.status == LocalTaskStatus.completed), isTrue);
    for (final task in queue.tasks) {
      expect(await queue.output(task).length(), greaterThan(0));
    }
    queue.dispose();
    final restored = LocalTaskQueue(root);
    await restored.load();
    expect(restored.tasks.map((t) => t.status), [LocalTaskStatus.completed, LocalTaskStatus.completed]);
    expect(restored.enabled, isFalse);
    restored.dispose();
  });

  test('pause prevents commit; resume retries from source', () async {
    final gate = Completer<Uint8List>();
    var calls = 0;
    final queue = LocalTaskQueue(root, generator: (source, format) async {
      calls++;
      return calls == 1 ? gate.future : generateLocalTask((source, format));
    });
    await queue.load();
    await queue.enqueue(sample('Pause'), LocalTaskFormat.txt);
    final id = queue.tasks.single.id;
    queue.start();
    await until(() => calls == 1);
    await queue.pause(id);
    gate.complete(Uint8List.fromList([1, 2]));
    await until(() => !queue.working);
    expect(queue.tasks.single.status, LocalTaskStatus.paused);
    expect(await queue.output(queue.tasks.single).exists(), isFalse);
    await queue.resume(id);
    await until(() => !queue.working && calls == 2);
    expect(queue.tasks.single.status, LocalTaskStatus.completed);
    expect(queue.tasks.single.attempts, 2);
    queue.dispose();
  });

  test('failure, retry, queued cancellation and cleanup', () async {
    var calls = 0;
    final queue = LocalTaskQueue(root, generator: (source, format) async {
      if (++calls == 1) throw StateError('fixture failure');
      return generateLocalTask((source, format));
    });
    await queue.load();
    await queue.enqueue(sample('Retry'), LocalTaskFormat.txt);
    await queue.enqueue(sample('Cancel'), LocalTaskFormat.txt);
    await queue.cancel(queue.tasks.last.id);
    queue.start();
    await until(() => !queue.working);
    expect(queue.tasks.first.status, LocalTaskStatus.failed);
    expect(queue.tasks.last.status, LocalTaskStatus.canceled);
    await queue.retry(queue.tasks.first.id);
    await until(() => !queue.working && calls == 2);
    expect(queue.tasks.first.status, LocalTaskStatus.completed);
    await queue.remove(queue.tasks.last.id);
    expect(queue.tasks.length, 1);
    queue.dispose();
  });

  test('missing or empty chapter is rejected before enqueue', () async {
    final queue = LocalTaskQueue(root);
    await queue.load();
    final invalid = jsonEncode({'bookId': 'b', 'title': 'Bad', 'chapters': [
      {'id': 'c1', 'content': '   '},
    ]});
    await expectLater(queue.enqueue(invalid, LocalTaskFormat.txt), throwsFormatException);
    expect(queue.tasks, isEmpty);
    queue.dispose();
  });
}
