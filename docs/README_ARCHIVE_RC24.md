<div align="center">

<img src="assets/logo.png" width="112" alt="猫番 MaoFan" />

# 猫番 MaoFan

**以 EPUB 为核心的小说下载与电子书制作工具**

下载正文 · 收录书评与段评 · 自定义排版 · 多轮补评 · 本地文件管理

[![Release](https://img.shields.io/github/v/release/Darkspace-As/qimao-downloader-enhanced?include_prereleases&style=flat-square&color=408C80)](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases)
[![CI](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ci.yml)
[![Build](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/build.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)](https://flutter.dev/)
[![License](https://img.shields.io/badge/License-SSLA%201.0-lightgrey?style=flat-square)](LICENSE.md)

**[下载发行版](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) · [快速上手](#快速上手) · [评论补充](#段评与多轮补评) · [开发文档](#项目文档) · [反馈问题](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues)**

</div>

---

## 关于猫番

猫番（原灵猫小说下载器）基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 开发，遵循 EPUB First：将有权使用的正文、书籍资料、书评及段评整理成可独立保存的电子书，而不是将阅读绑定在本应用内。

项目主要面向 iPhone/iPad，保留 Flutter 其他平台工程。七猫与番茄分别使用各自来源，番茄需要自行配置可用、获授权的服务。

> [!IMPORTANT]
> main 当前为 RC18 发行候选源码（内部版本 3.0.0+202612028）。最近已确认发行的是 RC15；RC18 是否已发布，请查看上方实时 Release 标签及发行页，不以源码功能清单代替安装包验收。实际评论数量受来源、授权、预算及匹配结果约束。仅处理有权使用的内容。

## 下载与安装

| 资源 | 用途 |
| --- | --- |
| [GitHub Releases（含预发行）](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) | 选择最新已成功发布的候选版 |
| `qimao-ios-unsigned.ipa` | iPhone/iPad 未签名安装包 |
| `SHA256SUMS` | IPA 完整性校验 |
| `manifest.json` | 实际版本、构建号、源码提交及摘要 |
| [RC15 回滚基线](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.15) | 已确认发行的历史候选版 |

1. 在 Releases 中下载 IPA 至「文件」App。
2. 核对发行清单，使用自己有权使用的签名工具安装。
3. 在书籍设置中选择排版、内容及评论收录选项。
4. 导出后使用兼容 EPUB3 的阅读器打开电子书。

未签名 IPA 并不等同于 App Store 安装包；CI 构建成功不能证明签名或真机安装成功。

| 平台 | 维护与验证 |
| --- | --- |
| iOS / iPadOS | 主要发行平台，未签名 IPA |
| Android | 保留构建工程，发行依赖签名配置 |
| macOS / Windows / Linux | 保留桌面工程，未完成本轮实机验收 |
| Web | 保留 Web 工程，原生文件/SQLite/后台功能受限 |

## 功能一览

以下包含 RC18 开发候选功能；已安装旧版不一定具有所有入口。

| 模块 | 功能 |
| --- | --- |
| 书籍发现 | 七猫搜索、书籍资料与评价；番茄自有服务搜索及下载 |
| 下载管理 | 整本/指定章节、批量导入、TXT/EPUB、历史搜索与文件操作 |
| 电子书制作 | 封面、扉页、书籍信息、分卷、正文排版、图片 |
| 书评 | 评分、评价人数、文字书评及来源提供的纯评分记录 |
| 段评 | 段落定位、评论气泡、脚注、点赞及返回正文 |
| 智能补评 | 独立气泡扫描、缺口分析、历史观察、四种采集策略 |
| 大容量处理 | 临时 SQLite、逐章增量合并、分卷导出及本地图片附件 |
| 文件保护 | 原 EPUB 不覆盖、资源校验、评论冲突报告、快照复用 |
| 维护工具 | 诊断日志、临时数据清理、原文快照管理、恢复已提交评论 |
| 外观 | 系统/浅色/深色与主题设置 |

## 快速上手

| 步骤 | 操作 |
| --- | --- |
| 01 · 设置 | 进入「书籍设置」，配置扉页、正文、收录内容与段评标记 |
| 02 · 搜索 | 在七猫或已配置的番茄来源中选择书籍，亦可批量导入 |
| 03 · 下载 | 选择格式及章节；评论收录需要相应授权，允许部分收录时优先保存完整正文 |
| 04 · 检查 | 在任务管理查看正文、来源观察、实际写入与异常报告 |
| 05 · 补评 | 对有有效快照的 EPUB 主动开始新一轮补评，生成完整新副本 |
| 06 · 阅读 | 在阅读器打开 EPUB；满意后清理不再需要的临时数据 |

番茄服务配置、授权及来源差异见 [双来源说明](docs/FANQIE_INTEGRATION_PLAN.md) 与 [番茄审计](docs/FANQIE_AUDIT.md)。

## EPUB 电子书制作

```text
电子书
├── 前置扉页（可选）
├── 正式封面
├── 书籍信息与简介
├── 独立书评
└── 正文
    ├── 卷 / 章目录
    ├── 正文及插图
    └── 段评入口 → 脚注评论 → 返回正文
```

| 可配置项 | 说明 |
| --- | --- |
| 扉页 | 固定版式、书封、书名作者、简介、自定义说明和分隔线 |
| 书籍资料 | 类型、标签、字数、上架日期、连载状态（缺失值不猜测） |
| 正文排版 | 字号、行高、段距、缩进、页边距、排版方案 |
| 卷目录 | 保留原分卷；无分卷可加入正文组或按章数/字数分卷 |
| 书评 | 默认20条，可设1–100条 |
| 段评 | 默认每段3条，可设1–20条 |
| 气泡 | 数字气泡、上/下角标、数字、文字、自定义图片 |
| 图片 | 有权使用且实际取得的封面、插图、评论图片 |

不同阅读器对脚注弹窗、固定版式、字体和 CSS 的实现不同；增量合并修改过的气泡可能降级为真实数量文字。示例文件由 CI 生成并使用 EPUBCheck 校验，不能保证所有阅读器视觉效果一致。

## 段评与多轮补评

### 为什么段评可能很少？

段评不是简单地按章下载：需要核验章节气泡、匹配原文段落、分页读取详情。软件不会猜测重复段落位置，也不会无限请求来源。

| 约束 | 规则 |
| --- | --- |
| 网络请求 | 普通单轮默认最多1000次 |
| 采集时间 | 普通单轮默认30分钟 |
| 访问间隔 | 默认500ms |
| 来源拒绝 | 停止后续收录 |
| 评论定位 | 必须可靠匹配，未匹配单独报告 |
| 评论数量 | 来源统计不等于实际 EPUB 写入 |

历史 RC10 真机例：212章正文完整，13章气泡核验，实际段评136条，100次请求耗尽，13个未匹配段落。此为历史基线，不是 RC18 的测试结果。

### 智能采集（RC16）

任务管理 → 段评管理中心（候选版）：

- 独立扫描：仅核验章节气泡，不修改 EPUB。
- 精准补评：按已收录的稳定评论身份及目标数量计算缺口。
- 四种策略：覆盖优先、热门优先、章节完整优先、指定顺序。
- 动态软预算：在固定硬限制内调整气泡与详情请求分配。
- 历史扫描观察不是当前来源完整率，用户主动确认每轮任务。

### 大容量增量（RC17–RC18）

```mermaid
flowchart TD
  A[正文及原始 EPUB] --> B[有效正文快照]
  A --> C[已有评论身份]
  B --> D[扫描与缺口规划]
  C --> D
  D --> E[用户主动启动单轮采集]
  E --> F[临时 SQLite]
  G[本地授权评论与图片] --> F
  F --> H[逐章增量合并]
  A --> H
  B --> H
  H --> I[校验新 EPUB 与原资源]
  I --> J[新副本及收录报告]
  J -->|继续补评| D
  J -->|确认结束| K[清理临时数据]
```

大容量入口支持本地合并及七猫指定连续章节在线补评。新增评论先进入临时处理区，逐章检查身份，保留原评论、封面及图片资源，输出新的完整 EPUB。相同身份但内容冲突不覆盖原记录。旧评论缺少可靠身份时不猜测合并。

RC18 增加可选本地 PNG/JPEG 附件 JSON：

```json
{
  "version": 1,
  "images": [
    {
      "review": "对应本轮新增评论的完整 Review JSON 对象",
      "data": "PNG/JPEG 的 Base64 内容"
    }
  ]
}
```

上例为结构说明，实际 `review` 必须是完整对象而非字符串。先导入对应评论，再选择图片资料。每张最多5MiB、每条最多20张、本轮总量20MiB；在线自动取得新评论图片尚未接入。图片签名及资源摘要校验不等同于完整像素安全解码。

### 容量与清理

| 项目 | 普通补评 | 大容量增量 |
| --- | --- | --- |
| 评论恢复 | 10,000条/16MiB恢复元数据 | 逐章处理，单章最多50,000条 |
| EPUB | 128MiB原文件/256MiB声明解压总量 | 2GiB文件/2GiB解压总量 |
| 单章 XHTML | 受普通恢复限制 | 32MiB |
| 处理方式 | 整书恢复及导出 | ZIP32逐条目、SQLite分页 |
| 正文快照 | 单次读取64MiB；全局32份/4GiB | 复用最初快照 |

5万、10万、50万、100万条是 RC18 离线测试门禁档位，不是已经确认的 iPhone 容量。大容量 ZIP 可能比原压缩文件更大，超限请使用分卷导出。

成功后可清理临时评论；失败、取消或冲突保留已提交的中断资料，最长24小时。恢复不自动联网；系统强杀前尚未提交的内容可能丢失，也不能从中间 ZIP 字节位置续写。请保留初始正文快照和原 EPUB，直到不再需要补评。

## 文件与任务

```text
文件 App → 我的 iPhone / iPad
└── 灵猫小说下载器（沿用原目录）
    └── 下载书籍
        ├── EPUB/
        └── TXT/
```

任务历史可查看状态、搜索书籍、打开与另存文件。删除记录与删除文件是不同操作；身份无法核验的文件不自动删除。卸载前请另存重要电子书。

iOS HTTPS 正文下载由后台 URLSession 调度；评论处理、解压及 EPUB 生成仍受系统执行时间限制，不承诺强制退出后整任务自动完成。详见 [后台说明](docs/RC8_IOS_BACKGROUND.md)。

诊断工具支持本地 TXT/JSONL 日志导出、评论缓存及快照清理；分享前请脱敏书籍 ID、任务信息及凭据，不公开无权分享的内容。

## 常见问题

<details>
<summary>为什么设置20条书评却只有少量文字评论？</summary>

来源评价总人数并不是文字书评数量。历史实测书籍 13177839 的1322条评价中，6条有文字，1316条仅评分；来源提供可核验纯评分时才补足设置目标，不能编造正文。详见 [折叠书评核对](docs/QIMAO_FOLDED_REVIEWS.md)。

</details>

<details>
<summary>为什么补评后依然没有覆盖全书？</summary>

先扫描，再按范围多轮补评。请求预算、来源拒绝、未匹配段落和缓存有效期都可能影响结果。实际写入、来源观察和配置目标需要分开看。原文件保留，不承诺全量。

</details>

<details>
<summary>为什么签名安装失败或文件打不开？</summary>

先核对 SHA256SUMS 与 manifest.json，确认下载完整，必要时从对应 Actions artifact 解压 IPA。签名、证书和设备兼容性需独立验证。EPUB 显示问题请注明阅读器及版本。

</details>

## 技术架构与开发

Flutter 3.38.3 / Dart · Riverpod · Dio · XML / Archive · SQLite · Swift / URLSession

| 目录 | 职责 |
| --- | --- |
| `lib/core/` | 正文下载与原生传输 |
| `lib/providers/` | 任务及应用状态 |
| `lib/enhanced/download/` | 采集、缺口规划、检查点、快照、审计 |
| `lib/enhanced/reviews/` | 评论模型、临时 SQLite、增量 EPUB 引擎 |
| `lib/enhanced/epub3_exporter.dart` | EPUB3 制作 |
| `lib/ui/` | 设置、任务、工作台与书籍界面 |
| `ios/Runner/` | iOS 后台桥接 |
| `test/` · `tool/` | 离线回归、样本校验与打包 |
| `docs/` | 规范、计划、验收及历史 |

```bash
git clone https://github.com/Darkspace-As/qimao-downloader-enhanced.git
cd qimao-downloader-enhanced
flutter pub get --enforce-lockfile
flutter analyze
flutter test
```

专项验证（合成数据）：

```bash
flutter test test/rc15_supplement_scale_test.dart --dart-define=RC15_CHAPTERS=4000
flutter test test/rc17_incremental_epub_test.dart --dart-define=RC17_ROWS=50000
dart run tool/export_download_sample.dart build/epub-samples
flutter test test/rc17_incremental_epub_test.dart --dart-define=RC18_SAMPLE_DIR=build/epub-samples
RC18_REQUIRE_INCREMENTAL=1 sh tool/validate_epub_samples.sh build/epub-samples
```

RC18 发行门禁包括静态分析、全套 Flutter/Python 回归、4000章、原始/增量 EPUBCheck、四档容量矩阵、iOS 构建及 IPA 摘要。普通提交不自动发行；明确发行请求才允许发布新标签。任何失败不跳过。构建详见 [iOS](docs/IOS_BUILD.md) 与 [CI](docs/CI_BUILD.md)。

## 开发路线

| 版本 | 重点 | 验证状态 |
| --- | --- | --- |
| RC10–14 | 评论采集、缓存、双来源与界面 | 历史预发行 |
| RC15 | 评论累计、全书范围补评与快照治理 | 已确认发行 |
| RC16 | 智能气泡扫描与精准采集 | 已合并至 main |
| RC17 | 分章节增量与临时索引 | 已合并至 main |
| RC18 | 图片附件、中断恢复、兼容性与容量门禁 | 发行候选，实时结果见 Actions |
| 正式稳定版 | 真实来源、签名安装、后台及阅读器实测 | 待验收 |

不将合成数据测试、源码提交或单次 CI 通过等同于完整真机验收。后续需使用相同书籍及评论设置对比历史212章基线。

## 项目文档

| 文档 | 说明 |
| --- | --- |
| [文档总览](docs/README.md) | 全部项目记录 |
| [RC15](docs/RC15_PARAGRAPH_COVERAGE.md) | 增量补评与覆盖率 |
| [RC16–RC18](docs/RC16_RC18_PLAN.md) | 智能采集、大容量、稳定性及验收 |
| [评论使用](docs/REVIEW_USAGE.md) | 书评、段评与导入 |
| [七猫接入](docs/QIMAO_REVIEW_INTEGRATION.md) | 来源与匹配边界 |
| [大容量架构](docs/LARGE_REVIEW_ARCHITECTURE.md) | 临时索引与分卷 |
| [EPUB First](docs/EPUB_FIRST.md) | 电子书设计原则 |
| [阅读器验证](docs/READER_VALIDATION.md) | 兼容性验收 |
| [更新日志](docs/CHANGELOG.md) · [路线图](docs/ROADMAP.md) | 历史与未来计划 |

问题反馈请提供版本、系统、书籍 ID、复现步骤、任务截图及脱敏诊断日志：[提交 Issue](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues)。

## 许可与致谢

感谢上游 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 及相关 Flutter、EPUB 工具作者。

遵循原项目 [星缘工作室软件共享许可证 A（SSLA 1.0）](LICENSE.md)，保留原署名及非商业限制。该许可证不符合 OSI 开源定义。本项目非七猫、番茄官方客户端，不提供或代表任何版权授权；仅供有权使用的内容整理，不传播未经授权的作品及评论。

---

<div align="center">

**EPUB First · 让电子书独立于应用保存**

[发行版](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases) · [文档](docs/README.md) · [问题反馈](https://github.com/Darkspace-As/qimao-downloader-enhanced/issues)

</div>

### RC19 连续评论采集候选

内容收录设置增加原生端自动连续采集选项；一次下载只建立一个任务，正文快照及临时 SQLite 在最终 EPUB 之前保存。选择本任务100/500/1000次总额度，顺序处理、500ms间隔、来源拒绝即停，不自动重置额度。暂停/预算耗尽后可在原任务恢复剩余额度或主动导出；临时任务最长24小时。普通输出仍受10,000条及64MiB正文读取边界，超长书大容量流式接入待完成。RC19 未完成真机验收，RC18 为当前发行基线。

RC19 进一步提供每批100次自动调度、覆盖/热门/完整/章节顺序策略、正常结束自动导出部分版开关；手动暂停不导出。总额度不自动补充，须遵守来源允许的访问范围。详见 [RC19 专项记录](docs/RC19_PLAN.md)。

### RC20 历史连续补评修复候选

已启用连续采集时，历史全书补评使用当前任务总额度，继承可可靠恢复的原评论，自动分批并只生成一个新副本；旧 EPUB 保留。部分输出可继续主动补评。指定范围/独立副本仍明确为单轮。任务与本批请求指标分开，真实来源、真机及发行状态以实际验收为准。

### RC21 采集入口核验

新建单本、批量、历史全书补评均在实际启动前明确确认有效总额度；旧快照仅作预选，不再由未保存的全局设置悄悄决定单轮。历史卡片、诊断末尾显示执行模式和额度；范围/独立副本仍显式单轮。详见 [审查记录](docs/RC21_REVIEW.md)。

### RC22 外观与稳定性候选

- 全局玻璃质感、半透明圆角卡片、模糊导航、柔和页面转场；保留搜索及任务状态。
- 书籍设置顶部任务管理；设置 → 使用指南内整合工具与诊断和关于猫番。
- 番茄首页与七猫统一入口，支持数字 ID 批量资料查询及已授权自有服务顺序导出（每本最多60章）。
- 新增黑白、深灰、淡灰、淡紫、珊瑚、森林及 HSV 自定义主题，原生设备持久化。应用内照片本地保存，iOS 桌面可切换原版、黑白、海蓝预置图标；任意照片无法直接作为系统桌面图标。
- 修正 SQLite busy_timeout 在移动端的调用方式并记录传输、解压、解密、工作区与失败阶段，真实设备故障复测待完成。

### RC23 普通单轮采集预算

普通单轮新增网络请求上限由100调整为1000，时间预算由3分钟调整为30分钟。连续任务每批仍最多100次，既有总额度和检查点不变。达到目标、来源拒绝或授权撤销时提前停止；不提高访问频率、不保证用完预算。历史记录保留实际请求上限。

### RC24 性能重构候选

- 结构化网络停止原因，合法本地部分导出不依赖来源仍可访问；主动暂停仍不自动生成文件。
- SQLite 原子请求账本、兼容旧清单、任务连接复用；每批仅必要的状态写入。
- 80/180/250动态批次、实际缺口预算、同快照有界气泡索引、已满足目标的段落跳过；日志/进度合并与性能指标。
- 现有任务额度及500ms间隔不变，来源限流/拒绝停，网络中断不自动重试。详见 [RC24审查记录](docs/RC24_REVIEW.md)，发布与真机验收状态以实际结果为准。
