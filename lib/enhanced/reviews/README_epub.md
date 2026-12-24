# ReviewEpubExporter：独立评论 EPUB 包装器

文件：`lib/enhanced/reviews/review_epub_exporter.dart`。只包装现有 `Epub3Exporter`，不修改原引擎、不请求网络、不写磁盘。调用方负责保存返回的 bytes、展示 warnings。

## 调用

```dart
import 'lib/enhanced/reviews/review.dart';
import 'lib/enhanced/reviews/review_epub_exporter.dart';

final result = ReviewEpubExporter().export(
  book, // EpubBook
  reviews: reviews, // Iterable<Review>
  mode: ReviewEpubMode.linked,
  modified: DateTime.utc(2026, 11, 24),
  // css: customCss,
  // configuration: configuration,
);
// result.bytes: Uint8List，完整 EPUB
// result.warnings: 不可修改 List<String>，评论错误/未定位的提示
```

支持 `ReviewEpubExporter(engine: Epub3Exporter())` 依赖注入。`modified/css/configuration` 原样传递给原引擎。默认模式为 **disabled**。

| 模式 | 行为 |
| --- | --- |
| disabled | 仅运行原引擎；不遍历 reviews、不解压 EPUB、不验证评论，warnings 为空。 |
| appendix | 书评独立附录；章评/段评置于对应章末。不插入正文评论链接或回链。段评仍执行定位，以正确标记未定位。 |
| linked | 与 appendix 相同，并为章评在章标题建立链接，为可信段评在对应段落建立链接；附录逐条回链到准确的正文引用点。 |
| groupedFootnotes | 仅可靠定位的 paragraph 评论按 chapter + paragraph 分组；每段末尾一个 `[段评 N]` 入口，同 XHTML 章末可见脚注包含该组所有评论和回链。书评、章评及未定位段评保持附录，不生成脚注入口。 |

### 分组脚注

调用时指定 `mode: ReviewEpubMode.groupedFootnotes`，默认模式及原 disabled/appendix/linked 行为不变。

- 只接受本书且通过 XML 字符校验的评论；仅 exact/moved 且有效下标的 paragraph 参与分组。重复文本有歧义时绝不猜测旧下标。组键使用章节下标和定位段落 ID，而非评论 ID。
- `[段评 2]` 中的 2 仅表示该组实际输出的两条有效评论，不使用点赞数、远端总数或输入总数。重复 review id 不覆盖、不去重，每条独立保留；组按首次出现顺序，组内按输入顺序。
- 单入口为 `a epub:type="noteref" role="doc-noteref"`，指向同 XHTML 的 `aside epub:type="footnote" role="doc-footnote"`。入口有含实际条数的 aria-label；aside 通过 aria-labelledby 关联标题，回链返回该段唯一入口。
- 每条评论沿用独立 article，昵称、正文、点赞等有值时分别显示，淡边框分隔。CSS 只加入含分组脚注的章节，继承文字颜色、透明背景，不修改公共样式文件，无 JavaScript。
- 章末脚注不添加 hidden、display:none 等隐藏措施。不支持弹窗的阅读器仍可通过普通 fragment 跳转、顺序阅读章末内容并返回入口；是否弹窗由阅读器决定，不保证各阅读器表现一致。
- 评论阶段异常仍事务回退到原始正文 EPUB；原引擎正文生成错误仍向上抛出。

## 与核心模块协调

- 消费 `review.dart` 的 `Review`、`ReviewType`；不新增同名模型，不改核心文件。
- 消费 `ReviewAnchor.locate(List<String>)` 的 `AnchorMatch.status/index`。仅 `AnchorStatus.exact/moved` 且下标有效时允许关联；`ambiguous/unmatched`、缺失 anchor 一律标注“未定位”。
- 评论不按 id 去重。linked 为每条评论生成独立 note/ref ID；groupedFootnotes 为每条评论生成独立 note ID，同组共享一个脚注入口与回链。
- 定位输入在插入任何评论链接之前冻结，避免第一条引用改变段落文本而破坏后续同段评论的定位。
- `ReviewExporter.select` 的筛选/排序可由调用方事先使用；包装器不重新排序。包装器始终再做书籍隔离：`review.bookId == book.identifier`，缺失 bookId 也不接受。
- `ReviewBatch.importJson` 的 issues 由调用方单独展示；包装器输入是强类型 `Review`，不会自动导入 JSON，也不自动合并导入警告。

## EPUB 组织

沿用当前引擎明确的路径和结构：`EPUB/package.opf`、`EPUB/nav.xhtml`、`EPUB/text/chapter-N.xhtml`。选择 `section.chapter` 下无 class 的直接 `p` 子元素作为正文段落，排除更新时间、卷标题、图片以及新建附录。保留空段落，顺序与引擎 CRLF/CR 换行拆分规则一致。

有章评/段评的章节增加 `review-chapter-N` 与 `review-paragraph-N` ID；评论序号生成 `review-note-N`，linked 模式另生成 `review-ref-N`；groupedFootnotes 使用 `review-group-N`、`review-group-N-ref`、`review-group-N-heading`。不将外部评论 ID 用作路径或 XML ID。linked 链接使用标准相对 fragment `href="#review-note-N"`，回链使用 `href="#review-ref-N"`，不依赖 JavaScript。书评不伪造正文段落关联，通过目录到独立附录。

- 书评：`EPUB/reviews.xhtml`，同步加入 OPF manifest、spine 末尾及 nav 顶层目录。
- 章评/段评：对应章末 `section.chapter-reviews`，已属于章节的 manifest/spine 项，无额外页面。
- 无法找到章节的评论：进入独立附录，明确显示“未定位”，不挂到任何现有章节，也不生成错误回链。
- 未触及的资源保留内容。ZIP 重新打包时显式将 `mimetype` 作为首项，使用 `ArchiveFile.noCompress`（STORE），内容为 `application/epub+zip`。

当前包装器依赖上述原引擎布局；引擎未来改动路径/DOM 时应同步更新测试和包装器。布局错误触发评论阶段回滚，而不是输出半成品。

## 安全、错误与降级

所有评论内容经 `XmlText` 输出，仅作为文本；HTML、`&`、引号、`]]>`、中文与 emoji 不解释成标记。检查 XML 1.0 允许的 Unicode 范围；含 NUL、非法控制符、孤立代理项等非法字符的评论逐条跳过并返回 warnings。所有字符串元数据及 anchor 文本一并检查。

- 没有可用的本书评论：直接返回原始正文 EPUB bytes，不重新打包。
- 评论遍历、定位、XML 或 ZIP 修改发生异常：丢弃所有评论修改，返回原始正文 EPUB bytes，并添加失败警告。
- 原引擎自身失败（例如书籍字段不合法、正文为空）：仍然抛出原错误；此时不存在可返回的正文 EPUB，不伪装成功。
- 未定位是可恢复结果：保留评论附录并警告，而不是把整本导出变成失败。
- 内置引擎先生成正文条目，按章修改评论和脚注，最后统一打包。发生异常时可从未修改的正文条目生成回退副本。注入的自定义引擎继续使用原 export 接口。普通导出仍在内存中保留条目和成品字节。
- 原生压缩按条目长度选择窗口，PNG、JPEG 直接存储并检查 CRC。独立增量工具按文件流写入，仅在内存处理单章、图片和有界索引。普通路径的复测方法见 tool/benchmark_illustrated_supplement.dart。

## 自动化测试源码

`test/enhanced_review_epub_test.dart` 覆盖：disabled 不遍历评论、无评论、书籍隔离、特殊字符、同段多评/重复 ID、内部链接与精确回链、重复段落歧义/上下文消歧/移动、缺失锚点/正文变化、appendix 模式、章评链接、书评 manifest/nav/spine、未知章节、非法 XML 单条跳过、评论迭代错误及中途修改失败回滚、错误 JSON、ZIP 首项 STORE、未修改资源保留、正文错误继续抛出。

新增 groupedFootnotes 回归源码覆盖：同段单入口/多条/重复 ID、实际计数（排除非法 XML 和外书/缺失 bookId）、特殊字符昵称与正文、跨章节与跨段落分组、所有 XHTML 锚链接及 ARIA 目标完整性、歧义与上下文消歧、章评/书评/未定位附录、异常回退、mimetype 首项 STORE 和未触及资源保持。

在有 Flutter SDK 的项目根目录执行：

```sh
flutter test test/enhanced_review_epub_test.dart
flutter analyze lib/enhanced/reviews/review_epub_exporter.dart test/enhanced_review_epub_test.dart
```

**本次交付验证状态：已核对落盘核心接口并检查源码；当前环境 PATH 中没有 dart/flutter，未执行上述 Dart/Flutter 测试或 analyzer，亦未执行 EPUBCheck 或真实阅读器弹窗/屏幕阅读器验证。groupedFootnotes 的新增测试同样尚未运行；测试文件存在不代表测试已通过。**
