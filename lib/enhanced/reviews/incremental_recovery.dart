import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

import '../download/download_history_native.dart';
import 'incremental_review_epub.dart';
import 'long_review_platform.dart';
import 'long_review_store.dart';
import 'review.dart';

/// Persist the verified output's identity before rename. A crash after rename
/// leaves a recoverable intent, never an instruction to re-run collection.
class IncrementalCommit {
  IncrementalCommit._(this.id, this._record, this._support);
  final String id;
  final Map<String, dynamic> _record;
  final Directory? _support;
  bool _prepared = false;

  static Future<IncrementalCommit> begin(
    Map<String, dynamic> record, {
    Directory? supportDirectory,
  }) async {
    if (!['qimao', 'fanqie', 'local'].contains(record['source']) ||
        record['path'] is! String ||
        !p.isAbsolute(record['path'] as String) ||
        p.extension(record['path'] as String).toLowerCase() != '.epub') {
      throw StateError('增量输出信息无效');
    }
    final data = <String, dynamic>{
      ...record,
      'format': 'epub',
      'rc17Incremental': true,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'status': '进行中',
      'progress': 0.0,
    };
    final id = await DownloadHistory.begin(
      data,
      supportDirectory: supportDirectory,
    );
    return IncrementalCommit._(id, data, supportDirectory);
  }

  Future<void> prepare(
    IncrementalEpubReport report,
    String digest, {
    Map<String, Object?> metrics = const {},
  }) async {
    if (_prepared || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw StateError('增量文件提交状态异常');
    }
    final details = <String, Object?>{
      ...metrics,
      ...report.metrics,
      'outputEpubSha256': digest,
    };
    // Online metrics only describe the chosen range, not the whole book.
    if (details.containsKey('paragraphCoverageV1')) {
      details['rc17ScopeCoverage'] = details.remove('paragraphCoverageV1');
    }
    await DownloadHistory.update(id, {
      ..._record,
      'status': '待确认文件',
      'preparedStatus': '部分完成',
      'outputCommitVersion': 3,
      'bytes': report.bytes,
      'outputSha256': digest,
      'completedChapters': _record['requestedChapters'],
      'metrics': details,
      'reviewFinalized': false,
    }, supportDirectory: _support);
    _prepared = true;
  }

  Future<void> finish() async {
    if (!_prepared ||
        !await DownloadHistory.recoverPreparedOutput(
          id,
          supportDirectory: _support,
        )) {
      throw StateError('请到任务管理核验增量副本');
    }
  }

  Future<void> failed() async {
    if (_prepared &&
        await FileSystemEntity.type(
              _record['path'] as String,
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
      return;
    }
    await DownloadHistory.update(id, {
      ..._record,
      'status': '已中断',
      'message': '原文件保留，可从临时处理区重试合并',
    }, supportDirectory: _support);
  }
}

/// A completed JSONL is preferred. If interrupted between SQLite batches and
/// JSONL publication, recover only committed rows for the requested book.
class IncrementalRoundRecovery {
  static Future<({int rounds, int inserted, int damaged})> restore(
    Directory root,
    String book,
    LongReviewStore destination, {
    DateTime? now,
  }) async {
    var rounds = 0, inserted = 0, damaged = 0;
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(hours: 24));
    await for (final dir in root.list(followLinks: false)) {
      if (dir is! Directory ||
          !p.basename(dir.path).startsWith('.rc17-online-') ||
          (await dir.stat()).modified.isBefore(cutoff)) {
        continue;
      }
      try {
        final file = File(p.join(dir.path, 'round.jsonl'));
        final type = await FileSystemEntity.type(file.path, followLinks: false);
        if (type == FileSystemEntityType.notFound) {
          final database = File(p.join(dir.path, 'round.sqlite'));
          if (await FileSystemEntity.type(database.path, followLinks: false) !=
              FileSystemEntityType.file) {
            continue;
          }
          final saved = await openTemporaryReviewStore(database.path);
          try {
            final books = await saved.books(limit: 2);
            if (books.length != 1 || books.single != book) continue;
            await saved.exportJsonl(book, file);
          } finally {
            await saved.close();
          }
        } else if (type != FileSystemEntityType.file) {
          damaged++;
          continue;
        }
        var count = 0;
        var matches = true;
        await for (final line in LongReviewStore.lines(file)) {
          final row = Review.fromJson(jsonDecode(line) as Map<String, dynamic>);
          if (row.bookId != book) {
            matches = false;
            break;
          }
          if (row.type != ReviewType.paragraph ||
              row.anchor == null ||
              !row.hasExportableContent) {
            throw const FormatException('评论资料不完整');
          }
          count++;
        }
        if (!matches || count == 0) continue;
        inserted += await destination.importJsonl(file, book);
        rounds++;
        await dir.delete(recursive: true);
      } catch (_) {
        // Retain a damaged or incompletely imported round for the next attempt.
        damaged++;
      }
    }
    return (rounds: rounds, inserted: inserted, damaged: damaged);
  }
}
