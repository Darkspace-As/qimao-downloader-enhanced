import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../widgets/book_prompts.dart';
import '../../enhanced/epub_configuration.dart';

const _numbers = <String, (String, double, double, int)>{
  'fontSize': ('字号 px', 8, 72, 128),
  'lineHeight': ('行高', 1, 4, 60),
  'paragraphSpacing': ('段间距 em', 0, 5, 100),
  'textIndent': ('首行缩进 em', 0, 10, 100),
  'marginTop': ('上边距 %', 0, 40, 80),
  'marginRight': ('右边距 %', 0, 40, 80),
  'marginBottom': ('下边距 %', 0, 40, 80),
  'marginLeft': ('左边距 %', 0, 40, 80),
};
const _flags = {
  'pageBreakBeforeChapter': '章节前分页',
  'showVolumeTitle': '显示分卷标题',
  'showIllustrations': '显示插图',
  'showUpdated': '显示更新时间',
  'showDescription': '显示简介',
  'showCopyright': '显示版权信息',
};
const _alignments = {
  'start': '随书写方向',
  'left': '左对齐',
  'right': '右对齐',
  'center': '居中',
  'justify': '两端对齐',
};

Future<EpubConfiguration?> editBookTypography(
  BuildContext context,
  EpubConfiguration initial, {
  required VoidCallback unsupported,
}) async {
  final json = initial.toJson();
  final fields = <String, BookField>{
    for (final e in _numbers.entries)
      e.key: BookField(
        e.value.$1,
        style: 'slider',
        value: json[e.key].toString(),
        bounds: (
          e.value.$2,
          e.value.$3,
          (e.value.$3 - e.value.$2) / e.value.$4,
        ),
      ),
    'alignment': BookField(
      '正文对齐',
      style: 'choice',
      value: initial.alignment,
      choices: _alignments,
    ),
    'titleTemplate': BookField(
      '章节标题模板',
      style: 'template',
      value: initial.titleTemplate,
      nonempty: true,
      help: '可用 {title}、{index}、{volume}',
    ),
    for (final e in _flags.entries)
      e.key: BookField(e.value, style: 'toggle', value: json[e.key].toString()),
  };
  final result = await showBookEditor(
    context,
    '正文与章节',
    fields.values.toList(),
    confirm: '应用',
    fallback: () async {
      unsupported();
      return null;
    },
  );
  if (result == null || !context.mounted) return null;
  for (final (i, key) in fields.keys.indexed) {
    final raw = result[i];
    json[key] = _numbers.containsKey(key)
        ? double.parse(raw)
        : _flags.containsKey(key)
        ? raw == 'true'
        : raw;
  }
  try {
    return EpubConfiguration.fromJson(json);
  } on ArgumentError {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('排版参数或标题模板无效，已保留原设置')));
    return null;
  }
}

/// Owns only the title draft; all committed values are validated by the engine.
class EpubConfigurationEditor extends StatefulWidget {
  final EpubConfiguration value;
  final ValueChanged<EpubConfiguration> onChanged;
  const EpubConfigurationEditor({
    super.key,
    required this.value,
    required this.onChanged,
  });
  @override
  State<EpubConfigurationEditor> createState() =>
      _EpubConfigurationEditorState();
}

class _EpubConfigurationEditorState extends State<EpubConfigurationEditor> {
  late final TextEditingController _title;
  String? _error;
  bool _native = false;
  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.value.titleTemplate);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) _probe();
  }

  Future<void> _probe() async {
    try {
      final supported = await const MethodChannel(
        'maofan/glass',
      ).invokeMethod<bool>('supported');
      if (mounted && supported == true) setState(() => _native = true);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  void didUpdateWidget(covariant EpubConfigurationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value.titleTemplate != widget.value.titleTemplate) {
      _title.text = widget.value.titleTemplate;
      _error = null;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _update(String key, dynamic value) {
    try {
      final config = EpubConfiguration.fromJson({
        ...widget.value.toJson(),
        key: value,
      });
      setState(() => _error = null);
      widget.onChanged(config);
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.value.toJson();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: () {
            setState(() {
              _title.text = const EpubConfiguration().titleTemplate;
              _error = null;
            });
            widget.onChanged(const EpubConfiguration());
          },
          child: const Text('恢复全部 EPUB 配置默认值'),
        ),
        if (_native)
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('正文与章节'),
            subtitle: Text(
              '字号 ${widget.value.fontSize} px · 行高 ${widget.value.lineHeight} · ${_alignments[widget.value.alignment]}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final initial = widget.value;
              final result = await editBookTypography(
                context,
                initial,
                unsupported: () {
                  if (mounted) setState(() => _native = false);
                },
              );
              if (mounted &&
                  result != null &&
                  identical(initial, widget.value)) {
                widget.onChanged(result);
              }
            },
          )
        else ...[
          for (final entry in _numbers.entries) ...[
            Text(
              '${entry.value.$1}：${(values[entry.key] as num).toStringAsFixed(2)}',
            ),
            Slider(
              value: (values[entry.key] as num).toDouble(),
              min: entry.value.$2,
              max: entry.value.$3,
              divisions: entry.value.$4,
              label: '${values[entry.key]}',
              onChanged: (v) => _update(entry.key, v),
            ),
          ],
          DropdownButtonFormField<String>(
            key: ValueKey(widget.value.alignment),
            initialValue: widget.value.alignment,
            decoration: const InputDecoration(labelText: '正文对齐'),
            items: const [
              DropdownMenuItem(value: 'start', child: Text('随书写方向')),
              DropdownMenuItem(value: 'left', child: Text('左对齐')),
              DropdownMenuItem(value: 'right', child: Text('右对齐')),
              DropdownMenuItem(value: 'center', child: Text('居中')),
              DropdownMenuItem(value: 'justify', child: Text('两端对齐')),
            ],
            onChanged: (v) {
              if (v != null) _update('alignment', v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: InputDecoration(
              labelText: '章节标题模板',
              helperText: '{title}、{index}、{volume}；编辑后点击应用',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (v) => _update('titleTemplate', v),
          ),
          TextButton(
            onPressed: () => _update('titleTemplate', _title.text),
            child: const Text('应用标题模板'),
          ),
          Text('当前生效模板：${widget.value.titleTemplate}'),
          for (final entry in _flags.entries)
            SwitchListTile(
              title: Text(entry.value),
              value: values[entry.key] as bool,
              onChanged: (v) => _update(entry.key, v),
            ),
        ],
      ],
    );
  }
}
