# 猫番 · 文档索引

[返回首页](../README.md)　·　**2026-12-26 暂时冻结**　·　[AI 接管规范](../AGENTS.md)

## 当前版本

| 要了解的内容 | 从这里开始 |
| --- | --- |
| 已实现哪些功能，哪些经过验证 | [开发进度](PROGRESS.md) · [变更记录](../CHANGELOG.md) |
| 还有哪些问题，何时继续 | [已知问题](KNOWN_ISSUES.md) · [六阶段路线图](ROADMAP.md) |
| 如何接手、定位有效提交 | [冻结与恢复交接](HANDOVER.md) |
| 如何核对 IPA，如何在获准后运行 | [构建与安装](BUILD.md) |
| 各项验证的实际结果 | [验收报告](../TEST_REPORT.md) · [08e8ad7 交付证据](archive/08e8ad7/README.md) |
| 最新图标与界面截图 | [图标说明](MAOFAN_BRANDING.md) · [文档资源](assets/) |

## 设计与实现参考

以下文档保留当时的设计与取舍。具体功能、菜单和可用范围以当前代码及上方记录为准。

- [EPUB 优先原则](EPUB_FIRST.md) · [扉页布局](TITLE_PAGE_LAYOUT_PLAN.md) · [分组脚注](GROUPED_FOOTNOTES.md) · [应用内阅读器](IN_APP_READER.md)
- [来源与评论审计](READER_SOURCE_REVIEW_AUDIT.md) · [七猫评论结构](QIMAO_REVIEW_INTEGRATION.md) · [番茄接入](FANQIE_INTEGRATION_PLAN.md) · [早期评论操作](REVIEW_USAGE.md)
- [长篇与增量架构](LARGE_REVIEW_ARCHITECTURE.md) · [离线容量基准](LARGE_REVIEW_REFERENCE_BENCHMARK.md) · [工程结构](PROJECT_STRUCTURE_AUDIT.md) · [阅读器验证](READER_VALIDATION.md)

## 历史记录

- **v3 开发**　[逐轮交接](CODEX_HANDOFF.md) · [原开发计划](DEVELOPMENT_V3.md) · [归档前路线图](https://github.com/Darkspace-As/qimao-downloader-enhanced/blob/08e8ad753ace5b10a2fc796655eb86c2208e0cfa/docs/ROADMAP.md)
- **早期发布**　[RC25 封存](PROJECT_FREEZE.md) · [历史变更](CHANGELOG.md) · [原 RC24 首页](README_ARCHIVE_RC24.md) · [原 RC10 首页](README_ARCHIVE_RC10.md)
- **技术演进**　[RC8 检查点](RC8_COLLECTION_CHECKPOINTS.md) · [后台传输](RC8_IOS_BACKGROUND.md) · [诊断](RC8_REVIEW_DIAGNOSTICS.md) · [补评快照](RC8_SUPPLEMENT.md) · [RC15 覆盖](RC15_PARAGRAPH_COVERAGE.md) · [RC16–18 增量](RC16_RC18_PLAN.md) · [RC25 缓存缺口](RC25_CACHE_GAPS.md)
- **早期工程资料**　[构建历史](CI_BUILD.md) · [iOS 历史](IOS_BUILD.md) · [旧验收清单](RELEASE_CHECKLIST.md) · [原增强版说明](archive/legacy/ENHANCED_README.md) · [原 EPUB 模块说明](archive/legacy/README_epub3.md) · [原源码打包备注](archive/legacy/SOURCE_ARCHIVE_NOTE.txt)

保留其余 RC 计划与审计的原路径，避免破坏历史引用。`tool/freeze/` 是 RC25 的模板目录，链接与占位符按当时生成后的目标位置解析。冻结期间不要运行旧生成脚本。
