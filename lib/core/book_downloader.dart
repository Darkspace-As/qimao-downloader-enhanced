// lib/core/book_downloader.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show PlatformException, MissingPluginException;
import '../enhanced/download/review_diagnostics.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;


import 'api_client.dart';
import 'ios_book_transfer.dart';
import '../models/book.dart';
import '../enhanced/download/download_epub.dart';
import '../enhanced/download/epub_source_snapshot.dart';
import '../enhanced/download/continuous_review_workspace.dart';
import '../enhanced/reviews/review.dart';

typedef EpubOutputPrepared = Future<void> Function(int size, Map<String, Object?> metrics);

enum DownloadFormat { singleTxt, chapterTxt, epub }

class BookDownloader {
  final ApiClient _apiClient;
  final Dio _dio = Dio();

  final DownloadReviewSource? reviewSource;
  final DownloadContextReviewSource? contextReviewSource;
  final Map<String, String> Function(Book book)? evaluationSource;
  final void Function(Map<String, Object?>)? onMetrics;
  final Future<void> Function(String bookId)? onFinalReviewExport;
  final Future<void> Function(ContinuousReviewWorkspace,EpubSourceSnapshot,void Function(String))? continuousSource;
  BookDownloader(this._apiClient, {this.reviewSource, this.evaluationSource, this.contextReviewSource, this.onMetrics, this.onFinalReviewExport, this.continuousSource});

  Future<String?> _finishReviewExport(Book book, DownloadEpubOptions options) async {
    if (!options.wantsReviews && !options.authorizedOnlineReviews) return null;
    try {
      await onFinalReviewExport?.call(book.bookId);
      return null;
    } catch (_) { return '文件已保存，但临时评论清理未完成，可在设置中清理'; }
  }

  // --- 新增: Web平台专用的下载方法 ---
  Future<Uint8List> downloadBookForWeb({
    required Book book,
    required DownloadFormat format,
    required Function(String) onStatusUpdate,
    required Function(double) onProgressUpdate,
    DownloadEpubOptions epubOptions = const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
    void Function(List<String>)? onEpubWarnings,
  }) async {
    var stage='transfer';
    try {
      onStatusUpdate('正在获取缓存文件链接...');
      onProgressUpdate(0.0);
      onMetrics?.call({'bodyPhase': 'transfer'});
      final zipLink = await _apiClient.getCacheZipLink(book.bookId);

      // 1. 下载ZIP文件到内存
      onStatusUpdate('正在下载缓存文件...');
      final response = await _dio.get<List<int>>(
        zipLink,
        options: Options(responseType: ResponseType.bytes),
        onReceiveProgress: (received, total) {
          onMetrics?.call({'receivedBytes': received, 'totalBytes': total > 0 ? total : null});
          if (total > 0) {
            onProgressUpdate((received / total) * 0.4); // 下载占40%进度
          }
          onStatusUpdate(
            '正在下载缓存文件... ${(received / 1024 / 1024).toStringAsFixed(2)}MB',
          );
        },
      );
      final zipBytes = Uint8List.fromList(response.data!);

      // 2. 在内存中解压文件
      stage='unzip';
      ReviewDiagnostics.record('download.stage',{'revision':'rc22','stage':stage});
      onStatusUpdate('正在解压文件...');
      final archive = ZipDecoder().decodeBytes(zipBytes);
      onProgressUpdate(0.5); // 解压完成，进度50%

      // 3. 解密章节
      stage='decode';
      ReviewDiagnostics.record('download.stage',{'revision':'rc22','stage':stage});
      onMetrics?.call({'bodyPhase': 'decode'});
      onStatusUpdate('正在解密章节...');
      final Map<String, String> decryptedChapters = {};
      int i = 0;
      for (var file in archive) {
        if (file.isFile) {
          final chapterId = p.basenameWithoutExtension(file.name);
          // 假设文件内容是UTF-8编码的
          final encryptedContent = utf8.decode(file.content as List<int>);
          decryptedChapters[chapterId] = _apiClient.decryptChapterContent(
            encryptedContent,
          );
        }
        i++;
        onProgressUpdate(0.5 + (i / archive.length) * 0.2); // 解密占20%进度
      }

      // 4. 根据格式生成文件内容 (返回 Uint8List)
      final verified = book.catalog.where((c) => decryptedChapters[c.id]?.trim().isNotEmpty == true).length;
      onMetrics?.call({'bodyPhase': 'verified', 'bodyChapters': verified});
      if (verified != book.catalog.length || book.catalog.isEmpty) throw StateError('正文不完整：$verified/${book.catalog.length} 章');
      stage='export';
      onStatusUpdate('正在生成文件...');
      Uint8List fileData;
      switch (format) {
        case DownloadFormat.singleTxt:
          fileData = await _generateSingleTxtForWeb(book, decryptedChapters);
          break;
        case DownloadFormat.epub:
        // 明确将 Map<String, String> 传递给 _generateEpubForWeb
          fileData = await _generateEpubForWeb(book, decryptedChapters, epubOptions, onStatusUpdate, onEpubWarnings);
          break;
        case DownloadFormat.chapterTxt:
        // 此处已在函数开头处理，理论上不会执行到
          throw UnsupportedError('Web平台不支持分章节下载。');
      }
      onProgressUpdate(1.0);
      onStatusUpdate('下载完成！');
      return fileData;
    } catch (e) {
      onStatusUpdate('下载失败: $e');
      ReviewDiagnostics.record('download.failed',{'revision':'rc22','stage':stage,'kind':e.runtimeType.toString()});
      ReviewDiagnostics.record('web.download.failed', {'kind': e.runtimeType.toString()});
      rethrow;
    }
  }

  // 主下载函数，负责调度 (原生平台)
  Future<void> downloadBook({
    required Book book,
    required DownloadFormat format,
    required String savePath,
    required Function(String) onStatusUpdate,
    required Function(double) onProgressUpdate,
    DownloadEpubOptions epubOptions = const DownloadEpubOptions(bookReviews: false, paragraphReviews: false),
    void Function(List<String>)? onEpubWarnings,
    String? continuousTaskId,
    EpubOutputPrepared? onEpubPrepared,
  }) async {
    // --- 新增: 如果在Web环境调用了此方法，则抛出异常 ---
    if (kIsWeb) {
      throw UnsupportedError(
        'downloadBook 方法不能在Web上调用，请使用 downloadBookForWeb。',
      );
    }
    // 创建一个唯一的临时目录，避免冲突
    final tempDir = await Directory.systemTemp.createTemp(
      'book_downloader_${book.bookId}_',
    );

    var stage='transfer';
    try {
      onStatusUpdate('正在获取缓存文件链接...');
      onProgressUpdate(0.0);
      onMetrics?.call({'bodyPhase': 'transfer'});
      final zipLink = await _apiClient.getCacheZipLink(book.bookId);

      // 1. 下载ZIP文件
      final zipFilePath = p.join(tempDir.path, '${book.bookId}.zip');
      void received(int received, int total) {
        onMetrics?.call({'receivedBytes': received, 'totalBytes': total > 0 ? total : null});
        if (total > 0) onProgressUpdate((received / total).clamp(0.0, 1.0).toDouble() * 0.4);
        onStatusUpdate('正在下载缓存文件... ${(received / 1024 / 1024).toStringAsFixed(2)}MB');
      }
      if (IosBookTransfer.supported && Uri.tryParse(zipLink)?.scheme == 'https') {
        onMetrics?.call({'transferMode': 'iosBackground'});
        onStatusUpdate('正在通过 iOS 系统后台传输正文...');
        try {
          await IosBookTransfer.download(zipLink, zipFilePath, received);
        } on PlatformException catch (error) {
          // Only a pre-transfer workspace failure may fall back. Never repeat
          // a request after an HTTP refusal or a failed in-flight transfer.
          if (error.code != 'workspace_unavailable' && error.code != 'invalid_path') rethrow;
          ReviewDiagnostics.record('background.foregroundFallback', {'reason': error.code});
          onMetrics?.call({'transferMode': 'foreground'});
          onStatusUpdate('后台目录不可用，使用普通下载，请保持应用在前台');
          await _dio.download(zipLink, zipFilePath, onReceiveProgress: received);
        } on MissingPluginException {
          ReviewDiagnostics.record('background.foregroundFallback', {'reason': 'missing_bridge'});
          onMetrics?.call({'transferMode': 'foreground'});
          onStatusUpdate('后台模块不可用，使用普通下载，请保持应用在前台');
          await _dio.download(zipLink, zipFilePath, onReceiveProgress: received);
        }
      } else {
        await _dio.download(zipLink, zipFilePath, onReceiveProgress: received);
      }

      // 2. 解压文件
      stage='unzip';
      ReviewDiagnostics.record('download.stage',{'revision':'rc22','stage':stage});
      onStatusUpdate('正在解压文件...');
      final extractDir = Directory(p.join(tempDir.path, 'extracted'));
      await extractDir.create();

      // --- 这里是关键的修改点 ---
      // 不再使用 InputFileStream，避免文件句柄泄露
      final zipBytes = await File(zipFilePath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);
      // --- 修改结束 ---

      for (var file in archive) {
        final filename = p.normalize(p.join(extractDir.path, file.name));
        if (p.isAbsolute(file.name) || !p.isWithin(extractDir.path, filename)) {
          throw const FormatException('压缩包路径越界');
        }
        if (file.isFile) {
          final outFile = File(filename);
          await outFile.create(recursive: true);
          await outFile.writeAsBytes(file.content as List<int>);
        }
      }
      onProgressUpdate(0.5); // 解压完成，进度50%

      // 3. 解密章节
      stage='decode';
      ReviewDiagnostics.record('download.stage',{'revision':'rc22','stage':stage});
      onMetrics?.call({'bodyPhase': 'decode'});
      onStatusUpdate('正在解密章节...');
      final chapterFiles = await extractDir.list().toList();
      final Map<String, String> decryptedChapters = {};
      for (int i = 0; i < chapterFiles.length; i++) {
        var fileEntity = chapterFiles[i];
        if (fileEntity is File) {
          final chapterId = p.basenameWithoutExtension(fileEntity.path);
          final encryptedContent = await fileEntity.readAsString();
          decryptedChapters[chapterId] = _apiClient.decryptChapterContent(
            encryptedContent,
          );
        }
        onProgressUpdate(0.5 + (i / chapterFiles.length) * 0.2); // 解密占20%进度
      }

      // 4. 根据格式生成文件
      final verified = book.catalog.where((c) => decryptedChapters[c.id]?.trim().isNotEmpty == true).length;
      onMetrics?.call({'bodyPhase': 'verified', 'bodyChapters': verified});
      if (verified != book.catalog.length || book.catalog.isEmpty) throw StateError('正文不完整：$verified/${book.catalog.length} 章');
      stage='export';
      ReviewDiagnostics.record('download.stage',{'revision':'rc22','stage':stage,'verified':verified});
      onStatusUpdate('正在生成文件...');
      switch (format) {
        case DownloadFormat.singleTxt:
          await _generateSingleTxt(book, decryptedChapters, savePath);
          break;
        case DownloadFormat.epub:
          await _generateEpub(book, decryptedChapters, savePath, epubOptions, onStatusUpdate, onEpubWarnings, continuousTaskId: continuousTaskId, onPrepared: onEpubPrepared);
          break;
        case DownloadFormat.chapterTxt:
          await _generateChapterTxts(book, decryptedChapters, savePath);
          break;
      }
      onProgressUpdate(1.0);
      onStatusUpdate('下载完成！');
    } catch (e) {
      ReviewDiagnostics.record('download.failed',{'revision':'rc22','stage':stage,'kind':e.runtimeType.toString()});
      onStatusUpdate('下载失败: $e');

      rethrow;
    } finally {
      // 确保临时文件夹最后一定会被清理
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  // --- 私有辅助方法 (这部分无需修改) ---

  String _sanitizeFilename(String name) {
    return name.replaceAll(RegExp(r'[/:*?"<>|]'), '_');
  }

  // --- 新增: 为Web生成TXT文件内容的方法 ---
  Future<Uint8List> _generateSingleTxtForWeb(
      Book book,
      Map<String, String> chapters,
      ) async {
    final buffer = StringBuffer();
    buffer.writeln('标题: ${book.title}');
    buffer.writeln('作者: ${book.author}');
    buffer.writeln('\n简介:\n${book.intro}\n\n---\n');

    for (var chapterMeta in book.catalog) {
      if (chapters.containsKey(chapterMeta.id)) {
        buffer.writeln('\n${chapterMeta.title}\n');
        buffer.writeln(chapters[chapterMeta.id]);
      }
    }
    // 将字符串转换为UTF-8编码的Uint8List
    return utf8.encode(buffer.toString());
  }

  Future<void> _generateSingleTxt(
      Book book,
      Map<String, String> chapters,
      String path,
      ) async {
    final buffer = StringBuffer();
    buffer.writeln('标题: ${book.title}');
    buffer.writeln('作者: ${book.author}');
    buffer.writeln('\n简介:\n${book.intro}\n\n---\n');

    for (var chapterMeta in book.catalog) {
      if (chapters.containsKey(chapterMeta.id)) {
        buffer.writeln('\n${chapterMeta.title}\n');
        buffer.writeln(chapters[chapterMeta.id]);
      }
    }
    await File(path).writeAsString(buffer.toString());
  }

  Future<void> _generateChapterTxts(
      Book book,
      Map<String, String> chapters,
      String dirPath,
      ) async {
    final bookDir = Directory(p.join(dirPath, _sanitizeFilename(book.title)));
    await bookDir.create(recursive: true);

    for (var chapterMeta in book.catalog) {
      if (chapters.containsKey(chapterMeta.id)) {
        final chapterFile = File(
          p.join(bookDir.path, '${_sanitizeFilename(chapterMeta.title)}.txt'),
        );
        await chapterFile.writeAsString(chapters[chapterMeta.id]!);
      }
    }
  }

  // ==================== EPUB 生成核心函数 ====================

  Future<Uint8List> _generateEpubForWeb(
      Book book, Map<String, String> chapters, DownloadEpubOptions options,
      void Function(String) status, void Function(List<String>)? onWarnings) async {
    status('正在准备 EPUB 封面及评论...');
    final cover = options.needsCover && book.imgUrl.isNotEmpty
        ? await _downloadImageForWeb(book.imgUrl) : null;
    final result = await prepareDownloadEpub(book, chapters, options: options,
      source: reviewSource, contextSource: contextReviewSource, cover: cover, onStatus: status,
      evaluationFields: evaluationSource?.call(book) ?? const {});
    onWarnings?.call(result.warnings);
    onMetrics?.call({...result.bookWriteMetrics, 'writtenParagraph': result.paragraphReviewCount,
      'writtenParagraphChapters': result.paragraphChapterCount});
    return result.bytes;
  }

  Future<void> _generateEpub(Book book, Map<String, String> chapters,
      String path, DownloadEpubOptions options, void Function(String) status,
      void Function(List<String>)? onWarnings, {String? continuousTaskId, EpubOutputPrepared? onPrepared}) async {
    final cover = options.needsCover && book.imgUrl.isNotEmpty ? await _downloadImageForWeb(book.imgUrl) : null;
    if (options.continuousRequests > 0 && options.authorizedOnlineReviews && options.paragraphReviews) {
      if(continuousTaskId==null||continuousSource==null){throw StateError('连续采集任务未初始化，未退回100次旧模式');}
      status('正在建立连续采集工作区…');
      ReviewDiagnostics.record('continuous.prepare',{'revision':'rc22','limit':options.continuousRequests});
      final workspace = await ContinuousReviewWorkspace.create(continuousTaskId,EpubSourceSnapshot(book,chapters,options,cover));
      await _runContinuous(workspace,path,status,onWarnings,exportOnly:false);
      return;
    }
    final result = await prepareDownloadEpub(book, chapters, options: options,
      source: reviewSource, contextSource: contextReviewSource, cover: cover, onStatus: status,
      evaluationFields: evaluationSource?.call(book) ?? const {});
    onWarnings?.call(result.warnings);
    final metrics = <String, Object?>{
      ...result.bookWriteMetrics, 'writtenParagraph': result.paragraphReviewCount,
      'writtenParagraphChapters': result.paragraphChapterCount,
    };
    await writeVerifiedEpub(path, result.bytes, onPrepared: (digest) async {
      if (result.warnings.isNotEmpty && options.wantsReviews) {
        try {
          await EpubSourceSnapshot.save(result.bytes, EpubSourceSnapshot(book, chapters, options, cover));
        } catch (_) { onWarnings?.call(['补评快照不可用']); }
      }
      metrics['outputEpubSha256'] = digest;
      await onPrepared?.call(result.bytes.length, metrics);
    });
    onMetrics?.call(metrics);
    if (result.warnings.isEmpty) {
      final cleanup = await _finishReviewExport(book, options);
      if (cleanup != null) onWarnings?.call([cleanup]);
    }
  }

  Future<void> beginContinuousSupplement(String id,EpubSourceSnapshot snapshot,String path,void Function(String) status,
    void Function(List<String>)? warnings,{required List<Review> preservedReviews,
    PreservedEpubMedia preservedMedia=PreservedEpubMedia.empty,String? priorCoverage,
    Map<String,String> evaluationFields=const {}}) async {
    if(continuousSource==null){throw StateError('连续补评来源不可用');}
    final workspace=await ContinuousReviewWorkspace.create(id,snapshot,preservedReviews:preservedReviews,preservedMedia:preservedMedia,
      priorCoverage:priorCoverage,evaluationFields:evaluationFields);
    onMetrics?.call({'transferMode':'local','rc19OriginalRows':preservedReviews.length});
    await _runContinuous(workspace,path,status,warnings,exportOnly:false);
  }

  Future<void> resumeContinuous(String id,String path,void Function(String) status,void Function(List<String>)? warnings,{required bool exportOnly}) async {
    final workspace=await ContinuousReviewWorkspace.open(id);
    await _runContinuous(workspace,path,status,warnings,exportOnly:exportOnly);
  }

  Future<void> _runContinuous(ContinuousReviewWorkspace workspace,String path,void Function(String) status,
      void Function(List<String>)? warnings,{required bool exportOnly}) async {
    final existing=File(path);
    if(await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.notFound){
      if(workspace.outputDigest==null||await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.file||
        (await sha256.bind(existing.openRead()).first).toString()!=workspace.outputDigest){throw StateError('目标文件已存在且无法确认归属，未覆盖');}
      onMetrics?.call(workspace.outputMetrics);
      warnings?.call(workspace.outputWarnings);
      return;
    }
    await workspace.startSession();
    try {
    final snapshot=await workspace.snapshot();
    final preserved=await workspace.preservedRows();
    final media=await workspace.preservedMedia();
    // Fail before spending any more requests if a committed attachment was lost.
    media.bind(preserved, snapshot.book.catalog.map((chapter) => chapter.id));
    ReviewDiagnostics.record('continuous.snapshotReady',{'revision':'rc22','chapters':snapshot.book.catalog.length});
    onMetrics?.call({'rc19Continuous':true,'bodyPhase':'verified','bodyChapters':snapshot.book.catalog.length,
      'totalChapters':snapshot.book.catalog.length,'rc19Used':workspace.used,'rc19Limit':workspace.limit});
    if (!exportOnly && !(workspace.bookComplete && workspace.paragraphComplete)) {
      if(workspace.sourceStopped || workspace.remaining<=0) {
        if(!snapshot.options.continuousExportPartial||workspace.paused)throw const ContinuousReviewPending('连续任务已停止或额度用尽，可直接导出已收集内容');
        // Previously saved source stop or budget exhaustion is not an export lock.
      }else{
        if(continuousSource==null)throw const ContinuousReviewPending('评论来源不可用，可直接导出已收集内容');
        await continuousSource!(workspace,snapshot,status);
      }
    }
    final data=await workspace.data();
    final complete=data.bookComplete&&data.paragraphComplete;
    // Source access and local output permission are independent. Even zero
    // comments is a valid explicitly permitted partial export of verified text.
    final autoPartial=snapshot.options.continuousExportPartial&&!workspace.paused;
    if (!exportOnly && (workspace.paused || (!complete && !autoPartial))) {
      throw const ContinuousReviewPending('已保存采集进度；可在同一任务继续或立即导出，未生成中间 EPUB');
    }
    status('正在统一生成最终 EPUB...');
    final options=DownloadEpubOptions.fromJson(snapshot.options.toJson(),allowWithoutReviews:exportOnly || autoPartial || workspace.allowPartial);
    final result=buildDownloadEpub(snapshot.book,snapshot.chapters,options:options,reviews:data,
      cover:snapshot.cover,preservedReviews:preserved,preservedMedia:media,verifyRecovery:true);
    final digest=sha256.convert(result.bytes).toString();
    final outputMetrics=<String,Object?>{...result.bookWriteMetrics,'writtenParagraph':result.paragraphReviewCount,
      'writtenParagraphChapters':result.paragraphChapterCount,'outputEpubSha256':digest,
      'preservedReviewImages':media.reviewCount, 'preservedChapterImages':media.chapterCount,
      'rc19Used':workspace.used,'rc19Limit':workspace.limit,'rc19Exported':true};
    final finalWarnings=List<String>.unmodifiable({...result.warnings,...data.sourceWarnings});
    if(finalWarnings.isNotEmpty){
      // A partial final copy remains eligible for later explicit supplementation.
      await EpubSourceSnapshot.save(result.bytes,EpubSourceSnapshot(snapshot.book,snapshot.chapters,options,snapshot.cover));
    }
    await workspace.recordOutput(digest,outputMetrics,finalWarnings);
    await writeVerifiedEpub(path,result.bytes);
    ReviewDiagnostics.record('continuous.export',{'revision':'rc25',
      'used':workspace.used,'limit':workspace.limit,'writtenBook':result.bookReviewCount,
      'writtenParagraph':result.paragraphReviewCount,'complete':complete});
    onMetrics?.call(outputMetrics);
    warnings?.call(finalWarnings);
    } finally {await workspace.closeSession();}
  }

  Future<void> finalizeContinuous(String id,String path) async {
    final workspace=await ContinuousReviewWorkspace.open(id);
    final snapshot=await workspace.reader();
    if(workspace.outputDigest==null||await FileSystemEntity.type(path,followLinks:false)!=FileSystemEntityType.file||
      (await sha256.bind(File(path).openRead()).first).toString()!=workspace.outputDigest){
      throw StateError('最终 EPUB 尚未保存或已变化，保留任务资料');
    }
    if(workspace.outputWarnings.isEmpty){
      final cleanup=await _finishReviewExport(snapshot.book,DownloadEpubOptions.fromJson(snapshot.options.toJson(),authorizedOnlineReviews:true));
      if(cleanup!=null){throw StateError(cleanup);}
    }
    await ContinuousReviewWorkspace.discard(id);
  }

  Future<DownloadEpubResult> supplementEpub(EpubSourceSnapshot snapshot, String path, DownloadEpubOptions options,
      void Function(String) status, {bool finalize = true, List<Review> preservedReviews = const [],
        PreservedEpubMedia preservedMedia = PreservedEpubMedia.empty, Map<String,String> evaluationFields=const {},
        Future<void> Function(DownloadEpubResult, Map<String,Object?>)? onPrepared,
        (int, int)? collectionRange}) async {
    if(options.continuousRequests>0&&options.authorizedOnlineReviews&&options.paragraphReviews){
      throw StateError('连续额度必须进入连续任务，禁止退回单轮补评');
    }
    if (collectionRange != null && finalize) throw ArgumentError('Scoped collection cannot finalize a whole book');
    onMetrics?.call({'bodyPhase': 'verified', 'bodyChapters': snapshot.book.catalog.length, 'transferMode': 'local'});
    final result = await prepareDownloadEpub(snapshot.book, snapshot.chapters, options: options,
      source: reviewSource, contextSource: contextReviewSource, cover: snapshot.cover, onStatus: status,
      evaluationFields: {...evaluationFields, ...?evaluationSource?.call(snapshot.book)}, preservedReviews: preservedReviews,
      preservedMedia: preservedMedia, verifyRecovery: true, collectionRange: collectionRange);
    final previous = preservedReviews.where((r) => r.type == ReviewType.paragraph).length;
    final metrics = <String,Object?>{
      ...result.bookWriteMetrics, 'writtenParagraph': result.paragraphReviewCount,
      'writtenParagraphChapters': result.paragraphChapterCount,
      'preservedReviewRows': preservedReviews.length,
      'preservedReviewImages': preservedMedia.reviewCount, 'preservedChapterImages': preservedMedia.chapterCount,
      'mergedReviewRows': result.bookReviewCount + result.paragraphReviewCount,
      'preservedParagraphRows': previous,
      'addedParagraphRows': result.paragraphReviewCount - previous,
    };
    var output = result;
    await writeVerifiedEpub(path, result.bytes, onPrepared: (digest) async {
      metrics['outputEpubSha256'] = digest;
      if (!finalize || result.warnings.isNotEmpty) {
        try {
          await EpubSourceSnapshot.save(result.bytes, EpubSourceSnapshot(snapshot.book,
            snapshot.chapters, options, preservedMedia.cover?.bytes ?? snapshot.cover));
        } catch (_) {
          output = result.withWarnings([...result.warnings, '补评副本后续快照不可用']);
        }
      }
      await onPrepared?.call(output, metrics);
    });
    onMetrics?.call(metrics);
    if (output.warnings.isEmpty && finalize) {
      final cleanup = await _finishReviewExport(snapshot.book, options);
      if (cleanup != null) return output.withWarnings([cleanup]);
    }
    return output;
  }

  /// The history intent must be durable before the verified file becomes visible.
  static Future<String> writeVerifiedEpub(String path, Uint8List bytes,
      {Future<void> Function(String digest)? onPrepared}) async {
    final target = File(path);
    final temp = await target.parent.createTemp('.epub-write-');
    final pending = File(p.join(temp.path, 'book.epub'));
    final digest = sha256.convert(bytes).toString();
    try {
      await pending.writeAsBytes(bytes, flush: true);
      if (await pending.length() != bytes.length ||
          (await sha256.bind(pending.openRead()).first).toString() != digest) {
        throw StateError('EPUB 文件写入校验失败');
      }
      // Supplement paths are allocated as unused paths. Reject an existing
      // target rather than allowing rename to overwrite an older EPUB.
      if (await FileSystemEntity.type(target.path,followLinks:false) != FileSystemEntityType.notFound) {
        throw StateError('目标文件已存在，请使用新的文件名');
      }
      if (onPrepared != null) {
        await onPrepared(digest);
        if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) {
          throw StateError('目标文件已存在，请使用新的文件名');
        }
      }
      await pending.rename(target.path);
      if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.file ||
          await target.length() != bytes.length ||
          (await sha256.bind(target.openRead()).first).toString() != digest) {
        throw StateError('最终 EPUB 校验失败，保留文件供检查');
      }
      return digest;
    } finally {
      // Never recursively remove unknown files or turn a verified save into
      // a failed download just because the temporary directory is busy.
      try {
        if (await FileSystemEntity.type(pending.path, followLinks: false) == FileSystemEntityType.file) {
          await pending.delete();
        }
        await temp.delete();
      } on FileSystemException {
        ReviewDiagnostics.record('epub.cleanupFailed', {});
      }
    }
  }

  // 下载封面图片（Web版本）
  Future<List<int>?> _downloadImageForWeb(String url) async {
    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      return response.data;
    } catch (e) {
      ReviewDiagnostics.record('cover.failed', {'kind': e.runtimeType.toString()});
      return null;
    }
  }
}
