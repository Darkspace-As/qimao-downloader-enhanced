import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';
import 'package:flutter/services.dart';
import '../../enhanced/download/review_diagnostics.dart';
import 'diagnostic_export_button.dart';

class ReviewDiagnosticsScreen extends StatefulWidget {
  const ReviewDiagnosticsScreen({super.key});
  @override
  State<ReviewDiagnosticsScreen> createState() => _ReviewDiagnosticsScreenState();
}
class _ReviewDiagnosticsScreenState extends State<ReviewDiagnosticsScreen> {
  late Future<String> _log = ReviewDiagnostics.read();
  void _refresh() => setState(() => _log = ReviewDiagnostics.read());
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BookPageBar('诊断日志', actions: [
      IconButton(tooltip: '刷新', icon: const Icon(Icons.refresh), onPressed: _refresh),
      IconButton(tooltip: '清空日志', icon: const Icon(Icons.delete_outline), onPressed: () async {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('清空诊断日志？'), content: const Text('仅删除诊断记录，不影响书籍与设置。'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('清空'))]));
        if (confirmed != true || !mounted) return;
        try {
          await ReviewDiagnostics.clear();
          if (mounted) _refresh();
        } catch (_) {
          if (mounted) ScaffoldMessenger.of(this.context).showSnackBar(const SnackBar(content: Text('清空失败，请重试')));
        }
      }),
    ]),
    body: FutureBuilder<String>(future: _log, builder: (context, snapshot) {
      final value = snapshot.data ?? '';
      return ListView(padding: const EdgeInsets.all(20), children: [
        const Text('保留最近 400 条评论诊断事件（UTC 时间）。记录结构类型、计数和异常类别。旧版已导出的日志可能含书籍标识。日志仅保存在本机；复制或导出前请自行检查。可将 TXT 保存到文件 App，主动分享给协助排查问题的人。'),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: value.isEmpty ? null : () async {
          await Clipboard.setData(ClipboardData(text: value));
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('诊断日志已复制')));
        }, icon: const Icon(Icons.copy), label: const Text('复制全部日志')),
        const SizedBox(height: 8),
        DiagnosticExportButton(enabled: value.isNotEmpty),
        const SizedBox(height: 12),
        if (snapshot.connectionState != ConnectionState.done) const LinearProgressIndicator()
        else SelectableText(value.isEmpty ? '暂无诊断日志，请先执行书评查询或下载。' : value),
      ]);
    }),
  );
}
