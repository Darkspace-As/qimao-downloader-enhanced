<div align="center">

<img src="assets/logo.png" width="112" alt="灵猫小说下载器 Logo" />

# 灵猫小说下载器 · 增强版

**Qimao Downloader Enhanced**

本地优先的小说整理、电子书导出、评论管理与阅读工作台。

![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)
![SQLite](https://img.shields.io/badge/SQLite-Local%20library-527DAE?style=flat-square&logo=sqlite)
![EPUB](https://img.shields.io/badge/Export-TXT%20%2F%20EPUB3-4B8E87?style=flat-square)
![License](https://img.shields.io/badge/License-SSLA%201.0-orange?style=flat-square)
![Status](https://img.shields.io/badge/Status-Development%20candidate-yellow?style=flat-square)

[功能](#功能概览) · [iOS 候选包](#ios-候选包) · [使用指南](#使用指南) · [构建](#本地构建) · [开发路线图](docs/ROADMAP.md) · [开发日志](docs/CHANGELOG.md)

</div>

---

## 项目介绍

本项目基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 源码快照开展增强开发，保留原作者署名及 SSLA 许可。增强功能以个人有权使用的本地正文和评论为核心，不依赖未验证的在线评论服务。

当前是 v2.0.0 开发路线图的稳定化候选，**不是已发布的 v2.0.0 正式版**。实际候选包内版本仍为 1.1.0+202602050。

## 功能概览

| 模块 | 当前实现 | 限制 |
| --- | --- | --- |
| 发现 | 原有搜索、书籍详情及基础下载入口 | 联网内容访问和授权未完成核验 |
| 工作台 | 离线导出、独立评论工具、本地书库 | 原生文件功能在 Web 受限 |
| 任务中心 | 本地 JSON 转 TXT/EPUB3 队列、暂停、取消、重试、历史 | 前台任务；安全检查点暂停，恢复时重做；未整合原联网下载 |
| 本地书库 | SQLite、搜索、分类、标签、收藏、封面、最近阅读 | JSON/TXT 导入，TXT 按单章处理；尚不支持 EPUB 直接导入 |
| 评论管理 | 书评、章评、段评、可靠段落定位、JSON/Markdown 导出 | 仅本地授权数据；不提供在线评论获取 |
| 阅读器 | 章节切换、书签、滚动位置、字号、行高、背景、段评开关、沉浸布局 | 跨屏幕/字号恢复为近似位置；真机及长篇性能待验收 |
| 电子书 | TXT 排版、EPUB3 卷目录、元数据、本地图片、封面、评论附录/双向链接/分组脚注 | Apple Books、独立 EPUBCheck 待验收 |
| 文件与备份 | 原文导出、单书/整库备份、事务恢复、跳过已有 ID | 未加密；不含全局设置及任务记录；不支持云同步 |
| 外观 | Material 3、淡青/淡蓝/淡粉/淡黄、手机底部导航及宽屏侧栏 | 全局配色当前为会话设置 |

## iOS 候选包

2026-12-01 的 [Flutter validation #138](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364347) 和 [Build candidate apps #8](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294) 已全部通过（iOS 候选构建；其他平台未执行）。

| 验证 | 实际结果 |
| --- | --- |
| 官方依赖锁文件 | 严格校验通过 |
| Flutter analyze | 0 issues |
| Flutter test | 157 通过 |
| Python EPUB 结构检查器测试 | 3 通过 |
| iPhoneOS Runner.app | 编译通过 |
| 无签名 IPA | 包装及 ZIP 完整性校验通过，已上传 |
| 真机安装、签名、Apple Books | 未验证 |

[下载 Actions 候选产物](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294/artifacts/15464833721)（需 GitHub 登录与仓库访问权限；产物预计 2026-12-15 到期）。

ZIP 内包含 `qimao-ios-unsigned.ipa`、`SHA256SUMS` 和 `manifest.json`。IPA 大小 21,071,912 字节，SHA-256：

```text
8fce7ae9b958d69abf058452a96809d9a8574c5e98a4b8202a21227322af1693
```

原 Bundle ID 为 `cn.staredges.swiftcat`；包内实际版本 1.1.0，build 202602050。普通 iPhone/iPad 无法直接安装未签名 IPA。请先检查来源、文件哈希，并使用有权控制的 Bundle ID 与合法匹配的签名配置。此产物不是公开 Release，也不是已验收正式发行版。

## 使用指南

### 本地正文与评论

从「工作台 → 我的书库」选择右上角文件管理入口，导入自有或获授权的 UTF-8 TXT 或正文 JSON。例如：

```json
{
  "bookId": "local-example",
  "title": "我的示例",
  "author": "原创作者",
  "chapters": [
    {
      "id": "chapter-1",
      "title": "第一章",
      "paragraphs": ["自有测试正文。", "第二段。"]
    }
  ]
}
```

书籍卡片可阅读、收藏、整理、换封面、管理评论、导出与备份。评论文件必须使用 version 1 reviews envelope，且 bookId 与本书一致。详细结构和锚点见 [评论使用说明](docs/REVIEW_USAGE.md)。

### 电子书与任务

通过书库的「导出」选择 TXT 或 EPUB3 正文、附录、双向链接、分组脚注；复用高级离线导出已保存的排版和 CSS。对未定位评论或导出降级，应用显示警告。高级离线导出仍可独立使用。

在「任务」中加载队列，添加本地 JSON 任务并启动。暂停/取消于生成后写入前生效，重启不自动继续。完成任务可另存、打开或将原始正文加入书库。

### 备份与恢复

在书库文件管理中备份整库，或在书籍卡片上单独备份。备份包含正文、哈希、元数据、封面、评论及阅读状态。恢复先验证，再执行事务；已有 ID 跳过。备份未加密，建议保存在受保护的位置。

| 数据限制 | 上限 |
| --- | --- |
| 本地正文 | 10 MB、5000 章 |
| 评论 | 5 MB、10000 条 |
| 本地任务记录 | 100 条 |
| 书库备份 | 50 MB |

## 本地构建

开发统一使用 `dev/v1.1.1-stabilization`，main 保留稳定基线。使用 Flutter 3.38.3（Dart 3.10.1），官方 pub.dev 锁文件。

```sh
git clone https://github.com/Darkspace-As/qimao-downloader-enhanced.git
cd qimao-downloader-enhanced
git switch dev/v1.1.1-stabilization
flutter pub get --enforce-lockfile
flutter analyze
flutter test
python3 tool/test_check_epub.py
```

macOS + Xcode + CocoaPods 环境可执行：

```sh
flutter build ios --release --no-codesign
sh tool/package_ios_candidate.sh
```

iOS 工程最低部署目标现为 13.0；这不是最低系统真机兼容性保证。其他平台构建与签名要求见 [CI 构建文档](docs/CI_BUILD.md)。

## 架构与目录

```mermaid
flowchart TD
    UI[Flutter / Riverpod] --> LIB[SQLite v3 书库]
    UI --> QUEUE[本地任务队列]
    UI --> LEGACY[保留的上游功能]
    LIB --> READER[阅读器与书签]
    LIB --> REV[本地评论与锚点]
    LIB --> BACKUP[书库备份与恢复]
    LIB --> EXPORT[TXT / EPUB3 导出]
    REV --> EXPORT
    QUEUE --> EXPORT
```

| 路径 | 用途 |
| --- | --- |
| lib/enhanced/library/ | 书库、评论、阅读进度、备份与导出 |
| lib/enhanced/tasks/ | 本地任务队列 |
| lib/enhanced/reviews/ | 评论模型、锚点、脚注与导出 |
| lib/ui/ | 自适应界面与阅读器 |
| lib/core/ | 原有核心模块 |
| test/ | 离线测试及自有测试夹具 |
| tool/ | 构建、导出及结构检查工具 |
| docs/ | 审计、使用指南及独立开发日志 |
| .github/workflows/ | 严格 CI 与候选构建 |

## 开发文档

- [路线图](docs/ROADMAP.md) · [开发日志](docs/CHANGELOG.md)
- [构建说明](docs/CI_BUILD.md) · [iOS 验收](docs/IOS_BUILD.md)
- [稳定版验收清单](docs/RELEASE_CHECKLIST.md) · [来源与安全审计](docs/AUDIT.md)
- [EPUB3](README_epub3.md) · [评论工具](docs/REVIEW_USAGE.md) · [分组脚注](docs/GROUPED_FOOTNOTES.md)

## 原作者、许可与使用范围

原作者：shing-yu / 星缘工作室（StarEdge Studio）。本作品按 [SSLA v1.0 或后续版本](LICENSE.md) 授权，禁止商业使用；SSLA 不是 OSI 定义的开源许可证。复制、修改与分发必须遵守完整许可、原作者署名及相同方式共享条款。

仅处理有权访问、复制及使用的内容，不得绕过付费、版权或访问限制。保留原 README 关于下载后 24 小时内删除小说文件的使用说明。来源比对、第三方依赖和素材许可仍需完整审查，联网功能授权未核实；不得因本地功能测试通过即认定线上功能可用或分发合规。软件按原样提供，责任限制以完整许可证为准。
