import 'package:flutter/material.dart';
import '../../enhanced/epub_configuration.dart';

/// Owns only the title draft; all committed values are validated by the engine.
class EpubConfigurationEditor extends StatefulWidget {
  final EpubConfiguration value;
  final ValueChanged<EpubConfiguration> onChanged;
  const EpubConfigurationEditor({super.key, required this.value, required this.onChanged});
  @override
  State<EpubConfigurationEditor> createState() => _EpubConfigurationEditorState();
}

class _EpubConfigurationEditorState extends State<EpubConfigurationEditor> {
  late final TextEditingController _title;
  String? _error;
  @override
  void initState() { super.initState(); _title = TextEditingController(text: widget.value.titleTemplate); }
  @override
  void didUpdateWidget(covariant EpubConfigurationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value.titleTemplate != widget.value.titleTemplate) {
      _title.text = widget.value.titleTemplate;
      _error = null;
    }
  }
  @override
  void dispose() { _title.dispose(); super.dispose(); }

  void _update(String key, dynamic value) {
    try {
      final config = EpubConfiguration.fromJson({...widget.value.toJson(), key: value});
      setState(() => _error = null);
      widget.onChanged(config);
    } catch (e) { setState(() => _error = e.toString()); }
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.value.toJson();
    const numbers = <String, (String, double, double, int)>{
      'fontSize': ('字号 px', 8, 72, 128),
      'lineHeight': ('行高', 1, 4, 60),
      'paragraphSpacing': ('段间距 em', 0, 5, 100),
      'textIndent': ('首行缩进 em', 0, 10, 100),
      'marginTop': ('上边距 %', 0, 40, 80),
      'marginRight': ('右边距 %', 0, 40, 80),
      'marginBottom': ('下边距 %', 0, 40, 80),
      'marginLeft': ('左边距 %', 0, 40, 80),
    };
    const flags = {
      'pageBreakBeforeChapter': '章节前分页',
      'showVolumeTitle': '显示分卷标题',
      'showIllustrations': '显示插图',
      'showUpdated': '显示更新时间',
      'showDescription': '显示简介',
      'showCopyright': '显示版权信息',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton(onPressed: () {
        setState(() { _title.text = const EpubConfiguration().titleTemplate; _error = null; });
        widget.onChanged(const EpubConfiguration());
      }, child: const Text('恢复全部 EPUB 配置默认值')),
      for (final entry in numbers.entries) ...[
        Text('${entry.value.$1}：${(values[entry.key] as num).toStringAsFixed(2)}'),
        Slider(value: (values[entry.key] as num).toDouble(),
          min: entry.value.$2, max: entry.value.$3, divisions: entry.value.$4,
          label: '${values[entry.key]}', onChanged: (v) => _update(entry.key, v)),
      ],
      DropdownButtonFormField<String>(key: ValueKey(widget.value.alignment), initialValue: widget.value.alignment,
        decoration: const InputDecoration(labelText: '正文对齐'),
        items: const [
          DropdownMenuItem(value: 'start', child: Text('随书写方向')),
          DropdownMenuItem(value: 'left', child: Text('左对齐')),
          DropdownMenuItem(value: 'right', child: Text('右对齐')),
          DropdownMenuItem(value: 'center', child: Text('居中')),
          DropdownMenuItem(value: 'justify', child: Text('两端对齐')),
        ], onChanged: (v) { if (v != null) _update('alignment', v); }),
      const SizedBox(height: 12),
      TextField(controller: _title, decoration: InputDecoration(
        labelText: '章节标题模板', helperText: '{title}、{index}、{volume}；编辑后点击应用',
        errorText: _error, border: const OutlineInputBorder()),
        onSubmitted: (v) => _update('titleTemplate', v)),
      TextButton(onPressed: () => _update('titleTemplate', _title.text), child: const Text('应用标题模板')),
      Text('当前生效模板：${widget.value.titleTemplate}'),
      for (final entry in flags.entries)
        SwitchListTile(title: Text(entry.value), value: values[entry.key] as bool,
          onChanged: (v) => _update(entry.key, v)),
    ]);
  }
}
