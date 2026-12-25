# 猫番 · 构建、安装与现存产物

[首页](../README.md) · [项目交接](HANDOVER.md) · [验收结果](../TEST_REPORT.md)

## 冻结前的最后一份 iOS 构建

| 项目 | 核对结果 |
| --- | --- |
| 应用 | 猫番 MaoFan · `cn.staredges.swiftcat` |
| 版本与构建号 | `3.0.0` · `202612035`。仅凭版本号不能区分历史候选包。 |
| 应用提交 | [08e8ad753ace5b10a2fc796655eb86c2208e0cfa](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/08e8ad753ace5b10a2fc796655eb86c2208e0cfa)，来自 [PR #4](https://github.com/Darkspace-As/qimao-downloader-enhanced/pull/4) |
| 编译 | 2026-12-25 · [iOS 26 development candidate](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992858) · Xcode 26.3，iPhoneOS 26.2 SDK，最低系统声明 iOS 13.0 |
| 产物 | `MaoFan.ipa`，iPhoneOS Release，24,480,922 字节，未签名。未验证真机安装。 |
| SHA-256 | `f21a9260a9d2c400585201d34917fedf4962c3ed562ae70301cab321f0b74646` |
| 记录 | [原 IPA 清单](archive/08e8ad7/manifest.json) · [原交付目录 13 项摘要](archive/08e8ad7/delivery-sha256.txt) · [模拟器与性能记录](archive/08e8ad7/README.md) |

原交付工作区中，仓库位于 `work/maofan/`，IPA 保存在同一工作区的 `outputs/round14/MaoFan-08e8ad7/MaoFan.ipa`，完整包位于 `outputs/round14/MaoFan-08e8ad7-Delivery.zip`。压缩包 SHA-256 为 `3183ade64d8c4b6eb21802b7266d960f68d4d22134462100838be0d3decfebe9`。这些路径在 Git 仓库外，克隆仓库不会取得二进制文件。

[原 GitHub Actions 附件](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51802992858/artifacts/17855668112) 需要相应访问权限，归档时平台显示将于 2027-01-08 15:11 UTC 到期。过期后以原交付副本和摘要核对。该构建没有对应的新 Release。此次文档归档提交没有重新编译。

**安装限制**　未签名 IPA 无法直接安装至普通 iPhone 或 iPad。模拟器运行的是单独编译的 Debug 程序。设备安装须在获准的签名环境下配置匹配的团队、证书与描述文件，并核对标识及权限。尚无真机运行或 Apple Books 的验收结论，见 [已知问题](KNOWN_ISSUES.md)。

## 恢复开发后的本地环境

以下命令只供明确恢复后使用。先检查 [工具链锁文件](../pubspec.lock) 和 [工作流](../.github/workflows/)。复现时使用 Flutter **3.38.3 stable** 自带 Dart **3.10.1**，保留 [pubspec.yaml](../pubspec.yaml) 的包名和平台标识。iOS 编译需要 macOS、Xcode 26 系列与对应 SDK、CocoaPods。运行模拟器另需相应运行时。旧系统兼容性要单独验证。

在仓库根目录执行，先确认锁文件保持不变。

```sh
flutter --version
flutter pub get --enforce-lockfile
git diff --exit-code -- pubspec.lock
flutter analyze --no-pub
flutter test --no-pub
```

### 运行与构建

先用 `flutter devices` 找到目标模拟器，在设备列表中选取目标，运行正常入口。签名配置只保存在受控环境。

```sh
flutter devices
flutter run -t lib/main.dart
```

如需再现未签名构建，核对 SDK 并确认原有交付包已单独保存。脚本会拒绝覆盖已有的候选目录。在 Mac 执行下列步骤。

```sh
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
flutter build ios --release --no-codesign
sh tool/package_ios_candidate.sh
```

本地构建目录为 `build/ios/iphoneos/Runner.app`。[打包脚本](../tool/package_ios_candidate.sh) 输出到 `dist/ios-candidate/`。[iOS 工作流](../.github/workflows/ios-development.yml) 另行重命名 IPA、写清单、归档源码及计算摘要。签名安装可在配置好团队的 Xcode 中打开 `ios/Runner.xcworkspace`，选择真实设备执行。签名后重新记录文件摘要。

### 专项与样书校验

使用 Bash 或兼容环境，准备 Python 3、Java、curl、unzip、sha256sum 和临时空间。校验脚本需要网络以下载指定的 EPUBCheck 5.4.0。使用干净的样本输出目录，禁止指向私人书库。

```sh
flutter test test/rc15_supplement_scale_test.dart --dart-define=RC15_CHAPTERS=4000
flutter test test/long_review_scale_test.dart --dart-define=LONG_REVIEW_SCALE=10000
python3 tool/test_check_epub.py
python3 tool/test_fetch_qimao_reviews.py
python3 tool/test_simulator_smoke.py
dart run tool/export_download_sample.dart build/epub-samples
flutter test test/rc17_incremental_epub_test.dart --dart-define=RC18_SAMPLE_DIR=build/epub-samples
flutter test test/unified_tasks_test.dart --dart-define=MAOFAN_SAMPLE_DIR=build/epub-samples
MAOFAN_REQUIRE_RESUME=1 RC18_REQUIRE_INCREMENTAL=1 sh tool/validate_epub_samples.sh build/epub-samples
```

BookCraft 核心库往返采用 [验证工作流](../.github/workflows/ci.yml) 中固定的 `08cf7f2` 和 [Swift 测试](../tool/BookCraftImportTests.swift)。模拟器入口 [simulator_smoke.dart](../tool/simulator_smoke.dart) 使用合成数据，见 [模拟器工作流](../.github/workflows/reader-acceptance.yml)。单独保留正常启动、获准来源、真机和阅读软件的验收结果。
