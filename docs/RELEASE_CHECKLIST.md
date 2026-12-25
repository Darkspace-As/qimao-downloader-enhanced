> 本页为旧候选版记录，当前产物见[构建说明](BUILD.md)。 [当前冻结与交接](HANDOVER.md)

# v3.0.0 EPUB First + 前置扉页验收

## 当前已验证基线（新增扉页前）

- [CI #288](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164814) / head `81ffbd7`：178 Flutter tests、0 analyzer issues、3 Python tests；六种实际 EPUB 均通过官方 EPUBCheck 5.4.0（0 fatal/error/warning/info）。原生配置与历史磁盘测试通过。
- [Build #73](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164930)：iOS 构建成功。[无签名 IPA 归档的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46618164930)（旧附件 15470883630 已失效），非新增扉页版。其他平台跳过。
- [项目结构与扉页审计](PROJECT_STRUCTURE_AUDIT.md)。已写入三个扉页模板、真实字段与封面复用、文案/显示开关、旧配置兼容、本书资料补充、三个回归测试、六本带扉页样本生成。新提交须重新验证全部门禁。

## 正式发布仍未完成

- [ ] 新扉页提交完整 CI / EPUBCheck 与 IPA 构建。
- [ ] iPhone/iPad 签名安装与 Apple Books 真机检查。
- [ ] 已授权在线正文、书评、段评、图片来源及完整许可/安全审计。
- [ ] 最终版本号、合并与正式发行（未将候选包冒称正式版）。

---

## 早期验收记录（保留历史）

# EPUB First v3.0.0 候选验收清单

## 最新已验证基线（2026-12-01）

- Head: `1e45cc9e347c33485828a4478d30dfee52927ef6`。
- [Flutter validation #273](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46617365104)：锁文件通过、静态分析 0 问题、175/175 Flutter 测试、3 项 Python 测试、六本实际 EPUB 结构检查全部通过。
- [六本 EPUB 样本的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46617365104)（旧附件 15470653191 已失效）：真实构建归档 32221 bytes，SHA256 a2fda4af15c511bdaebeaba5702d31e23f1e356e8b3c68141ddfd0e5075c21a6，2026-12-15 09:33:31 UTC 到期。仅原创测试数据和占位图片。
- [Build candidate apps #67](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46617365144)：候选校验已成功；截至本次查看 iOS 编译仍在执行，不能当作已生成的新 IPA。

## 本轮新增验收门禁

- [x] 已验证样本 ZIP mimetype 无额外字段，资源清单、目录及脚注引用通过内部检查。
- [x] 六种段评标记生成真实 EPUB 文件。
- [ ] 独立 EPUBCheck 5.4.0（官方固定版本 HTTPS 分发；记录下载 SHA256，尚无独立已核实的预期摘要）。CI 已新增执行及 JSON 报告保存，warning/error 均阻断候选构建；新结果尚未取得。
- [ ] 新增原生设置读取/写入/替换/损坏文件处理以及历史检查点实际磁盘测试，待 CI 验证。
- [ ] iPhone/iPad Apple Books：书评目录、双向段评跳转、图片、六种气泡、字体及夜间阅读。
- [ ] iOS 真机：下载配置重启保留、章节范围、文件编号与保存、历史状态及权限；不把原生目录离线测试当成真机通过。
- [ ] 已授权的真实在线评论、正文及插图来源和许可；无来源时不能宣称实现用户核心目标，不生成虚假评论。
- [ ] 正式版本号、签名身份、完整来源/许可审计、最终 CI、真机验证、Release notes、合并和发布。仍保留同一开发分支和 PR #1。

## 历史基线（v2.0.0，以下仅为历史证据）

更新：2026-12-01。当前为联合开发候选，尚未正式发行。

## 已验证的候选基线

- PR #1 head: `c7b296a8d42348ed3a2503db7ef90fa40c4e4c9d`。
- [Flutter validation #138](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364347)：严格锁文件通过，0 个静态分析问题，157 项 Flutter 测试、3 项 Python 测试全部通过。
- [Build candidate apps #8](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294)：严格门禁、iPhoneOS 编译、无签名打包、ZIP 完整性检查及归档成功；其他平台跳过。
- [Actions artifact的运行记录](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294)（旧附件 15464833721 已失效，原预计到期日为 2026-12-15）。
- IPA 实际字节数 21071912；SHA256 `8fce7ae9b958d69abf058452a96809d9a8574c5e98a4b8202a21227322af1693`。
- manifest 记录的构建 checkout commit：`27e2d062bfb023735981ac0b63310c8d8f557b95`（PR 构建上下文，不等同于 head）。
- 包内版本 1.1.0、build 202602050、Bundle ID cn.staredges.swiftcat；未签名，未安装。不能当作 v2.0.0 正式包。

## 来源核验（部分完成）

通过 GitHub 上游仓库查询确认原始快照提交 [1aad711](https://github.com/shing-yu/swiftcat-downloader-flutter/commit/1aad711316d065ac08dd6ec6b53c2c388b9b9529) 存在。与本仓库 main 基线 6a9cd9c66aa2bbaaffc8f059ca329685c1410ad7 对比下列 Git blob：

| 文件 | 相同 Git blob SHA |
| --- | --- |
| LICENSE.md | f0f14fcd0f5836cd8466beab4d5b0aa200d94ff9 |
| lib/core/book_downloader.dart | c38c2a1496469f9ee1212f0469337954afc20fe5 |
| lib/models/book.dart | 5b63835fe5539d70d65fa818d823e5716ac541d3 |
| lib/providers/book_provider.dart | d39050371c182f387bc3c86de7c63f13ae5524e5 |
| pubspec.yaml | 4fb902336a716af392ac92fd8ee25c528104d360 |
| lib/main.dart | 83b5e4a63695d261cb5413148782fcc8be0d6a3a |

六个文件一致，仅证明抽样文件与上游基线一致；不替代完整树、二进制资产、依赖及网络访问授权审核。

## 发布门禁

- [x] 官方锁文件严格检查。
- [x] 静态分析无问题及完整离线测试通过（上述候选基线）。
- [x] iPhoneOS 无签名编译、归档校验与产物上传。
- [x] 上游提交存在、六个核心基线文件比对。
- [ ] 最终提交重新验证 CI。
- [ ] 完整来源树与资产、字体、117 项锁定依赖的许可和必要归属清单；SSLA 原作者署名与非商业限制。
- [ ] 原网络内容接口授权核实，必要时移除不符合授权的联网功能。
- [ ] 使用有权控制的 Bundle ID、签名身份和匹配描述文件；安全检查、真机安装（不提交证书或凭据）。
- [ ] iPhone/iPad 真机：启动、主题与布局、文件选择/导出、书库迁移、备份恢复、重启阅读进度、任务异常恢复及长书性能。
- [ ] 独立 EPUBCheck 与 Apple Books 阅读验证；不把 Python 自测当成 EPUBCheck。
- [ ] 确定正式版本号与 build，重新构建对应提交并核验 manifest。
- [ ] 确认回滚策略、完整 Release notes 后再合并 main、建立 tag 并发布符合许可的产物。

## 明确范围

SQLite v3 书库、独立评论、导出任务、阅读状态、50 MB 未加密书库备份为本轮实现。暂不提供原联网下载的队列整合、系统后台下载、在线评论、直接 EPUB 导入、整机备份、全局配置备份及云同步。其他平台的源码存在不等于构建通过。
