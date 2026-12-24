# CI 与构建候选产物

> **历史记录。开发分支以[当前交接](CODEX_HANDOFF.md)及相同 SHA 的 Actions 结果为准。**：2026-12-01 实际验收：CI #138 严格锁文件通过、0 分析问题、157 项 Flutter 与 3 项 Python 测试通过；构建 #8 iPhoneOS 编译、无签名 IPA 包装及上传成功。产物内仍为 1.1.0+202602050，未签名、未真机安装；详细下载链接、SHA-256、部分来源核验及剩余发布门禁见 [稳定版验收清单](RELEASE_CHECKLIST.md)。其他平台构建未执行，独立 EPUBCheck 与 Apple Books 仍待验证。


更新：2026-12-01。SSLA v1.0 或后续版本，仅限非商业使用。

## 开发分支

后续开发统一使用 dev/v1.1.1-stabilization，不为每个版本创建新分支。main 保留为稳定基线。当前版本号保持不变，直到候选通过验收。

## CI 验证

开发分支推送及 PR 触发 Flutter validation。Flutter 固定 3.38.3，使用官方 pub.dev。2026-12-01 首次 PR CI #4 的锁文件门禁失败（预计 104 个依赖变化）；Python 检查器 3 项测试通过，Flutter 分析及测试未执行。旧锁文件指向镜像且解析结果变化，不能仅替换域名或凭日志伪造哈希。

新 CI 会先运行普通 pub get，以便保存候选 pubspec.lock 和显示差异，并继续诊断 analyze/test。只要锁文件有差异，整个 CI 仍然失败。候选锁文件从 Actions artifact 下载，逐项审查版本、来源、哈希及许可再提交，随后以 --enforce-lockfile 验证。

## 构建候选

GitHub Actions → Build candidate apps → Run workflow（工作流在默认分支可用后，或已有同名工作流可选目标分支）→ 选择现有开发分支 → platform: ios（默认）或 all。v* 标签也触发多平台候选构建。不要为测试随意创建发布标签。

所有构建先通过严格锁文件、Flutter analyze、Flutter test 和 Python 检查器。各平台重新解析时继续使用严格锁文件。iOS 使用 macOS runner，执行 flutter build ios --release --no-codesign，然后调用 sh tool/package_ios_candidate.sh。

产物 dist/ios-candidate/：
- qimao-ios-unsigned.ipa：未签名设备包，不是可直接安装的 IPA。
- SHA256SUMS：完整文件 SHA-256。
- manifest.json：实际 bundle 版本、build、ID、Git commit、大小、哈希及未验证签名/安装状态。

Actions 保存候选产物 14 天。下载后须检查来源与哈希，并使用有权控制的 Bundle ID、合法签名和匹配描述文件。ZIP 完整性不等于代码签名或真机验收。Android 全平台构建需要现有合法签名 Secrets；不在仓库提交证书或密码。

## 发布门禁

本流程不自动创建公开 GitHub Release，也不绕过现有授权与来源审核。仅在依赖许可、原内容访问授权、编译测试、iOS 签名及设备验收通过后创建正式版本。未完成前仅视为开发候选。

本次尚未运行新构建脚本或验证真实 IPA。


## 2026-12-01 联合阶段更新

CI #78 通过 152 项 Flutter 测试与 3 项 Python 测试，但旧锁文件与静态分析失败。现已将该轮实际生成的 pub.dev 锁文件通过完整 Git diff 重建并确认 Git blob 为 b6d9cef4971bcc7bea6d8986e3466402ce7f1c5d；依赖版本和哈希没有手工猜测。此锁文件要求 Flutter >=3.38.0、Dart >=3.10.0，CI 固定 Flutter 3.38.3。下一轮仍必须通过 --enforce-lockfile，不等于完整第三方许可审核。

Build candidate apps 现也由 main 的 PR 触发，仅运行严格验证和 iOS 构建；全平台仍仅由 v* 标签或手动选择 all 触发。iOS 新增 Podfile，最低部署目标 13.0；macOS runner 记录 Xcode、CocoaPods 版本，成功后才归档 IPA、SHA256SUMS 和 manifest.json。当前未取得实际构建结果；没有签名、真机或公开发行确认。
