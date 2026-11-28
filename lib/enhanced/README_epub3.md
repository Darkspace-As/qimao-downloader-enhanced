# 纯 Dart EPUB3 导出器

`epub3_exporter.dart` 只依赖 Dart、archive 和 xml，不依赖 Flutter、文件系统或网络。同步返回 `Uint8List`，CLI 自行保存文件。

```dart
final book = EpubBook(
  identifier: 'urn:example:book:123',
  title: '书名',
  author: '作者',
  description: '简介（可选，纯文本）',
  language: 'zh-CN',
  chapters: [
    EpubChapter(id: '1', title: '第一章', content: '第一段\n第二段'),
  ],
  // coverBytes: imageBytes,
);
final exporter = Epub3Exporter();
final bytes = exporter.export(book); // 原接口保持兼容
final custom = exporter.export(
  book,
  modified: DateTime.utc(2026, 11, 24),
  css: '${Epub3Exporter.stylesheet}\np { line-height: 2; }',
);
```

## 稳定接口与行为

- `EpubChapter({required String id, required String title, required String content})`。
- `EpubBook({required String identifier, required String title, required String author, required List<EpubChapter> chapters, String language = 'zh-CN', List<int>? coverBytes, String? description})`。
- `Uint8List export(EpubBook book, {DateTime? modified, String css = stylesheet})`。
- `export(book)` 与 `export(book, modified: ...)` 无需修改。
- `css` 完整替换默认 CSS，允许空字符串；如需追加，请拼接 `Epub3Exporter.stylesheet`。原样 UTF-8 写入 `EPUB/styles/book.css`，不验证 CSS，也不下载或打包 CSS 引用的外部资源。
- `description == null` 不生成简介；非 null（含空字符串）写入 `dc:description`。按纯文本转义，拒绝 XML 1.0 非法字符。
- 章节内容为纯文本，换行拆段；中文、补充平面字符、emoji、XML 特殊字符均通过 XML 节点序列化。章节顺序遵循输入列表，不按 ID 排序。
- 无章节、空白正文/标题/ID、重复 ID（去首尾空白后比较）、空白必填元数据均抛出 `ArgumentError`。
- 输出路径和 XML ID 使用内部序号，不直接使用调用者 ID，避免路径穿越及 XML ID 冲突。
- 封面通过 JPEG/PNG 魔数字节识别，不依赖扩展名；缺失、空或未知格式省略封面。仅签名嗅探，不保证图片完整、可解码或 CRC 正确。
- 封面存在时生成 cover-image manifest 项及封面 XHTML；nav、各章 XHTML、manifest、spine、container、CSS 均自动生成。
- 内存导出，非流式；`modified` 控制 OPF 修改时间，不承诺 ZIP 字节级可复现。

## archive API 核对

已查阅官方 archive 4.0.7 发布源码：
https://pub.dev/api/archives/archive-4.0.7.tar.gz

`ArchiveFile.noCompress` 设置 `compression = CompressionType.none`；`ZipEncoder` 将其映射为 STORE（method 0）。导出器首先加入无 BOM/换行的 `mimetype`，其余文件随后加入。不要用 `compressionLevel = 0` 替代 STORE。

## 测试与当前限制

测试文件：`test/enhanced_epub_test.dart`，使用项目已有 flutter_test，未新增依赖。

```sh
flutter test test/enhanced_epub_test.dart
```

覆盖本地 ZIP 头及中央目录、mimetype 首项/STORE/无 extra、XML 解析及命名空间、资源引用、中文特殊字符往返、章节顺序、默认/自定义/空 CSS、可选简介、封面嗅探/降级、空章、重复 ID 和 DTO 列表快照。

当前环境无 Dart/Flutter SDK；用户已确认 Flutter 命令 exit 127。测试已编写但未执行，未声称测试通过；也尚未运行 EPUBCheck。导出器本身是纯 Dart，CLI 集成无需 Flutter API。
