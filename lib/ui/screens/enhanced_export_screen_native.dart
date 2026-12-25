import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../widgets/book_page_bar.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../enhanced/cover_optimizer.dart';
import '../../enhanced/epub3_exporter.dart';
import '../../enhanced/export_store.dart';
import '../../enhanced/txt_exporter.dart';
import '../../models/book.dart';
import 'epub_configuration_editor.dart';
import 'offline_epub_import.dart';

class EnhancedExportScreen extends StatefulWidget {
  const EnhancedExportScreen({super.key});
  @override
  State<EnhancedExportScreen> createState() => _EnhancedExportScreenState();
}

class _EnhancedExportScreenState extends State<EnhancedExportScreen> {
  ExportStore? _store;
  Book? _book;
  Map<String, String> _contents = {};
  List<EpubChapter> _epubChapters = [];
  String? _copyright;
  Map<String, dynamic> _preferences = {};
  EpubConfiguration _epub = const EpubConfiguration();
  Uint8List? _cover;
  bool _busy = false;
  bool _customCss = false;
  String? _error, _message, _savedPath;
  int _chapter = 0;
  final _filename = TextEditingController(text: '{书名}-{作者}');
  final _css = TextEditingController(text: Epub3Exporter.stylesheet);
  final _title = TextEditingController(text: '{章节标题}');
  final _separator = TextEditingController(text: '\n\n---\n\n');
  final _indent = TextEditingController(text: '　　');
  bool _metadata = true, _repeat = true, _bom = false, _crlf = false;
  int _gap = 1;

  @override
  void initState() {
    super.initState();
    _run(_load);
  }

  @override
  void dispose() {
    for (final c in [_filename, _css, _title, _separator, _indent]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('操作失败：$e'),
          duration: const Duration(seconds: 6),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    final root = await getApplicationSupportDirectory();
    final store = ExportStore(Directory(p.join(root.path, 'enhanced-export')));
    final txt = await store.loadTxt();
    final epub = await store.loadEpub();
    final preferences = await store.loadPreferences();
    if (!mounted) return;
    _store = store;
    _epub = epub;
    _preferences = preferences;
    _title.text = txt.titleTemplate;
    _separator.text = txt.separator;
    _indent.text = txt.indent;
    _metadata = txt.metadata;
    _repeat = txt.removeRepeatedTitle;
    _bom = txt.bom;
    _crlf = txt.newline == '\r\n';
    _gap = txt.paragraphGap;
    _filename.text = preferences['filenameTemplate'] as String? ?? '{书名}-{作者}';
    _css.text = preferences['css'] as String? ?? Epub3Exporter.stylesheet;
    _customCss = preferences['customCssEnabled'] as bool? ?? preferences.containsKey('css');
  }

  TxtConfiguration get _txt => TxtConfiguration(
    titleTemplate: _title.text, separator: _separator.text,
    indent: _indent.text, metadata: _metadata, removeRepeatedTitle: _repeat,
    bom: _bom, newline: _crlf ? '\r\n' : '\n', paragraphGap: _gap,
  );

  Future<void> _saveSettings() async {
    // Snapshot controller values before any await: the page may be disposed.
    final txt = _txt;
    final epub = _epub;
    final preferences = {..._preferences, 'filenameTemplate': _filename.text,
      'css': _css.text, 'customCssEnabled': _customCss};
    txt.validate();
    epub.validate();
    if (_filename.text.trim().isEmpty) throw const FormatException('文件名模板不能为空');
    await _store!.saveTxt(txt);
    await _store!.saveEpub(epub);
    await _store!.savePreferences(preferences);
    _preferences = preferences;
    if (mounted) setState(() => _message = '设置已保存');
  }

  Future<Uint8List?> _pick(List<String> extensions, int limit) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: extensions, withData: true,
    );
    if (result == null || !mounted) return null;
    final file = result.files.single;
    if (file.size > limit) throw const FormatException('文件过大');
    final bytes = file.bytes ?? (file.path == null ? null : await File(file.path!).readAsBytes());
    if (bytes == null) throw const FormatException('无法读取所选文件');
    if (bytes.length > limit) throw const FormatException('文件过大');
    return bytes;
  }

  Future<void> _import() async {
    final bytes = await _pick(['json'], 50 * 1024 * 1024);
    if (bytes == null || !mounted) return;
    final value = jsonDecode(utf8.decode(bytes).replaceFirst(RegExp('^\uFEFF'), ''));
    if (value is! Map<String, dynamic>) throw const FormatException('JSON 根节点须为对象');
    String requiredText(Map<String, dynamic> map, String key) {
      final text = map[key];
      if (text is! String || text.trim().isEmpty) throw FormatException('$key 必须是非空字符串');
      return text;
    }
    final id = requiredText(value, 'bookId').trim();
    final title = requiredText(value, 'title');
    final author = requiredText(value, 'author');
    final chapters = value['chapters'];
    if (chapters is! List || chapters.isEmpty) throw const FormatException('chapters 必须是非空数组');
    final catalog = <BookChapter>[];
    final contents = <String, String>{};
    for (final item in chapters) {
      if (item is! Map<String, dynamic>) throw const FormatException('章节须为对象');
      final cid = requiredText(item, 'id').trim();
      if (contents.containsKey(cid)) throw FormatException('章节 ID 重复: $cid');
      contents[cid] = requiredText(item, 'content');
      catalog.add(BookChapter(id: cid, title: requiredText(item, 'title'), sort: catalog.length));
    }
    final intro = optionalImportText(value, 'intro');
    final description = optionalImportText(value, 'description');
    if (intro != null && description != null && intro != description) {
      throw const FormatException('intro 和 description 同时提供时必须一致');
    }
    final extras = await parseOfflineEpubExtras(value);
    if (!mounted) return;
    final book = Book(bookId: id, title: title, author: author,
      intro: intro ?? description ?? '', wordsNum: 0, tags: '', imgUrl: '', catalog: catalog);
    final storedCover = await _store!.loadCover(id) ?? await _store!.loadDefaultCover();
    final cover = storedCover == null ? null : await optimizeCover(storedCover);
    if (!mounted) return;
    setState(() {
      _book = book; _contents = contents; _cover = cover; _chapter = 0;
      _epubChapters = extras.chapters; _copyright = extras.copyright;
      _savedPath = null; _message = '已导入 ${catalog.length} 章（按 JSON 顺序）';
    });
  }

  Future<void> _pickCover() async {
    final bytes = await _pick(['png', 'jpg', 'jpeg'], 20 * 1024 * 1024);
    if (bytes == null) return;
    final cover = await optimizeCover(bytes, maxDimension: 1600);
    if (!mounted) return;
    await _store!.saveCover(_book!.bookId, cover);
    if (mounted) setState(() { _cover = cover; _message = '封面已验证、缩放并按书籍 ID 保存'; });
  }

  Future<void> _saveFile(String name, Uint8List bytes) async {
    if (!mounted) return;
    setState(() => _savedPath = null);
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '保存到文件', fileName: name, bytes: bytes,
      type: FileType.custom, allowedExtensions: [p.extension(name).substring(1)],
    );
    // Desktop pickers return a destination; mobile pickers write the bytes.
    if (path != null && (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
      await File(path).writeAsBytes(bytes, flush: true);
    }
    if (!mounted) return;
    setState(() {
      _savedPath = path;
      _message = path == null ? '已取消保存' : '已保存到文件';
    });
  }

  Future<void> _export(String format) async {
    final book = _book!;
    final name = renderFilename(_filename.text, {
      '书名': book.title, '作者': book.author, '书籍ID': book.bookId,
      'title': book.title, 'author': book.author, 'bookId': book.bookId,
    });
    await _saveSettings();
    if (!mounted) return;
    late Uint8List bytes;
    late String extension;
    if (format == 'epub') {
      bytes = Epub3Exporter().export(EpubBook(
        identifier: book.bookId, title: book.title, author: book.author,
        description: book.intro, copyright: _copyright, coverBytes: _cover,
        chapters: _epubChapters,
      ), configuration: _epub, css: _customCss ? _css.text : null);
      extension = 'epub';
    } else if (format == 'chapters') {
      final files = TxtExporter(_txt).separate(book, _contents, updated: {
        for (final c in _epubChapters) if (c.updated != null) c.id: c.updated!.toIso8601String(),
      });
      final archive = Archive();
      for (final entry in files.entries) {
        archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
      }
      bytes = Uint8List.fromList(ZipEncoder().encodeBytes(archive));
      extension = 'zip';
    } else {
      bytes = Uint8List.fromList(TxtExporter(_txt).merged(book, _contents, updated: {
        for (final c in _epubChapters) if (c.updated != null) c.id: c.updated!.toIso8601String(),
      }));
      extension = 'txt';
    }
    await _saveFile('$name.$extension', bytes);
  }

  Future<void> _openSaved() async {
    final result = await OpenFile.open(_savedPath!);
    if (result.type != ResultType.done) throw StateError(result.message);
  }

  Widget _field(TextEditingController controller, String label, {int lines = 1}) =>
    Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: TextField(
      controller: controller, minLines: lines, maxLines: lines == 1 ? 1 : lines + 3,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ));

  @override
  Widget build(BuildContext context) {
    final book = _book;
    return Scaffold(
      appBar: const BookPageBar('高级离线导出'),
      body: SafeArea(child: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 800),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('仅导入您自有或获授权的本地正文，不联网获取书籍。'),
              if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                child: SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (_store == null && !_busy) OutlinedButton(onPressed: () => _run(_load), child: const Text('重新加载设置')),
              AbsorbPointer(absorbing: _busy || _store == null, child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FilledButton.icon(onPressed: () => _run(_import), icon: const Icon(Icons.file_open), label: const Text('选择 JSON 导入')),
                const ExpansionTile(title: Text('JSON 格式说明（UTF-8，最大 50 MB）'), children: [
                  Padding(padding: EdgeInsets.all(12), child: SelectableText(
                    '{"bookId":"my-book-1","title":"我的书","author":"作者","intro":"简介","chapters":[{"id":"1","title":"第一章","content":"第一段\\n第二段"}]}\n所有 ID、标题、作者和正文须为非空字符串；章节 ID 不可重复。')),
                ]),
                const ExpansionTile(title: Text('扩展 JSON 字段与插图限制'), children: [
                  Padding(padding: EdgeInsets.all(12), child: SelectableText(
                    '书籍可含 intro（或 description）和 copyright 字符串。\n'
                    '每章可含 volume 字符串、updated 时间及 illustrations 数组。\n'
                    'updated 示例：2026-11-24T12:30:00Z 或 2026-11-24T20:30:00+08:00；可有1–6位小数秒，必须含时区，拒绝非法日期。\n'
                    'illustrations: [{"base64":"标准PNG/JPEG的base64数据","alt":"插图说明"}]\n'
                    '不接受 data: 前缀、URL、路径或其他插图字段。单张原始/优化后均不超过5MB，全书原始/优化后均不超过20MB、100张；本地验证并缩放到最长边1600px。\n'
                    '分卷、版权、插图传入 EPUB；TXT 保留简介并传入章节更新时间，不包含图片。')),
                ]),
                if (book != null) ...[
                  Text('${book.title} · ${book.author}', style: Theme.of(context).textTheme.titleLarge),
                  Text('ID: ${book.bookId} · ${book.catalog.length} 章'),
                  if (book.intro.isNotEmpty) Text('简介：${book.intro}'),
                  if (_copyright != null) Text('版权：$_copyright'),
                  Text('已导入插图：${_epubChapters.fold<int>(0, (n, c) => n + c.illustrations.length)} 张'),
                  if (_cover != null) Padding(padding: const EdgeInsets.all(12), child: Image.memory(_cover!, height: 160, fit: BoxFit.contain,
                    errorBuilder: (_, error, stack) => const Text('封面无法显示，请重新选择'))),
                  Wrap(spacing: 8, children: [
                    OutlinedButton(onPressed: () => _run(_pickCover), child: const Text('选择本书封面')),
                    OutlinedButton(onPressed: _cover == null ? null : () => _run(() async {
                      await _store!.setDefaultCover(_cover!);
                      if (mounted) setState(() => _message = '已设为默认封面，供后续无封面的书籍使用');
                    }), child: const Text('设为默认封面')),
                    OutlinedButton(onPressed: () => _run(() async {
                      final bytes = await _store!.loadDefaultCover();
                      if (bytes == null) throw StateError('尚未设置默认封面');
                      final optimized = await optimizeCover(bytes);
                      if (!mounted) return;
                      await _store!.saveCover(book.bookId, optimized);
                      if (mounted) setState(() => _cover = optimized);
                    }), child: const Text('使用默认封面')),
                    OutlinedButton(onPressed: _cover == null ? null : () => _run(() => _saveFile(
                      '${safeExportName(book.title)}-cover.${_cover![0] == 137 ? 'png' : 'jpg'}', _cover!)), child: const Text('封面保存到文件')),
                  ]),
                  ExpansionTile(title: const Text('正文预览'), children: [
                    Row(children: [
                      IconButton(onPressed: _chapter == 0 ? null : () => setState(() => _chapter--), icon: const Icon(Icons.chevron_left)),
                      Expanded(child: Text('${_chapter + 1}/${book.catalog.length} ${book.catalog[_chapter].title}')),
                      IconButton(onPressed: _chapter == book.catalog.length - 1 ? null : () => setState(() => _chapter++), icon: const Icon(Icons.chevron_right)),
                    ]),
                    if (_epubChapters[_chapter].volume != null) Text('分卷：${_epubChapters[_chapter].volume}'),
                    if (_epubChapters[_chapter].updated != null) Text('更新：${_epubChapters[_chapter].updated!.toIso8601String()}'),
                    SizedBox(height: 280, child: SingleChildScrollView(padding: const EdgeInsets.all(12),
                      child: SelectableText(_contents[book.catalog[_chapter].id]!))),
                  ]),
                ],
                _field(_filename, '文件名模板：{书名}、{作者}、{书籍ID}'),
                ExpansionTile(title: const Text('TXT 排版设置'), children: [
                  _field(_title, '章节标题模板：{章节标题}、{章节序号}、{章节ID}'),
                  _field(_separator, '章节分隔文本（可直接换行）', lines: 3),
                  _field(_indent, '段首缩进'),
                  SwitchListTile(title: const Text('包含书籍元数据'), value: _metadata, onChanged: (v) => setState(() => _metadata = v)),
                  SwitchListTile(title: const Text('移除正文开头重复章节标题'), value: _repeat, onChanged: (v) => setState(() => _repeat = v)),
                  SwitchListTile(title: const Text('UTF-8 BOM'), value: _bom, onChanged: (v) => setState(() => _bom = v)),
                  SwitchListTile(title: const Text('Windows CRLF 换行'), value: _crlf, onChanged: (v) => setState(() => _crlf = v)),
                  Text('段落空行：$_gap'),
                  Slider(value: _gap.toDouble(), min: 0, max: 8, divisions: 8, label: '$_gap', onChanged: (v) => setState(() => _gap = v.round())),
                ]),
                ExpansionTile(title: const Text('EPUB 排版与 CSS 设置'), children: [
                  const Text('排版预设会替换已存 EPUB 配置；不开启自定义 CSS 时由引擎生成样式。'),
                  Wrap(spacing: 8, children: [
                    for (final preset in {
                      '标准': EpubConfiguration.standard,
                      '紧凑': EpubConfiguration.compact,
                      '宽松': EpubConfiguration.loose,
                    }.entries)
                      OutlinedButton(onPressed: () => setState(() {
                        _epub = preset.value; _customCss = false;
                      }), child: Text(preset.key)),
                  ]),
                  EpubConfigurationEditor(value: _epub, onChanged: (value) => setState(() {
                    _epub = value;
                    // Editing typography switches back to engine-generated CSS.
                    _customCss = false;
                  })),
                  const Text('修改以上配置自动关闭自定义 CSS；需要覆盖样式时可再次开启。'),
                  SwitchListTile(title: const Text('自定义 CSS'),
                    subtitle: const Text('开启后下方 CSS 完全替换预设样式；不要引用远程资源。'),
                    value: _customCss, onChanged: (v) => setState(() => _customCss = v)),
                  const Text('CSS 不会在本页执行；正文预览仅显示原始文字，不模拟 EPUB 排版。'),
                  Wrap(spacing: 8, children: [
                    TextButton(onPressed: () => setState(() { _css.text = Epub3Exporter.stylesheet; _customCss = true; }), child: const Text('默认 CSS')),
                    TextButton(onPressed: () => setState(() { _css.text = '${Epub3Exporter.stylesheet}\nbody { font-family: sans-serif; line-height: 1.6; }\np { text-indent: 0; margin: 1em 0; }'; _customCss = true; }), child: const Text('清爽 CSS')),
                  ]),
                  _field(_css, '完整 CSS（替换默认样式）', lines: 8),
                ]),
                OutlinedButton(onPressed: () => _run(_saveSettings), child: const Text('保存导出设置')),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final entry in {'txt': 'TXT 保存到文件', 'chapters': '分章 TXT（ZIP）保存到文件', 'epub': 'EPUB 保存到文件'}.entries)
                    FilledButton(onPressed: book == null ? null : () => _run(() => _export(entry.key)), child: Text(entry.value)),
                  if (_savedPath != null) OutlinedButton(onPressed: () => _run(_openSaved), child: const Text('打开已保存文件')),
                ]),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('分章 TXT 按目录顺序编号后打包为 ZIP。保存到文件不等同于系统分享。')),
              ])),
            ]),
          )),
        )),
      ])),
    );
  }
}
