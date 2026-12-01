// lib/providers/book_provider.dart
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/api_client.dart';
import '../models/book.dart';
import '../core/book_downloader.dart';
import '../enhanced/download/download_epub.dart';
import '../enhanced/download/download_history.dart';

// API Client 的单例 Provider
final apiClientProvider = Provider((ref) => ApiClient());

// --- 书籍信息状态 ---
class BookState {
  final Book? book;
  final bool isLoading;
  final String? error;

  BookState({this.book, this.isLoading = false, this.error});

  BookState copyWith({Book? book, bool? isLoading, String? error, bool clearError = false}) {
    return BookState(
      book: book ?? this.book,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : error ?? this.error,
    );
  }
}

class BookNotifier extends StateNotifier<BookState> {
  final ApiClient _apiClient;
  BookNotifier(this._apiClient) : super(BookState());

  Future<void> fetchBook(String bookId) async {
    state = BookState(isLoading: true);
    try {
      final bookInfo = await _apiClient.fetchBookInfo(bookId);
      final chapters = await _apiClient.fetchChapterList(bookId);
      final fullBook = bookInfo.copyWith(catalog: chapters);
      state = BookState(book: fullBook);
    } catch (e) {
      state = BookState(error: e.toString());
    }
  }

  void clear() {
    state = BookState();
  }
}

final bookProvider = StateNotifierProvider<BookNotifier, BookState>((ref) {
  return BookNotifier(ref.watch(apiClientProvider));
});


// --- 下载状态 ---
class DownloadState {
  final bool isDownloading;
  final double progress;
  final String status;
  final Uint8List? data; // 新增：用于在Web平台存储下载的文件字节

  DownloadState({
    this.isDownloading = false,
    this.progress = 0.0,
    this.status = '准备就绪',
    this.data,
  });

  DownloadState copyWith({
    bool? isDownloading,
    double? progress,
    String? status,
    Uint8List? data,
    bool clearData = false, // 新增：用于强制清除数据
  }) {
    return DownloadState(
      isDownloading: isDownloading ?? this.isDownloading,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      data: clearData ? null : data ?? this.data,
    );
  }
}

class DownloadNotifier extends StateNotifier<DownloadState> {
  final BookDownloader _downloader;
  DownloadNotifier(this._downloader) : super(DownloadState());

  // --- 新增: 清理下载数据的方法 ---
  void clearDownloadData() {
    if (state.data != null) {
      state = state.copyWith(clearData: true);
    }
  }

  Future<void> startDownload({
    required Book book,
    required DownloadFormat format,
    required String savePath,
    DownloadEpubOptions epubOptions = const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
  }) async {
    if (state.isDownloading) return;

    // 重置数据字段，开始新的下载
    state = DownloadState(isDownloading: true, status: '开始下载...');

    final warnings = <String>[];
    final record = <String, dynamic>{
      'title': book.title, 'bookId': book.bookId, 'format': format.name,
      'requestedChapters': book.catalog.length, 'path': savePath,
      'startedAt': DateTime.now().toUtc().toIso8601String(),
      'status': '进行中', 'progress': 0.0,
    };
    String? historyId;
    if (!kIsWeb) {
      try {
        historyId = await DownloadHistory.begin(record);
      } catch (error) {
        state = DownloadState(status: '无法保存下载历史：$error');
        return;
      }
    }
    try {
      if (kIsWeb) {
        // --- Web 平台逻辑 ---
        final fileData = await _downloader.downloadBookForWeb(
          book: book,
          format: format,
          epubOptions: epubOptions,
          onEpubWarnings: warnings.addAll,
          onStatusUpdate: (status) => state = state.copyWith(status: status),
          onProgressUpdate: (progress) =>
              state = state.copyWith(progress: progress),
        );
        // 下载成功后，将文件数据存入 state
        state = state.copyWith(
            status: warnings.isEmpty ? '下载成功！' : '已生成（部分内容不可用）：${warnings.join('；')}', data: fileData);
      } else {
        // --- 原生平台逻辑 ---
        await _downloader.downloadBook(
          book: book,
          format: format,
          epubOptions: epubOptions,
          onEpubWarnings: warnings.addAll,
          savePath: savePath,
          onStatusUpdate: (status) => state = state.copyWith(status: status),
          onProgressUpdate: (progress) =>
              state = state.copyWith(progress: progress),
        );
        state = state.copyWith(status: warnings.isEmpty ? '下载成功！' : '已生成（部分内容不可用）：${warnings.join('；')}');
      }
    } catch (e) {
      state = state.copyWith(status: '错误: ${e.toString()}');
    } finally {
      if (historyId != null) {
        try {
          final done = state.progress >= 1 && !state.status.startsWith('错误:');
          record.addAll({
            'status': done ? (warnings.isEmpty ? '完成' : '部分完成') : '失败',
            'message': state.status, 'progress': state.progress,
            'finishedAt': DateTime.now().toUtc().toIso8601String(),
            if (done && format == DownloadFormat.epub) 'completedChapters': book.catalog.length,
            if (done && format != DownloadFormat.chapterTxt) 'bytes': await DownloadHistory.outputBytes(savePath),
          });
          await DownloadHistory.update(historyId, record);
        } catch (error) {
          state = state.copyWith(status: '${state.status}；历史保存失败：$error');
        }
      }
      state = state.copyWith(isDownloading: false);
    }
  }
}

// Override only with a verified, authorized review source. Null means unsupported.
final downloadHistoryLoaderProvider = Provider<Future<List<Map<String, dynamic>>> Function()>((ref) => DownloadHistory.list);

final downloadReviewSourceProvider = Provider<DownloadReviewSource?>((ref) => null);

final downloadProvider =
    StateNotifierProvider<DownloadNotifier, DownloadState>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return DownloadNotifier(BookDownloader(apiClient, reviewSource: ref.watch(downloadReviewSourceProvider)));
});