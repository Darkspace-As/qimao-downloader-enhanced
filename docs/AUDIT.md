# 源码审计与交付边界

审计日期：2026-11-24（Asia/Shanghai）。本次仅新增 `docs/AUDIT.md`、`docs/IOS_BUILD.md`、`tool/build_ios.sh`，不修改上游业务代码、iOS 工程、依赖、测试或他人开发的新模块。本作品依据 SSLA v1.0 或后续版本授权；本作品包含受 SSLA 约束的组件，禁止商业使用。原创项目为 shing-yu/swiftcat-downloader-flutter（灵猫小说下载器），原有作者信息及 LICENSE.md 保留。

## 1. 来源与可信度

- 基于标记为 `1aad711` 的源码快照，而非完整上游 Git 克隆。按本任务提供的获取记录：`git clone` 超时；curl 缺少证书，获取快照时使用了 `-k`，因此传输来源**未认证**。本次没有重新认证远端，也未把短哈希当作可信供应链证明。
- 本地 baseline：`03b99b340d06346df006c84651911eb404e524a0`；分支：`enhancement/offline-export`。本次用 isomorphic-git 的只读 log/branch 查询核实两者。baseline 是本地重新提交，不是上游 commit。
- 对照本地 `qimao-snapshot/shing-yu-swiftcat-downloader-flutter-1aad711`：其中 `lib/`、`ios/`、`test/`、`pubspec.yaml`、`pubspec.lock` 共 62 个文件与工作区对应文件逐字节相同。此检查只证明两个本地副本一致，不能证明远端身份或快照完整性；新增文件不计入这 62 个文件。
- 后续应在可信 TLS/CA 环境重新取得上游，核实完整 commit、来源和文件差异后再发布。不继续以 `-k` 作为常规获取方法。

## 2. 许可与内容授权（发布阻断项）

`LICENSE.md` 为 StarEdge Studio Software Sharing License A / SSLA 1.0（2025-07-21），明确非 OSI 开源许可，仅限非商业目的，包含同许可共享、保留许可/版权、标注修改及日期等义务。不能称为可任意商用的开源项目。内部研发例外也不能自行推定，需按许可向权利人确认书面授权。

**尚未逐个获取、阅读或核验依赖许可证。** `pubspec.lock` 不是许可证清单，也不证明组合分发兼容性。待核验范围包括直接依赖、传递 Dart 包、iOS 原生 Pods/SPM 依赖、Flutter 引擎，以及 HarmonyOS 字体、图标等资产。发布前应记录锁定版本、来源、许可证文本、版权、NOTICE 和再分发义务；不能把所有第三方组件笼统改成 SSLA。

软件许可不等于小说、封面、评论或服务接口的使用授权。`lib/core/api_client.dart` 已有请求签名、加密章节解密及 `getCacheZipLink` 中固定 `is_vip: 1`；请求头中的 AUTHORIZATION 为空，未看到账户权益验证流程。**其访问与内容导出授权不明**，不能以“可返回数据”证明获准。本次只作离线代码审查，未调用这些接口、未下载或解密在线内容、未增加端点、密钥、绕过或访问能力。后续仅以自有/明确获许可的离线样本验证导出，授权未确认前不扩展现有访问路径。

## 3. 逐项差距与验收条件

| 项目 | 源码证据/现状 | 差距与后续验收 |
|---|---|---|
| 搜索与详情 | `api_client.dart` 支持搜索、详情、章节目录，搜索固定 page=1 | 无完整分页与服务契约验证；响应空值/类型、超时、限流、取消、失败恢复需用 mock 覆盖，不为此扩展访问 |
| 章节顺序 | 目录先对 `chapter_sort` 作 `as int` 排序，模型另有宽松数字解析 | 字符串排序值可能在模型转换前失败；需离线类型边界测试 |
| 下载安全 | `book_downloader.dart` 下载 ZIP、内存解压并解密 | 未见大小/条目数/解压比限制；直接拼接 archive entry 路径，缺少应用层归一化与目录边界检查；应针对恶意归档、内存压力补测，不能宣称依赖库已防护 |
| 完整性 | 仅遍历存在的章节内容 | 缺章被静默跳过仍报成功；需缺章清单、数量对账和明确失败/部分成功状态 |
| TXT | 既有单本与分章导出 | 同名章节可能覆盖；移动端分章路径在 UI 与 downloader 都追加书名，可能重复嵌套；需唯一命名、长名/空名测试、原子写入及失败清理 |
| EPUB | 原 `lib/core/epub_builder.dart` 是 EPUB 2 OPF + NCX | 不能称为已验证 EPUB 3；具体缺陷见下节 |
| 评论 | 上游模型、API、UI 未见评论模型、获取流程或可核实来源 | **评论无已验证源**。不得编造“真实评论”、推断隐藏接口或把占位数据当抓取结果；如展示离线样本须明确标注来源/授权/时间 |
| 离线增强 | 工作区已有他人开发的新模块与测试（如 `lib/enhanced/`） | 本次不修改、不替其宣称完成或验证通过；主界面仍引用原 downloader，新增文件存在不等于已完成集成 |
| 测试 | 上游 `test/widget_test.dart` 为计数器模板；MyApp 是 ConsumerWidget，实际 main 包含 ProviderScope | 测试直接 pump MyApp，缺 ProviderScope，且查找 0/1/+ 与业务界面不符，预期需修正；本次未运行，不能报通过。`RunnerTests` 只有空示例 |
| 依赖兼容 | Dart `^3.8.1`；archive、xml、Dio、文件插件等有锁文件 | Dart 下限不保证 Flutter API 兼容（如 UI 的 SnackBar.persist）；需选定 Flutter 版本并实际 analyze/test/build |
| iOS | 工程/Workspace/Swift 注册模板存在 | 仅有骨架不等于可安装应用；网络、文件、后台、签名与插件集成见 IOS_BUILD.md |

## 4. 原 EPUB 缺陷（不代表新模块状态）

审阅 `lib/core/epub_builder.dart`：

1. `mimetype` 虽首先加入，但用 `ArchiveFile.mode = 0` 声称不压缩。mode 是文件模式而不是 ZIP compression method，不能据此保证 EPUB 要求的首条目 STORE；必须检查实际 ZIP local header/压缩方法，并使用 archive 对应的存储设置。
2. `_createChapterXhtml` 先 `_escapeXml(para)` 再交给 XML builder 文本节点，存在二次转义（例如 `&` 显示为字面量 `&amp;`）问题；需包含 `<>&` 等字符的往返测试。
3. CSS 引用 `../fonts/HarmonyOS_Sans_SC_Regular.woff`，资源构建未加入该字体，也无对应 manifest 项。App 内 TTF 并不会自动成为 EPUB 资源；嵌入字体还须单独验证许可。
4. 封面数据固定保存为 `cover.jpg` 并声明 `image/jpeg`，没有实际格式嗅探；PNG/WebP 等会造成媒体类型不匹配。无封面时仍生成空 cover.xhtml 并加入 spine/NCX。
5. OPF 为 2.0，未生成 EPUB 3 nav.xhtml、3.0 元数据（如 modified）；这是相对 EPUB 3 目标的差距，不应说 EPUB 2 本身非法。identifier 声明 UUID scheme 而调用传入 `book-<id>`，需一致化。
6. 同文件还重复定义 BookDownloader，并与另一个 downloader 相互引用，增加维护/分析风险；不能仅凭这一点断言一定编译失败。
7. 尚无本次 Dart 运行产物、EPUBCheck 结果或 Apple Books 真机验证。后续需检查容器、manifest/spine/导航链接、Unicode、空章/缺章、封面类型、长篇内存和实际阅读顺序。

## 5. 本次环境检查与结果边界

- Python `platform.platform()`：`iOS-27.2-iPhone14,2-arm64-64bit`，非 macOS Xcode 构建宿主。
- 受管 shell 可运行 Python 3（实际完成备份/字节比较）与 `scripting-ts`（完成 Git 元数据查询）。原生 Git 二进制不可由此假定存在；仓库 Git 数据由 isomorphic-git 存于 App Group，工作区无 `.git` 不等于无本地仓库。
- `flutter --version`、`xcodebuild -version` 均实际返回 127 / Command not found。
- Python `shutil.which` 对 python3/sh/bash/git/curl/flutter/dart/xcodebuild/xcrun/pod/codesign/security 均返回 None；连已实测能运行的 Python 也如此，说明该沙箱 PATH 探测不能等同宿主能力。`sh -c 'command -v …'` 探测返回 127、无输出，不能视为完整工具清单。本次没有验证 curl 的 TLS 能力。
- 本会话没有可调用的 subagent 工具，独立工具探测使用并行调用；审计为单代理检查，不冒称独立复核。
- **未执行 Flutter analyze/test、Pod 解析、Xcode 编译、签名、IPA 导出、EPUBCheck 或真机测试。没有完成 IPA。** 构建脚本只是待 macOS 执行的可复现入口；语法检查结果与真实构建必须分开记录。

### 本次交付复核

`sh -n qimao-enhanced/tool/build_ios.sh` 在受管 shell 返回 0（仅语法检查，不是 macOS 构建验证）。脚本已设可执行权限。本次写操作仅涉及本任务三份文件；结束时与开始备份比较发现 `lib/enhanced/epub3_exporter.dart` 已变化，并出现其他新增模块/测试/文档，符合并行开发中的工作区状态。这些不是本次写入，未覆盖、回滚或纳入本次功能验收；不能将整个工作区差异声称为“只有三份文件”。

发布门槛：可信来源复核 → 内容/API 授权确认 → 第三方许可清单 → 离线回归和静态分析 → macOS 无签名编译 → 配置签名导出 → 真机验证。不得跳过失败步骤或以空产物/旧 IPA 报告成功。
