# EPUB 3 离线导出模块

## 范围

- `lib/enhanced/epub3_exporter.dart`
- `lib/enhanced/epub_configuration.dart`
- `test/enhanced_epub_test.dart`（保留既有回归测试）
- `test/enhanced_epub_configuration_test.dart`

只生成内存中的 `Uint8List` ZIP；无网络、文件读取、图片下载或 Flutter UI 依赖。保存文件由调用方处理。依赖现有 `archive` 和 `xml`，未更改 pubspec。

## 接口与兼容性

```dart
import 'lib/enhanced/epub3_exporter.dart'; // 同时导出配置类型

const configuration = EpubConfiguration(
  fontSize: 18,
  lineHeight: 1.9,
  paragraphSpacing: 0.6,
  textIndent: 2,
  marginTop: 5,
  marginRight: 4,
  marginBottom: 5,
  marginLeft: 4,
  alignment: 'justify',
  titleTemplate: '{index} · {title}',
  pageBreakBeforeChapter: true,
  showVolumeTitle: true,
  showIllustrations: true,
  showUpdated: true,
  showDescription: true,
  showCopyright: true,
);
configuration.validate(); // void；无效时 ArgumentError
final restored = EpubConfiguration.fromJson(configuration.toJson());
final bytes = Epub3Exporter().export(book,
    modified: DateTime.utc(2026, 11, 24), configuration: restored);
```

保留 `export(book)`、`export(book, modified: ...)`、`export(book, css: ...)` 调用兼容性；新增可选 `configuration`。

优先级：显式 `css`（包括空字符串）原样替换整个样式表；否则配置非空时使用基础样式 + 配置样式；配置为空时使用 `Epub3Exporter.stylesheet`。自定义 CSS 不改变内容开关，配置仍须通过校验。此为源代码调用兼容，并非保证旧版 ZIP 字节完全一致。

## 配置与 JSON

默认构造为 `const EpubConfiguration()`，等价标准配置；预设为静态常量：

| 预设 | 字号 px | 行高 | 段距 em | 四边距 % |
| --- | --- | --- | --- | --- |
| `EpubConfiguration.standard` | 16 | 1.8 | 0.5 | 5 |
| `EpubConfiguration.compact` | 15 | 1.5 | 0.25 | 3 |
| `EpubConfiguration.loose` | 18 | 2 | 0.8 | 7 |

自定义直接用默认具名参数构造；不存储独立 preset 标签，JSON 保存实际字段值。`toJson()` 返回 `Map<String, dynamic>`，`fromJson()` 接收同类型 map；需文本时由调用方 `jsonEncode` / `jsonDecode`。

- `fontSize`：8–72 px；`lineHeight`：1–4 倍。
- `paragraphSpacing`：0–5 em，上下段距；`textIndent`：0–10 em。
- `marginTop/Right/Bottom/Left`：各 0–40%，是正文边距，不是阅读器物理页边距。
- `alignment`：`start/left/right/center/justify`，正文对齐；章节标题仍居中。
- `titleTemplate`：支持 `{title}`、`{index}`（全书从 1 起）、`{volume}`；单次替换，用户标题中的占位符不递归展开。作用于 XHTML title、章节 h1 和章节目录链接。空白模板、未知/残缺占位符、非法 XML 字符被拒绝；实际展开为空白的标题在导出时被拒绝。
- 六个 bool：`pageBreakBeforeChapter`、`showVolumeTitle`、`showIllustrations`、`showUpdated`、`showDescription`、`showCopyright`，均默认 true。
- JSON 缺字段采用标准默认值；未知字段、null、错误类型、越界值、NaN/Infinity 均抛 `ArgumentError`；数字接受 int/double，不接受字符串转换。
- const 构造本身不运行验证；`validate()`、`fromJson()`、`toCss()` 和导出入口执行验证。`toJson()` 仅序列化，不验证。

## 数据 DTO

```dart
final image = EpubIllustration(
  bytes: localPngBytes, // List<int>：编码后的本地图片文件字节
  alt: '插图说明',
  width: 600, height: 900, // 可省略；提供则必须同时为正整数
);
final chapter = EpubChapter(
  id: 'chapter-1', title: '第一章', content: '正文\n第二段',
  volume: '第一卷',
  updated: DateTime.utc(2026, 11, 24),
  illustrations: [image],
);
final book = EpubBook(
  identifier: 'urn:book:local-1', title: '书名', author: '作者',
  chapters: [chapter], description: '简介', copyright: '版权声明',
  coverBytes: localCoverBytes, // 可不提供
);
```

`EpubIllustration.bytes` 是 PNG/JPEG 编码字节的只读快照，不是路径、URL、data URI、base64 字符串或裸像素。`EpubChapter` 保持 const 构造兼容，`illustrations` 默认空列表；为了保持 const，章节不复制传入列表，调用方应传 const/不可变列表，或保证构造后不再修改。书籍章节列表与封面字节保留只读快照。

所有文本作为纯文本 XML 转义，不解释 HTML；仍要求至少一个非空正文章节。新增字段均可选。

## 导航、资源和开关

- `volume` 为可选单层卷名：trim 后为空视为无卷；连续同名卷形成 `ol > li > ol > li` 两级“卷 → 章”导航，卷链接指向该组首章。无卷章节保留顶层；中断后再次出现同名卷重新成组，不重排章节。不支持任意深度卷路径。
- `showVolumeTitle` 只控制卷组首章中的可见卷标题，不移除目录分组，也不覆盖模板中显式使用的 `{volume}`。
- 插图按列表顺序放在章末，不支持段内定位。路径统一为 `EPUB/images/illustration-N-M.png|jpg`；用户 ID 不作为路径。每张图有唯一 manifest ID；PNG 为 `image/png`，JPEG 为 `image/jpeg`。
- 章节 CSS 为 `../styles/book.css`，插图为 `../images/...`；封面、目录、简介、版权页 CSS 为 `styles/book.css`。OPF href 相对 `EPUB/package.opf`。spine 先封面、简介、版权（若存在），再按输入章节顺序。
- 图片使用 `max-width:100%; height:auto; object-fit:contain` 保持自然比例；可选 width/height 应反映实际图像尺寸，模块不解码核实。封面同样使用 auto 尺寸与 contain。
- 缺封面、空封面、无法识别的封面正常跳过，既不写封面文件也不留下 manifest/spine 悬空项。
- 启用插图时未知格式/非法字节值/无效尺寸抛 `ArgumentError`；禁用插图时不验证、不打包、不引用该插图。
- `showUpdated` 控制章节 UTC ISO 8601 更新时间文本；不影响 EPUB 必需的 `dcterms:modified`。
- `showDescription/showCopyright` 同时控制简介/版权独立页面及 `dc:description/dc:rights` 元数据。输入文本即使隐藏仍须为合法 XML 字符。

## 已知限制

1. 图片只识别 PNG/JPEG 魔数，不作完整解码、CRC、尺寸真实性检查；魔数正确但损坏的图片可能仍被打包。不支持 GIF/WebP/SVG、转码或图片去重。
2. 每章仍为单独 XHTML。关闭章节分页只移除强制分页 CSS，无法保证所有阅读器跨 XHTML 连续排版；字号/边距也可能被阅读器用户设置覆盖。
3. 显式 CSS 是可信调用方输入，未经消毒；模块不会下载其中的资源，也不会自动把外部链接纳入 manifest。离线输出应仅使用本地已打包资源或无外部引用的 CSS。
4. 内存中构造整个 ZIP，不提供流式输出；未做大书籍性能或内存压力测试。
5. 简介和版权页进入 spine，但不加入章节 TOC；无 NCX、DRM、嵌入字体或任意深度卷目录。

## 检查与测试状态（2026-11-24 续作）

**代码与测试已落盘，但未宣称测试通过。**

- 已人工复查配置字段、旧调用方式、相对资源路径、manifest/spine 生成规则和 XML 转义路径。
- 修正新增测试原先用最后一个 p 查找更新时间的错误；现在按 `class=updated` 定位。
- 已添加配置往返、预设、自定义 CSS 优先级、范围/类型/模板异常、卷组顺序、图片 MIME/尺寸、开关和本地资源链接闭环测试。
- 原 `enhanced_epub_test.dart` 保留，覆盖 ZIP mimetype/STORE、XML、旧接口、封面缺失降级和旧 DTO 行为。
- 本机 PATH 未发现 Dart、Flutter、Java；**未运行** Dart analyzer、formatter、Flutter tests、EPUBCheck 或真实阅读器验证；未生成并运行验证真实 EPUB 产物。源码检查不能替代这些验证。
- 未连接网络、未安装 SDK/依赖、未改其他代理模块。

在已有 Flutter SDK 和离线依赖缓存的环境运行：

```sh
flutter test --no-pub test/enhanced_epub_test.dart test/enhanced_epub_configuration_test.dart
dart analyze lib/enhanced/epub3_exporter.dart lib/enhanced/epub_configuration.dart test/enhanced_epub_test.dart test/enhanced_epub_configuration_test.dart
dart format --output=none --set-exit-if-changed lib/enhanced/epub3_exporter.dart lib/enhanced/epub_configuration.dart test/enhanced_epub_configuration_test.dart
```

如需初始化依赖，只可在已有缓存的前提下 `flutter pub get --offline`。EPUBCheck 与阅读器测试需在具备工具的环境另行执行。
