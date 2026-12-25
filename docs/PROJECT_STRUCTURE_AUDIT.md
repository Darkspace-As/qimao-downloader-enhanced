> 本页为早期结构审计，当前模块位置见交接说明。 [当前冻结与交接](HANDOVER.md)

# 项目结构与 EPUB First 验收（2026-12-01）

## 已验证的基线
- Head 81ffbd7ac7e905c5660ee9801291a085f3ee9843。
- [CI #288](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814)：178 项 Flutter、0 静态分析问题、3 项 Python 检查器测试；六种输出经过官方 EPUBCheck 5.4.0，均 0 fatal / error / warning / info。
- [样本与报告的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814)（旧附件 15472035421 已失效）；[独立报告的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814)（旧附件 15472150202 已失效）。
- [Build #73](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164930)：iOS 校验、编译、无签名 IPA 包装、归档全部成功。[产物的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164930)（旧附件 15470883630 已失效）。归档 20947623 bytes，SHA256 1352dbed16441a6cca820fa43761a8c206c59792845dcab8cb19f66f9efb8914（归档摘要，不是 IPA 摘要）。其他平台跳过。均为新增扉页前基线，非新扉页版。

## 代码职责核对
检查 PR #1 变更文件列表及本次相关源码，未执行完整树逐字节审计。
| 路径 | 责任 | 验收结论 |
|---|---|---|
| lib/ui/widgets/book_detail_view.dart | 正常下载入口、章节及本书元数据、路径 | 调用真实下载 provider；待新增扉页真机 |
| lib/ui/widgets/download_epub_dialog.dart | 共用设置 | 扉页/排版/评论配置在此传递 |
| lib/providers/book_provider.dart | 任务与历史 | 上一基线测试通过；真实下载待验收 |
| lib/core/book_downloader.dart | 原有下载和输出 | 正常入口走统一 EPUB3；旧网络获取及许可未审计完 |
| lib/enhanced/download/download_epub.dart | 配置、真实数据到 EPUB 桥接 | 新扉页和封面复用、源缺失显式处理 |
| lib/enhanced/epub_title_page.dart | 前置扉页纯数据模型 | 三模板、文案、开关、模板替换、校验 |
| lib/enhanced/epub3_exporter.dart | EPUB 主结构 | title-page → cover → info → 书评（若有）→ 章节 |
| lib/enhanced/reviews/ | 评论定位、筛选、链接与资源 | 基线通过；在线数据未接入 |
| lib/enhanced/download/authorized_review_feed.dart | 授权来源契约 | 通用适配器；不是已验证七猫 API |
| lib/enhanced/download/download_settings* / download_history* | 原生本地持久化 | 原生临时目录测试通过；Web 受限 |
| lib/enhanced/library/ | 辅助离线工具 | 保留，不再作为下载必经流程 |
| test/、tool/、.github/workflows/ | 测试、样本、构建门禁 | 两套流水线均要求实际 EPUBCheck |
| docs/ | 核心规范、审计和历史 | README 更新，不删除历史记录 |

## 前置扉页验收
参考用户截图的结构，不复制平台标志或官方发行声明；默认开，允许关闭。三模板使用可重排 XHTML/CSS，真实封面复用不重复打包。书名、作者、字数和已明确提供的状态自动带入；当前模型没有已核验的自动上架日期和分类字段，未知时显示已有标签（明确标为标签）或省略；本次书籍可手动补充类型、日期、状态。不会自动把当前日期当上架日期。中间导语、署名、底部两行、平台名均可编辑，空字符串隐藏，支持 {title}/{author}。默认底部明确为个人导出，避免未经证实的发行/作者声明。原生默认配置保留，本书资料不作为全局默认。阅读器可能自行打开封面或记忆上次位置；spine 首项并不保证所有阅读器一定展示该页。动态分页布局不是固定画布。

新增三项回归测试：扉页最先、封面共用、真实元数据及 XML 转义；扉页与独立封面开关、隐藏目录及未知字段；配置往返与旧配置兼容。实际样本六种气泡覆盖三种扉页模板，替换像素占位为原创可见几何图像。新 CI、设备表现仍须核实。

## 尚不能判为完成的外部依赖
1. 真实在线书评、段评及插图来源/授权未验证；不能从评分、原生路由或猜测字段推导真实接口。参阅 REVIEW_SOURCE_AUDIT.md。
2. 完整上游及资产/依赖许可核查、旧联网内容获取授权、安全与长书性能审计。
3. iPhone/iPad 签名安装、Apple Books 实际页序/分页、配置重启保留、真实下载；其他平台未构建。
4. 新增扉页后的最终 CI、IPA、版本号/签名/正式发布。不得把基线产物冒称新版本。
