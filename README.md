<div align="center">

<img src="assets/logo.png" width="96" alt="灵猫小说下载器" />

# 灵猫小说下载器 · EPUB First

**Qimao Downloader Enhanced**

专注电子书下载与排版，将有权使用的小说内容整理为精美、可离线阅读的 EPUB。

![Flutter](https://img.shields.io/badge/Flutter-3.38.3-02569B?style=flat-square&logo=flutter)
![EPUB](https://img.shields.io/badge/EPUB-3-4B8E87?style=flat-square)
![License](https://img.shields.io/badge/License-SSLA%201.0-orange?style=flat-square)
![Status](https://img.shields.io/badge/Status-Preview-yellow?style=flat-square)

[下载与验收](#下载与验收) · [使用指南](#使用指南) · [书籍设置](#书籍设置) · [项目结构](#项目结构)

</div>

## 产品定位

**一本完整、清晰、美观的 EPUB，比复杂的本地书架更重要。**

本项目基于 [swiftcat-downloader-flutter](https://github.com/shing-yu/swiftcat-downloader-flutter) 增强开发。保留原作者署名和 SSLA 许可。优先完善 EPUB 下载、封面、前置扉页、正文排版、评论资源和下载历史；离线书库及阅读器作为辅助。

真实在线书评、段评和插图的授权来源尚未接入。支持将合法提供的数据写入 EPUB，但不能把测试夹具当作真实评论。

## 界面与功能

| 导航 | 功能 |
| :--- | :--- |
| 发现 | 搜索、批量导入、书籍详情、EPUB / TXT 下载 |
| 工作台 | 任务管理、下载历史、高级离线导出、独立评论、书库 |
| 书籍设置 | 扉页与书籍资料、单书默认资料、正文排版、内容收录、气泡 |
| 设置 | 应用外观、使用指南、关于及项目链接 |

### 电子书输出

- 前置扉页采用独立固定版式（600 × 1300）；普通正文可重排，保留字号调节能力。
- 顶部平台文字、居中封面、标题作者、三栏资料、导语与底部说明；支持独立调整字号、区域纵向偏移、封面与资料间距，实时预览；独立加粗、底部左/中/右对齐、上下分隔线样式、颜色、长度和粗细均可设置。长屏比例减少手机上下留白。
- 类型或标签、上架日期、字数及状态；缺失日期与状态显示未知。
- 可编辑导语、署名和底部说明，支持 `{title}`、`{author}`；过长扉页内容缩短以适应固定页面，完整书名及可用资料保存在书籍信息页。
- EPUB 3、可选卷目录分组（关闭仅改变导航）、封面、正文插图、独立书评、段评脚注及评论图片（取决于合法输入数据）。
- 四种排版配置与实时正文示例、六种段评标记、颜色、尺寸及自定义 PNG。扉页标签支持多选和自定义，每本书单独保存。
- 默认使用个人导出文案，不冒称官方出版。混合固定版式需要阅读器支持，不能保证所有阅读器都显示为一页。

## 使用指南

### 1 · 设置默认配置

打开 **书籍设置**，按需进入扉页、正文、内容收录或段评气泡的二级设置页。保存后自动用于后续下载。当前选中的小说也可设置自己的默认分类、上架日期和状态；留空恢复来源数据。

### 2 · 下载小说

在发现页选择有权使用的小说，选择 EPUB 或 TXT，点击开始下载。任务面板默认整本，直接确认即可。

展开「自定义本次任务」后，按折叠区块选择章节范围、补充书籍资料，或进入具体设置页临时调整配置；确认按钮固定底部。本次修改不改变全局默认值。章节范围只限制输出，上游可能仍提供整本缓存。

真实评论来源不可用时，用户必须明确同意部分导出或取消，不能将不含评论的文件标记为完整评论版。

批量导入入口位于搜索框下方；每批最多 30 本，解析链接/ID、去重，确认后使用默认设置串行下载。原生端支持，队列仅本次会话有效。

### 3 · 管理下载

进入 **工作台 → 任务管理**，查看当前任务、历史、进度和文件状态。

- 点击存在的文件打开。
- 另存已有 EPUB / 单文件 TXT 副本。
- 搜索书名、作者或 ID，筛选文件存在或缺失，单选或多选记录。
- 同时删除校验通过的文件和记录，文件删除失败时保留记录。
- iOS 新下载位于「文件 → 我的 iPhone / iPad → 灵猫小说下载器 → 下载书籍 → EPUB / TXT」，首次下载创建目录；旧文件保持原位。
- 仅删除历史记录，保留小说文件。
- 仅删除通过身份校验的下载文件，保留历史。
- 旧记录无修改时间校验时禁止自动删除文件；分章节 TXT 目录不进行递归删除。

原生端保存设置、历史及本书资料，Web 端仅提供有限会话配置，不支持本地历史文件管理。系统后台下载、断点续传及横屏适配不属于本轮范围。

## 书籍设置

| 二级页面 | 配置 |
| :--- | :--- |
| 扉页与书籍资料 | 三种模板、显示开关、封面、文案、字号预设、高级布局微调与整页预览 |
| 本书默认资料 | 选定书籍的类型、上架日期、连载状态 |
| 正文排版 | 默认、紧凑、宽松、自定义字体和间距 |
| 内容收录 | 封面、插图、书评、段评、评论图片、数量与排序、保留卷目录分组 |
| 段评气泡 | 图形选择、颜色和尺寸预览、自定义 PNG |

## 下载与验收

当前已验证发行：**[v3.0.0-rc.5](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/tag/v3.0.0-rc.5)**（预发行，非正式稳定版）。

- [直接下载 iOS 未签名 IPA](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/qimao-ios-unsigned.ipa)
- [SHA256SUMS](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/SHA256SUMS) · [构建清单](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases/download/v3.0.0-rc.5/manifest.json)
- [CI #465](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46649472641)：静态分析、Flutter/Python 测试、六种实际 EPUB、EPUBCheck 5.4.0 全部通过。
- [构建与发行 #148](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46649472500)：iOS 编译、文件校验与预发行成功，源码提交 `bf57a55`。

IPA 需合法签名安装；仍需真机验证。其他平台未随该候选版构建。

### 主分支开发约定

自 2026-12-01 起，已通过验收的 rc.5 源码经 [PR #1](https://github.com/Darkspace-As/qimao-downloader-enhanced/pull/1) 合并到 `main`，后续直接在 main 开发。保留旧开发分支与快照，不将 web-builds 产物合入源码。

- main 提交自动运行 CI、EPUBCheck 与 iOS 候选构建。
- 发行新预发行版时，从 Actions → Build candidate apps → Run workflow 选择 main，填写一个未使用的 `prerelease_tag`（例如 `v3.0.0-rc.6`），平台选 ios。通过所有检查后自动创建预发行版并上传 IPA、校验文件和构建清单。
- 普通 main 提交不自动重发旧版本；发行流程拒绝重复标签、已有 Release 或过时源码。
- [Actions](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions) · [Releases](https://github.com/Darkspace-As/qimao-downloader-enhanced/releases)

## 项目结构

```text
lib/
├── core/                  原下载及保存流程
├── models/                书籍数据
├── providers/             任务状态及来源注入
├── enhanced/
│   ├── download/          下载配置、历史、资料、授权来源
│   ├── reviews/           评论关联和资源
│   ├── library/           辅助书库
│   ├── epub3_exporter.dart EPUB 输出
│   ├── epub_title_page.dart 扉页配置
│   └── epub_zip.dart      ZIP 容器
└── ui/
    ├── screens/           导航、任务管理、辅助工具
    └── widgets/           书籍详情与分区设置
test/                      回归测试
tool/                      EPUB 样本、规范检查、IPA 打包
docs/                      开发日志及验收记录
```

## 开发与验证

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
python3 tool/test_check_epub.py
dart run tool/export_download_sample.dart build/epub-samples
sh tool/validate_epub_samples.sh build/epub-samples
```

[RC5 开发计划](docs/RC5_PLAN.md) · [扉页微调计划](docs/TITLE_PAGE_LAYOUT_PLAN.md) · [核心规范](docs/EPUB_FIRST.md) · [结构审计](docs/PROJECT_STRUCTURE_AUDIT.md) · [验收清单](docs/RELEASE_CHECKLIST.md) · [开发记录](docs/CHANGELOG.md)

## 许可

本项目非七猫官方客户端，不代表平台发行或授权。遵守上游 [SSLA 1.0](LICENSE.md) 的署名和非商业限制，仅处理有合法使用权的数据。真实在线来源、版权许可及阅读器兼容性仍是正式发布的验收条件。
