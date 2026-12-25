<p align="center">
  <img src="docs/assets/app-icon.png" width="112" height="112" alt="猫番默认应用图标，曜石黑">
</p>

<h1 align="center">猫番 · MaoFan</h1>

<p align="center">
  在 iPhone 和 iPad 上整理小说、书籍资料与读者评价，导出一本可带走的 EPUB。
</p>

<p align="center">
  <a href="docs/PROGRESS.md">开发进度</a> ·
  <a href="docs/BUILD.md">构建与安装</a> ·
  <a href="docs/KNOWN_ISSUES.md">已知问题</a> ·
  <a href="docs/ROADMAP.md">后续计划</a> ·
  <a href="docs/HANDOVER.md">恢复开发</a>
</p>

> **暂时冻结 · 2026 年 12 月 26 日**
>
> 已有源码、界面资源和验收记录已归档，未来计划恢复开发。当前开发版基于 [08e8ad7](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/08e8ad753ace5b10a2fc796655eb86c2208e0cfa)，已有 iOS 未签名候选包，尚未完成签名安装和真机验收。

## 从选书到导出

1. **找书**　在七猫或番茄搜索作品，打开详情查看来源提供的封面、作者、简介、标签、评分和目录。
2. **选内容**　在「书籍设置」选择排版和评论范围。可单独浏览书评，或在内容可用时从详情发起整书、书评或段评任务。
3. **看进度**　在任务管理查看章节与评论收录情况，暂停、恢复或重试。来源没有返回的部分会影响成品完整度。
4. **带走 EPUB**　核对成品后保存或分享。书评可作附录，段评可通过脚注往返正文。已有兼容 EPUB 可继续补评。另保留 TXT、书库、阅读器和离线工具。

| 来源 | 当前接入范围 |
| --- | --- |
| 七猫小说 | 书名、书号或链接查书，已有正文与评论采集路径。可得内容取决于平台授权和响应。 |
| 番茄小说 | 已接入公开资料查询。正文、书评及段评需要获准的内容服务，默认构建未接通。 |

两个平台均未接入真实账号登录。仅使用有权获取和保存的内容。[了解接入与验证边界](docs/KNOWN_ISSUES.md)

## 界面一览

<p align="center">
  <img src="docs/assets/book.png" width="30%" alt="iPhone 七猫书籍详情">
  <img src="docs/assets/typography.png" width="30%" alt="iPhone 排版表单">
  <img src="docs/assets/review.png" width="30%" alt="iPhone 书评收录报告">
</p>

<details>
<summary>展开查看 iPad 深色模式下的段评收录报告</summary>
<p align="center">
  <img src="docs/assets/coverage.png" width="65%" alt="iPad 段评收录报告">
</p>
</details>

以上为 [iOS 26.5 模拟器运行截图](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992893)，使用独立 Debug 入口和离线合成书籍。iOS 26 部分导航、列表与表单采用原生 Liquid Glass，旧系统保留兼容界面。

## 安装与源码

当前候选包为 **3.0.0（202612035）**，不能直接安装到真机。恢复开发后可用 Flutter 3.38.3 和 Xcode 在 macOS 上运行，设备安装需要有效签名。[环境、运行命令与构建记录](docs/BUILD.md)

| 位置 | 内容 |
| --- | --- |
| [lib](lib/) · [ios](ios/) | Flutter 应用、数据与导出逻辑、iOS 工程和原生界面 |
| [assets](assets/) · [图标资源](ios/Runner/Assets.xcassets/) | 字体、图标预览与应用图标 |
| [test](test/) · [tool](tool/) | 回归用例、合成样本与校验工具 |
| [文档索引](docs/README.md) · [变更记录](CHANGELOG.md) · [验收记录](TEST_REPORT.md) | 当前状态与历次开发依据 |

仓库保留其他平台工程，本轮验收范围以 [开发进度](docs/PROGRESS.md) 为准。获准恢复开发后，先读 [交接说明](docs/HANDOVER.md) 和 [协作规范](AGENTS.md)，核对远端提交再继续。

## 许可与声明

基于星缘工作室的 [SwiftCat Downloader](https://github.com/shing-yu/swiftcat-downloader-flutter) 演进，保留上游署名。归档整理于 2026-12-26，详见[变更记录](CHANGELOG.md)。

本作品依据SSLA v1.0或后续版本授权。本作品包含受SSLA约束的组件，禁止商业使用。[许可证全文](LICENSE.md) 说明了共享条件和适用范围，该许可证不符合 OSI 开源定义。

猫番与七猫、番茄平台无官方隶属关系。项目许可不授予小说、图片或评论的使用权。
