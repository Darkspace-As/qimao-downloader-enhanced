import 'package:flutter/material.dart';
import 'book_prompts.dart';

/// Only display strings and the list order cross the platform boundary.
/// Values (e.g. a task or snapshot object) stay with the caller.
class BookAction<T extends Object> {
  const BookAction(
    this.value,
    this.title,
    this.symbol, {
    this.detail = '',
    this.destructive = false,
    this.enabled = true,
  });
  final T value;
  final String title, symbol, detail;
  final bool destructive, enabled;

  Map<String, Object> get spec => {
    'title': title,
    'symbol': symbol,
    'detail': detail,
    'destructive': destructive,
    'enabled': enabled,
  };
}

Future<T?> chooseBookAction<T extends Object>(
  BuildContext context,
  String title,
  List<BookAction<T>> options, {
  String message = '',
  String empty = '暂无可用操作',
}) async {
  final actions = List<BookAction<T>>.unmodifiable(options);
  final text = [
    if (message.isNotEmpty) message,
    if (actions.isEmpty) empty,
  ].join('\n');
  final answer = await showBookEditor(
    context,
    title,
    [
      BookField(
        title,
        style: 'actions',
        actions: [for (final item in actions) item.spec],
      ),
    ],
    message: text,
    fallback: () => showDialog<List<String>>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: actions.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return text.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(text),
                      );
              }
              final item = actions[index - 1];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: item.enabled,
                textColor: item.destructive && item.enabled
                    ? Theme.of(context).colorScheme.error
                    : null,
                title: Text(item.title),
                subtitle: item.detail.isEmpty ? null : Text(item.detail),
                onTap: item.enabled
                    ? () => Navigator.pop(dialog, ['${index - 1}'])
                    : null,
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
        ],
      ),
    ),
  );
  if (answer == null || !context.mounted || answer.length != 1) return null;
  final i = int.tryParse(answer.single);
  if (i == null || i < 0 || i >= actions.length || !actions[i].enabled) {
    return null;
  }
  return actions[i].value;
}

Future<String?> chooseLibraryFileAction(BuildContext context) =>
    chooseBookAction(context, '书库文件管理', const [
      BookAction('json', '导入正文 JSON', 'doc.badge.plus'),
      BookAction('txt', '导入 UTF-8 TXT', 'doc.text'),
      BookAction('backup', '备份整库 JSON', 'square.and.arrow.up'),
      BookAction('restore', '恢复书库备份', 'arrow.counterclockwise'),
    ], message: '备份仅包含书库及其关联数据，不包含任务队列或全局设置。文件未加密，请妥善保管。');
