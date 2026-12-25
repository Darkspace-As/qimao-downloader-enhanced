import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/book_downloader.dart';
import '../enhanced/download/download_epub.dart';
import '../enhanced/download/download_history.dart';
import '../enhanced/download/download_paths.dart';
import '../enhanced/download/download_settings.dart';
import '../enhanced/download/fanqie_chapter_cache.dart';
import '../enhanced/download/fanqie_service_client.dart';
import '../enhanced/download/fanqie_novel_bundle.dart';
import '../enhanced/download/qimao_review_client.dart';
import '../enhanced/download/qimao_review_data.dart';
import '../enhanced/download/staged_epub.dart';
import '../enhanced/reviews/review.dart';
import '../enhanced/txt_exporter.dart';
import '../models/book.dart';
import 'book_provider.dart';

enum ReaderSite {
  qimao('七猫'),
  fanqie('番茄');

  const ReaderSite(this.label);
  final String label;
}

enum ReaderAction {
  epub('整本 EPUB'),
  bookReviews('书评'),
  notes('段评'),
  txt('TXT');

  const ReaderAction(this.label);
  final String label;
}

// Public metadata never becomes a content transport. Only a verified service
// adapter may be supplied for the optional body and comment capabilities.
final fanqieMetadataProvider = Provider<FanqieServiceClient>(
  (ref) => FanqieServiceClient.publicMetadata(),
);
final fanqieContentProvider = Provider<FanqieServiceClient?>((ref) => null);
final qimaoBookPageProvider = Provider((ref) {
  final client = QimaoReviewClient();
  ref.onDispose(client.cancelActive);
  return client.fetchBook;
});
final readerTasksProvider = StateNotifierProvider<ReaderTasks, List<ReaderJob>>(
  (ref) => ReaderTasks(ref),
);
final readerHistoryRevision = StateProvider<int>((ref) => 0);
final fanqieRecentProvider = StateProvider<Map<String, List<Review>>>(
  (ref) => const {},
);

// Keep the write and cache invalidation together even if the settings route
// closes during the write. This does not touch files, tasks or checkpoints.
final setReviewAccessProvider = Provider<Future<void> Function(bool)>((ref) {
  return (enabled) async {
    await DownloadSettings.saveReviewConsent(enabled);
    if (!enabled) {
      ref.read(reviewAccessRevisionProvider.notifier).state++;
      ref.read(qimaoCollectorProvider)
        ..pause()
        ..clearCache();
      ref.read(fanqieRecentProvider.notifier).state = const {};
      ref.read(qimaoReviewSessionsProvider.notifier).state = const {};
      ref.read(qimaoTaskReviewsProvider.notifier).state = const {};
      ref.read(verifiedPreviewProvider.notifier).state = const {};
      ref.read(qimaoEvaluationCacheProvider.notifier).state = const {};
      ref.read(autoReviewStatusProvider.notifier).state = const {};
    }
    ref.invalidate(reviewConsentProvider);
    if (enabled) {
      final book = ref.read(bookProvider).book;
      if (book != null) await ref.read(autoBookReviewLoaderProvider)(book);
    }
  };
});

class ReaderJob {
  ReaderJob(this.site, this.book, this.action, this.id);
  final ReaderSite site;
  final Book book;
  final ReaderAction action;
  final String id;
  bool _pause = false, _committing = false;
  bool get pause => _pause;
  bool get canPause =>
      !_committing &&
      (site == ReaderSite.fanqie || action == ReaderAction.bookReviews);
  int? verifiedChapters;
  String get label => '${site.label} · ${book.title} · ${action.label}';
  Map<String, dynamic> record(String status) => {
    'bookId': site == ReaderSite.fanqie ? 'fanqie:${book.bookId}' : book.bookId,
    'source': site.name,
    'taskKind': action.name,
    'title': book.title,
    'author': book.author,
    'format': action == ReaderAction.txt ? 'singleTxt' : 'epub',
    'status': status,
    'requestedChapters': action == ReaderAction.bookReviews
        ? 0
        : book.catalog.length,
    'startedAt': DateTime.now().toUtc().toIso8601String(),
  };
}

class ReaderTasks extends StateNotifier<List<ReaderJob>> {
  ReaderTasks(this.ref) : super(const []);
  final Ref ref;
  bool _running = false;
  final _reserved = <String>{};

  Future<void> enqueue(
    ReaderSite site,
    Book book,
    ReaderAction action, {
    Map<String, dynamic>? resume,
  }) async {
    final key = '${site.name}/${book.bookId}/${action.name}';
    if (_reserved.contains(key)) return;
    if (_reserved.length >= 30) throw StateError('任务队列已满');
    _reserved.add(key);
    try {
      final entry = ReaderJob(site, book, action, '').record('等待中');
      final String id;
      if (resume == null) {
        id = await DownloadHistory.begin(entry);
      } else {
        id = resume['recordId'] as String;
        // A completed receipt can appear while a slow catalog was loading.
        // Never overwrite a prepared commit or a different attempt.
        final latest = await DownloadHistory.readRecord(id);
        if ([
              'bookId',
              'title',
              'author',
              'source',
              'taskKind',
            ].any((key) => latest[key] != entry[key]) ||
            [
              'bookId',
              'author',
              'title',
              'source',
              'taskKind',
              'status',
              'startedAt',
            ].any((key) => latest[key] != resume[key]) ||
            latest['outputSha256'] != null ||
            latest['rc19Continuous'] == true ||
            !['进行中', '等待中', '失败', '已暂停', '已取消'].contains(latest['status']) ||
            await DownloadHistory.existingPath(id) != null) {
          throw StateError('任务记录已变化，请刷新后重试');
        }
        await DownloadHistory.update(id, entry);
      }
      state = [...state, ReaderJob(site, book, action, id)];
      ref.read(readerHistoryRevision.notifier).state++;
      if (!_running) unawaited(_drain());
    } catch (_) {
      _reserved.remove(key);
      rethrow;
    }
  }

  void pause(String id) {
    if (state.isEmpty || state.first.id != id || !state.first.canPause) return;
    state.first._pause = true;
    state = [...state];
  }

  Future<void> retry(Map<String, dynamic> record) async {
    if (record['recordId'] is! String ||
        !['进行中', '等待中', '失败', '已暂停', '已取消'].contains(record['status']) ||
        record['rc19Continuous'] == true) {
      throw StateError('该任务不能按普通任务重试');
    }
    final site = ReaderSite.values.byName(record['source']);
    final id = (record['bookId'] as String).replaceFirst(
      RegExp('^fanqie:'),
      '',
    );
    final action = ReaderAction.values.byName(record['taskKind']);
    final api = ref.read(apiClientProvider);
    final book = site == ReaderSite.fanqie
        ? await (ref.read(fanqieContentProvider) ??
                  ref.read<FanqieServiceClient>(fanqieMetadataProvider))
              .detail(id, includeCatalog: action != ReaderAction.bookReviews)
        : action == ReaderAction.bookReviews
        ? await api.fetchBookInfo(id)
        : (await api.fetchBookInfo(
            id,
          )).copyWith(catalog: await api.fetchChapterList(id));
    if (book.bookId != id ||
        book.title != record['title'] ||
        book.author != record['author']) {
      throw StateError('来源书籍身份发生变化');
    }
    await enqueue(site, book, action, resume: record);
  }

  Future<void> cancelWaiting(String id) async {
    final job = state.skip(1).where((job) => job.id == id).firstOrNull;
    if (job == null) throw StateError('任务已开始执行');
    state = [
      for (final current in state)
        if (current != job) current,
    ];
    try {
      final record = await DownloadHistory.readRecord(id);
      if (record['status'] != '等待中') throw StateError('任务记录已变化');
      await DownloadHistory.update(id, {
        ...record,
        'status': '已取消',
        'message': '已取消排队，可重新开始',
      });
    } finally {
      _reserved.remove(
        '${job.site.name}/${job.book.bookId}/${job.action.name}',
      );
      ref.read(readerHistoryRevision.notifier).state++;
    }
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (state.isNotEmpty) {
        if (ref.read(downloadProvider).isDownloading) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        final job = state.first;
        try {
          await _run(job);
        } catch (e) {
          final text = e is _Unavailable
              ? e.message
              : e is FanqiePaused && job.action == ReaderAction.bookReviews
              ? '已暂停，继续时将从首批重新核验书评'
              : e is FanqiePaused && (job.verifiedChapters ?? 0) > 0
              ? '已保存已核对章节，可继续下载'
              : e is FanqiePaused
              ? '已暂停，可继续下载'
              : '来源或文件核验未完成，请检查网络、访问权限和存储空间后重试';
          // Never overwrite a prepared or completed file receipt.
          try {
            final current = await DownloadHistory.readRecord(job.id);
            if (['进行中', '等待中'].contains(current['status'])) {
              await DownloadHistory.update(
                job.id,
                {
                  ...current,
                  if (job.verifiedChapters != null)
                    'completedChapters': job.verifiedChapters,
                  'status': e is FanqiePaused ? '已暂停' : '失败',
                  'message': text,
                }..remove('recordId'),
              );
            }
          } catch (_) {
            /* Original receipt remains available for recovery. */
          }
        } finally {
          _reserved.remove(
            '${job.site.name}/${job.book.bookId}/${job.action.name}',
          );
          state = state.skip(1).toList();
          ref.read(readerHistoryRevision.notifier).state++;
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _run(ReaderJob job) async {
    final isBook = job.action == ReaderAction.bookReviews;
    final notes = job.action == ReaderAction.notes;
    final txt = job.action == ReaderAction.txt;
    final defaults = await DownloadSettings.load();
    final revision = ref.read(reviewAccessRevisionProvider);
    final consent = await ref.read(reviewConsentProvider.future);
    bool revoked() =>
        revision != ref.read(reviewAccessRevisionProvider) ||
        ref.read(reviewConsentProvider).asData?.value != true;
    final q = job.site == ReaderSite.qimao;
    final client = ref.read(fanqieContentProvider);
    if ((notes || isBook) && !consent) {
      throw const _Unavailable('请在账号管理中确认评论访问权限，再重试此任务');
    }
    if (!q && client == null) {
      throw const _Unavailable('番茄当前仅提供公开书籍信息和目录，暂无获准的下载服务');
    }
    if (!q && notes && client?.paragraphSource == null) {
      throw const _Unavailable('番茄当前来源未提供获准的段评');
    }
    final id = q ? job.book.bookId : 'fanqie:${job.book.bookId}';
    final meta = await DownloadSettings.loadBookMetadata(id);
    final book = job.book.copyWith(
      category: meta['category'],
      publishedDate: meta['publishedDate'],
      publicationStatus: meta['publicationStatus'],
    );
    final json = defaults.withBookTags(id, meta['titleTags']).toJson();
    if (!q) (json['titlePage'] as Map)['platform'] = '番茄小说';
    json['bookReviews'] = !txt && !notes && (isBook || defaults.bookReviews);
    json['paragraphReviews'] =
        !txt && !isBook && (notes || defaults.paragraphReviews);
    final options = DownloadEpubOptions.fromJson(
      json,
      allowWithoutReviews: !notes,
      authorizedOnlineReviews: consent,
    );
    bool accessLost() => consent && options.wantsReviews && revoked();
    void checkActive() {
      if (accessLost()) throw const _Unavailable('评论授权已关闭');
      if (job.pause) throw const FanqiePaused();
    }

    checkActive();
    final dir = await bookDownloadDirectory(epub: !txt);
    final filename = safeBookFileName(book.title, id);
    final target = await unusedBookPath(
      p.join(
        dir.path,
        '${job.site.label}-$filename${isBook || notes ? '-${job.action.label}' : ''}.${txt ? 'txt' : 'epub'}',
      ),
    );
    if (ref.read(downloadProvider).isDownloading) {
      throw const _Unavailable('其他任务已开始，请稍后重试');
    }
    final notifier = ref.read(downloadProvider.notifier);
    if (q && !isBook) {
      await notifier.startDownload(
        book: book,
        format: txt ? DownloadFormat.singleTxt : DownloadFormat.epub,
        savePath: target,
        epubOptions: options,
        reservedId: job.id,
        taskKind: job.action.name,
      );
      return;
    }
    await notifier.runPublication((status) async {
      final record = job.record('进行中')..['path'] = target;
      await DownloadHistory.update(job.id, record);
      final stage = StagedPublication(dir, fanqie: !q, txt: txt);
      final support = await getApplicationSupportDirectory();
      final metrics = <String, Object?>{};
      final warnings = <String>[];
      int size;
      try {
        checkActive();
        List<Review>? recent;
        DownloadEpubResult? result;
        if (isBook) {
          status('正在收录书评');
          final rows = <Review>[];
          metrics['bookTarget'] = options.bookReviewLimit;
          if (q) {
            final cached = reusableBookPreview(
              ref.read(verifiedPreviewProvider)[id],
              id,
              options,
            );
            final (data, warning) = cached != null
                ? (cached, null)
                : await QimaoReviewImport.loadBookPreview(
                    id,
                    options.bookReviewLimit,
                    (cursor) async {
                      checkActive();
                      return ref.read(qimaoBookPageProvider)(
                        id,
                        nextId: cursor,
                        sort: options.sort == ReviewSort.hot ? '0' : '1',
                      );
                    },
                  );
            if (warning != null) warnings.add(warning);
            rows.addAll(data.inSourceOrder.take(options.bookReviewLimit));
            metrics.addAll({
              'bookPreviewReused': cached != null,
              'bookPages': data.pagesRead,
              'bookCompletion': warning != null
                  ? 'partial'
                  : rows.length == options.bookReviewLimit
                  ? 'target'
                  : data.sourceExhausted
                  ? 'source_end'
                  : 'reported_total',
              'bookStopReason': ?warning,
              'bookReceived': data.received,
              'bookCollected': rows.length,
              'bookReportedTotal': data.evaluation.commentCount,
            });
          } else {
            final report = await client!.previewBookReviews(
              book.bookId,
              options.bookReviewLimit,
              forPublication: true,
              cancelled: () => job.pause || accessLost(),
            );
            warnings.addAll(report.warnings);
            rows.addAll(
              report.rows.map((row) => Review.fromJson({...row, 'bookId': id})),
            );
            metrics.addAll({
              'bookPages': report.pages,
              'bookRejected': report.rejected,
              'bookDuplicates': report.duplicates,
              'bookCompletion': report.stopReason,
              if (!report.complete) 'bookStopReason': report.statusLabel,
              'bookReceived': report.received,
              'bookCollected': rows.length,
              'bookReportedTotal': report.reportedTotal,
            });
          }
          checkActive();
          if (!q) recent = rows;
          if (rows.isEmpty) throw const _Unavailable('来源未返回可保存的书评，未生成空文件');
          final info = Book(
            bookId: id,
            title: '${book.title} · 书评',
            author: book.author,
            intro: book.intro,
            wordsNum: 0,
            tags: book.tags,
            imgUrl: '',
            catalog: [BookChapter(id: 'summary', title: '作品资料', sort: 1)],
          );
          final details = [
            book.title,
            book.author,
            job.site.label,
            book.intro,
          ].where((s) => s.isNotEmpty).join('\n');
          result = await stage.render(
            downloadRender(
              info,
              {'summary': details},
              options: options,
              reviews: DownloadReviewData(
                bookComplete: warnings.isEmpty,
                reviews: rows,
              ),
              verifyRecovery: true,
            ),
            onStatus: status,
          );
          if (result.bookReviewCount != rows.length) {
            throw const _Unavailable('成品书评数量不一致');
          }
          size = result.length;
        } else {
          final cache = await FanqieChapterCache.open(support, job.id, book);
          job.verifiedChapters = 0;
          final bundle = await client!.download(
            book,
            1,
            book.catalog.length,
            reviewLimit: consent && options.bookReviews
                ? options.bookReviewLimit
                : 0,
            includeParagraphs: consent && options.paragraphReviews,
            restore: cache.read,
            checkpoint: cache.save,
            onVerified: (count) async {
              job.verifiedChapters = count;
              if (count % 20 == 0 || count == book.catalog.length) {
                await DownloadHistory.update(job.id, {
                  ...record,
                  'completedChapters': count,
                });
              }
            },
            cancelled: () => job.pause || accessLost(),
            onStatus: status,
          );
          checkActive();
          if (notes &&
              !bundle.reviews.any((r) => r.type == ReviewType.paragraph)) {
            throw const _Unavailable('本次未取得可以准确定位的段评');
          }
          recent = bundle.reviews;
          metrics.addAll(bundle.reviewMetrics);
          if (!consent && options.wantsReviews) warnings.add('评论访问未授权，仅保存正文');
          if (txt) {
            final data = TxtExporter().merged(bundle.book, bundle.chapters);
            stage.writeBytes(
              data is Uint8List ? data : Uint8List.fromList(data),
            );
            size = data.length;
          } else {
            record['fanqieCatalog'] = FanqieNovelBundle.historyCatalog(
              bundle.book,
            );
            record['wordsNum'] = bundle.book.wordsNum;
            final cover = options.needsCover && book.imgUrl.isNotEmpty
                ? await _cover(book.imgUrl)
                : null;
            if (options.needsCover && book.imgUrl.isNotEmpty && cover == null) {
              warnings.add('来源封面未能取得');
            }
            result = await stage.render(
              bundle.renderEpub(options, 1, book.catalog.length, cover: cover),
              onStatus: status,
            );
            if (notes && result.paragraphReviewCount == 0) {
              throw const _Unavailable('成品未写入可定位的段评，请检查来源后重试');
            }
            size = result.length;
          }
        }
        if (result != null) {
          warnings.addAll(result.warnings);
          metrics.addAll({
            ...result.bookWriteMetrics,
            'writtenParagraph': result.paragraphReviewCount,
            'writtenParagraphChapters': result.paragraphChapterCount,
            'bodyChapters': isBook ? 0 : book.catalog.length,
          });
        }
        checkActive();
        status('正在保存并核验文件');
        await stage.commit(
          target,
          onPrepared: (digest) async {
            // Last cancellable boundary. Once the durable receipt starts,
            // recovery must resolve it even if the user leaves this screen.
            checkActive();
            job._committing = true;
            state = [...state];
            await DownloadHistory.update(job.id, {
              ...record,
              'status': '待确认文件',
              'preparedStatus': warnings.isEmpty ? '完成' : '部分完成',
              'outputCommitVersion': q ? 2 : 1,
              'progress': .95,
              'reviewFinalized': true,
              'completedChapters': isBook ? 0 : book.catalog.length,
              'outputSha256': digest,
              'bytes': size,
              'warnings': warnings,
              'message': warnings.isEmpty ? '文件已核验' : warnings.first,
              'metrics': {...metrics, if (!txt) 'outputEpubSha256': digest},
            });
          },
        );
        if (!await DownloadHistory.recoverPreparedOutput(job.id)) {
          throw StateError('成品确认失败');
        }
        if (recent != null && recent.isNotEmpty && !revoked()) {
          // Keep the last verified chapters when a separate book-review
          // publication replaces just the book section for the same title.
          final previous = ref.read(fanqieRecentProvider)[book.bookId];
          ref.read(fanqieRecentProvider.notifier).state = {
            book.bookId: [
              ...recent,
              if (isBook && previous != null)
                ...previous.where((row) => row.type == ReviewType.paragraph),
            ],
          };
        }
        if (!q && !isBook) await FanqieChapterCache.remove(support, job.id);
        return warnings.isEmpty ? '文件已保存并核验' : '部分完成，请查看任务记录';
      } catch (_) {
        // A request may finish with a transport error after the user paused.
        // Never turn an explicit pause into a failed or partial publication.
        // A prepared receipt, however, must still be resolved by recovery.
        if (!job._committing) checkActive();
        rethrow;
      } finally {
        await stage.dispose();
      }
    });
  }
}

class _Unavailable implements Exception {
  const _Unavailable(this.message);
  final String message;
}

Future<Uint8List?> _cover(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 10));
    const max = 4 * 1024 * 1024;
    if (response.statusCode != 200 || response.contentLength > max) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.timeout(const Duration(seconds: 8))) {
      if (part.length + bytes.length > max) return null;
      bytes.add(part);
    }
    final data = bytes.takeBytes();
    if (data.length >= 8 &&
        ((data[0] == 255 && data[1] == 216) ||
            (data[0] == 137 && data[1] == 80))) {
      return data;
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
