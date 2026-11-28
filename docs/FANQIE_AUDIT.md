# Fanqie-novel-Downloader 公开资料审计

审计时间：2026-11-24（Asia/Shanghai）。目标：https://github.com/POf-L/Fanqie-novel-Downloader 。

## 1. 结论摘要

- **适合作为产品功能参考，不是可直接移植的公开应用源码库。** `CONTRIBUTING.md` 第 3–4 行明确说“应用源码不在本仓库”；公开内容是发布调度、Issue 管理、辅助脚本和测试。
- **未发现项目自身的明确开源许可。** 当前完整树中没有 LICENSE / COPYING / NOTICE 类文件，GitHub 元数据 `license` 为 `null`。不能据此认定 MIT、Apache 或其他开源授权，更不能把“免费提供”理解为允许复制、修改、商业集成或再分发全部代码与素材。
- **存在第三方许可证附件，但它只授权所列组件。** 已下载 Release 的 `THIRD_PARTY_LICENSES.html`；其开头明确限定为本软件使用的开源组件，不是整个应用的许可证。
- 搜索、单本多章下载、TXT/EPUB、离线阅读、书架、WebDAV、漫画/短剧和听书等属于**维护者公开声明**，本次没有运行应用或验证真实上游功能。
- **证据可信度限制：当前环境缺少 CA 链，最终下载跳过了 TLS 证书校验。** 已保存文件摘要及提交固定快照；这些可检查本地一致性，不能替代来源真实性认证。正式合规决定前应在可信 TLS 环境复核。

## 2. 取证范围与方法

使用 curl 获取仓库元数据，Python 下载公开 GitHub API、codeload 提交 ZIP 和一个纯文档 Release 附件。未使用认证凭据、未访问私有源码、未下载或执行安装包、未执行仓库程序及测试、未修改主项目或 scripts 项目目录。仅创建工作区 `fanqie-reference/` 和本报告。

固定默认分支 `main` 提交：

`a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc`

- [固定目录树](https://github.com/POf-L/Fanqie-novel-Downloader/tree/a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc)
- [固定 README](https://github.com/POf-L/Fanqie-novel-Downloader/blob/a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc/README.md)
- [固定贡献指南](https://github.com/POf-L/Fanqie-novel-Downloader/blob/a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc/CONTRIBUTING.md)
- [固定构建工作流](https://github.com/POf-L/Fanqie-novel-Downloader/blob/a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc/.github/workflows/build-release.yml)

Git tree 返回 `truncated: false`。解压后的 58 个文件逐个按 Git blob SHA-1 与目录树比对，全部一致。ZIP SHA-256：`8cc2e412b823d38d3bde89417735ca5a75449bd59675c5bce3b1779a9fca1f1f`。

本次只覆盖该提交及发布列表前 10 条、分支列表第一页（返回 main）、标签列表前 100 条；**没有穷尽历史提交、所有标签、旧版许可证或安装包内条款**，不作“历史上从未开放源码”的结论。没有可用的子代理工具，本次用 Python 并行采集并做本地交叉核验。

## 3. 仓库结构与源码可用性

| 路径 | 文件数 | 可验证用途 |
|---|---:|---|
| `.github/` | 12 | Actions 工作流、Issue 表单、PR 模板 |
| `scripts/` | 20 | 发布资产整理、更新元数据、跨平台打包辅助、Issue 自动处理等 |
| `tests/` | 16 | 上述公开辅助脚本与工作流的测试文件；不是应用业务测试全集 |
| `docs/images/` | 4 | Logo 与三张演示截图 |
| 根目录 | 6 | README、CONTRIBUTING、SECURITY 和三个点配置文件 |

证据：`fanqie-reference/tree.json`、`tree-paths.txt`、`snapshot-verification.json`。

当前树没有应用 `src/`、`src-tauri/`、`Cargo.toml`、`package.json`，不能仅依赖此快照编译完整客户端。这个结论并不是仅凭目录名称推断：

1. `CONTRIBUTING.md:3–4`：明确定位为 Issue、发布说明和 Actions 调度仓库，不接受应用行为修改 PR。
2. `CONTRIBUTING.md:94–95`：要求不要提交任何应用源码快照。
3. `.github/workflows/build-release.yml:62–63`：配置 `PRIVATE_SOURCE_REPOSITORY: "POf-L/Fanqie-novel-Downloader-tauri"`、`PRIVATE_SOURCE_PATH: "private-src"`。
4. 同文件 `103–119`：校验 `secrets.PRIVATE_SOURCE_TOKEN`，再执行 “Checkout private Tauri source”。
5. `SECURITY.md:5–7`：范围是发布产物、更新元数据、Issue 和构建发布工作流。

因此可静态研究公开发布工具的组织方式，但**不能审计应用实际接口、请求签名、章节处理、下载实现、阅读器源码、账号数据处理与依赖全集**。Tauri/Rust 构建路径有工作流证据，具体前端实现不应猜测。GitHub 自动生成的 Source code ZIP 也不能被当作私有应用源码。

## 4. 有证据的功能参考

下表“声明”均来自固定 README，不是本次运行验证。可以据此制定独立实现的需求，但不要直接复制未获授权的代码、Logo、截图或完整文案。

| 功能参考 | 证据 | 边界与参考价值 |
|---|---|---|
| 小说搜索 → 详情 → 目录/章节 → 在线阅读 | README:25、31 | 可参考阅读主流程；无公开实现可验证真实接口 |
| 单本下载与 TXT / EPUB 导出 | README:31、38 | 可在一本内选多章；明确不支持一次批量下载多本/多部 |
| 离线阅读、本地 TXT / EPUB 导入 | README:25、32 | 可优先独立实现本地导入与阅读，减少上游依赖 |
| 翻页/滚动、紧凑控件、字号和外观 | README:32 | 交互能力声明，不代表公开了排版算法 |
| 书架、进度、阅读历史 | README:33 | 可参考本地数据模型与状态持久化需求 |
| 本地备份/恢复及可选 WebDAV | README:33、96；CONTRIBUTING:76 | WebDAV 默认关闭、连接用户自己的服务器；已下载 TXT/EPUB 需另行复制，不是完整书籍自动迁移 |
| 漫画与短剧浏览、在线播放/缓存/下载 | README:34、38 | 依具体内容与平台变化；同一部剧可多集操作，不等于跨剧批量下载 |
| 有声书、AI 音色、系统朗读 | README:35 | 作品、账号与设备会影响可用性；不能认定全部离线或免费 |
| 中文、英语、俄语；浅色/深色 | README:36 | 可参考国际化与主题切换需求 |
| 桌面/移动自适应界面 | README:25、43–54 | 截图为 Chromium 演示构建和本地测试数据，不是真实原生设备/线上账号实测 |
| 可选保存目录 | README:89 | 可访问范围取决于设备权限与系统 |
| 诊断日志导出与脱敏 | README:102；CONTRIBUTING:24–37、78 | 日志始终开启；维护者称仅本地存储、用户决定导出。源码不可见，无法独立确认无遥测或脱敏完备性 |

**产品边界**（`CONTRIBUTING.md:67–79`）：不解锁付费/会员/未上架内容，不绕过权限或风控，不提供公共下载服务和共享书库，不运营云同步服务器，不自动评论/点赞/刷时长/签到，不接通用或其他平台书源。文档提及多设备轮换默认关闭且频率受限，不能解释为允许规避限速。

**上游限制**（README:27、108）：网络、账号、地区和平台接口变化可能导致功能不可用。项目免责声明不授予小说、漫画、音频或视频的版权许可。

## 5. 发布可用性与文档差异

发布列表采集到 `unsigned-v2026.11.22-202-r865`（published_at：2026-11-22T05:54:53Z），该条有 37 个附件元数据，包含 Windows、macOS、Linux、Android 和 iOS 文件，以及签名、校验清单、更新元数据和第三方许可证。

证据：[该 Release](https://github.com/POf-L/Fanqie-novel-Downloader/releases/tag/unsigned-v2026.11.22-202-r865)，本地 `releases.json` 中对应条目的 `body`、`assets`。没有单独调用 `/releases/latest`，这里不把“列表首条”当成已独立验证的 Latest 指针。

- README:62–68 声明 Windows 无 Authenticode、macOS 无 Developer ID/公证、iOS 为无 Apple 签名 IPA；Android 覆盖升级需要一致签名。
- Release 说明区分了**系统/厂商代码签名**与**项目 Minisign 更新签名**。“unsigned”不表示所有附件都无任何签名，也不表示本次验过签。
- README:54 将演示截图绑定到 `unsigned-v2026.11.20-1136-r861`。发布列表已有较新的 r865，因此截图不是最新版本实测证据。
- README:64 仅特别提及 x64 AppImage；r865 资产列表还包含 `FanqieNovelDownloader-tauri-aarch64.AppImage`。这说明平台支持应逐 Release 按实际附件确认。
- Release 的“verify 9/9 通过”和私有源码提交 `2508bfa5a10b` 是发布方声明；不等于本次复现测试，也不是本报告固定的公开仓库提交。

本次只核对附件清单并下载许可证文档；没有验证安装包完整性、恶意行为、平台启动能力或更新签名。

## 6. 许可证与复用限制

### 6.1 项目自身授权：未确认

证据链：

- `repository.json` 的 `license: null` 仅说明 GitHub 没识别出许可证，不能单独视为法律结论。
- 完整树与快照中不存在 LICENSE、COPYING、NOTICE 类文件；本地 `license-search.txt` 保存了文本许可关键词命中，主要涉及第三方许可证生成流程。
- README:108 是“免费提供，供个人学习和阅读使用”的用途与免责声明，**不是标准开源许可证，也没有清楚授予通用的代码修改/分发/商业利用权**。
- 公开贡献流程不等于授予所有公开脚本、文档、图片的开源复用权。

建议将本项目标为：**公开发布与维护仓库；应用源码未在当前仓库公开；项目自身复用授权不明确**。不要标成 MIT、Apache、GPL 项目，也不应把未找到许可描述成已证明存在明确的“禁止商用”条款。

一般而言，公开可访问和 GitHub 平台内查看/fork 的机制并不自动赋予任意站外复制、修改、分发权。法律例外与平台条款可能另有规定，但不能当成产品集成授权；这不是法律意见。

### 6.2 第三方许可证：不能替代项目许可

已保存 `fanqie-reference/THIRD_PARTY_LICENSES.html`（493,869 字节），来源为 r865 对应 Release 附件；下载地址与 SHA-256 见 `third-party-download.json`。

文档开头：“本软件使用了以下开源组件。各组件的版权归其作者所有，按下列许可证授权。”概览列出 MIT、ISC、Unicode-3.0、Apache-2.0、BSD-3-Clause、MPL-2.0、Zlib、CDLA-Permissive-2.0。

- 这些条款只对对应组件及其授权范围生效，不给项目私有代码、品牌、图片或内容资源自动授权。
- 若独立使用这些组件，应从各组件官方来源取得代码，并逐项履行版权/许可通知、NOTICE、修改说明或适用的源代码提供义务；MPL 等条件不能一概按 MIT 处理。
- 构建工作流 `141–177` 有第三方许可生成/检查逻辑，也有生成器缺失时跳过的路径。存在附件不能证明依赖清单完整、所有历史产物合规，或二进制与所列组件完全一致。

### 6.3 实际落地建议

| 计划 | 审计建议 |
|---|---|
| 写功能需求、比较交互、独立实现通用阅读能力 | 可把公开功能声明作为事实参考；使用自己的代码、美术与文案，并保留来源说明 |
| 直接拷贝 scripts/tests、README、截图或 Logo | 先取得适用于目标用途的明确许可；不要默认可复用 |
| 修改/重新打包/商业分发客户端 | 当前证据不足以确认授权，应向权利人取得书面许可并审阅安装包条款 |
| 构建完整应用或审计下载协议 | 当前公开仓库不足，需合法获得对应应用源码及依赖资料 |
| 下载、导出或分享作品 | 另行核对账号权限、平台条款和内容版权；工具可用不代表作品可再分发 |

## 7. 本地交付清单与复核

所有路径相对工作区：

- `fanqie-audit.md`：本报告。
- `fanqie-reference/repository.json`：仓库元数据。
- `fanqie-reference/commit.json`、`tree.json`：固定提交与完整目录树。
- `fanqie-reference/snapshot.zip`、`snapshot/Fanqie-novel-Downloader-a7ad4597ecc00e1a6eb5fc0b916abfba3a9e85cc/`：原始 ZIP 与解压文件。
- `fanqie-reference/releases.json`、`branches.json`、`tags.json`：限定页数的公开 API 响应。
- `fanqie-reference/download-manifest.json`：主要下载 URL、时间、字节数、SHA-256 和 TLS 状态。
- `fanqie-reference/THIRD_PARTY_LICENSES.html`、`third-party-download.json`：第三方许可附件与来源摘要。
- `fanqie-reference/tree-paths.txt`、`snapshot-verification.json`、`license-search.txt`：结构、快照一致性和许可检索证据。
- `fanqie-reference/evidence-lines.txt`：README、CONTRIBUTING、SECURITY、CI、构建工作流的逐行编号文本。
- `fanqie-reference/fetch_public.py`：本次采集脚本（显式使用未验证 TLS；再次取证时应先修复 CA 并启用验证；重新运行会获取新的 main 提交，不保证复现本次快照）。

**最终建议：以“功能需求参考、独立实现、不复制未获授权资产”为路线；若需要直接复用或分发，先补齐项目授权与源码。正式审计归档前，在具备有效 CA 的环境按本报告固定提交和 Release 重新下载、比对摘要。**
