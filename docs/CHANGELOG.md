# 开发记录 / Development Log

本文件汇总现有开发交付文档与 Git 历史，不替代原始审计、测试或验收记录。开发日期沿用原文档；Git 提交日期采用 UTC。

## 2026-12-01 — v1.3.0 界面候选

- 沿用同一开发分支与 PR #1，重构发现、工作台、任务及设置四区。
- 手机底部导航、宽屏侧边导航；搜索输入保留，宽屏双栏、窄屏纵向列表。
- 增加四种配色与系统/浅色/深色模式，当前仅会话有效。
- 工作台保留原有导出和评论工具；任务页仅显示真实单任务状态，书库尚未实现。
- 前轮 CI #15：依赖解析成功但锁文件门禁失败，静态分析 36 项提示/警告，Flutter 133 项通过、1 项失败，Python 3 项通过。
- 针对失败的阅读器测试，使用独立评论列表键与纵向 Scrollable 查找；新增紧凑及宽屏导航测试。新测试及真机尚待验证。
- 未修改联网访问权限、未升级发行版本号或发布 IPA。

## 2026-12-01 — v1.2.0 构建流程候选

- 根据用户要求沿用一个开发分支，不再为每个版本创建新分支。
- 上次 PR CI #4：锁文件门禁失败，Flutter 分析和测试跳过；Python 检查器 3 项通过。
- 新 CI 使用官方 pub.dev、保存待审查的候选 lockfile 并继续诊断；锁文件变更仍阻断合并。
- 多平台构建增加统一验证门禁，手动构建默认 iOS；Android 签名配置通过环境变量传入，不直接插值到 shell。
- 新增 iOS 无签名候选打包、完整性检查、SHA-256 和 manifest.json；产物仅用于验收，不自动发布。
- 新增 [CI 与构建说明](CI_BUILD.md)。实际新 CI、IPA 编译、签名、授权审核与设备测试仍待确认。

## 2026-12-01 — v1.1.1 稳定化候选

- 新建 `dev/v1.1.1-stabilization` 开发分支。
- 首页搜索控制器改为 Stateful 生命周期，避免重绘丢失输入并释放控制器。
- 替换计数器模板为离线应用冒烟测试：入口、主题切换保留输入、空搜索校验。
- 新增 Flutter CI：锁文件约束、静态分析、完整 Flutter 测试及 Python EPUB 检查器测试。
- 新增 [版本路线图](ROADMAP.md)，明确后续构建、界面、书库与阅读器验收门槛。
- 本次尚未确认远程 CI 结果，不代表测试通过、构建成功或稳定版发行；原授权与真机验收缺口仍然有效。

## 2026-11-29 — 文档整理

- 重写项目 README，统一项目展示、功能状态、平台说明和开发指南。
- 将开发记录集中索引至本文件；原有开发文档和许可证保持不变。
- 移除旧 README 的技术支持栏目及联系方式。
- 本次仅修改文档，未运行 Flutter、EPUBCheck 或真机测试。

## 2026-11-28 — 源码归档

- 上传完整增强版 Flutter 项目，包含平台工程、增强模块、测试源码和开发文档。
- Git 提交：[a65971b](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/a65971b4c3d2333ea25289ef32bed890dbd591b9)。

## 2026-11-27 — 应用内段评阅读器

- 新增正文阅读页面、可靠定位的段评数量气泡、手机评论面板与宽屏对话框。
- 支持章节切换、字号和行高调整、会话内阅读位置保留。
- 跨重启阅读进度持久化、在线评论及真机验收仍未完成。
- Git 初始提交：[eaa6748](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/eaa67486aa8218f6e887dd9e6d5bb50a238a1efc)。
- 详见 [应用内阅读器](IN_APP_READER.md) 和 [阅读器验收](READER_VALIDATION.md)。

## 2026-11-26 — EPUB 分组脚注

- 新增同段评论分组入口、标准 EPUB 脚注与回链。
- 未定位评论保留在附录；第三方阅读器展示方式取决于其支持情况。
- 原记录显示 Python 检查器三项测试通过，不代表 Dart 或 EPUBCheck 验收通过。
- 详见 [分组脚注](GROUPED_FOOTNOTES.md)。

## 2026-11-25 — 评论管理与高级导出

- 新增本地书评、章评、段评数据导入、筛选、定位以及 JSON / Markdown 导出。
- 新增高级离线导出和独立评论工具入口，支持 EPUB 附录与内部链接。
- 未验证七猫在线评论来源；下载任务管理未完成。
- 详见 [评论开发进度](REVIEW_PHASE_PROGRESS.md)、[评论使用说明](REVIEW_USAGE.md)、[评论来源审计](REVIEW_SOURCE_AUDIT.md)。

## 2026-11-24 — 基线审计与离线导出

- 基于 shing-yu / 星缘工作室的 swiftcat-downloader-flutter 源码快照开展增强开发，并保留上游版权与 SSLA 许可。
- 新增可配置 TXT、EPUB3、封面处理、导出设置和离线文件存储模块。
- 新增测试源码、离线结构检查器及 iOS 构建脚本。
- 详见 [基线审计](AUDIT.md)、[第二阶段进度](PHASE2_PROGRESS.md)、[第二阶段审查](PHASE2_REVIEW.md)、[iOS 构建](IOS_BUILD.md)。

## 完整历史与验收资料

- [原增强版交付记录](../ENHANCED_README.md)
- [EPUB3 模块说明](../README_epub3.md)
- [阅读器 API](READER_API.md)
- [Git 提交历史](https://github.com/Darkspace-As/qimao-downloader-enhanced/commits/main)

现有文档记录的 Flutter 工具缺失、构建与签名验收缺口仍然有效。本次没有新增测试通过记录。

本作品依据 SSLA v1.0 或后续版本授权，包含受 SSLA 约束的组件，禁止商业使用。完整条款见 [LICENSE.md](../LICENSE.md)。
