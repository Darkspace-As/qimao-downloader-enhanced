import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_file/open_file.dart';
import 'package:flutter/foundation.dart';
import 'dart:io' show Platform, Directory;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_saver/file_saver.dart';
import 'package:device_info_plus/device_info_plus.dart'; // 新增: 用于获取设备信息

import '../../core/book_downloader.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/download_settings.dart';
import '../../enhanced/download/download_paths.dart';
import '../../enhanced/download/chapter_selection.dart';
import 'download_epub_dialog.dart';
import 'review_task_budget_dialog.dart';
import 'book_review_summary.dart';
import '../screens/qimao_evaluation_screen.dart';
import '../../models/book.dart';
import '../../enhanced/reviews/review.dart';
import '../../providers/book_provider.dart';

final bool isAndroid = !kIsWeb && Platform.isAndroid;
final bool isIOS = !kIsWeb && Platform.isIOS;

class BookDetailView extends ConsumerStatefulWidget {
  const BookDetailView({super.key});

  @override
  ConsumerState<BookDetailView> createState() => _BookDetailViewState();
}

class _BookDetailViewState extends ConsumerState<BookDetailView> {
  DownloadFormat _selectedFormat = DownloadFormat.epub;
  DownloadEpubOptions _epubOptions = const DownloadEpubOptions();
  String? _lastDownloadedPath;

  Future<String?> _getMobileDownloadsDirectory() async {
    Directory? directory;
    try {
      if (Platform.isIOS) {
        directory = await bookDownloadDirectory(epub: _selectedFormat == DownloadFormat.epub);
      } else {
        directory = Directory('/storage/emulated/0/Download');
        if (!await directory.exists()) {
          directory = await getExternalStorageDirectory();
        }
      }
    } catch (err) {
      if (!mounted) return null;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('无法获取下载目录')));
    }
    return directory?.path;
  }

  Future<Book?> _chooseTask(Book book) async {
    var first = '1';
    var last = '${book.catalog.length}';
    var category = book.category ?? '';
    var publishedDate = book.publishedDate ?? '';
    var publicationStatus = book.publicationStatus ?? '';
    var advanced = false;
    String? error;
    final epub = _selectedFormat == DownloadFormat.epub;
    final onlineReviews = epub && (await ref.read(reviewConsentProvider.future).catchError((Object _) => false));
    if (!mounted) return null;
    final sourceAvailable = onlineReviews || ref.read(downloadReviewSourceProvider) != null;
    final defaults = _epubOptions;
    var draft = defaults;
    var partial = true;
    return Navigator.of(context).push<Book>(MaterialPageRoute(builder: (context) =>
      StatefulBuilder(builder: (context, update) {
        final effective = advanced ? draft : defaults;
        final showReviewPolicy = epub && effective.wantsReviews;
        Widget field(String label, String value, ValueChanged<String> changed, {bool numeric = false, int? maxLength}) =>
          Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(
            key: ValueKey(label), initialValue: value, onChanged: changed, maxLength: maxLength,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            decoration: InputDecoration(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.always,
              border: const OutlineInputBorder(), counterText: '', contentPadding: const EdgeInsets.all(14)),
          ));
        Widget panel(String title, IconData icon, List<Widget> children) => Card(
          margin: const EdgeInsets.only(bottom: 12), clipBehavior: Clip.antiAlias,
          child: ExpansionTile(leading: Icon(icon), title: Text(title), childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8), children: children));
        return Scaffold(appBar: AppBar(title: const Text('下载任务')),
          body: SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(book.title, style: Theme.of(context).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Text('共 ${book.catalog.length} 章 · ${epub ? "EPUB" : "TXT"}'),
              Text(advanced ? '仅本次调整，不修改默认配置' : '默认整本 · 使用已保存的设置', style: Theme.of(context).textTheme.bodySmall),
            ]))),
            const SizedBox(height: 12),
            SwitchListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 8), title: const Text('自定义本次任务'),
              value: advanced, onChanged: (v) => update(() { advanced = v; partial = true; error = null; })),
            if (advanced) ...[
              panel('导出范围', Icons.format_list_numbered, [
                const Text('包含起止章节，来源可能仍提供整本缓存。'),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: field('起始章', first, (v) => first = v, numeric: true)),
                  const SizedBox(width: 12),
                  Expanded(child: field('结束章', last, (v) => last = v, numeric: true)),
                ]),
              ]),
              if (epub) ...[
                panel('本书资料', Icons.edit_note, [
                  field('类型', category, (v) => category = v, maxLength: 80),
                  field('上架日期（未知可留空）', publishedDate, (v) => publishedDate = v, maxLength: 40),
                  field('连载状态', publicationStatus, (v) => publicationStatus = v, maxLength: 40),
                  const Text('标签多选可在下方扉页设置中调整。'),
                ]),
                panel('本次 EPUB 设置', Icons.tune, [
                  for (final item in [('title', '扉页与标签'), ('layout', '正文排版'), ('content', '内容收录'), ('marker', '段评气泡')])
                    ListTile(title: Text(item.$2), trailing: const Icon(Icons.chevron_right), onTap: () async {
                      final options = await showDownloadEpubOptions(context, draft,
                        sourceAvailable: sourceAvailable, section: item.$1, book: book.copyWith(
                          category: category, publishedDate: publishedDate, publicationStatus: publicationStatus));
                      if (!context.mounted || options == null) return;
                      update(() { draft = options; partial = true; });
                    }),
                ]),
              ],
            ],
            if (epub) Card(child: ListTile(
              title: Text(onlineReviews ? '评论自动收录已启用' : '评论自动收录未启用'),
              subtitle: const Text('授权在设置中统一管理；段评随已取得的正文自动匹配。'))),
            if (showReviewPolicy) Card(child: CheckboxListTile(
              title: const Text('允许部分评论收录'),
              subtitle: const Text('接口、预算或段落匹配失败时保留已取得的内容并标记部分完成；不勾选则严格失败。'),
              value: partial, onChanged: (v) => update(() => partial = v ?? false))),
            if (error != null) Padding(padding: const EdgeInsets.all(12), child: Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ])),
          bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(16),
            child: FilledButton(onPressed: () {
              try {
                final selected = advanced ? selectDownloadChapters(book, int.parse(first.trim()), int.parse(last.trim()))
                  .copyWith(category: category.trim(), publishedDate: publishedDate.trim(), publicationStatus: publicationStatus.trim()) : book;
                _epubOptions = DownloadEpubOptions.fromJson(effective.toJson(), allowWithoutReviews: partial, authorizedOnlineReviews: epub && onlineReviews);
                Navigator.pop(context, selected);
              } catch (_) { update(() => error = '章节范围或配置无效，请检查后重试'); }
            }, child: const Text('开始下载')))),
        );
      })));
  }

  Future<void> _startDownload(Book book) async {
    if (book.catalog.isEmpty) return;
    if (_selectedFormat == DownloadFormat.epub) {
      try {
        _epubOptions = await DownloadSettings.load();
        final metadata = await DownloadSettings.loadBookMetadata(book.bookId);
        _epubOptions = _epubOptions.withBookTags(book.bookId, metadata['titleTags']);
        book = book.copyWith(category: metadata['category'], publishedDate: metadata['publishedDate'], publicationStatus: metadata['publicationStatus']);
      }
      catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法读取书籍设置，请检查后重试')));
        return;
      }
    }
    if (!mounted) return;
    final originalCatalog = book.catalog;
    final originalCount = originalCatalog.length;
    final selection = await _chooseTask(book);
    if (!mounted || selection == null) return;
    book = selection;
    if (!kIsWeb && _selectedFormat==DownloadFormat.epub && _epubOptions.authorizedOnlineReviews && _epubOptions.paragraphReviews) {
      final hasImages = _epubOptions.commentImages && _epubOptions.bookReviews &&
        (ref.read(qimaoReviewSessionsProvider)[book.bookId]?.reviewImages.isNotEmpty ?? false);
      int? budget;
      if (hasImages) {
        if (!mounted) return;
        budget = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('书评图片使用单轮导出'),
        content: const Text('已导入书评图片。连续模式尚不保存图片，请使用单轮模式保留图片。'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 0), child: const Text('单轮导出'))],
        ));
      } else {
        if (!mounted) return;
        budget = await chooseReviewTaskBudget(context,initial:_epubOptions.continuousRequests,title:'确认本次下载采集额度');
      }
      if(!mounted||budget==null)return;
      _epubOptions=_epubOptions.withContinuousBudget(budget);
    }
    String? outputPath;
    final fileName = safeBookFileName(book.title, book.bookId) +
      (book.catalog.length == originalCount ? '' : '-${originalCatalog.indexOf(book.catalog.first) + 1}-${originalCatalog.indexOf(book.catalog.last) + 1}');

    try {
      if (kIsWeb) {
        if (_selectedFormat == DownloadFormat.chapterTxt) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('不支持分章节下载'),
              content: const Text('Web 平台不支持分章节下载，请选择单文件下载。'),
              actions: [
                TextButton(
                  child: const Text('确定'),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          );
          return;
        } else {
          String extension = _selectedFormat == DownloadFormat.singleTxt
              ? 'txt'
              : 'epub';
          outputPath = '$fileName.$extension';
        }
      } else if (isAndroid || isIOS) {
        var hasPermission = true;
        if (isAndroid) {
          // --- 修改点: 根据安卓版本请求权限 ---
          final deviceInfo = await DeviceInfoPlugin().androidInfo;
          PermissionStatus status;

          // Android 11 (API 30) 或更高版本
          if (deviceInfo.version.sdkInt >= 30) {
            status = await Permission.manageExternalStorage.status;
            if (!status.isGranted) {
              status = await Permission.manageExternalStorage.request();
            }
          } else {
            // Android 10 (API 29) 或更低版本
            status = await Permission.storage.status;
            if (!status.isGranted) {
              status = await Permission.storage.request();
            }
          }
          hasPermission = status.isGranted;
        }

        if (hasPermission) {
          final String? downloadsPath = await _getMobileDownloadsDirectory();

          if (downloadsPath != null) {
            if (_selectedFormat == DownloadFormat.chapterTxt) {
              outputPath = '$downloadsPath/$fileName';
            } else {
              String extension = _selectedFormat == DownloadFormat.singleTxt
                  ? 'txt'
                  : 'epub';
              outputPath = '$downloadsPath/$fileName.$extension';
            }
            if (_selectedFormat != DownloadFormat.chapterTxt) {
              outputPath = await unusedBookPath(outputPath);
            }
          } else {
            throw Exception("无法获取下载目录。");
          }
        } else {
          if (!mounted) return;
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('权限不足'),
              content: const Text('需要存储权限才能下载文件'),
              actions: [
                TextButton(
                  child: const Text('确定'),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          );
          return;
        }
      } else {
        if (_selectedFormat == DownloadFormat.chapterTxt) {
          outputPath = await FilePicker.platform.getDirectoryPath(
            dialogTitle: '请选择保存目录',
          );
        } else {
          String extension = _selectedFormat == DownloadFormat.singleTxt
              ? 'txt'
              : 'epub';
          outputPath = await FilePicker.platform.saveFile(
            dialogTitle: '请选择保存位置',
            fileName: '$fileName.$extension',
            type: FileType.custom,
            allowedExtensions: [extension],
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('文件路径获取失败: $e')));
      return;
    }

    if (!mounted) return;
    if (outputPath != null) {
      setState(() {
        _lastDownloadedPath = outputPath;
      });
      ref
          .read(downloadProvider.notifier)
          .startDownload(
        book: book,
        format: _selectedFormat,
        savePath: outputPath,
        epubOptions: _epubOptions,
      );
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(behavior: SnackBarBehavior.floating, content: Text('操作已取消')));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<DownloadState>(downloadProvider, (previous, next) {
      if (previous?.isDownloading == true && !next.isDownloading && (next.status.contains('成功') || next.status.startsWith('已生成（部分内容不可用）'))) {
        if (_lastDownloadedPath != null) {
          final String path = _lastDownloadedPath!;
          final String fileName = p.basename(path);

          if (kIsWeb) {
            if (next.data != null) {
              FileSaver.instance.saveFile(
                  name: p.basenameWithoutExtension(fileName),
                  bytes: next.data!,
                  fileExtension: p.extension(fileName).replaceFirst('.', ''),
                  mimeType: MimeType.text
              );
              ref.read(downloadProvider.notifier).clearDownloadData();
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('${next.status}\n$path'),
                  behavior: SnackBarBehavior.floating,
                  persist: false,
                  action: _selectedFormat != DownloadFormat.chapterTxt
                      ? SnackBarAction(
                    label: '打开',
                    onPressed: () => OpenFile.open(path),
                  )
                      : null,
                )
            );
          }
          _lastDownloadedPath = null;
        }
      }
    });

    ref.listen<BookState>(bookProvider, (previous, next) {
      if (next.error != null && previous?.error == null) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('获取信息失败'),
            content: Text('请检查小说ID是否正确\n${next.error}'),
            actions: [
              TextButton(
                child: const Text('确定'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        );
      }
    });

    final bookState = ref.watch(bookProvider);
    final book = bookState.book;

    if (bookState.isLoading) {
      return Container(
        constraints: const BoxConstraints(minHeight: 400),
        child: const Center(child: CircularProgressIndicator()),
      );
    }

    if (book == null) {
      return Container(
        constraints: const BoxConstraints(minHeight: 400),
        child: const Center(child: Text('请输入小说ID以获取信息')),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (book.imgUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      book.imgUrl,
                      width: 88,
                      height: 124,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.book, size: 88),
                    ),
                  ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        '作者: ${book.author}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '标签: ${book.tags}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        '字数: ${book.wordsNum}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('简介', style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            Text(book.intro, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
            _evaluationCard(book),
            const SizedBox(height: 24),
            _buildDownloadControls(book),
          ],
        ),
      ),
    );
  }

  Widget _evaluationCard(Book book) {
    final session = ref.watch(qimaoReviewSessionsProvider)[book.bookId];
    final fields = {...?ref.watch(qimaoEvaluationCacheProvider)[book.bookId], ...?session?.bookReviews?.evaluation.fields};
    final reviewStatus = ref.watch(autoReviewStatusProvider)[book.bookId];
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('书籍评价', style: Theme.of(context).textTheme.titleMedium),
        Text('评分：${fields['评分'] ?? "未知"} · 评价人数：${fields['评价人数'] ?? "未知"}'),
        if (fields['评价评论数'] != null) Text('评价评论数：${fields['评价评论数']}'),
        if (reviewStatus != null) Text(reviewStatus),
        if (session?.bookReviews case final reviews?)
          BookReviewSummary(
            textCount: reviews.reviews.where((row) => !row.isRatingOnly).length,
            ratingCount: reviews.reviews.where((row) => row.isRatingOnly).length,
            reportedTotal: reviews.evaluation.commentCount,
            pages: reviews.pagesRead, rejected: reviews.skippedRows,
            status: reviewStatus ?? '当前会话取得的评价',
          )
        else
          const Text('尚未载入书评'),
        for (final row in session?.bookReviews?.reviews.take(2) ?? const <Review>[])
          ListTile(contentPadding: EdgeInsets.zero, dense: true,
            title: Text(row.nickname ?? '匿名'),
            subtitle: Text(row.body ?? '', maxLines: 3, overflow: TextOverflow.ellipsis)),
        OutlinedButton.icon(icon: const Icon(Icons.chat_bubble_outline),
          label: const Text('书评、段评与评分'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => QimaoEvaluationScreen(book: book)))),
      ],
    )));
  }

  Widget _buildDownloadControls(Book book) {
    final downloadState = ref.watch(downloadProvider);

    // 1. 定义选项数据结构 (图标 + 文字)
    final List<ButtonSegment<DownloadFormat>> formatSegments = [
      const ButtonSegment(
        value: DownloadFormat.singleTxt,
        icon: Icon(Icons.description_outlined), // 未选中图标
        label: Text('TXT'),
      ),
      if (!kIsWeb)
        const ButtonSegment(
          value: DownloadFormat.chapterTxt,
          icon: Icon(Icons.format_list_numbered),
          label: Text('分章 TXT'),
        ),
      const ButtonSegment(
        value: DownloadFormat.epub,
        icon: Icon(Icons.import_contacts),
        label: Text('EPUB'),
      ),
    ];

    // 2. 构建选择器组件
    // 使用 Flexible 或 Expanded 防止溢出，或者放入 SingleChildScrollView
    final formatSelector = SegmentedButton<DownloadFormat>(
      segments: formatSegments,
      selected: {_selectedFormat}, // SegmentedButton 需要 Set 集合
      showSelectedIcon: false, // 选中时不显示额外的对勾图标（可选，看喜好）
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      onSelectionChanged: downloadState.isDownloading
          ? null // 下载中禁用
          : (Set<DownloadFormat> newSelection) {
        setState(() {
          // 获取集合中的第一个元素（也是唯一一个）
          _selectedFormat = newSelection.first;
        });
      },
    );

    final downloadButton = ElevatedButton.icon(
      icon: const Icon(Icons.download),
      label: const Text('开始下载'),
      onPressed: downloadState.isDownloading ? null : () => _startDownload(book),
      style: ElevatedButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // 由于 SegmentedButton 比下拉框宽，可能需要更大的断点
        const double breakpoint = 600.0;

        // 移动端/窄屏布局：垂直排列
        if (constraints.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, // 拉伸填满宽度
            children: [
              const Text('下载格式', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              // 如果选项太多，可以包裹在 SingleChildScrollView(scrollDirection: Axis.horizontal, child: ...)
              formatSelector,
              const SizedBox(height: 16),
              downloadButton,
            ],
          );
        }
        // 宽屏布局：水平排列
        else {
          return Row(
            children: [
              const Text('下载格式: ', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              formatSelector,
              const Spacer(),
              downloadButton,
            ],
          );
        }
      },
    );
  }
}
