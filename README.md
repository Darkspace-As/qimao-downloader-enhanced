<div align="center">
<img src="assets/logo.png" width="112" alt="猫番 MaoFan" />

# 猫番 MaoFan

**EPUB First · 让电子书独立于应用保存**

正文下载 · 书评与段评 · 精细排版 · 多轮补评 · 本地管理

[![预发行 RC25](https://img.shields.io/badge/Release-v3.0.0--rc.25-408C80?style=flat-square)](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.25)
[![项目状态](https://img.shields.io/badge/状态-v3开发中-408C80?style=flat-square)](docs/CODEX_HANDOFF.md)
[![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)](https://flutter.dev/)
[![许可](https://img.shields.io/badge/License-SSLA%201.0-lightgrey?style=flat-square)](LICENSE.md)

[下载 IPA](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.25) · [快速上手](#快速上手) · [评论收录](#评论收录与继续采集) · [封存与恢复](docs/PROJECT_FREEZE.md)

</div>

---

## 项目状态

**v3 开发已恢复。** 详见[开发交接](docs/CODEX_HANDOFF.md)。以下为 2026-12-04 封存记录。 RC25 为本阶段最后一个预发行候选，不是经过全面真机验收的稳定版。源码、发行包、历史记录及后续计划全部保留；没有计划中的自动升级。

| 本阶段交付 | 核验情况 |
| --- | --- |
| 发行 | [v3.0.0-rc.25](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.25) |
| 构建号 | 202612035 |
| 正式 CI | [运行 47295392018](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/47295392018) 已通过 |
| Build / Release | [运行 47295392060](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/47295392060)，已验证发布附件 |
| IPA 大小 | 22064919 字节 |
| 源码 | [d7b85acc1b9e15fa6e0cbf940f21c72eef604a82](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/d7b85acc1b9e15fa6e0cbf940f21c72eef604a82) |
| 真机安装及真实网络 | 尚未完成 RC25 验收 |

## 关于猫番

猫番基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 开发，重点是将有权保存的小说正文、资料、书评与段评整理成可独立阅读的 EPUB。主要面向 iPhone / iPad；保留其他 Flutter 平台工程。番茄公开来源支持搜索与目录，正文与评论仍需获准的服务接入。

## 下载与安装

在 [RC25 发行页](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.25) 下载：

| 附件 | 用途 |
| --- | --- |
| qimao-ios-unsigned.ipa | 未签名 iPhone / iPad 安装包 |
| SHA256SUMS | IPA 完整性校验 |
| manifest.json | 文件大小、构建号、提交、校验值 |

IPA 需要合法签名后安装，不是 App Store 安装包。若签名软件报告压缩包错误，请先校验 SHA-256，而不是删除已有 EPUB。可从 [RC24](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.24) 获取上一发行候选。安装旧版前注意数据库迁移及数据兼容，先备份文件。

## 功能一览

| 模块 | 当前能力 |
| --- | --- |
| 小说发现 | 七猫书籍信息、番茄公开搜索与目录、双来源共用详情和批量 ID 入口 |
| 下载 | TXT / EPUB、整本与指定章节、任务历史、搜索和文件操作 |
| EPUB | 扉页、封面、书籍资料、分卷、正文及图片、自定义字体与段评样式 |
| 评价 | 评分、评价人数、书评及来源提供的无文字评分记录 |
| 段评 | 精确段落匹配、脚注与气泡、覆盖率、缺口、历史补评 |
| 连续任务 | 持久化额度、批次、暂停与主动恢复、部分收录与单一新文件 |
| 外观 | 玻璃质感、深浅模式、10种预设和自定义配色、应用内照片与 iOS 预置图标 |
| 工具 | 诊断导出、临时数据、书库、高级离线导出 |

iOS 桌面图标仅可切换随包提供的图标；任意照片用于应用内图标。开发版移除 60 章截断。番茄公开来源仅提供资料和目录，当前分发包没有获准的正文或评论服务。两平台均未接入账号登录。原生后台正文传输不代表 iOS 保证持续后台评论采集。

## 快速上手

1. 进入书籍设置，配置扉页、正文、内容收录、书评数量和段评数量。
2. 搜索小说或批量导入 ID，确认合法内容访问权限。
3. 详情页点「整本 EPUB」「下载书评」或「下载段评」，任务按全局设置执行。书评单独成册，段评保留匹配所需的正文。七猫指定章节及其他格式可用搜索页的「自定义下载」。
4. 在「书籍设置 → 任务管理」查看正文、评论写入、覆盖率和任务结果。
5. 需要补评时，对历史 EPUB 主动继续采集；原文件保留，输出为新副本。
6. 在「文件」App 或 EPUB 阅读器打开；确认结果后再清理不需要的快照。

### 在 BookCraft 继续编辑

新安装默认启用可重排扉页。旧设置会保留固定版式，请在「书籍设置 → 扉页与书籍资料」打开「可重排扉页」并保存，再生成新书。也可以关闭扉页。已保存的 EPUB 保持原样。BookCraft 08cf7f2 的专业编辑器遇到固定版式页会拒绝编辑整本书。

## EPUB 排版结构

```text
EPUB3
├── 前置扉页（可选）
├── 正式封面
├── 书籍信息与简介
├── 独立书评
└── 正文
    ├── 卷 / 章目录
    ├── 正文与图片
    └── 段评入口 → 脚注 → 返回正文
```

可设置字体、字重、标题、分隔线、字号、目录分组及气泡样式。兼容阅读器的最终显示仍需实机检查。

## 评论收录与继续采集

普通单轮默认最多1,000次新增网络请求、30分钟。连续任务总额度可选100/500/1,000次，单批上限80/180/250次，总预算不自动刷新。时间预算8/25/45分钟，超长书可增加5–20分钟；保留500ms默认请求间隔。实际请求可能因完成目标、来源拒绝、超时、限流或没有有效缺口而提前结束。

RC24 引入结构化异常、SQLite 原子请求账本、连接复用和有界索引。RC25 修复缓存回放后零新增请求结束的问题：仅在有真实数量缺口或原文哈希未匹配时进行有界重新核验；不猜测评论位置、伪造游标或绕过来源限制。保留已有评论；缺少游标或无法唯一匹配时明确标记部分收录，不保证全量。

自动部分导出设置决定停止联网后是否生成已验证内容；主动暂停不自动生成文件。普通路径仍受正文、评论容量保护；大规模离线合成验收不代表真实线上长书全部覆盖。

## 开发和验证

Flutter 3.38.3，锁定 pubspec.lock。开发使用 main 或独立 dev 分支，恢复前阅读封存记录。

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
# macOS + Xcode：仅生成未签名候选
flutter build ios --release --no-codesign
sh tool/package_ios_candidate.sh
```

工程门禁包含真实 EPUB 样本、EPUBCheck、离线长书、5万/10万/50万/100万条合成评论、IPA ZIP 与 SHA-256。不会以模拟测试代替真实源、设备、签名或版权授权验收。

## 项目文档

| 文档 | 内容 |
| --- | --- |
| [项目封存与恢复](docs/PROJECT_FREEZE.md) | 当前状态、版本、风险及恢复顺序 |
| [开发路线图](docs/ROADMAP.md) · [更新日志](docs/CHANGELOG.md) | 后续工作和历史版本 |
| [RC25 缓存缺口](docs/RC25_CACHE_GAPS.md) · [RC24 性能](docs/RC24_REVIEW.md) | 最近故障与专项回归 |
| [使用指南](docs/REVIEW_USAGE.md) · [番茄接入](docs/FANQIE_INTEGRATION_PLAN.md) | 评论和双来源 |
| [EPUB First](docs/EPUB_FIRST.md) · [阅读器验证](docs/READER_VALIDATION.md) | 排版原则与验收 |
| [CI / Build](docs/CI_BUILD.md) · [iOS 构建](docs/IOS_BUILD.md) | 工程维护 |
| [完整文档索引](docs/README.md) | 历史资料 |

## 许可与致谢

保留上游署名与 [星缘工作室软件共享许可证 A（SSLA 1.0）](LICENSE.md)，包含非商业限制，并非 OSI 定义的开源许可证。猫番不是七猫或番茄官方客户端，也不提供作品或评论授权。仅处理自己有权保存与使用的内容。

感谢上游项目、Flutter 和 EPUB 生态作者。暂停期间不承诺更新或响应时间；恢复开发时以封存文档为起点。
