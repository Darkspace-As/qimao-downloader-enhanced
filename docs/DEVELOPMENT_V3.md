# 猫番 MaoFan · v3 恢复开发计划

2026-12-24，用户确认恢复开发。从 RC25 后的 main 文档基线 9708725ad5fb5b12984203aef6f56f1abff8fe73 建立长期开发分支 dev/maofan-v3。历史 main、分支与 Release 保留；本分支普通提交触发 CI，不自动申请新 Release。

## 产品决策

- **EPUB 下载器**，iPhone 与 iPad 优先；其他已有平台、TXT、书库、阅读器、离线工具和主题保留，作为兼容或辅助功能。
- 正文、评论、图片、来源观察与断点仅在生成和未完成任务所需期间暂存；已核验 EPUB 是最终长期成果。不默认建立永久正文/评论资料库，不删除用户已有成品。中断任务保留现有 24 小时策略，后续核验清理与备份边界。
- Apple 原生 Liquid Glass 优先用于导航/工具栏等功能层；支持系统通过 UIKit 或 SwiftUI 桥接，旧系统与其他平台继续 Flutter 兼容效果。不能把普通 blur 声称为原生材质。遵循系统深浅模式、辅助功能、宽屏导航，保留十种预设与自定义配色。
- 关键数字可视化：正文校验、段评目标与观察、实际 EPUB 写入、缓存、预算、停止原因、存储。不要用已匹配段落的完成率冒充全书完整率；重要错误、授权与破坏性操作说明保留，其余说明收纳到二/三级页面。
- 七猫与番茄独立来源，统一任务/EPUB 配置。参考公开合法项目的资料模型、接口契约、评论呈现、EPUB 规范与 UX；不复制无授权内容，不扩大既有访问权限，不绕过拒绝、付费或访问控制。

## 阶段

| 候选 | 主要任务 | 验收门槛 |
|---|---|---|
| RC26 | 基线恢复、历史与工作区保护、覆盖率组件、原生玻璃导航试点 | 旧数据兼容、离线测试、CI；iOS 候选及真机另验 |
| RC27 | 57 个未匹配段落诊断、真实数量缺口、原文版本与身份 | 获授权脱敏真实日志复现，不猜测位置，原文件保留 |
| RC28 | 正文与评论分页、流式导出接入、内存与磁盘有界 | 日常路径 1万/5万/10万/50万/100万离线记录专项；400万极限另测 |
| RC29 | 统一普通/大容量 EPUB 排版和脚注、图片与增量文件审计 | EPUBCheck、同配置样本比较、Apple Books 真机 |
| RC30 | 下载状态机、断点与文件提交恢复、历史清理 | 中断、磁盘不足、文件保存后崩溃、重复恢复测试 |
| RC31 | 授权七猫/番茄独立来源及可选能力 | 授权服务契约与真机验证；未提供能力明确不可用 |
| RC32 | 统一原生视觉、iPad 适配、多级界面、辅助功能 | 真机视觉与操作，旧主题与入口不丢失 |
| RC33 | 全面质量与发行验收 | 真实设备、授权、签名、端到端 EPUB、完整门禁 |
| v3.0.0 | 正式稳定版 | 上述条件通过后另行决定发行 |

## 本轮代码记录（RC26 开发候选）

- 下载历史元数据读写上限一致，4 MiB 有界；原 64 KiB 读取上限可能隐藏长书记录。超限写入保留上一记录，损坏/缺失记录可见，不触碰成品。
- 复用 ParagraphCoverage 状态模型，将精确总量、按章节顺序分桶和混合状态分布接入任务历史、收录报告、段评管理和当前任务；历史与独立扫描分别显示。10000 章最多 60 个默认绘制桶，无虚构完整率。
- iOS 26+ 紧凑宽度导航试点：UIKit UIGlassEffect + 原生按钮 + Flutter platform view，主题与选中状态双向同步；旧 SDK/系统、缺少原生桥接或大字号回退，iPad 宽屏侧栏保持。此处是源码候选，尚未验证实际玻璃材质、手势、平台视图组合与 Xcode 编译。后续评估原生 UITabBarController 与 iPad 侧栏、原生工具栏，不为每张内容卡片叠玻璃。
- 图表色带使用明确高度；组合删除先核验并删除成品，再清理工作区，避免文件校验拒绝时丢失断点。
- 上轮 CI 51544693809 静态分析与原生导航 Flutter 测试失败；本次修正 lint 和测试平台变体，等待重跑。
- 新增离线回归测试。未实际运行的测试不得标为通过。原 RC25 真机、真实来源与签名验收仍待完成。

## 参考与边界

- Apple [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) 与 [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)：原生材质、功能层与无障碍。
- [Flutter iOS platform views](https://docs.flutter.dev/platform-integration/ios/platform-views)：原生导航桥接；保留现有 Flutter 业务层。当前 Flutter 3.38.3 使用现有 AppDelegate 生命周期；升级 UIScene 时独立迁移。
- [EPUB 3.3](https://www.w3.org/TR/epub-33/) / [EPUBCheck](https://github.com/w3c/epubcheck)：继续作为电子书验收。
- [Readium Swift Toolkit](https://github.com/readium/swift-toolkit)：出版物与导航模型、EPUB 兼容和阅读设置参考；不将阅读器变为下载必经流程。
- [Legado 书源架构文档](https://github.com/LegadoTeam/Legado-docs/blob/main/guide/introduction.md)：搜索、书籍资料、章节目录、正文分离的来源契约参考；不执行任意来源脚本或引入未经授权的具体规则。
- 既有 [FANQIE_INTEGRATION_PLAN.md](FANQIE_INTEGRATION_PLAN.md)、[REVIEW_SOURCE_AUDIT.md](REVIEW_SOURCE_AUDIT.md)、[PROJECT_FREEZE.md](PROJECT_FREEZE.md) 保留原有来源和授权限制。公开书源规则不等于版权许可或接口授权。真实书评/段评来源待核验，不宣称已取得新的合法接口。

## RC27 来源结构专项（初步）

见 [READER_SOURCE_REVIEW_AUDIT.md](READER_SOURCE_REVIEW_AUDIT.md)。新增授权服务书评结构归一化、分页边界、同书段评完整锚点导入与历史实写数量。未承诺真实书源可用，未接入其他来源凭据或限制修改。

## RC27 双来源书评专项

用户将当前重点收紧为七猫与番茄书评。保留既有段评、EPUB 与原生 UI，不再扩展墨阅等来源。番茄独立书评测试仅通过已有自有授权服务契约读取，不请求正文，报告文字与仅评分记录、请求页数、拒绝记录及明确停止原因，退出不保存评论内容。下载与预览共享分页；七猫修正来源总数与实际列表矛盾、重复游标、异常记录导致的错误完成状态。新增合成回归；无真实服务授权/响应与真机验收，未执行真实线上实验。

CI 51547209365：308 项通过、1 项失败、1 项跳过。已移除确认的测试冗余 import；旧数字游标测试改为同时核验有效行保留与异常明确警告（不再将坏游标判为无警告）。预览拒绝重复游标，返回原始异常计数；下载终止时将有效纯评分计入来源总数核对。新提交仍需 CI 验证。

源代码、CI、未签名包与真实设备验收分开记录。此文档不修改封存历史或已发行版本状态。
