# 灵猫增强版：高级离线导出与评论工具开发交付

## 2026-11-27 应用内段评阅读器
新增正文阅读页、可靠定位段末数量气泡、手机底部评论面板/宽屏对话框，以及书评/章评/未定位入口。仅有已定位段评时显示气泡，不显示0气泡。支持章节切换、字号/行高、会话内滚动位置保留，未实现跨重启进度持久化。使用与验收见docs/IN_APP_READER.md。不是截图像素复刻，未经过Flutter编译/真机运行验收。在线评论仍unsupported。

## 2026-11-26 分组脚注更新
新增groupedFootnotes模式：同段单个实际数量入口，标准EPUB noteref/footnote和回链，未定位段评仍附录。阅读器可能弹窗或跳转，不能保证截图样式。运行说明及验收清单见 docs/GROUPED_FOOTNOTES.md。Python检查器3项测试通过不代表Dart导出通过；Flutter测试仍因命令不存在退出127。

## 2026-11-25 状态
第二阶段排版设置/封面/原生页面和提前开发的评论模块已写入源码。首页提供高级离线导出与独立评论工具入口。书评/章评/段评支持用户JSON导入、筛选、JSON/Markdown、段落定位和EPUB附录/内部链接；**没有已验证的七猫在线评论获取能力**。详情见 docs/REVIEW_USAGE.md、docs/REVIEW_SOURCE_AUDIT.md、docs/PHASE2_PROGRESS.md。

原core/api_client.dart、core/book_downloader.dart、core/epub_builder.dart及providers/book_provider.dart与上游快照逐字节一致；首页新增入口，不能再称所有上游文件均未修改。

本机Flutter测试尝试仍退出127。测试源码、静态接口核对不是运行验收；未通过EPUBCheck/AppleBooks/真机/IPA构建。第三阶段下载管理尚未实现。本作品保留SSLA非商业限制。

下文为第一阶段历史记录，新增功能状态以上方更新及进度文档为准。

---

日期：2026-11-24。原作者 shing-yu / 星缘工作室。原仓库 https://github.com/shing-yu/swiftcat-downloader-flutter 。本作品依据 SSLA v1.0 授权，包含受 SSLA 约束的组件，禁止商业使用。完整条款见 LICENSE.md；上游版权声明保留。新模块没有复制番茄私有应用代码。

## 当前状态
这是阶段一审计与阶段二首批源码实现，不是六阶段完成版。旧 Flutter 应用及 iOS 工程完整保留，162 个上游文件逐字节对比无修改。新增导出器尚未接入旧 UI/下载流程，避免未经测试切换核心链路。Git clone 超时，实际使用源码快照，不能称完整历史克隆。

新增文件：
- lib/enhanced/txt_exporter.dart：UTF-8（可选 BOM）、LF/CRLF、合并与分章、标题模板、分隔符、缩进/间距、重复开头标题清理、元数据、可选更新时间、安全文件名。缺章/空章拒绝静默导出。
- lib/enhanced/export_store.dart：原生文件存储、版本化 TXT 设置 JSON、重启读取、唯一导出目录防覆盖。Windows 已存在配置的替换行为需实测；Web 不应导入此 dart:io 适配器。
- lib/enhanced/epub3_exporter.dart：离线 EPUB3；具体接口和约束见源码及模块说明。
- tool/export_local.dart：真实命令行入口，从用户自有 JSON 正文导出 TXT、每章 TXT 和 EPUB。不请求七猫接口。
- test/enhanced_*_test.dart：自动化测试源码；test/fixtures/local_book.json 是明确标注的自有测试文本，不是真实小说数据。

## 在具备 Flutter 的机器运行
```sh
flutter pub get
flutter analyze
flutter test test/enhanced_txt_test.dart test/enhanced_store_test.dart test/enhanced_epub_test.dart
dart run tool/export_local.dart test/fixtures/local_book.json ./local-output
# 再用 EPUBCheck 验证实际生成的 .epub，并导入 Apple Books
```
设置可通过输入 JSON 的 txtSettings 字段配置（字段见 TxtConfiguration.toJson），成功导出时保存至输出根目录。高级导出输出保存在随机 export-* 子目录，不覆盖以前文件。文件名模板传入不含扩展名的 filenameTemplate。语言默认 zh-CN。正文与图片由用户提供，不自动下载。

## 已执行验证
- 上游 162 文件逐字节保护检查通过，见 docs/baseline-verification.json。
- Flutter 测试尝试：退出127，Command not found: flutter。所有 Dart 单元测试均未运行，不计为通过。
- 未运行 Dart 编译、EPUBCheck、Apple Books、网络回归、真机安装、后台恢复或签名构建。
- 未生成实际 TXT/EPUB 样本或 IPA；夹具 JSON 不等于已验证输出。

## 尚未完成
UI接入、完整排版预设与配置页、卷目录/插图、封面选择压缩、系统分享预览、评论插件与导出、章节选择下载/重试/暂停恢复、SQLite书库/增量更新/备份迁移、所有依赖的完整许可证核对。TXT目前编码只支持UTF-8，不提供其他编码选择。清洗保留非空段落的顺序和分界，不保留原始空白行数量。

原有API中有固定签名与解密、is_vip参数；接口授权语义未经确认，本轮未调用、未增强。评论来源未证实可用，不能标为支持。原始下载逻辑保留不等于线上仍正常，须使用授权数据做回归。

## 下一阶段门禁
先在macOS安装Flutter/Xcode，跑分析和测试，修复后生成样本并通过EPUBCheck/Apple Books。之后才以可关闭的增强导出入口接入现有正文缓存。下载管理应先确认合法数据来源与缓存粒度，再设计稳定ID任务持久化。详细审计与iOS构建说明见 docs/。
