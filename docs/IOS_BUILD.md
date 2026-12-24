# iOS 构建与验收

> **历史记录。开发分支以[当前交接](CODEX_HANDOFF.md)及相同 SHA 的 Actions 结果为准。**：2026-12-01 实际验收：CI #138 严格锁文件通过、0 分析问题、157 项 Flutter 与 3 项 Python 测试通过；构建 #8 iPhoneOS 编译、无签名 IPA 包装及上传成功。产物内仍为 1.1.0+202602050，未签名、未真机安装；详细下载链接、SHA-256、部分来源核验及剩余发布门禁见 [稳定版验收清单](RELEASE_CHECKLIST.md)。其他平台构建未执行，独立 EPUBCheck 与 Apple Books 仍待验证。


2026-11-24；本次新增构建说明与脚本，未修改 iOS 工程或他人新模块。本作品依据 SSLA v1.0 或后续版本授权，仅限非商业用途；保留原项目 shing-yu/swiftcat-downloader-flutter 的作者与许可证信息。来源/授权限制见 [AUDIT.md](AUDIT.md)。

## 当前状态

这是基于 `1aad711` 源码快照的工作区，本地 baseline 为 `03b99b340d06346df006c84651911eb404e524a0`，分支 `enhancement/offline-export`，不是完整 Git 克隆。原获取时 clone 超时、curl 缺 CA 使用 `-k`，来源未认证，发布前应可信重取并核对。

**当前没有完成 IPA，也没有执行 Flutter 分析、测试或 iOS 编译。** 本机是 iOS 27.2 / arm64 的 Scripting 沙箱，`flutter` 和 `xcodebuild` 实测不可用（127）。Python 与受管 TypeScript/Git 工具可用，不代表有 Flutter SDK、macOS、Xcode、CocoaPods 或签名能力。详细环境证据见 AUDIT.md。

## macOS 前置条件

1. 准备 Mac 和完整 Xcode（不是只有 Command Line Tools），选择正确 Developer 目录，完成许可接受/首次启动组件安装，安装 iPhoneOS SDK。
2. 安装 Flutter stable 的一个明确版本，其 Dart 满足 `^3.8.1`。记录 `flutter --version`、`flutter doctor -v`、`xcodebuild -version`、`xcrun --sdk iphoneos --show-sdk-path` 输出。版本满足 Dart 下限不保证本项目全部 Flutter API 可用；以实际分析结果为准。
3. 保留 `pubspec.lock`，运行 `flutter pub get` 后审查锁文件变化，不为绕过失败盲目升级。逐个核验文件插件等实际锁定版本的 iOS 支持、最低系统版本、隐私清单和原生依赖。
4. 当前 `ios/` 没有 Podfile/Podfile.lock；不能因此认定插件已集成，也不应盲目执行 pod install。按所选 Flutter 版本核实 CocoaPods 或 Swift Package Manager 集成。若需 CocoaPods，安装兼容 Ruby/CocoaPods 并在独立分支生成/审查配置；如需 `flutter create --platforms=ios .` 补骨架，先备份并评审差异，不能覆盖他人代码。本次脚本不会自动重建工程。
5. 工程 `IPHONEOS_DEPLOYMENT_TARGET = 12.0` 是原配置，不是插件兼容性承诺；应按 Flutter 与所有原生插件要求统一 target、工程/Pod/SPM 设置，并在目标最低系统验证。

## 平台要求与差距

### 网络

- API 常量使用 HTTPS；返回的封面/下载 URL、重定向、TLS 证书和域名仍须验证。Info.plist 未配置 ATS 放行；保持安全默认，不增加 `NSAllowsArbitraryLoads`，不关闭证书验证，不把获取快照用过的 `-k` 延续到 App。
- 普通互联网请求不需要 Android INTERNET 权限，也不应为网络下载索要相册/全盘权限。仅确实使用本地网络等受保护能力时添加相应用途声明。
- 当前 Dio 调用未见统一超时/取消/重试与后台持久化策略；需离线 mock 覆盖错误、取消、未知长度、断网与磁盘不足。不以在线测试为由扩大授权不明的 `is_vip`/解密访问。

### 文件与分享

- UI 的 iOS 分支使用 `getApplicationDocumentsDirectory()`；不是 Android `/storage/emulated/0/Download`。Info.plist 已有 `UIFileSharingEnabled` 和 `LSSupportsOpeningDocumentsInPlace`。
- 这些键不等于实现完整分享面板或任意目录写入，也不保证所有文件提供者可用。应实测“文件”App 可见性、打开 EPUB/TXT、取消导出、外部文件提供者和安全作用域访问（如后续增加文档选择器）。
- 普通沙箱 Documents 写入无需广泛存储授权；Android permission_handler 分支不能搬到 iOS。共享 Documents 会暴露其中所有文件，临时内容/凭据不要放入其中。
- 当前同名覆盖、分章重名和重复目录、缺章提示、临时文件清理/原子写入均需验收；较大可再生成缓存应考虑备份排除与磁盘占用。`OpenFile.open` 的插件支持和返回错误仍需真机验证。

### 后台和生命周期

- AppDelegate 仅注册插件，Info.plist 未声明 UIBackgroundModes，也未见原生后台 URLSession/BGTask 集成。现有 Dart/Dio 前台任务不能承诺锁屏、挂起、被杀后继续下载。
- 先明确“保持前台”的限制，测试切后台/锁屏/进程终止后的状态恢复与残留文件。若确需后台传输，应另行设计合规的原生后台 session 和状态持久化，不能只添加后台模式或滥用音频模式保活。

### 签名与分发

- 现有 Bundle ID `cn.staredges.swiftcat`、默认签名 identity 与 Automatic 设置不是用户的可用签名配置；未见 DEVELOPMENT_TEAM。正式构建需使用有权控制且唯一的 Bundle ID、正确 Team、证书和 provisioning profile。
- `--no-codesign` 只生成无签名设备 `.app`；不能安装到普通真机，不能声称完成 IPA、TestFlight 或 App Store 发布。
- IPA 导出需要与 Xcode 版本及分发方式相符的 ExportOptions.plist、有效签名身份/描述文件、匹配的 entitlements。Ad Hoc/Development 还须满足设备注册要求。不要在仓库放私钥、证书密码或凭据。
- 核查隐私清单/Required Reason APIs、第三方 SDK、内容许可、SSLA 非商业限制及商店规则。加密库用途/出口合规声明须按实际功能确认，不可随意标为豁免。

## 执行方式

在可信 macOS 工作副本中：

```sh
# 必选：依赖解析 → analyze → test → release 无签名编译
sh tool/build_ios.sh

# 可选：在上述流程全部成功后，进一步签名归档和导出 IPA
sh tool/build_ios.sh --export-options /absolute/path/ExportOptions.plist
```

脚本支持含空格的路径、严格失败退出、不跳过 analyze/test；其顺序是：

```text
宿主/工具/参数检查
flutter pub get
flutter analyze
flutter test
flutter build ios --release --no-codesign
[提供 ExportOptions 才执行] flutter build ipa --release --export-options-plist=...
```

ExportOptions 的 plist 语法会先检查，但其签名语义由 Xcode 验证。脚本不创建签名材料、不自动接受许可、不自动更改 Bundle ID/Team、不修改新模块、不调用业务下载接口。导出前若已有 `build/ios/ipa` 或 `build/ios/archive` 会失败，须自行移走旧产物再重跑，避免把旧 IPA 误报成功。默认不生成 IPA；可选导出后也仅确认存在非空 IPA，不等于完成签名审计、安装或上架。

原上游 widget test 是与实际应用不符的计数器模板，且缺少 ProviderScope；很可能阻断测试。应交由对应模块开发者修复并增加离线测试，**不能删除测试、屏蔽错误或改脚本绕过门禁**。本次未触碰任何现有测试。

## 验收记录模板（当前均待执行）

- Mac/系统/Xcode/Flutter/Dart/CocoaPods 或 SPM 版本、SDK、锁文件摘要。
- `flutter analyze` 退出码与完整日志；`flutter test` 测试数/失败项与日志。
- 无签名 build 退出码、Runner.app 路径及构建时间。
- 可选 IPA：导出命令退出码、xcarchive/IPA 路径、大小/哈希、Bundle ID/Team/分发类型；检查 codesign 与 provisioning 一致性，不公开私密材料。
- 真机：安装启动、最低系统、离线合法样本导出、文件/分享、Apple Books 阅读、锁屏/断网/磁盘不足/取消/大书内存；EPUBCheck 结果单列。
- 来源认证、依赖与资产许可证、内容授权清单。**依赖许可尚未逐个获取，当前不能出具完整合规结论。**
