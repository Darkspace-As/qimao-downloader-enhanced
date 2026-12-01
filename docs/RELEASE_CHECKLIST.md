# v2.0.0 稳定版验收清单

更新：2026-12-01。当前为联合开发候选，尚未正式发行。

## 已验证的候选基线

- PR #1 head: `c7b296a8d42348ed3a2503db7ef90fa40c4e4c9d`。
- [Flutter validation #138](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364347)：严格锁文件通过，0 个静态分析问题，157 项 Flutter 测试、3 项 Python 测试全部通过。
- [Build candidate apps #8](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294)：严格门禁、iPhoneOS 编译、无签名打包、ZIP 完整性检查及归档成功；其他平台跳过。
- [Actions artifact](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/46604364294/artifacts/15464833721)：预计 2026-12-15 到期。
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
