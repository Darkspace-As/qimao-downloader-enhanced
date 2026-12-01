<div align="center">

<img src="assets/logo.png" width="112" alt="灵猫小说下载器 Logo" />

# 灵猫小说下载器 · 增强版

**Qimao Downloader Enhanced — EPUB First**

以可配置、精美且可离线阅读的 EPUB3 电子书为核心；本地书架与阅读器仅为辅助。

![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)
![EPUB](https://img.shields.io/badge/EPUB-3-4B8E87?style=flat-square)
![License](https://img.shields.io/badge/License-SSLA%201.0-orange?style=flat-square)
![Status](https://img.shields.io/badge/Status-Development%20candidate-yellow?style=flat-square)

[使用说明](#使用说明) · [验收产物](#验收产物) · [项目结构](#项目结构) · [核心规范](docs/EPUB_FIRST.md) · [验收清单](docs/RELEASE_CHECKLIST.md) · [历史开发记录](docs/CHANGELOG.md)

</div>

## 项目定位

基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 增强开发，保留原作者署名和 SSLA 许可。以正常下载入口生成 EPUB3 为目标：封面、扉页、正文、书评、段评、图片、目录和自由排版。仅处理有权获取和使用的内容，不声称官方出版或平台授权。

**当前为 v3.0.0 开发验收候选，不是正式发行。** 真实在线书评、段评及插图来源尚未完成授权核验；测试评论仅为原创夹具。未连接来源时明确显示不可用，不能把不含评论的成品冒称完整评论版。

## 功能概览

| 模块 | 开发范围 |
| --- | --- |
| 下载 | EPUB 为默认，保留 TXT；整本或指定章节导出 |
| 扉页 | 封面之前的独立展示页；参考图/简洁/极简三种模板；平台文字、实际书名作者、封面、可用元数据、自定义导语、署名及底部两行 |
| 排版 | 样本/紧凑/宽松/自定义；字号、行高、缩进、段距、页边距及对齐 |
| 评论 | 书评和段评独立开关；数量、排序、可靠段落定位及双向脚注；来源尚未连接 |
| 气泡 | 五种内置样式和自定义 PNG，颜色与大小可配 |
| 图片 | 封面、已提供的正文插图、评论图片和本地标记；不伪造来源 |
| 下载中心 | 实时进度、历史检查点、完成/部分完成/失败、文件大小、章节数 |
| 设置 | 原生端持久化，Web 暂为会话；部分导出许可每次确认 |
| 辅助工具 | 原有本地书库、阅读器、授权正文/评论导入、离线导出与备份 |

## 使用说明

1. 在发现页选择有权下载的小说，选择 EPUB 和导出章节范围。章节范围仅约束输出，原来源可能仍提供整本缓存。
2. 在本次扉页资料中补充已知类型、上架时间和连载状态。缺失字段留空，不用导出时间代替上架日期。
3. 在下载设置中选择前置扉页、排版、气泡、图片及评论选项；扉页的 `{title}`、`{author}` 自动替换；文案留空隐藏对应行。
4. 评论来源不可用时，取消下载或明确接受部分输出；仅在用户有权使用的数据可用时收录真实评论。
5. 保存 EPUB，查看下载中心，并使用独立 EPUB 阅读器打开。移动端同名文件会自动编号，EPUB 先临时写入后重命名。

默认扉页说明为“来源：七猫小说 · 个人电子书导出”，不是官方发行声明；可编辑、关闭。类别、上架日期和状态只采用明确提供的值或用户本次补充的资料。上架日期并非当前时间；标签不等同分类。独立封面与扉页图片开关互不依赖。

## 验收产物

以下是**加入前置扉页之前**、已验证的基线 `81ffbd7`，不是含新扉页的最终包。

- [CI #288](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814)：178 项 Flutter 测试、0 静态分析问题、六本实际 EPUB 及官方 EPUBCheck 5.4.0 零错误/警告。
- [六本原创 EPUB 样本](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814/artifacts/15472035421)
- [EPUBCheck JSON 报告](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814/artifacts/15472150202)
- [iOS 未签名候选包 #73](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164930/artifacts/15470883630)：构建及归档成功，需合法签名；未完成新版本真机验证。包内版本号仍按 pubspec。
- [当前 PR #1](https://github.com/Darkspace-As/qimao-downloader-enhanced/pull/1) · [最新 CI / 构建](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions)

Actions 产物需要 GitHub 登录并按保留期下载，以上电子书采用原创测试内容。新扉页候选需重新通过全部门禁。

## 项目结构

| 路径 | 责任 |
| --- | --- |
| `lib/core/book_downloader.dart` | 原有获取流程、调用统一 EPUB 导出、文件保存 |
| `lib/providers/book_provider.dart` | 下载状态、进度、来源注入与历史 |
| `lib/enhanced/download/` | 下载选项、章节选择、授权来源契约、配置与历史存储 |
| `lib/enhanced/epub3_exporter.dart` | EPUB3 主生成器、资源清单、目录和阅读顺序 |
| `lib/enhanced/epub_title_page.dart` | 扉页配置、模板和文案替换 |
| `lib/enhanced/epub_zip.dart` | 符合 EPUB mimetype 约束的 ZIP32 封装 |
| `lib/enhanced/reviews/` | 评论数据、定位、筛选与资源打包 |
| `lib/ui/widgets/download_epub_dialog.dart` | 下载与全局默认设置共用界面 |
| `lib/enhanced/library/` | 辅助本地书库，不是 EPUB 下载必经流程 |
| `test/`、`tool/` | 自动化测试、真实样本、结构检查和 IPA 打包 |
| `docs/` | 核心规范、来源审计、路线图、验收与开发记录 |

## 本地构建

使用 Flutter 3.38.3、Dart 3.10.1，严格保留依赖锁。

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
python3 tool/test_check_epub.py
dart run tool/export_download_sample.dart build/epub-samples
sh tool/validate_epub_samples.sh build/epub-samples
```

iOS 在 macOS/Xcode 环境构建，见 [iOS 构建说明](docs/IOS_BUILD.md)。独立 EPUBCheck 校验必须通过后才允许候选 App 构建。没有设备验证、真实授权内容来源及完整许可审核，不发布正式稳定版。

## 许可与致谢

保留上游 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 作者署名及 [LICENSE.md](LICENSE.md) 的 SSLA 1.0 约束。项目并非七猫官方客户端；不提供版权许可或绕过访问控制的保证。请仅处理拥有合法使用权的内容。
