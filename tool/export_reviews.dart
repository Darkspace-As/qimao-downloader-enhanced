import 'dart:convert';
import 'dart:io';
import 'package:swiftcat_downloader/enhanced/reviews/review.dart';
import 'package:swiftcat_downloader/enhanced/reviews/review_exporter.dart';
import 'package:swiftcat_downloader/enhanced/export_store.dart';

/// No network. Input must be user-owned or lawfully obtained comments.
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('用法: dart run tool/export_reviews.dart comments.json output-directory');
    exitCode = 64;
    return;
  }
  try {
    final input = File(args[0]);
    if (await input.length() > 20 * 1024 * 1024) throw const FormatException('评论输入超过20MB');
    final batch = ReviewBatch.importJson(await input.readAsString());
    for (final issue in batch.issues) { stderr.writeln('评论导入问题: $issue'); }
    if (batch.reviews.isEmpty && batch.issues.isNotEmpty) {
      throw const FormatException('没有可导出的有效评论');
    }
    final store = ExportStore(Directory(args[1]));
    final folder = await store.writeExport({
      'reviews.json':utf8.encode(ReviewExporter.toJson(batch.reviews)),
      'reviews.md':utf8.encode(ReviewExporter.toMarkdown(batch.reviews)),
      'import-report.txt':utf8.encode('离线导入；非七猫在线获取\n有效记录: ${batch.reviews.length}\n问题数: ${batch.issues.length}\n${batch.issues.join('\n')}'),
    });
    stdout.writeln('评论文件已写入: ${folder.path}');
    if (batch.issues.isNotEmpty) exitCode = 2;
  } catch (e) {
    stderr.writeln('评论导出失败（未修改正文文件）: $e');
    exitCode = 1;
  }
}
