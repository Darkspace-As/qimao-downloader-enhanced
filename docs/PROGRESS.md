# 猫番 · 冻结时的开发进度

2026-12-26 · 应用源码 [08e8ad7](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/08e8ad753ace5b10a2fc796655eb86c2208e0cfa) · [验收报告](../TEST_REPORT.md) · [已知问题](KNOWN_ISSUES.md) · [恢复开发](HANDOVER.md)

**判读方法**　「已完成且经过实际验证」只覆盖同一行写明的环境与输入。「已实现但尚未完整验证」表示有可追溯代码，仍缺关键场景证据。「部分完成」表示路径中仍缺一环。「尚未完成」表示没有可用实现。「存在外部条件阻塞」表示需要仓库之外的授权、服务、签名或设备。冻结时未重跑应用。

## 1　工程与数据流

| 模块 | 状态 | 已有实现及范围 |
| --- | --- | --- |
| 应用和平台 | 已完成且经过实际验证 | [Flutter 入口](../lib/main.dart) 与 Riverpod 组织界面、来源和任务状态。[iOS Runner](../ios/Runner/) 包含原生桥接。已编译 iPhoneOS Release，并在 iOS 模拟器运行独立验收入口。 |
| 请求与调度 | 已实现但尚未完整验证 | [七猫客户端](../lib/core/api_client.dart) 与 [番茄客户端](../lib/enhanced/download/fanqie_service_client.dart) 分离。[任务控制](../lib/providers/reader_tasks.dart) 按来源、作品、任务类型管理运行和重试。来源实网可用性待验证。 |
| 本地存储 | 已实现但尚未完整验证 | [SQLite 书库](../lib/enhanced/library/library_store.dart)、下载设置、历史、章节缓存、评论检查点、原文快照与暂存成品各有独立职责。保留已有数据结构，需在旧设备数据副本上验证迁移和低空间恢复。 |
| 文件与恢复 | 已完成且经过实际验证 | 合成任务覆盖中断、缓存损坏、重放与成品回读。先校验临时成品再提交。恢复时核对身份与摘要，番茄有效章节优先，临时章节须匹配目录、章节和摘要。[历史与缓存实现](../lib/enhanced/download/) |

## 2　七猫小说

- **已实现但尚未完整验证**　书名、书号和链接查书，加载详情、目录与可取得的正文。入口见 [书籍状态](../lib/providers/book_provider.dart)、[正文下载](../lib/core/book_downloader.dart) 和 [iOS 文件传输](../lib/core/ios_book_transfer.dart)。没有以本版完成授权实网整书验收。
- **已完成且经过实际验证**　[书评解析](../lib/enhanced/download/qimao_review_data.dart) 和 [分页收集](../lib/enhanced/download/qimao_review_collector.dart) 有离线回归。文字评价和仅评分记录共同占用去重后配额。已接受的评分不能因文字优先展示被替换。总数、重复游标和异常行影响完整性判断。
- **部分完成**　段评按章节、段落锚点和预算匹配，可记录覆盖、补采与历史观察。合成样本验证了多轮带图补评，源站未返回的记录无法推算。平台登录见下节。

## 3　番茄小说与共用权限

- **已实现但尚未完整验证**　[番茄入口](../lib/ui/screens/fanqie_novel_screen.dart) 可按书名或书号查询公开资料、展示详情和目录。字段以响应为准。
- **已完成且经过实际验证**　[书评分页](../lib/enhanced/download/fanqie_book_review_page.dart)、章节缓存、冲突处理与重试已有离线证据。相同段评只更新点赞时保留首条，图片归属冲突阻止合并。样书已验证跨 60 章、同批重放和三轮补评。
- **存在外部条件阻塞**　`fanqieMetadataProvider` 提供资料查询，`fanqieContentProvider` 默认返回 `null`。正文、书评、段评已有内容服务契约和消费逻辑，默认构建没有可供验证的正式内容服务。
- **部分完成**　[账号管理](../lib/ui/screens/account_screen.dart) 显示两平台接入状态，可控制本地评论访问并在撤销时清除相关内存缓存。此开关不能授予平台权限。
- **尚未完成**　两平台真实账号登录、资料、切换、退出、到期提醒、会话续期及 Keychain 凭据管理。需要先取得正式授权方案。

## 4　成品、评论与任务

| 能力 | 状态 | 验收边界 |
| --- | --- | --- |
| 一键任务 | 部分完成 | [共用详情](../lib/ui/widgets/reader_book_detail.dart) 分开处理浏览、整书、书评和段评操作。按可用能力与设置创建任务，在[任务管理](../lib/ui/screens/download_center_screen.dart)查看进度、失败与成品。无统一 60 章截断，仍受来源权限、分页及采集预算约束。 |
| EPUB 生成 | 已完成且经过实际验证 | [EPUB 3 导出](../lib/enhanced/epub3_exporter.dart)、[ZIP 写出](../lib/enhanced/epub_zip.dart) 与 [下载成书](../lib/enhanced/download/download_epub.dart) 覆盖元数据、封面、目录、章节排版、正文插图、书评附录、段评脚注和回链。合成 EPUB 经过结构检查及 BookCraft 核心库往返。 |
| 收录与回读 | 已完成且经过实际验证 | 分开看请求返回、去重接受、写入及回读核验。用户上限、来源明确结束、部分取得、来源异常有不同含义。未知总数保留未知。[成品核验](../lib/enhanced/download/review_epub_audit.dart) 检查记录及关联，单独段评任务没有定位到段评时不提交空副本。 |
| 带图补评 | 已完成且经过实际验证 | [既有成品恢复](../lib/enhanced/download/epub_review_recovery.dart) 与图片绑定核对覆盖兼容样书，保留旧图和脚注。按章渲染、分块写目录，文件引用模式延迟读取。任意第三方 EPUB 的无损合并不在已验范围内。 |
| 保存与再使用 | 已实现但尚未完整验证 | 保留保存、分享、下载历史、TXT、批量、离线 EPUB、书库及阅读器。系统文件提供商、Apple Books 和 BookCraft 应用内编辑仍待实机验证。 |

## 5　界面与交互

- **已完成且经过实际验证**　[首页](../lib/ui/screens/home_screen.dart) 保留七猫、番茄、书籍设置和设置。两来源共用详情组件，按资料展示封面、书名、作者、状态、字数、分类、评分、标签、简介与目录。书评可展开浏览，章评与段评按来源返回和匹配情况分别展示。模拟器已取证详情、排版、书评和段评收录等界面。[精选截图](../README.md)
- **部分完成**　[Swift 原生层](../ios/Runner/AppDelegate.swift) 与 [导航桥](../lib/ui/widgets/native_glass_navigation.dart) 支持 iOS 26 的部分 Liquid Glass 导航、选择、表单、报告和工具栏。旧系统保留 Flutter 回退。主题、自定义色、深浅模式、字体与大字号布局保留。所有层级的原生化、分屏和辅助功能尚未完整验收。
- **已实现但尚未完整验证**　[默认图标与替换图标](../ios/Runner/Assets.xcassets/) 包括曜石黑、象牙白、松石绿和雾霭蓝。已核对默认 1024 像素资源、应用声明及文档副本。系统切换及桌面显示待真机确认。

## 6　可核实的历史结果

下列均为 2026-12-25 交付记录。各专项可能重叠，不累加为用例总数。

| 环境 | 已记录的结果 |
| --- | --- |
| Windows、[Flutter validation](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992868) | Flutter 3.38.3、Dart 3.10.1，锁文件一致，分析通过。Windows 494 项通过，默认跳过的独立容量测试另以 10,000 档通过。4000 章三轮回读 8000 条，增量 3 项、任务与恢复 11 项，Python 三组 3、11、5 项。 |
| EPUB | CI 的 12 份样本通过 EPUBCheck 5.4.0 及 BookCraft 核心库导入、编辑、重开、导出。本地另 8 份通过 EPUBCheck。121 章样本在第 63 章中断并损坏一处缓存，共请求 122 次。 |
| 多轮合成样本 | 普通正文 4000 章、256000 段。两种图片输入均回读 4002 → 8002 条、401 → 801 张评论图，另有 40 张正文插图和 4000 组脚注往返。番茄 257 章三轮分别 8、14、20 条和 7、13、19 张图。[数据文件](archive/08e8ad7/README.md) |
| iOS | [Release](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992858) 产出未签名 IPA。[Apple Silicon](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992893) 与 [Intel](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51803010569) 模拟器共 104 帧。Intel 另用验收提交 `44c67a8` 固定检出应用 `08e8ad7`，有截图超时重试。 |

**尚无证据**　真实平台账号和获准内容服务端到端、可安装签名包、真机资源峰值、Apple Books 阅读效果、BookCraft 图形界面编辑流程。详见 [已知问题](KNOWN_ISSUES.md)。
