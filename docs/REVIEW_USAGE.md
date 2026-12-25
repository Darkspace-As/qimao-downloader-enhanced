> 早期手动评论操作仅作历史参考，现有流程见[首页](../README.md)。 [当前冻结与交接](HANDOVER.md)

# 书评、章评、段评模块用法

## 支持边界
本轮实现的是用户合法取得评论数据的离线导入、定位、保存与导出。没有已验证的七猫在线评论列表接口，默认提供器返回unsupported。不能把评分徽章、推荐语或原生App路由当作书评/段评HTTP接口。调查证据见 REVIEW_SOURCE_AUDIT.md。

## 输入格式
根对象必须是 `{"version":1,"reviews":[...]}`。每条至少有type：book/chapter/paragraph。id、source、bookId、chapterId、body、nickname、rating、likes、time、parentId、anchor为可选字段。不凭空填补缺失值。

EPUB仅附加bookId与正文identifier一致的评论，缺失bookId的记录可独立导出，但不会猜测其所属书籍。chapterId不存在时收入未定位附录；段评缺锚点或匹配有歧义时只放附录，不插入正文标记。

正文阅读/定位工具接受正文根字段bookId或id，二者同时出现时须一致；与离线导出的local_book.json夹具兼容。

段落anchor：index（从0开始）、text、hash（规范化原文的SHA256）、previousText、nextText。请用 ReviewAnchor.capture(paragraphs,index) 生成，勿手填不一致hash。索引只是证据之一，不用于猜测重复段落。每个换行分隔段落，保留空行位置；正文格式变化后算法按文本/上下文重新定位。

## 独立导出
在有Flutter/Dart环境的项目目录执行：
```sh
flutter pub get
dart run tool/export_reviews.dart test/fixtures/local_reviews.json ./review-output
```
输出JSON、Markdown和导入问题报告。无效项被隔离，有效项继续导出；部分错误返回exitCode 2，全失败返回1。同段多评、重复ID不自动覆盖。

## 带评论EPUB
在正文JSON加入：
```json
{
  "reviewMode": "linked",
  "reviewsPath": "test/fixtures/local_reviews.json"
}
```
以上字段需加入完整正文对象，不是独立正文。reviewMode支持disabled（默认）、appendix、linked，以及groupedFootnotes（同段单个数量入口＋标准脚注）。分组模式夹具为test/fixtures/local_book_grouped_reviews.json；阅读器兼容说明见GROUPED_FOOTNOTES.md。执行：
```sh
dart run tool/export_local.dart test/fixtures/local_book_with_reviews.json ./local-output
# 实际使用时换成您的合法正文JSON
```
夹具包含明确标注的测试书评、章评、未定位段评及同段两条评论，不是七猫真实数据。尚未在本环境生成实际EPUB样本。

评论文件不可读、评论格式错误不会阻止正文导出；警告输出stderr。正文自身无效仍会失败，不伪装成功。TXT保持原正文导出，不在本轮冒称TXT评论附录已实现。

## 验证命令
```sh
flutter test test/enhanced_review_test.dart test/enhanced_review_store_test.dart test/enhanced_review_epub_test.dart
python3 tool/check_epub.py path/to/export.epub
# 还需运行官方EPUBCheck并在Apple Books中实测链接与回链
```
2026-11-25当前环境实际尝试Flutter测试返回127：Command not found: flutter。测试源码不代表测试通过，未完成Dart编译/EPUBCheck/AppleBooks验收。

## 获取在线支持还缺什么
需要本人正常访问到的评论页面链接或脱敏响应样本，最好含两页分页及一条评论对应正文段落的字段。不要提供Cookie、Authorization、Token、设备标识等敏感凭据。仅凭截图可以确认展示形式，不能据此推定网络协议或自动获取能力。
