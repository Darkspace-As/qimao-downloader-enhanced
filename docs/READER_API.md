# 独立段评阅读器 API

本实现为功能性 Flutter 阅读 UI，明确不是截图像素复刻；不接入或修改工具页。

## UI

`ParagraphReaderScreen({Key? key, required ReviewToolsBody body, required List<Review> reviews})`

文件：`lib/ui/screens/paragraph_reader_screen.dart`。复用 `review_tools_body.dart` 与 `enhanced/reviews/review.dart`，可作为 Navigator 路由的页面。章节按 body.chapters 插入顺序选择，正文保留原始段落（包括空段），使用 ListView.builder。仅当该段 `reviews.isNotEmpty` 时，在段末插入 WidgetSpan 显示气泡与真实匹配条数，触控至少 44×44 logical pixels。无评论及空白段落不显示 0 气泡；空段仍保留原始下标。书评、当前章评、全书未定位评论各有独立入口。

手机使用可滚动 bottom sheet，宽度 >= 720 使用 dialog；关闭面板不会重建正文控制器。各章分别保留内存滚动位置；字号/行高调整不重置控制器（不保证重排后同一文本处于同一像素）。跟随宿主深浅主题、SafeArea 与系统文字缩放。昵称/正文缺失显示明确“未提供”状态，点赞缺失不显示数值；不生成虚构作者、点赞或评论正文。使用页面私有 PageStorageBucket，换书同时清空控制器和滚动缓存；页面销毁后不持久化位置。

正文 JSON 的 `id/bookId` 兼容与冲突拒绝由现有 `ReviewToolsBody.parse` 负责；阅读器只消费解析后的 `body.bookId`，不重复解析、不修改正文模型。

## 纯 Dart 索引

文件：`lib/enhanced/reviews/reader_review_index.dart`，仅依赖 review 模型，无 Flutter/UI 依赖。

```dart
final index = ReaderReviewIndex(
  bookId: body.bookId,
  chapters: body.chapters, // Map<String, List<String>>
  reviews: reviews,       // Iterable<Review>，只遍历一次
);
index.groups;       // Map<String, Map<int, List<Review>>>：章节 ID → 段落下标 → 评论
index.book;         // List<Review>：书评
index.chapter;      // Map<String, List<Review>>：有效章节的章评
index.unlocated;    // List<ReaderUnlocatedReview>：当前书未定位段评/章评，含 reason
index.excludedCount;// bookId 缺失或与当前书不一致的条数，绝不混入上述集合
index.reviewsAt(chapterId, paragraphIndex); // 无匹配时为空只读列表
```

所有输出集合深层只读，组内保留输入顺序，不按 review.id 去重，同段多评完整保留。bookId 必须非空，逐字精确匹配，不做 trim 后匹配或跨书降级。章节 ID 也精确匹配。仅使用现有 ReviewAnchor.locate 的 exact/moved 且合法下标建立段落关联；禁止旧下标、模糊匹配、跨章节搜索兜底。缺章节、缺 anchor、ambiguous、unmatched 均进入未定位，并保留原因。空白正文段落不移除、不重编号。未定位章评不混入有效章评。

## 验证边界

仅交付上述两个 Dart 文件和本文档，不改工具页、模型或测试。已回读核对落盘代码与正文模型接口，并进行源码逻辑审查。未执行 Dart analyzer、Flutter 测试或真机渲染验证；不宣称测试通过。待具备 Flutter SDK 的环境验证：exact/moved 与歧义隔离、跨书过滤、同段多评、无评论不显示气泡、章节位置恢复、面板关闭恢复、深色/大字/窄屏布局。
