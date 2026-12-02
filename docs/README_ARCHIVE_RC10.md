<div align="center">

<img src="assets/logo.png" width="108" alt="灵猫小说下载器图标" />

# 灵猫小说下载器 · 增强版

**Qimao Downloader Enhanced**

以 EPUB 为核心的小说下载与电子书制作工具

让封面、扉页、正文、目录、书评与段评成为一本完整的电子书。

[![Release](https://img.shields.io/badge/Release-v3.0.0--rc.5-527c78?style=flat-square)](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.5)
[![CI](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ci.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)](https://flutter.dev/)
[![EPUB](https://img.shields.io/badge/EPUB-3-527c78?style=flat-square)](https://www.w3.org/publishing/epub3/)
[![License](https://img.shields.io/badge/License-SSLA%201.0-lightgrey?style=flat-square)](LICENSE.md)

**[下载 IPA](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/qimao-ios-unsigned.ipa) · [全部发行版本](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) · [使用教程](#快速上手) · [功能说明](#核心功能) · [开发文档](#开发文档)**

</div>

---

> [!IMPORTANT]
> 已存在的预发行版包括 **v3.0.0-rc.7**；RC8 源码候选以实际 CI 与 Release 为准。IPA 未签名，需要使用合法签名方式安装。书评、段评及图片的 EPUB 打包能力已经实现，但真实在线评论和正文插图的授权来源尚未接通。请仅下载、转换和保存有权使用的内容。

## 目录

- [项目介绍](#项目介绍)
- [下载与安装](#下载与安装)
- [快速上手](#快速上手)
- [核心功能](#核心功能)
- [书籍设置详解](#书籍设置详解)
- [任务管理与文件保存](#任务管理与文件保存)
- [常见问题](#常见问题)
- [技术架构与项目结构](#技术架构与项目结构)
- [开发、验收与发行](#开发验收与发行)
- [开发文档](#开发文档)
- [许可与致谢](#许可与致谢)

## 项目介绍

灵猫小说下载器增强版基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 开发，保留上游署名及许可。项目以 **EPUB First** 为核心设计原则：相比复杂的本地书架，更优先做好下载后的电子书本身。

无论是保存整本小说、导出指定章节，还是调整封面、扉页、段落样式与评论标记，都尽量通过统一的 EPUB3 导出流程完成。用户可以一次配置默认设置，后续重复使用，也可针对单本书临时调整。

### 应用导航

| 页面 | 主要用途 |
| :--- | :--- |
| 发现 | 搜索书名或 ID、查看书籍详情、批量导入、下载 EPUB / TXT |
| 工作台 | 任务管理、下载历史、高级离线导出、独立评论工具、我的书库 |
| 书籍设置 | 扉页与书籍资料、本书默认资料、正文排版、内容收录、段评气泡 |
| 设置 | 应用外观、主题、使用指南、关于与项目链接 |

## 下载与安装

### iPhone / iPad

| 文件 | 用途 |
| :--- | :--- |
| [qimao-ios-unsigned.ipa](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/qimao-ios-unsigned.ipa) | iOS 未签名安装包 |
| [SHA256SUMS](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/SHA256SUMS) | 安装包完整性校验 |
| [manifest.json](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/manifest.json) | 构建来源、实际版本、大小与摘要 |
| [发行说明](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.5) | 本版更新及限制 |

1. 在 Release 页面下载 IPA，保存到「文件」App。
2. 使用自己有权使用的证书或受支持的个人签名工具安装。
3. 打开灵猫小说下载器，进入「书籍设置」配置默认导出选项。
4. 首次下载后，通过「文件」App 找到生成的 EPUB，并用兼容的阅读器打开。

发行标签与 App 内部版本号是不同概念。rc.5 对应的安装包内部版本仍以构建清单为准（当前源码的 pubspec 为 `1.1.0+202602050`）。不要仅凭应用内版本号判断是否为旧安装包。

### 其他平台

Flutter 工程保留 Android、macOS、Windows、Linux 与 Web 构建基础。rc.5 实际验收并发布的是 iOS 未签名候选包，**不代表其他平台已经完成本版构建和实机测试**。其他平台可依据源码和构建工作流自行验证。Web 的本地文件、持久化及批量下载功能受限。

## 快速上手

### 1. 设置一次，长期使用

在「书籍设置」中选择扉页模板、正文排版、内容收录和段评气泡。点击保存默认设置，后续下载会读取该配置。

### 2. 搜索并下载

在「发现」页输入书名、书籍 ID 或受支持的书籍链接，进入详情页，选择 EPUB、TXT 或分章 TXT（依平台支持情况），点击「开始下载」。

任务页默认选择整本和已保存配置。开启「自定义本次任务」后，可以按需展开章节范围、本书资料和 EPUB 设置。本次调整不覆盖全局默认设置。章节范围仅控制导出内容，不能保证减少原来源的网络传输量。

### 3. 查看电子书

下载完成后进入「工作台 → 任务管理」，查看进度、结果和文件位置。点击存在的文件打开，或者另存一个副本。

在 iOS 上也可以通过「文件 → 我的 iPhone / iPad → 灵猫小说下载器 → 下载书籍」找到电子书，分享至 Apple Books 等兼容阅读器。

## 核心功能

### RC8 评论与后台传输（main 开发候选）

- 任务管理分别展示正文核验、书评目标、气泡核验、段评采集、实际写入与请求预算；设置支持本地诊断日志、评论缓存和正文快照清理。
- 新版生成的 EPUB 可通过历史菜单补评，另存副本；旧版无原文快照的文件不自动匹配。iOS HTTPS 正文采用系统后台传输，评论和 EPUB 处理受系统限制。
- [RC8 验收清单](docs/RC8_ACCEPTANCE.md) · [诊断日志](docs/RC8_REVIEW_DIAGNOSTICS.md) · [采集检查点](docs/RC8_COLLECTION_CHECKPOINTS.md) · [补评](docs/RC8_SUPPLEMENT.md) · [后台传输](docs/RC8_IOS_BACKGROUND.md)。待 CI、候选包及真机验收，不保证来源提供完整评论。

### RC7 真机反馈改进（历史开发记录）

- 设置中一次授权，选中书籍后自动载入评分及首批书评；关闭授权停止新增评论请求。
- 下载时段评自动匹配原文章节；默认允许部分收录，评论异常不会让完整正文丢失。
- 原书无分卷时默认生成「正文」目录组，也可按自定义章数或非空白字符数分卷，已有真实卷名优先。
- [RC7 实现与验收边界](docs/RC7_PLAN.md)。长篇全量段评及真机行为尚未验收，当前版本仍受保守请求预算限制。


RC6 候选评价中心支持评分、评价人数、评价评论数与来源提供的好中差评统计，手动资料及最近自动任务结果分开浏览，支持书评/段评筛选、昵称与正文搜索、点赞排序和全文查看。缺少真实来源值时显示未知；未确认时区的发布时间不作精确时间排序。此段为尚未发行的 main 功能，不代表 rc.5 IPA 已包含。

### RC6 自动评论收录与评价中心（main 候选，待发行验收）

单本与批量 EPUB 下载任务可选择自动获取评分、评价人数、书评与段评。基于已取得的章节正文核对来源气泡标识，按照现有收录设置处理分页；重复或不匹配的段落不会猜测位置。请求达到预算或发生失败时，按本次部分导出许可处理，并显示收录进度及警告。成功结果提供十分钟会话缓存。默认每本最多 100 次请求、3 分钟预算，不保证全书全部评论。需要具备来源访问授权；新增自动流程尚未实机联网验收。详见 [RC6 自动收录说明](docs/RC6_AUTOMATIC_REVIEWS.md)。


### 书评、段评与评价统计（main 开发中）

在书籍详情打开「书评、段评与评分」，可尝试用户提供的首批公开评价请求，或导入有权使用的 JSON 响应。评分、评价人数、评价评论数分别展示并写入 EPUB 书籍信息页；已取得的书评与准确定位的段评可按现有内容收录设置导出。

已增加直接读取真实书评和段评的 Python 脚本，并验证书评分页、段评续页和原文哈希定位。书籍详情支持首屏评分统计及下一页书评；脚本导出的段落映射与评论可导入后写入 EPUB。当前按指定页数采集，数据仅保存于当前会话，下载时收录评论需要允许部分导出。脚本命令及实测范围见 [评价资料接入与导入格式](docs/QIMAO_REVIEW_INTEGRATION.md)。这些改动尚未包含在已发布的 rc.5 IPA 中。

### EPUB 电子书制作

典型电子书阅读顺序如下（可选页面依配置和实际数据生成）：

```text
前置扉页
    ↓
正式封面
    ↓
书籍信息与简介
    ↓
独立书评（存在有效书评且开启时）
    ↓
正文 · 卷 / 章目录
    ├── 正文插图
    ├── 段评标记
    └── 段评脚注及评论图片
```

前置扉页采用 600 × 1300 的独立固定版式，正文仍然使用可重排布局。图片资源在可用时内嵌，段评与正文建立双向跳转；目录可以按卷组织或直接显示章节。缺失的书籍信息、评论和图片不会用虚构内容补齐。

> [!NOTE]
> 阅读器可能覆盖正文的字号与行高，也可能选择从封面或上次阅读位置打开。混合固定版式需要阅读器支持；不同屏幕比例可能产生留白，不能保证每款阅读器都完全铺满屏幕或正确弹出脚注。

### 批量导入

首页搜索框下方提供「批量导入」，适合整理多本小说。

- 支持数字 ID，以及既有的 `www.qimao.com/shuku/ID/` 和 `app-share.wtzw.com/article-detail/ID/` 书籍链接格式。
- 可使用换行、空格、逗号、分号分隔；自动去重并提示无效项目。
- 每批最多 30 本。解析后确认内容使用权，选择 EPUB 或 TXT，依次下载。
- EPUB 沿用默认设置及各书独立资料；评论来源不可用时需要明确同意部分导出。
- 显示每本书的任务结果，可以在当前书完成后停止后续任务。

批量任务当前仅支持原生端的本次页面会话，不提供系统后台运行、跨重启队列恢复或断点续传。

### 辅助工具

工作台保留高级离线导出、独立评论工具与本地书库。它们适合整理已有的、合法取得的正文与评论数据，而不是正常下载的必经步骤。可按现有工具支持的格式导入正文/评论 JSON，进行离线 EPUB 导出、收藏、阅读进度管理及本地备份。

## 书籍设置详解

### 扉页与书籍资料

| 模块 | 可调整内容 |
| :--- | :--- |
| 基础模板 | 参考图风格、简洁、极简；扉页独立开关 |
| 展示区域 | 平台名、扉页封面、书名作者、三栏资料、导语、署名、底部两行 |
| 书籍资料 | 类型或多选标签、上架日期、字数与连载状态；未知字段显示未知 |
| 自定义文案 | 平台名称、导语、署名、底部第一行及第二行 |
| 文字与布局 | 小 / 标准 / 大字号；独立字号、加粗、位置及间距 |
| 分隔线 | 上下分别设置，随模板 / 隐藏 / 实线 / 虚线 / 点线 |
| 分隔线细节 | 颜色、1–3px 粗细、40%–100% 长度 |
| 底部文字 | 左对齐、居中、右对齐及加粗 |
| 预览 | 实时预览、全屏查看、恢复默认布局 |
| 目录 | 是否显示扉页入口；不影响原有正式封面开关 |

**自动替换变量**

| 变量 | 用途 | 示例 |
| :--- | :--- | :--- |
| `{title}` | 当前小说书名 | 正在阅读：{title} |
| `{author}` | 当前小说作者 | 作者：{author} |

默认文案采用个人电子书导出说明，不冒称平台官方发行或作者亲自留言。为维持单页布局，超长文字可能缩短显示，完整书名和已有资料仍保留在书籍信息中。

### 本书默认资料

先在发现页选定小说，再进入「书籍设置 → 本书默认资料」，即可保存这本书的类型、上架日期及状态。留空恢复来源提供的信息；缺失值显示未知。

在扉页设置中还可为当前书选择来源标签，或者新增自定义标签（最多 8 个、每个最多 16 字）。保存默认设置时按书籍 ID 单独存储，不影响其他小说。单次任务也可临时调整。

### 正文排版

使用同一段示例文字实时比较字体大小、行距、段落间距、缩进与页边距。

| 预设 | 字号 | 行高 | 段距 | 页边距 |
| :--- | ---: | ---: | ---: | ---: |
| 样本风格（默认） | 16px | 1.8 | 0.6em | 5% |
| 紧凑 | 15px | 1.5 | 0.25em | 3% |
| 宽松 | 18px | 2.0 | 0.8em | 7% |
| 自定义 | 自选 | 自选 | 自选 | 自选 |

正文与扉页独立设置。扉页字号调整不改变正文章节的 CSS。实际阅读器的字体与排版效果可能和 App 预览略有差别。

### 内容收录

| 项目 | 默认状态 / 说明 |
| :--- | :--- |
| 正式封面 | 开启，可独立关闭 |
| 正文插图 | 开启，仅收录实际取得且有权使用的图片 |
| 书评 | 开启，默认最多 20 条，可设 1–100 条 |
| 段评 | 开启，默认每段最多 3 条，可设 1–20 条 |
| 评论图片 | 开启，取决于可用数据 |
| 评论排序 | 热度（默认）、最新、原始顺序 |
| 保留卷目录分组 | 默认开启，关闭仅将导航目录扁平化 |

评论的收录数量是上限，并非保证能够取得相应数量。**当前版本的在线评论及插图来源尚未接通**。如果需要纯正文电子书，可以关闭书评、段评；也可在任务页明确同意部分导出。正文缺失或章节空白不能视为完整下载成功。

卷目录示例：

```text
开启                         关闭
├─ 第一卷                    ├─ 第一章
│  ├─ 第一章                 ├─ 第二章
│  └─ 第二章                 ├─ 第三章
└─ 第二卷                    └─ 第四章
   ├─ 第三章
   └─ 第四章
```

该开关只影响 EPUB3 导航层级，不删除正文、原有卷信息或更改章节顺序。当前生成器不输出旧版 NCX。

### 段评气泡

提供六种标记样式：气泡内数字、右上角数字、右下角数字、纯数字、文字标记、自定义 PNG。支持颜色、大小及图形预览。

自定义 PNG 最大 256 KiB，宽高均不得超过 512 像素。仅在有效段评数据存在时生成对应标记；无法可靠定位的评论不会强行关联到错误段落。

## 任务管理与文件保存

进入「工作台 → 任务管理」，可以查看当前下载状态、进度、历史记录与文件大小，并按书名、作者或 ID 搜索。支持筛选文件存在/缺失、单选和多选。

| 操作 | 实际行为 |
| :--- | :--- |
| 打开文件 | 打开已存在且通过必要检查的 EPUB / TXT |
| 另存 / 再次导出 | 保存已有文件副本，不重新排版或下载 |
| 仅删除记录 | 保留实际电子书 |
| 仅删除文件 | 保留任务历史 |
| 同时删除 | 先删除经过校验的文件，再删除记录；文件删除失败则保留记录 |

删除文件需要相应的身份校验（文件大小、修改时间等）。旧记录缺少校验信息时，禁止自动删除对应文件。分章 TXT 目录不会被递归清除。

### iOS 文件目录

```text
文件 App
└── 我的 iPhone / iPad
    └── 灵猫小说下载器
        └── 下载书籍
            ├── EPUB
            │   ├── 小说名称.epub
            │   └── 小说名称 (1).epub
            └── TXT
                └── 小说名称.txt
```

首次下载时创建相应目录。重复文件名自动编号；原有文件不自动迁移。私有设置、书籍资料与任务历史保存在应用支持目录，不通过上述下载目录共享。建议在卸载 App 前把重要电子书另存到其他位置。

## 常见问题

<details>
<summary><b>为什么安装后显示的版本号与 Release 不一样？</b></summary>

GitHub 发行标签与 Flutter 内部版本字段独立。请检查 Release 中的 manifest.json 和 SHA256SUMS，确认下载的 IPA 对应正确提交。当前包尚未统一修改内部版本号。

</details>

<details>
<summary><b>为什么下载的 EPUB 没有书评、段评或图片？</b></summary>

导出引擎支持这些资源，但在线授权来源尚未接通。开启选项不意味着一定能获得数据。关闭不需要的收录项，或明确同意部分导出；可使用有权使用的离线评论数据进行独立导出。

</details>

<details>
<summary><b>为什么扉页没有完全铺满屏幕，或者打开后先显示封面？</b></summary>

600 × 1300 固定扉页和可重排正文混合使用。阅读器的固定版式支持、屏幕比例以及阅读进度会影响效果。可在扉页文字与布局中调整字号、区域偏移和间距；不要期待所有阅读器强制采用相同页序或缩放比例。

</details>

<details>
<summary><b>为什么在文件 App 里找不到下载书籍文件夹？</b></summary>

新路径会在首次下载时创建。确认使用 rc.5 或后续含此功能的版本，并检查「工作台 → 任务管理」中的实际记录。之前的下载文件不会自动迁移；设备上的文件共享显示仍需真机验收。

</details>

<details>
<summary><b>为什么文件存在却不能通过任务历史删除？</b></summary>

旧记录可能缺少必要的文件身份校验，或者文件已被修改、移动。为避免误删其他文件，App 会拒绝自动删除；请先确认真实文件位置，再使用系统文件管理器处理。

</details>

<details>
<summary><b>是否支持后台下载、断点续传和跨设备同步？</b></summary>

RC8 main 候选增加 iOS 系统后台 HTTPS 正文传输，以及评论检查点复用和补评任务。系统挂起时正文传输可继续，后续解压、评论与 EPUB 生成可能需返回前台；强制退出或系统终止进程后的整个任务恢复不保证。批量队列与跨设备同步仍未完成。详见 RC8 验收清单。

</details>

## 技术架构与项目结构

采用 Flutter / Dart 构建应用界面，Riverpod 管理状态，Dio 提供已有网络层，XML 与 Archive 用于 EPUB 生成和封装，SQLite 用于辅助本地书库。

```mermaid
flowchart TD
    A[发现 / 批量导入] --> B[下载任务]
    S[书籍设置 / 本书资料] --> B
    B --> C[现有正文获取层]
    C --> D[统一 EPUB3 导出]
    R[合法提供的评论与图片] --> D
    D --> E[文件保存与任务历史]
    E --> F[系统文件 App / EPUB 阅读器]
```

| 路径 | 职责 |
| :--- | :--- |
| `lib/core/book_downloader.dart` | 正常下载流程与文件输出 |
| `lib/models/` | 书籍、章节等数据模型 |
| `lib/providers/book_provider.dart` | 下载状态、进度、历史、来源注入 |
| `lib/enhanced/download/` | 下载配置、批量输入、章节范围、路径、历史与本书资料 |
| `lib/enhanced/epub3_exporter.dart` | EPUB3 文档、资源清单、阅读顺序、目录 |
| `lib/enhanced/epub_title_page.dart` | 扉页模板、文字与布局参数 |
| `lib/enhanced/epub_configuration.dart` | 正文排版配置 |
| `lib/enhanced/epub_zip.dart` | EPUB ZIP 封装 |
| `lib/enhanced/reviews/` | 评论结构、定位、筛选、脚注与图片 |
| `lib/enhanced/library/` | 辅助本地书库、阅读状态、备份 |
| `lib/ui/screens/` | 四栏导航、批量导入、任务管理等页面 |
| `lib/ui/widgets/` | 书籍详情、下载与书籍设置交互 |
| `test/` | 功能、界面和磁盘存储回归测试 |
| `tool/` | 原创 EPUB 样本、独立检查器、IPA 包装 |
| `.github/workflows/` | CI 与候选构建、预发行门禁 |
| `docs/` | 开发计划、历史日志、验收及审计 |

## 开发、验收与发行

### 本地开发

推荐使用与 CI 一致的 Flutter 3.38.3 / Dart 3.10.1。保留提交的依赖锁文件，不随意升级依赖。

```bash
git clone https://github.com/Darkspace-As/qimao-downloader-enhanced.git
cd qimao-downloader-enhanced
flutter pub get --enforce-lockfile
flutter analyze
flutter test
python3 tool/test_check_epub.py
```

生成原创测试电子书并执行规范检查（需要 Python 3、Java、curl 与 unzip）：

```bash
dart run tool/export_download_sample.dart build/epub-samples
sh tool/validate_epub_samples.sh build/epub-samples
```

在具备 Xcode 和 CocoaPods 的 macOS 环境中构建无签名 iOS 候选：

```bash
flutter build ios --release --no-codesign
sh tool/package_ios_candidate.sh
```

安装包、构建清单及校验文件输出至 `dist/ios-candidate/`。更多平台构建要求见对应工作流及 [iOS 构建说明](docs/IOS_BUILD.md)。

### 已验证发行基线

| 检查项 | rc.5 验收结果 |
| :--- | :--- |
| 依赖锁文件 | 通过 |
| Flutter 静态分析 | 0 个问题 |
| Flutter 功能与界面测试 | 通过 |
| Python 检查器测试 | 3 项通过 |
| 六本实际原创 EPUB | 全部生成并通过结构检查 |
| 官方 EPUBCheck 5.4.0 | 0 错误、0 警告 |
| iOS 编译与 IPA 封装 | 通过 |
| 自动预发行及上传附件 | 成功 |

证据：[CI #465](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46649472641) · [Build #148](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46649472500) · [Release rc.5](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.5)

以上对应发行源码 `bf57a55`，不将它视为未来 main 提交的测试结果。规范检查通过也不等同于真机兼容性或在线评论来源验收通过。

### 主分支开发约定

自 2026-12-01 起，最新 rc.5 源码经 [PR #1](https://github.com/Darkspace-As/qimao-downloader-enhanced/pull/1) 合并至 **main**。以后直接在 main 维护，保留原有开发历史、早期快照和网页产物分支，不再为每个版本新建开发分支。

普通 main 提交自动触发 Flutter CI、EPUBCheck 和 iOS 候选构建，不重复发行旧版本。

需要发行新候选时，在 GitHub 中操作：

1. 打开 [Actions → Build candidate apps](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/build.yml)，点击 Run workflow。
2. 选择 main，平台选择 ios，填写未使用的 `prerelease_tag`，例如 `v3.0.0-rc.6`。
3. 工作流依次执行依赖检查、静态分析、测试、EPUBCheck、iOS 编译和 IPA 校验。
4. 全部通过且源码仍对应当前 main 时，自动创建 Pre-release，附带 IPA、SHA256SUMS 和 manifest.json。

拒绝覆盖已存在的 Release 或 Tag，拒绝发布过时源码。留空版本标签则只构建，不发布。最新工作流以仓库源码为准。

### 后续验收重点

| 范围 | 当前安排 |
| :--- | :--- |
| EPUB 下载、扉页与排版 | 持续依据真机反馈改善 |
| 批量导入与文件管理 | rc.5 已提交并通过自动化验收，仍待新版真机检查 |
| 真实在线评论、段评和插图 | 待落实合法授权的数据来源 |
| 系统后台下载、断点续传 | 后续独立规划 |
| 正式稳定发行 | 待真实数据、兼容性与完整许可审核 |

## 开发文档

开发计划和历史记录独立保留，README 只介绍当前使用方式及维护规则。

| 文档 | 内容 |
| :--- | :--- |
| [评价资料接入](docs/QIMAO_REVIEW_INTEGRATION.md) | 响应格式、书评段评导入、评价字段及线上验收边界 |
| [核心规范](docs/EPUB_FIRST.md) | EPUB First 的范围与实施原则 |
| [开发日志](docs/CHANGELOG.md) | 各阶段的改动与历史验收 |
| [路线图](docs/ROADMAP.md) | 阶段规划 |
| [RC5 开发计划](docs/RC5_PLAN.md) | 扉页细节、批量导入和任务管理 |
| [扉页布局计划](docs/TITLE_PAGE_LAYOUT_PLAN.md) | 字号、区域位置与实时预览 |
| [项目结构审计](docs/PROJECT_STRUCTURE_AUDIT.md) | 代码职责及审计边界 |
| [验收清单](docs/RELEASE_CHECKLIST.md) | 发行条件及历史证据 |
| [CI 构建说明](docs/CI_BUILD.md) | 自动化质量检查 |
| [iOS 构建说明](docs/IOS_BUILD.md) | iOS 候选包生成 |

## 许可与致谢

本项目基于 [shing-yu/swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 增强开发，感谢原作者与相关 Flutter、EPUB 工具项目的贡献。

保留原项目的 [SSLA 1.0 许可及署名](LICENSE.md)，遵守非商业使用等限制。项目并非七猫小说官方客户端，不代表平台提供版权授权、官方出版或发行服务。请仅处理自己有合法使用权的正文、封面、评论及图片。

---

<div align="center">

**EPUB First — 让下载的每一本书，更完整、更清晰、更易阅读。**

[返回顶部](#灵猫小说下载器--增强版) · [问题反馈](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues) · [历史版本](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases)

</div>
