import '../../models/book.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class BookField {
  const BookField(
    this.label, {
    this.value = '',
    this.hint = '',
    this.limit,
    this.number = false,
    this.multiline = false,
    this.nonempty = false,
    this.style = 'text',
    this.help = '',
    this.choices = const {},
    this.actions = const [],
    this.bounds,
  });
  final String label, value, hint, style, help;
  final Map<String, String> choices;
  final List<Map<String, Object>> actions;
  final (double, double, double)? bounds;
  bool accepts(String input) {
    if (style == 'report') return false;
    if (style == 'actions') {
      final index = int.tryParse(input, radix: 10);
      return index != null &&
          input == '$index' &&
          index >= 0 &&
          index < actions.length &&
          actions[index]['enabled'] == true;
    }
    if (choices.isNotEmpty && !choices.containsKey(input)) return false;
    if (style == 'color' && !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(input)) {
      return false;
    }
    if (style == 'toggle' && input != 'true' && input != 'false') return false;
    if (bounds case (final min, final max, _)) {
      final number = double.tryParse(input);
      if (number == null || !number.isFinite || number < min || number > max) {
        return false;
      }
    }
    return true;
  }

  final int? limit;
  final bool number, multiline, nonempty;
  Map<String, Object?> get spec => {
    'label': label,
    'style': style,
    if (style == 'actions' || style == 'report') 'actions': actions,
    'help': help,
    'options': [
      for (final e in choices.entries) [e.key, e.value],
    ],
    if (bounds case (final min, final max, final step))
      'bounds': [min, max, step],
    'value': value,
    'hint': hint,
    'limit': limit,
    'number': number,
    'multiline': multiline,
    'nonempty': nonempty,
  };
}

const _channel = MethodChannel('maofan/prompts');

Future<bool> confirmBookAction(
  BuildContext context,
  String title,
  String message, {
  String confirm = '确认',
  bool destructive = false,
}) async =>
    await showBookEditor(
      context,
      title,
      const [],
      message: message,
      confirm: confirm,
      destructive: destructive,
    ) !=
    null;

/// Null is cancellation, including a busy presenter or invalid native result.
/// Only a missing bridge may present a second (Flutter) form.
Future<List<String>?> showBookEditor(
  BuildContext context,
  String title,
  List<BookField> fields, {
  String message = '',
  String confirm = '保存',
  int? rangeTotal,
  bool destructive = false,
  Future<List<String>?> Function()? fallback,
}) async {
  String? validate(List<String> values) {
    if (values.length != fields.length) return '表单不完整';
    for (var i = 0; i < fields.length; i++) {
      final field = fields[i];
      if (!field.accepts(values[i])) return '请检查${field.label}';
      if (field.nonempty && values[i].trim().isEmpty) {
        return '请输入${field.label}';
      }
      if (field.limit != null && values[i].characters.length > field.limit!) {
        return '${field.label}最多 ${field.limit} 个字符';
      }
    }
    if (rangeTotal != null) {
      final first = values.length == 2
          ? int.tryParse(values.first, radix: 10)
          : null;
      final last = values.length == 2
          ? int.tryParse(values.last, radix: 10)
          : null;
      if (first == null ||
          last == null ||
          first < 1 ||
          last < first ||
          last > rangeTotal ||
          last - first >= 100) {
        return '请选择有效范围，每个副本最多 100 章';
      }
    }
    return null;
  }

  final theme = Theme.of(context);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      final answer = await _channel.invokeMethod<Object>('present', {
        'title': title,
        'message': message,
        'confirm': confirm,
        'destructive': destructive,
        'rangeTotal': rangeTotal,
        'fields': [for (final f in fields) f.spec],
        'dark': theme.brightness == Brightness.dark,
        'accent': theme.colorScheme.primary.toARGB32(),
      });
      if (!context.mounted || answer == null) return null;
      if (answer is List && answer.every((v) => v is String)) {
        final values = answer.cast<String>();
        if (validate(values) == null) return values;
      }
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('输入内容无效，请重新填写')));
      return null;
    } on MissingPluginException {
      // Older iOS and non-native hosts use the same validation below.
    } on PlatformException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.code == 'busy' ? '请先关闭其他窗口' : '无法打开窗口，请重试')),
        );
      }
      return null;
    }
  }
  if (!context.mounted) return null;
  if (fallback != null) return fallback();
  final values = [for (final f in fields) f.value];
  String? issue;
  return showDialog<List<String>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.isNotEmpty) Text(message),
            for (var i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  initialValue: values[i],
                  maxLength: fields[i].limit,
                  maxLines: fields[i].multiline ? 6 : 1,
                  keyboardType: fields[i].number
                      ? TextInputType.number
                      : fields[i].multiline
                      ? TextInputType.multiline
                      : TextInputType.text,
                  textInputAction: fields[i].multiline
                      ? TextInputAction.newline
                      : i + 1 == fields.length
                      ? TextInputAction.done
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: fields[i].label,
                    hintText: fields[i].hint,
                  ),
                  onChanged: (value) {
                    values[i] = value;
                    if (issue != null) update(() => issue = validate(values));
                  },
                ),
              ),
            if (issue != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  issue!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  )
                : null,
            onPressed: () {
              final error = validate(values);
              if (error != null) {
                update(() => issue = error);
                return;
              }
              Navigator.pop(dialog, values);
            },
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
}

Future<List<String>?> editBookMetadata(
  BuildContext context,
  Book book,
  Map<String, String> saved,
) => showBookEditor(
  context,
  '本书默认资料',
  [
    BookField(
      '类型',
      value: saved['category'] ?? '',
      limit: 80,
      hint: book.category ?? '自动 / 未知',
    ),
    BookField(
      '上架日期',
      value: saved['publishedDate'] ?? '',
      limit: 40,
      hint: book.publishedDate ?? '自动 / 未知',
    ),
    BookField(
      '连载状态',
      value: saved['publicationStatus'] ?? '',
      limit: 40,
      hint: book.publicationStatus ?? '自动 / 未知',
    ),
  ],
  message: '《${book.title}》\n留空恢复来源提供的资料，缺失时显示未知。',
  confirm: '保存本书资料',
);

Future<bool> confirmClearReviewCache(BuildContext context) => confirmBookAction(
  context,
  '清除评论缓存？',
  '已保存的评论采集进度将被清除。',
  confirm: '清除',
  destructive: true,
);
