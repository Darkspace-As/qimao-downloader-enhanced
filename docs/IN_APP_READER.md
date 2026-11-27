# 应用内段评阅读器阶段

2026-11-26。目标是Flutter应用内正文阅读＋段末数量气泡＋可滚动评论面板，不依赖EPUB阅读器弹窗支持，不要求像素级复制参考图。

## 入口与数据
首页 → 独立评论工具 → 导入合法正文JSON → 可选导入合法评论JSON → 正文阅读与段评。
阅读器使用当前筛选范围内评论；数量仅代表本书可靠关联的实际记录，不代表在线总数。不提供在线获取或点赞写入。

正文支持bookId或兼容离线导出的id；同时存在时必须一致。章节提供content或paragraphs之一，保留空段落和稳定章节ID。测试输入test/fixtures/local_book.json和local_reviews.json均为自有测试，不是真实小说或七猫评论。

## 实现目标
- 只有存在已定位段评的段落才显示计数气泡，每段一个；无评论段落不显示0气泡。可靠exact/moved匹配才挂接，不同书籍评论排除。
- 同段多评不去重覆盖；未定位评论单独查看。
- 显示已有昵称、点赞、时间和正文，缺失不造数据。
- 章节切换、字号/行高调整、深色主题与SafeArea。
- 面板关闭不重置正文滚动位置；位置保留仅本次阅读会话，不冒称跨重启进度持久化。
- 手机评论面板优先可滚动底部sheet，宽屏可使用dialog；不是EPUB脚注面板，也非截图像素复刻。

## 2026-11-27恢复检查点
上轮子代理中断，不算完成。已恢复实现与测试任务，源码审查发现原草稿显示0气泡，已要求修正为仅有评论时显示。正文输入bookId/id兼容修复已落盘。正式测试状态将在交付时记录。

## 必须运行的验收（本机缺Flutter，尚未执行）
```sh
flutter test test/paragraph_reader_test.dart test/reader_review_index_test.dart test/review_body_compatibility_test.dart
flutter analyze
```
真机：同段计数、长评论滚动、关闭保持正文位置、无评论正常阅读、章节切换、横竖屏、大字号、深色模式、iPhone安全区、筛选变化与跨书籍隔离。

## 未完成的其他目标
在线七猫评论来源未验证；默认unsupported。下载管理/断点恢复/SQLite书库不属于本阶段，仍未完成。Flutter编译、EPUBCheck、Apple Books、IPA签名验证缺口仍在。
