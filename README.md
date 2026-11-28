<div align="center">

<img src="assets/logo.png" width="112" alt="灵猫小说下载器 Logo" />

# 灵猫小说下载器 · 增强版

**Qimao Downloader Enhanced**

面向个人阅读与离线资料整理的跨平台 Flutter 客户端，扩展 TXT / EPUB3 导出、评论管理与应用内阅读体验。

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart)
![Version](https://img.shields.io/badge/Version-1.1.0-3478F6?style=flat-square)
![EPUB](https://img.shields.io/badge/Export-TXT%20%2F%20EPUB3-64748B?style=flat-square)
![License](https://img.shields.io/badge/License-SSLA%201.0-orange?style=flat-square)
![Status](https://img.shields.io/badge/Status-Development-yellow?style=flat-square)

[项目介绍](#项目介绍) · [功能概览](#功能概览) · [快速开始](#快速开始) · [平台说明](#平台说明) · [开发记录](docs/CHANGELOG.md)

</div>

---

## 项目介绍

本项目基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 的源码快照进行增强开发，保留原有小说搜索、正文处理与基础导出架构，并增加独立的离线导出和评论工具模块。

增强版着重于可配置的电子书排版、个人资料整理、合法取得的本地评论数据管理，以及带段落评论的阅读体验。

> 当前为开发中的源码版本。新增功能已写入代码，但尚未完成 Flutter 编译、完整测试、EPUBCheck 或真机验收。不得将上游原有功能或新增源码视为已经验证的线上服务或可安装发行版。

## 功能概览

| 功能 | 说明 | 当前状态 |
| --- | --- | --- |
| 小说搜索与基础下载 | 保留上游书名搜索及下载架构 | 原有源码保留，联网回归待验证 |
| 基础 TXT / EPUB | 原有合并及分章保存、电子书导出 | 原有源码保留 |
| 高级 TXT | UTF-8、可选 BOM、换行符、标题模板、分隔符及排版设置 | 新增源码，待运行验证 |
| 高级 EPUB3 | 排版预设、卷目录、元数据、本地插图与版权信息 | 新增源码，待 EPUB 验收 |
| 封面管理 | 本地图片选择、缩放、封面配置与书籍关联 | 新增源码，待运行验证 |
| 评论管理 | 合法取得的本地书评、章评、段评 JSON 导入、筛选与导出 | 新增源码，待运行验证 |
| 段落定位 | 区分准确匹配、移动匹配、歧义与未匹配 | 新增源码 |
| 带评论 EPUB | 附录、内部链接、同段分组脚注 | 新增源码，阅读器兼容性待验证 |
| 应用内阅读器 | 正文阅读、段末评论气泡、评论面板、字号与行高调整 | 新增源码，待真机验证 |
| 下载任务管理 | 队列、暂停恢复、重试、后台任务 | 未完成 |
| 在线评论 | 七猫在线书评、章评、段评获取 | 尚无已验证数据来源，不支持 |
| 本地书库与同步 | SQLite 书库、增量更新、跨重启阅读进度 | 未完成 |

## 增强功能

### 高级离线导出

支持将用户有权使用的本地正文整理为 TXT 或 EPUB3，并提供排版预设、标题模板、封面及元数据配置。增强模块与原有下载核心分离，减少对既有功能的影响。

详细说明：[EPUB3 导出](README_epub3.md) · [排版与导出进度](docs/PHASE2_PROGRESS.md)

### 评论管理与电子书脚注

支持导入用户合法取得的本地评论数据，进行书籍、章节与段落级整理。可将评论导出为 JSON 或 Markdown，也可通过 EPUB 附录、内部链接或分组脚注保留关联。

同一段落的多条评论不会因共用定位而被合并丢失；未可靠定位的数据保留在独立区域。第三方 EPUB 阅读器可能采用弹窗或跳转展示脚注，实际效果取决于阅读器。

详细说明：[评论工具](docs/REVIEW_USAGE.md) · [分组脚注](docs/GROUPED_FOOTNOTES.md)

### 应用内段评阅读器

独立阅读页面支持章节切换、字号与行高调整、深色主题、段末评论数量气泡和评论面板。气泡仅代表当前本地数据中可靠关联的记录，不代表在线评论总数。阅读位置目前仅设计为会话内保留。

详细说明：[应用内阅读器](docs/IN_APP_READER.md) · [阅读器验收](docs/READER_VALIDATION.md)

## 快速开始

### 环境要求

- Flutter SDK（所含 Dart 满足 `^3.8.1`）。
- 对应目标平台的构建工具及 SDK。
- iOS 构建需要 macOS、完整 Xcode 和有效签名配置。

### 获取源码与检查

```sh
git clone https://github.com/Darkspace-As/qimao-downloader-enhanced.git
cd qimao-downloader-enhanced
flutter pub get
flutter analyze
flutter test
```

以上为待执行的开发检查命令，不代表已经通过。修复分析与测试问题后再进行目标平台构建。请保留锁文件并审查依赖变更。

### 离线功能说明

应用新增「高级离线导出」与「独立评论工具」入口，用于用户自有或合法授权的正文及评论数据。仓库测试夹具仅为自有测试文本，不是真实七猫小说或在线评论。

项目包含离线导出及评论工具的 CLI 源码，相关输入格式和限制见 [增强版交付说明](ENHANCED_README.md) 与 [评论使用说明](docs/REVIEW_USAGE.md)。

### iOS 构建

在符合要求的 macOS 环境执行：

```sh
sh tool/build_ios.sh
```

脚本依次进行依赖解析、静态分析、测试及无签名编译。无签名 .app 不能直接安装到普通 iPhone；IPA 导出还需要合法有效的证书、描述文件和分发配置。

完整说明：[iOS 构建与验收](docs/IOS_BUILD.md)。当前不承诺存在已验证的 IPA。

## 平台说明

原项目包含 Android、iOS、macOS、Windows、Linux、Web 工程。增强版各平台的编译与运行兼容性仍需分别验收。

| 平台 | 说明 |
| --- | --- |
| Android | 原版受存储权限约束，主要保存至 Download；增强导出实际路径待验证 |
| iOS / iPadOS | 应用文档目录及文件共享配置已保留；需要有效签名，真机文件操作待验收 |
| macOS | 保留桌面工程；仅运行来源可信且通过系统安全检查的构建 |
| Windows | 保留桌面工程；文件保存与配置替换行为待验证 |
| Linux | 保留桌面工程；原版支持 arm64、x86_64 |
| Web | 原版支持现代浏览器；原生文件系统增强模块受限，不能视为与原生端功能一致 |

## 技术架构

```mermaid
flowchart TD
    A[Flutter UI] --> B[原有核心与状态管理]
    A --> C[高级离线导出]
    A --> D[评论工具与阅读器]
    C --> E[TXT / EPUB3 导出器]
    C --> F[排版与封面配置]
    D --> G[本地评论模型与定位]
    G --> H[评论导出与 EPUB 脚注]
    G --> I[应用内段评阅读]
    E --> J[本地文件与设置]
    H --> J
```

## 项目结构

```text
qimao-downloader-enhanced/
├── lib/
│   ├── core/                 # 上游核心模块
│   ├── models/               # 书籍数据模型
│   ├── providers/            # Riverpod 状态管理
│   ├── enhanced/             # 高级 TXT、EPUB3 与封面处理
│   │   └── reviews/          # 评论、定位与导出
│   ├── ui/
│   │   ├── screens/          # 页面及阅读器
│   │   └── widgets/          # 通用界面组件
│   └── main.dart             # 应用入口
├── assets/                   # 图标与字体资源
├── android/ ios/             # 移动端工程
├── macos/ windows/ linux/    # 桌面端工程
├── web/                      # Web 工程
├── test/                     # 测试源码及自有测试夹具
├── tool/                     # 离线工具与构建脚本
├── docs/                     # 开发文档与验收记录
│   └── CHANGELOG.md          # 独立开发日志
├── pubspec.yaml              # 依赖与版本配置
├── LICENSE.md
└── README.md
```

## 开发状态与后续规划

- 完成 Flutter 静态分析、单元测试与各平台构建。
- 使用合法测试样本验证 TXT / EPUB3 输出、EPUBCheck 及 Apple Books 兼容性。
- 完成阅读器和评论界面的真机交互验收。
- 完善下载管理、故障恢复、本地书库与阅读进度。
- 仅在数据来源及授权明确的情况下评估在线评论功能。

已有开发记录显示历史环境缺少 Flutter 工具，相关测试未能执行；Python 结构检查器的部分测试通过不能替代 Flutter 或 EPUBCheck 验收。原核心源码保留也不意味着在线功能已验证。

## 项目文档

| 文档 | 内容 |
| --- | --- |
| [CHANGELOG](docs/CHANGELOG.md) | 开发历史与修改记录 |
| [ENHANCED_README](ENHANCED_README.md) | 原始增强版开发交付 |
| [EPUB3](README_epub3.md) | EPUB3 导出模块说明 |
| [REVIEW_USAGE](docs/REVIEW_USAGE.md) | 评论导入、管理与导出 |
| [IN_APP_READER](docs/IN_APP_READER.md) | 应用内阅读器 |
| [IOS_BUILD](docs/IOS_BUILD.md) | iOS 构建与验收 |
| [AUDIT](docs/AUDIT.md) | 基线、来源与安全审计 |

## 原项目与许可证

- 原作者：shing-yu / 星缘工作室（StarEdge Studio）。
- 上游项目：[swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter)。
- 增强开发记录及日期：[CHANGELOG.md](docs/CHANGELOG.md)。

本作品依据 SSLA v1.0 或后续版本授权。

**本作品包含受 SSLA 约束的组件，禁止商业使用。** SSLA 不是符合 OSI 定义的开源许可证。复制、修改和分发必须遵守相同方式共享、版权署名及完整许可证保留等条款。详情见 [LICENSE.md](LICENSE.md)。

## 免责声明

本项目仅供个人非商业学习研究使用。书籍及评论的著作权归相应权利人所有；仅处理有权访问和使用的内容，不得绕过付费、版权或访问限制。保留原 README 关于下载后 24 小时内删除小说文件的使用说明。

软件按原样提供，不保证在线服务可用性或输出兼容性；责任限制以许可证完整条款为准。

---

<div align="center">

**Qimao Downloader Enhanced**

Flutter · EPUB3 · Reading · Local-first

</div>
