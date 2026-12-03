# 项目文档导航

[返回项目首页](../README.md)

## 使用与技术规范

| 文档 | 说明 |
| --- | --- |
| [EPUB First](EPUB_FIRST.md) | 电子书优先设计原则 |
| [评论使用](REVIEW_USAGE.md) | 评论资料与导出 |
| [评论来源接入](QIMAO_REVIEW_INTEGRATION.md) | 来源结构与导入格式 |
| [分组脚注](GROUPED_FOOTNOTES.md) | 段评脚注设计 |
| [扉页布局](TITLE_PAGE_LAYOUT_PLAN.md) | 扉页样式与预览 |
| [原 README 存档](README_ARCHIVE_RC10.md) | 重写前完整说明（历史内容，非当前状态） |

## 开发与验收

| 文档 | 说明 |
| --- | --- |
| [开发日志](CHANGELOG.md) | 历史记录及最近状态 |
| [路线图](ROADMAP.md) | 历史阶段规划 |
| [RC15](RC15_PARAGRAPH_COVERAGE.md) | 当前增量补评、验收及限制 |
| [RC16–RC18](RC16_RC18_PLAN.md) | 后续智能采集与大容量计划 |
| [RC10 / RC11](RC10_PLAN.md) | 历史评论系统开发记录 |
| [RC9](RC9_HOTFIX.md) | 下载路径热修复、TXT 日志 |
| [RC8 验收](RC8_ACCEPTANCE.md) | 专项验收与发行条件 |
| [RC8 日志](RC8_REVIEW_DIAGNOSTICS.md) | 诊断与脱敏 |
| [RC8 检查点](RC8_COLLECTION_CHECKPOINTS.md) | 评论缓存和暂停恢复 |
| [RC8 补评](RC8_SUPPLEMENT.md) | 原文快照及 EPUB 审计 |
| [RC8 后台下载](RC8_IOS_BACKGROUND.md) | iOS 后台传输 |
| [RC7](RC7_PLAN.md) | 自动评论、目录分卷 |
| [RC6](RC6_AUTOMATIC_REVIEWS.md) | 评论采集与评价中心 |
| [RC5](RC5_PLAN.md) | 扉页、批量任务与文件管理 |
| [CI](CI_BUILD.md) | 自动化验证 |
| [iOS 构建](IOS_BUILD.md) | 候选包制作 |
| [发行清单](RELEASE_CHECKLIST.md) | 验收条件 |
| [结构审计](PROJECT_STRUCTURE_AUDIT.md) | 代码职责 |
| [评论来源审计](REVIEW_SOURCE_AUDIT.md) | 来源边界 |

其余历史文档和审计文件仍保留在本目录。各阶段记录反映当时状态；当前发行版本以 GitHub Releases 和首页为准。

- [长篇小说评论规模专项](LARGE_REVIEW_ARCHITECTURE.md)：SQLite 页存储、章节范围补评、百万级离线数据路线及验收标准。

长期资料库、完整分卷与离线规模测试见 [长篇小说评论规模专项](LARGE_REVIEW_ARCHITECTURE.md)。

最新评论生命周期策略见 [长篇评论专项文档](LARGE_REVIEW_ARCHITECTURE.md) 末尾：临时处理，完成后清理，而非永久归档。

RC16 源码候选与验收边界见 [专项计划及实现记录](RC16_RC18_PLAN.md)。

RC17 大容量本地增量合并及测试档位见 [专项计划](RC16_RC18_PLAN.md#rc17-源码候选不构建不发行)。
