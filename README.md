<div align="center">

<img src="assets/logo.png" width="112" alt="猫番图标" />

# 猫番 · 小说下载器

**MaoFan**

以 EPUB3 为核心的小说下载、电子书制作与本地评论整理工具。

[![预发行](https://img.shields.io/badge/预发行-v3.0.0--rc.15-408C80?style=flat-square)](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.15)
[![开发版本](https://img.shields.io/badge/开发中-RC15-8496A8?style=flat-square)](#开发路线)
[![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)](https://flutter.dev/)
[![EPUB](https://img.shields.io/badge/EPUB-3-408C80?style=flat-square)](#电子书制作)
[![许可](https://img.shields.io/badge/License-SSLA%201.0-lightgrey?style=flat-square)](LICENSE.md)

**[下载 IPA](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.15/qimao-ios-unsigned.ipa) · [全部版本](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) · [快速上手](#快速上手) · [问题反馈](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues) · [开发文档](#开发文档)**

</div>

---

## 项目简介

猫番（原灵猫小说下载器）基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 开发，遵循 **EPUB First** 的设计原则：优先做好导出电子书本身，而非将阅读限制在特定应用中。

支持书籍搜索、章节选择、批量任务、TXT / EPUB 导出、自定义扉页与排版、评论收录及本地文件管理。可将有权使用的正文与评论整理为带目录、书籍信息和段评脚注的电子书，并交给兼容的阅读器阅读。

> [!IMPORTANT]
> RC15 已预发行；RC16/RC17 为未构建的开发源码。可下载版本与对应 IPA 以 [Releases](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) 为准。当前可下载 RC15，后续源码不等同于已发行包。评论数据受来源实际返回内容、访问授权和采集预算限制，不能保证完整收录。请仅处理自己有合法使用权的内容。

## 下载与安装

### iPhone / iPad

| 文件 | 说明 |
| --- | --- |
| [qimao-ios-unsigned.ipa](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.15/qimao-ios-unsigned.ipa) | RC15 未签名 iOS 安装包 |
| [SHA256SUMS](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.15/SHA256SUMS) | 文件完整性校验 |
| [manifest.json](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.15/manifest.json) | 构建版本、源码与摘要 |
| [Release 发行说明](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.15) | 更新内容及使用限制 |

1. 下载 IPA 并保存到「文件」App。
2. 使用自己有权使用的证书或受支持的签名工具安装。
3. 打开应用，在「书籍设置」配置默认导出选项。
4. 下载完成后，使用支持 EPUB3 的阅读器打开电子书。

应用内部版本字段目前为 `3.0.0+202612027`（RC15 候选），GitHub 预发行标签与内部版本号并不等同，请以发行清单核对实际包。

### 平台支持

| 平台 | 当前说明 |
| --- | --- |
| iOS / iPadOS | 主要维护与真机反馈平台，已有 RC10 IPA |
| Android | 保留 Flutter 工程与独立构建工作流；本轮未验证发行包 |
| macOS / Windows / Linux | 保留桌面构建基础，未完成本轮实机验收 |
| Web | 保留 Web 构建基础；本地文件、缓存及批量任务受浏览器限制 |

## 核心功能

| 模块 | 功能 |
| --- | --- |
| 书籍发现 | 按书名、ID 或支持的书籍链接搜索，查看资料与评价 |
| 下载任务 | 整本或指定章节导出，EPUB / TXT / 分章 TXT（视平台而定） |
| 批量导入 | 输入多本书籍 ID 或链接，解析、去重、依次处理 |
| 电子书制作 | 封面、固定版式扉页、简介、卷章目录、正文排版 |
| 评论收录 | 评分及评价统计、书评、段评、点赞数、段评气泡与脚注 |
| 评论补充 | 利用有效原文快照补评，生成新副本，不覆盖旧 EPUB |
| 本地管理 | 下载历史、搜索、文件校验、另存及删除 |
| 后台传输 | iOS HTTPS 正文文件由系统后台 URLSession 调度 |
| 工具与诊断 | TXT 日志导出、评论缓存与原文快照清理 |
| 外观设置 | 系统 / 浅色 / 深色模式及主题配色 |

### 应用导航（RC13 开发版）

| 七猫 | 番茄 | 书籍设置 | 设置 |
| --- | --- | --- | --- |
| 搜索与详情 | 实时在线搜索（待验证） | 扉页与资料 | 主题显示 |
| 批量导入 | 在线详情与目录（待验证） | 正文排版 | 任务管理 / 高级离线导出 |
| 下载与评价 | 自有服务正文 / 书评 | 内容收录 | 独立评论工具 / 评论临时处理区 / 我的书库 |
|  | 需自有可用下载服务 | 段评气泡 | 底部独立组：使用指南 / 工具与诊断 / 关于猫番 |

## 快速上手

### 01 · 配置默认设置

进入「书籍设置」，根据自己的阅读习惯调整扉页、正文排版、内容收录和段评标记，并保存默认配置。可以为单次任务临时调整选项，也可以为特定书籍保存独立资料。

### 02 · 搜索并下载

在「发现」中选定书籍，选择输出格式与章节范围。若需要在线评论，在「设置 → 工具与诊断」中确认相应访问授权，再启用书评和段评收录。评论不完整时可以选择保留完整正文并部分收录。

### 03 · 查看任务与导出结果

进入「设置 → 任务管理」，查看正文核验、书评采集、气泡核验、段评数量、实际 EPUB 写入、请求次数和异常统计。完成后打开文件或另存副本。

### 04 · 继续补充评论

对具有有效原始章节快照的 EPUB，可从下载历史选择「补充评论 / 继续采集」。程序复用有效评论缓存，并生成新文件。旧版无快照、已修改或超出限制的文件不支持直接自动补评。

## 电子书制作

生成的 EPUB3 根据实际资源和选项组织以下内容：

```text
电子书
├── 前置扉页（可选）
├── 正式封面
├── 书籍信息与简介
├── 独立书评
└── 正文
    ├── 卷 / 章目录
    ├── 正文及可用插图
    └── 段评气泡 → 脚注 → 返回正文
```

### 排版与内容设置

| 设置 | 说明 |
| --- | --- |
| 扉页 | 参考图、简洁、极简模板；600 × 1300 固定版式，可调整文字与分隔线 |
| 本书资料 | 书名作者、类型、标签、上架日期、字数与连载状态 |
| 正文 | 字号、行高、段距、缩进与页边距；预设及自定义 |
| 目录 | 保留原卷、正文目录组，或按章数 / 字数自动分卷 |
| 书评 | 默认最多 20 条，可设置 1–100 条 |
| 段评 | 默认每段最多 3 条，可设置 1–20 条 |
| 段评标记 | 气泡数字、角标、纯数字、文字、自定义 PNG 等 |
| 图片 | 封面、正文插图、评论图片仅在实际取得合法资源时内嵌 |

RC10 的评论排版取消可见评论编号，昵称与点赞同行展示，保留内部锚点及双向跳转。不同阅读器对固定版式、脚注弹窗与 CSS 的支持可能不同，实际效果以阅读器为准。

## 评论系统与当前限制

评论统计、采集数量和实际写入数量是三个不同的指标。

- **书评**：普通评价结束后，按来源的折叠提示继续读取折叠评价及其游标。已验证书籍 `13177839` 可从 5 条取得第 6 条文字书评；其 1322 条评价记录中有 1316 条无文字评分，不能当作书评正文。设置 20 条仍是收录上限，详见[真实来源核对](docs/QIMAO_FOLDED_REVIEWS.md)。
- **段评**：核对章节及原文段落标识，仅将可可靠定位的评论关联到正文。无法唯一匹配的段落保持未匹配。
- **预算**：默认每次采集最多 100 次网络请求、3 分钟，并保留访问间隔与授权检查；遇来源拒绝停止请求。RC15 采用先核验章节、再按章节轮流获取段评的调度；有效缓存页不占新增请求预算，实际来源覆盖率仍需真机验证。
- **缓存与补评**：RC15 按章节版本隔离缓存（评论临时检查点最长24小时），支持指定章节补评并另存全书、跨轮保留已核验的文字评论、历史来源观察和快照管理。原文件不覆盖。
- **导入**：可导入有权使用的评论资料。RC11 新增多页书评 JSON 合并与追加，不能视为自动书评分页已解决。

详见 [评论使用说明](docs/REVIEW_USAGE.md)、[评价资料接入](docs/QIMAO_REVIEW_INTEGRATION.md) 和 [RC10 / RC11 开发记录](docs/RC10_PLAN.md)。

### 最近一次真机反馈（RC10）

以下是单本小说的实际任务结果，不是所有书籍的性能指标。

| 指标 | 结果 |
| --- | ---: |
| 正文核验 | 212 / 212 章 |
| 书评收录 | 5 / 20 条 |
| 段评气泡核验 | 13 / 212 章 |
| EPUB 实际写入段评 | 136 条 |
| 解析异常 | 0 |
| 未匹配段落 | 13 |
| 网络请求 | 100 / 100 |

书评续页、段评覆盖率与长期续采是下一阶段重点，不将部分收录描述为全量完成。

## 任务管理与后台下载

### 文件保存

```text
文件 App
└── 我的 iPhone / iPad
    └── 灵猫小说下载器（沿用原存储目录）
        └── 下载书籍
            ├── EPUB/
            └── TXT/
```

首次下载时创建目录；重复名称自动编号。任务历史支持按书名、作者或 ID 查找、文件存在状态筛选、打开、另存和删除。文件身份不明确时不会自动删除。卸载应用前请另存重要电子书。

### iOS 后台能力

HTTPS 正文文件可以通过系统后台 URLSession 在切换其他 App 或挂起期间继续传输。后续解压、评论请求和 EPUB 生成仍受 iOS 执行时间限制，可能需要返回前台。强制退出、系统终止进程后的整任务恢复及完整后台批量队列尚未实现。

[后台传输说明](docs/RC8_IOS_BACKGROUND.md) · [真机验收清单](docs/RC8_ACCEPTANCE.md)

### 诊断与维护

进入「设置 → 工具与诊断」：

| 工具 | 用途 |
| --- | --- |
| 诊断日志 | 查看、复制及导出最近 400 条本地事件 |
| 清除评论采集缓存 | 清理已保存的评论页与进度 |
| 清除 EPUB 补评快照 | 清理原文章节快照，不删除电子书 |
| 评论访问授权 | 管理在线评论访问与自动加载 |

任务失败或部分完成时，也可以直接导出 TXT 日志。日志采用 UTF-8 JSONL 文本，记录结构、计数及异常类别，不自动上传。分享日志前请自行检查其中的书籍 ID 与任务信息。

## 常见问题

<details>
<summary>为什么书评设置为 20 条却只有 5 条？</summary>

当前已验证的来源可能只提供首批书评，没有可验证的续页信息。程序保留有效评论并提示部分收录，不猜测分页机制。RC11 的多页导入是补充途径，不是自动翻页修复。

</details>

<details>
<summary>为什么段评没有覆盖全书？</summary>

段评需要章节气泡核验、准确段落定位和独立评论请求。任务受请求及时间预算、来源可用性限制，可在保留有效快照和缓存时继续补评。RC15 支持范围建议、全书增量补评及历史观察；不保证全量收录。

</details>

<details>
<summary>为什么 EPUB 中的气泡或扉页显示与预览不同？</summary>

不同阅读器对脚注弹窗、固定版式和样式表的实现不同。有效段评包含实际脚注及链接，但不保证所有阅读器采用相同展示形式。

</details>

<details>
<summary>如何反馈下载失败或评论不完整？</summary>

请提供安装包版本、设备与系统版本、书籍 ID、任务截图和脱敏 TXT 诊断日志。可以通过 [Issues](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues) 提交问题；不要公开账号凭据或无权分享的内容。

</details>

## 技术架构

```mermaid
flowchart TD
    A[发现与批量导入] --> B[正文下载与核验]
    S[书籍设置] --> B
    B --> C[原文快照]
    C --> D[评论采集与段落匹配]
    D <--> E[评论检查点]
    C --> F[EPUB3 导出]
    D --> F
    F --> G[实际写入与链接审计]
    G --> H[文件保存与任务历史]
    H -->|有效快照补评| D
    D --> I[本地诊断日志]
    G --> I
```

Flutter / Dart · Riverpod · Dio · XML / Archive · SQLite · Swift / URLSession

| 目录 | 职责 |
| --- | --- |
| `lib/core/` | 网络与正文下载、iOS 传输桥接 |
| `lib/providers/` | 应用状态、任务管理与评论来源 |
| `lib/enhanced/download/` | 评论采集、缓存、快照、诊断、文件输出 |
| `lib/enhanced/reviews/` | 评论结构、段落定位与脚注导出 |
| `lib/enhanced/epub3_exporter.dart` | EPUB3 内容、清单及目录 |
| `lib/ui/` | 应用界面与配置 |
| `ios/Runner/` | iOS 原生模块 |
| `test/` · `tool/` | 自动化测试、原创样本、检查与打包工具 |
| `docs/` | 开发计划、规范、验收和历史记录 |

## 开发路线

| 阶段 | 状态 |
| --- | --- |
| RC7–RC9 | 已发行历史候选：自动评论、诊断、补评、后台传输及路径热修复 |
| RC10 | 已预发行；两项构建工作流通过；真实评论覆盖仍有限 |
| RC11–RC14 | 已预发行：章节缓存、临时处理区、双来源界面与品牌更新 |
| RC15 | 全书增量补评、历史覆盖、快照治理；前一候选 CI/Build 已通过，最终发行门禁待确认 |
| RC16–RC18 | 智能精准采集、流式大容量、稳定性验收（计划） |
| 后续 | 确认授权书评续页来源、长篇采集调度、可靠段落匹配、长期缓存 |
| 稳定版 | 待自动化回归、实际数据和设备验收 |

RC10 验收证据：[Flutter validation](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46811685891) · [Build candidate apps](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46811685884) · [Release](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.10)。以上仅对应 RC10 源码，不代表后续 main 提交已经通过测试。

### 本地开发

使用与 CI 一致的 Flutter 3.38.3 工具链，保留依赖锁文件。

```bash
git clone https://github.com/Darkspace-As/qimao-downloader-enhanced.git
cd qimao-downloader-enhanced
flutter pub get --enforce-lockfile
flutter analyze
flutter test
```

原创 EPUB 样本与规范检查：

```bash
dart run tool/export_download_sample.dart build/epub-samples
sh tool/validate_epub_samples.sh build/epub-samples
```

iOS 候选构建需要 macOS、Xcode 和 CocoaPods，详见 [iOS 构建说明](docs/IOS_BUILD.md)。普通 main 提交可能触发 CI 和候选构建；仅文档更新或暂缓构建时使用 `[skip ci]`。正式请求预发行前应明确版本标签，所有质量检查通过后才允许发布。

## 开发文档

README 聚焦用户使用与项目现状，详细历史保留在 docs 中。

| 文档 | 内容 |
| --- | --- |
| [文档导航](docs/README.md) | 所有主要文档与历史入口 |
| [开发日志](docs/CHANGELOG.md) | 历史变更记录 |
| [开发路线](docs/ROADMAP.md) | 阶段规划 |
| [RC15 开发与验收](docs/RC15_PARAGRAPH_COVERAGE.md) | 当前增量补评、限制及验收 |
| [RC16–RC18 后续计划](docs/RC16_RC18_PLAN.md) | 智能段评与大容量路线 |
| [RC10 / RC11 开发记录](docs/RC10_PLAN.md) | 历史评论系统改进 |
| [RC9 热修复](docs/RC9_HOTFIX.md) | iOS 路径与日志导出 |
| [RC8 验收](docs/RC8_ACCEPTANCE.md) | 评论、后台与发行门禁 |
| [EPUB First](docs/EPUB_FIRST.md) | 核心设计原则 |
| [CI 与发行](docs/CI_BUILD.md) | 自动化验证 |

## 许可与致谢

本项目基于 [shing-yu/swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter)，感谢上游作者及 Flutter、EPUB 工具的贡献。

遵循原项目 [星缘工作室软件共享许可证 A（SSLA 1.0）](LICENSE.md)，保留原有署名与非商业限制。该许可证不符合 OSI 开源定义，本项目不宣称采用 OSI 认可的开源许可。

本项目不是七猫小说官方客户端，不提供或代表任何版权授权。请仅下载、转换和保存有权使用的内容，不传播未经授权的作品或评论资料。

---

<div align="center">

**EPUB First · 更清晰、更完整的个人电子书整理体验**

[问题反馈](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues) · [历史版本](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) · [项目文档](docs/README.md)

</div>

## RC15 使用边界与后续规划

- 普通 EPUB 无损恢复限于具有有效快照及恢复标识的纯文字评论；10000条、16 MiB恢复元数据、128 MiB原文件、256 MiB声明解压容量、64 MiB单次正文读取。旧版评论及图片不保证无损迁移。
- 完整导出后清理对应临时评论数据；部分任务保留24小时以内的评论检查点，正文快照另有32份/4 GiB配额，可主动清理。工作台的临时SQLite/分卷导出不是普通EPUB无损合并容量。
- RC15 4,000章/8,000条三轮离线合成测试已经通过；真实来源及iOS真机仍需验收。
- RC16 优先改善真实段评覆盖率；RC17 处理流式大容量及图片；RC18 稳定性验收。[后续计划](docs/RC16_RC18_PLAN.md)。

猫番（MaoFan）保留原 Bundle ID、应用包名、存储目录和发行资产名称。番茄正文与评论仍需自有可用服务；详见 [双来源规划](docs/FANQIE_INTEGRATION_PLAN.md) 与 [品牌记录](docs/MAOFAN_BRANDING.md)。

### RC16 源码候选（暂不构建）

任务历史新增段评管理中心：独立气泡扫描、按已写入稳定评论 ID 分析缺口、覆盖/热门/完整/指定范围策略、动态软预算和未匹配原因报告。原 EPUB 不覆盖，网络硬限制不变。RC16 尚未运行新增测试、构建或发行；以 Releases 为准。详见 [RC16–RC18 专项计划](docs/RC16_RC18_PLAN.md)。

### RC17 大容量源码候选

工作台新增离线 EPUB 增量合并路径，利用临时SQLite评论资料、原始快照、逐章有界读取，保留原资源并输出新文件。独立于旧版10000条内存补评路径；在线指定章节大容量补评已接入源码，原有图片保留；新评论图片、真实容量与设备验收仍待完成。未构建或发行。详见专项计划。

### RC18 发行候选

RC18 收尾包含 RC16/17 的工程验证、增量 EPUBCheck、四档规模专项门禁、本地图片附件及已提交评论恢复。当前已发行版本仍以 Releases 为准，RC18 仅在完整门禁成功后自动预发行。真实七猫/番茄服务、iOS签名安装和阅读器兼容性必须实际验证。
