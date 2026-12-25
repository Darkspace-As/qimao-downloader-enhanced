# 猫番 · 冻结与恢复交接

**2026-12-26（UTC+8）起暂时冻结。** 用户因近期开发额度有限暂停持续开发，未来计划恢复。本次仅整理现有成果和证据，不新增功能、运行测试、重建 IPA 或发布版本。保留现有分支、PR 与发行历史，不设置仓库只读。

产品面向 iPhone 和 iPad，帮助用户整理有权保存的小说、书籍资料与书评，核心输出为 EPUB。正式应用名为「猫番」，英文名 MaoFan。保留兼容所需的旧包名、Bundle ID、数据库和历史路径。

## 从哪个提交接手

| 引用 | 冻结时的含义 |
| --- | --- |
| [archive/maofan-freeze-20261226](https://github.com/Darkspace-As/qimao-downloader-enhanced/tree/archive/maofan-freeze-20261226) | 冻结快照。归档提交直接接在下列应用提交之后，仅含文档、图标副本、模拟器截图与既有验收资料。可用 `git log -1 --format=%H -- docs/HANDOVER.md` 定位本次记录。 |
| [dev/maofan-v3-codex-unified](https://github.com/Darkspace-As/qimao-downloader-enhanced/tree/dev/maofan-v3-codex-unified) | [PR #4](https://github.com/Darkspace-As/qimao-downloader-enhanced/pull/4) 的开发分支。最新有效应用提交 [08e8ad753ace5b10a2fc796655eb86c2208e0cfa](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/08e8ad753ace5b10a2fc796655eb86c2208e0cfa)，对应最新 IPA 和报告。 |
| [dev/maofan-v3](https://github.com/Darkspace-As/qimao-downloader-enhanced/tree/dev/maofan-v3) | PR 目标，冻结时为 `52dbd2b4afa200ee4c66a52a3722d8b0b044f5bc`。仅取目标分支会遗漏 PR 中的开发成果。 |
| [44c67a8](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/44c67a84d5f036a4e7ebec0b3ad9f87e97b68f13) | Intel 模拟器专用验收提交，固定检出 `08e8ad7`。不作为应用基线。 |

**为何单独归档**　[Flutter 验证](../.github/workflows/ci.yml) 对 `main` 和 `dev/**` 的推送生效，[模拟器工作流](../.github/workflows/reader-acceptance.yml) 对 PR 源分支推送生效，均包含纯文档推送。[iOS 构建](../.github/workflows/ios-development.yml) 还限定分支及文件。冻结要求不触发 CI，故使用独立归档分支，未改工作流、未向原开发分支追加提交，也未改动 main 或发版。GitHub 默认页与 PR 内的旧文档不会自动更新。

**本地状态**　整理前应用工作树干净，相关开发与验收分支没有待推提交或未提交修改。旧基线工作树与临时副本没有发现遗漏的有效源码改动。交付目录的 13 项文件已按原清单核对，源码压缩包 454 个文件与应用提交一致。归档纳入了原先只在本地交付资料中的辅助脚本和结果。忽略的编译缓存、工具链、原始日志、用户数据和大型二进制包不纳入版本控制。[产物位置与校验](BUILD.md)

## 代码入口与已有能力

| 从这里看 | 负责什么 |
| --- | --- |
| [main.dart](../lib/main.dart) · [首页](../lib/ui/screens/home_screen.dart) · [详情](../lib/ui/widgets/reader_book_detail.dart) | Flutter、Riverpod、七猫与番茄入口、书籍设置和共用详情 |
| [七猫](../lib/core/api_client.dart) · [番茄](../lib/enhanced/download/fanqie_service_client.dart) · [任务](../lib/providers/reader_tasks.dart) | 两种来源、内容能力、书评与段评、任务状态和重试 |
| [下载目录](../lib/enhanced/download/) · [阅读与增量评论](../lib/enhanced/reviews/) | 分页、章节与评论检查点、历史、快照、旧 EPUB 图片恢复和成品核验 |
| [EPUB 3](../lib/enhanced/epub3_exporter.dart) · [ZIP](../lib/enhanced/epub_zip.dart) · [书库](../lib/enhanced/library/library_store.dart) | 按章写出、封面排版、目录、附录、脚注、图片、保存和本地数据 |
| [界面组件](../lib/ui/widgets/) · [iOS 原生层](../ios/Runner/AppDelegate.swift) · [图标](../ios/Runner/Assets.xcassets/) | 原生导航与表单、主题、回退界面、主图标和三套替换图标 |
| [test](../test/) · [tool](../tool/) · [工作流](../.github/workflows/) | 离线回归、样本生成、EPUB 核验、设备编译及模拟器入口 |

**仍缺的条件**　番茄默认构建没有接通获准的正文和评论服务。两平台未接入正式登录。七猫真实来源、签名安装、真机性能、Apple Books 和 BookCraft 应用内交互均缺完整证据。详见 [已知问题](KNOWN_ISSUES.md)。

## 获准恢复后的第一项任务

**先确定远端最新有效代码，复现正常启动与下载恢复基线。** 在此之前不推进新功能。按 [AI 规范](../AGENTS.md) 先读 [首页](../README.md)、[进度](PROGRESS.md)、[路线图](ROADMAP.md)、[已知问题](KNOWN_ISSUES.md) 和本页。

1. 检查本地修改、工作树与远端。以下只读取状态、更新远端跟踪引用，不切换或覆盖工作树。

   ```sh
   git status --short --branch
   git worktree list
   git remote -v
   git ls-remote --heads origin
   git fetch origin
   git branch -vv
   git log -1 --format="%H %s" origin/archive/maofan-freeze-20261226
   git log --oneline --left-right origin/dev/maofan-v3...origin/dev/maofan-v3-codex-unified
   ```

2. 查看 PR 是否已有新提交、改名或合并。若是受限克隆，先核对 `remote.origin.fetch` 并按需获取缺少的引用。比较应用、归档和最新开发分支。若应用无后续变动，可从归档快照继续。若已有开发，保留新成果并带上冻结文档，避免退回旧 SHA。推送前重读工作流范围和用户授权。
3. 保持 Flutter 3.38.3、Dart 3.10.1 与锁文件一致。按 [构建指南](BUILD.md) 做依赖解析、静态分析、离线回归，用 `flutter run -t lib/main.dart` 检查正常入口，再复核 121 章中断、4000 章补评与 EPUB 样本。iOS 需要 macOS、Xcode、对应 SDK 和 CocoaPods。先记录实际结果和阻塞，再按 [阶段一](ROADMAP.md) 处理。
4. 对照 [既有验收记录](../TEST_REPORT.md) 区分历史结果和新提交证据。旧 Intel 工作流固定了源码版本，不能直接当成新版本验证。后续测试与构建必须核对真正检出的应用提交。

## 必须保留

- 保留双来源分离、共用详情、一键任务、任务恢复、成品核验、书库、阅读器、TXT、批量、离线工具、主题和其他平台工程。保留原文快照、可恢复任务和用户成品。
- 评论与作品一起处理。保留评分计额、冲突提示、来源总数与用户配额的区别。禁止重建独立评论临时区、手工输入接口或段落标识的流程，避免重复确认与人为 60 章上限。
- 参照 BookCraft 实际 SwiftUI 组件，保留 iOS 26 原生 Liquid Glass、悬浮操作、多级信息层级、深浅模式、大字号和 iPad 适配。兼容回退和模拟器截图不能证明全部界面已获真机验收。
- [v3 开发记录](CODEX_HANDOFF.md)、[旧封存记录](PROJECT_FREEZE.md)、[历史资料索引](README.md) 仅供追溯。不要用 RC25 的旧模板生成脚本覆盖新版文档。冻结期间无自动后续任务。
