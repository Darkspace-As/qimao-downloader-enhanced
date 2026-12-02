# 书屿 BookIsle 品牌更新

RC13 开发阶段统一更名为书屿（BookIsle），适用于七猫与番茄等小说来源。iOS、Android、Web 显示书屿，macOS、Linux 与 Windows 文件属性使用 BookIsle 或书屿。应用首页、关于页面、诊断导出文件名、README 与界面回归同步更新。保留原仓库名称、Dart 包名、Bundle ID、Android applicationId、历史文件目录、设置和旧发行资产名以避免不必要的数据迁移。来源平台名称仍准确标为七猫/番茄，不将来源标识伪装为新品牌。现有电子书不重写。此次不构建、不发行。

## 图标与构建配置

原创图标：深青绿渐变背景、米白展开书页、暖杏书签。替换 iOS/iPadOS 全尺寸 AppIcon、Android 两组 mipmap 资源、macOS 全尺寸、Web 图标和 favicon、Windows ICO、应用内 assets/logo.png。`node tool/generate_bookisle_icons.mjs` 可重建同一几何图标。已同步 macOS Xcode product reference、scheme 和 test host，避免新旧 .app 名称冲突。生成资源为不透明 RGB PNG；原仓库和已有版本文件保持不变。尚未执行工程测试或 IPA 构建。
