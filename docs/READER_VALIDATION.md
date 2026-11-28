# 阅读器验证记录（2026-11-27）

## 实际执行
- `flutter test test/paragraph_reader_test.dart test/reader_review_index_test.dart test/review_body_compatibility_test.dart`：退出127，Command not found: flutter，未进入编译/测试执行。
- Python读取现有自有夹具，确认两条带锚点测试段评指向同一段，SHA256与该段原文一致：通过。仅验证夹具，不替代Dart锚点算法测试。
- 旧core/api_client.dart、core/book_downloader.dart、core/epub_builder.dart、providers/book_provider.dart与上游源码快照逐字节比较：全部一致。
- 源码审查：索引按bookId严格隔离，仅exact/moved建组；未定位保留原因；输出集合不可变；UI气泡按reviews.isNotEmpty条件显示。

## 未执行
Dart analyzer/formatter、Flutter编译、widget测试、截图视觉校验、iPhone/iPad安装与运行、Apple Books、EPUBCheck及IPA构建均未完成。不能据源码推定无布局溢出或真机交互无误。

## 产品边界
- 本阶段手机采用底部评论面板，宽屏为对话框，不是截图中的带箭头悬浮卡片的像素复刻。
- 滚动位置在页面会话内按章保存；关闭重启应用后的阅读进度与字号设置持久化未实现。
- 评论来自用户合法导入，不是七猫在线获取；不提供向平台点赞/回复。
- 修改字号或行高后文字重排，不能保证同一句话保留在同一像素位置。
- 大书评论索引目前在主isolate计算，需真机测量耗时和内存；不得称大型小说性能已验收。
