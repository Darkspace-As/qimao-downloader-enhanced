# 离线评论接口 v1

独立纯 Dart 模块，不接触下载/EPUB，不执行网络请求。依赖项目已有 crypto。

## 集成接口
- `review.dart`: `ReviewType { book, chapter, paragraph }`；不可变 `Review`，字段 `type` 必填，`id/source/bookId/chapterId/body/nickname/rating/likes/time/parentId/anchor` 均可 null。不生成 ID、昵称、时间、评分、点赞。rating 为有限数值（不假设平台评分量纲），likes 为非负整数。time 为含 Z/时区的 ISO8601。
- `ReviewBatch.importJson(String)` 返回 `reviews` 和 `issues`；issue.index 为数组下标，null 为整个文档错误。严格根结构 `{"version":1,"reviews":[...]}`，拒绝未知字段/错误类型/非整数版本；单条错误不影响其他记录。保持列表和原始顺序，同段多评以及重复 ID 均不会覆盖或去重。
- `ReviewAnchor.capture(List<String>, int)` 保存原始 `index/text/hash/previousText/nextText`；SHA256 基于规范化文本。CRLF/CR/连续 Unicode 空白折叠为单空格。JSON hash 必须与 text 一致。
- `anchor.locate(paragraphs)` 返回 `AnchorMatch`，`status` 为 exact/moved/ambiguous/unmatched，`index` 仅唯一定位时存在，`candidates` 保留候选下标。先全文匹配；重复文本仅在非空相邻上下文唯一吻合时定位，否则 ambiguous。绝不凭旧 index 消歧。exact 表示唯一候选仍在原下标，moved 表示已移动；正文变更不模糊猜测。上下文都不存在时不能消歧。
- `ReviewExporter.select(reviews, {bookId, chapterId, sort})`：精确过滤非 null 参数；`ReviewSort.original/hot/newest`，hot 按真实 likes 降序，newest 按真实 time 降序，null 永远末尾，同值保留输入顺序，不将 null 当 0。
- `ReviewExporter.toJson(...)` / `toMarkdown(...)` 支持同样过滤排序参数。JSON 保留显式 null，用标准编码转义；Markdown 用户文本中的 HTML/Markdown 标点及换行均转为安全实体（换行仅由导出器插入 `<br>`），缺失值不输出。JSON 是独立文件格式，不可直接内嵌 script HTML。
- `ReviewProvider.fetch({required bookId, chapterId})` 返回 `Future<ReviewProviderResult>`。默认 `UnsupportedReviewProvider` 返回 `ReviewProviderStatus.unsupported`，不返回假评论，不请求网络。真实插件自行实现接口，只有已获得数据才能标为 supported。

## JSON 示例
```json
{"version":1,"reviews":[{"type":"book","bookId":"b1","body":"真实正文","rating":null},{"type":"chapter","bookId":"b1","chapterId":"c1"}]}
```

段评可以缺少 anchor，此时仅表示尚未定位；book 评论不得含 chapterId/anchor，chapter 评论不得含 anchor。未知父评论可用 parentId 保留，不制造父评论。字段缺失和显式 null 统一为 null；空字符串保持原样。JSON anchor 的 index/text/hash 必填，previousText/nextText 可空。锚点保存原始正文，仅匹配和摘要时规范化。

## 验证
`flutter test test/enhanced_review_test.dart`
已对照 `tool/export_reviews.dart` 核对：`ReviewBatch.importJson(input)`、`ReviewExporter.toJson(batch.reviews)`、`ReviewExporter.toMarkdown(batch.reviews)` 保持静态接口，返回类型分别为 ReviewBatch/String/String。`issues.join('\n')` 和字符串插值会输出 `reviews[下标]: 原因` 或 `document: 原因`，不是对象实例名。未修改 CLI。

测试文件共 18 个 test，覆盖 schema、单项隔离、同段多评、SHA256、四种定位结果、重复上下文、稳定排序、静态导出筛选、JSON 往返、Markdown 注入、日期时区及 provider 边界。本机未找到 Dart/Flutter SDK；已完成源码核对，尚未执行 Dart analyzer 或 Flutter 测试，不表示测试通过。Markdown 也编码普通空格，防止前导空格形成缩进代码块。
