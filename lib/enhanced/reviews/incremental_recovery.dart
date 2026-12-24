import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'review_stage.dart';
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

/// The private SQLite database is authoritative while it is available.
/// A truncated JSONL (even one ending on a valid line) must not lose batches.
/// Rounds that only have the legacy JSONL continue to use that file.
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
        if (type != FileSystemEntityType.notFound &&
            type != FileSystemEntityType.file) {
          damaged++;
          continue;
        }
        final database = File(p.join(dir.path, 'round.sqlite'));
        final dbType = await FileSystemEntity.type(
          database.path,
          followLinks: false,
        );
        if (dbType == FileSystemEntityType.file) {
          final saved = await openTemporaryReviewStore(database.path);
          try {
            final books = await saved.books(limit: 2);
            if (books.length != 1 || books.single != book) continue;
            // Validate the entire round before the first write. Replay pages
            // directly, without materializing another copy of the whole book.
            final lines = type == FileSystemEntityType.file
                ? StreamIterator(LongReviewStore.lines(file))
                : null;
            var prefixEnded = lines == null;
            Future<int> scan({required bool apply}) async {
              int? cursor = 0;
              var total = 0;
              do {
                final page = await saved.page(
                  book,
                  after: cursor!,
                  limit: LongReviewStore.batchSize,
                );
                if (page.rows.any(
                  (r) =>
                      r.bookId != book ||
                      r.type != ReviewType.paragraph ||
                      r.anchor == null ||
                      !r.hasExportableContent,
                )) {
                  throw const FormatException('评论资料不完整');
                }
                if (apply) {
                  inserted += await destination.add(page.rows);
                } else if (!prefixEnded) {
                  for (final row in page.rows) {
                    if (!await lines!.moveNext()) {
                      prefixEnded = true;
                      break;
                    }
                    final savedRow = Review.fromJson(
                      jsonDecode(lines.current) as Map<String, dynamic>,
                    );
                    if (jsonEncode(savedRow.toJson()) !=
                        jsonEncode(row.toJson())) {
                      throw const FormatException('恢复副本与数据库不一致');
                    }
                  }
                }
                total += page.rows.length;
                cursor = page.next;
              } while (cursor != null);
              return total;
            }

            final int count;
            try {
              count = await scan(apply: false);
              if (!prefixEnded && await lines!.moveNext()) {
                throw const FormatException('恢复副本包含未确认的记录');
              }
            } finally {
              await lines?.cancel();
            }
            if (count == 0 || await scan(apply: true) != count) {
              throw StateError('恢复期间批次发生变化');
            }
          } finally {
            await saved.close();
          }
          rounds++;
          await cleanReviewStage(dir);
          continue;
        }
        if (dbType != FileSystemEntityType.notFound ||
            type != FileSystemEntityType.file) {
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
        await cleanReviewStage(dir);
      } catch (_) {
        // Retain a damaged or incompletely imported round for the next attempt.
        damaged++;
      }
    }
    return (rounds: rounds, inserted: inserted, damaged: damaged);
  }
}
