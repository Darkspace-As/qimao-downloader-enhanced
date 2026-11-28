# 第二阶段进度记录

更新时间：2026-11-24 19:53（恢复开发检查点，非最终验收）。

## 已保留
- 第一阶段基线：上游1aad711快照；本地分支 enhancement/offline-export。
- 第一阶段提交2beb714b3d21d704f3deff04606b98921f86e8f7。
- 第二阶段修改前备份：Documents/backup/qimao-enhanced/qimao-enhanced_第二阶段高级导出_20261124_020156。
- 原下载逻辑未作为本轮修改目标；新增功能以离线导出入口集成。

## 已落盘代码，尚待编译验收
- epub_configuration.dart：排版参数、标准/紧凑/宽松预设、JSON转换及验证。
- epub3_exporter.dart：卷目录、本地插图DTO、更新时间、简介/版权设置扩展；代理中断后正在复核完整性。
- export_store.dart：EPUB设置版本封装、通用偏好、按书籍ID哈希关联封面和默认封面。
- cover_optimizer.dart：本地图片解码、尺寸上限、按比例缩放并编码PNG。
- txt_exporter.dart：章节标题占位符验证，文件名按UTF-8字节截断，输出文件名冲突检查。
- enhanced_export_screen*.dart：应用内离线导出页面已存在，当前正在复核所有控件、保存路径和异常处理。
- tool/export_local.dart：接入EPUB配置与卷/更新时间元数据，导出成功与设置保存失败分开提示。
- tool/check_epub.py：独立ZIP/XML/资源链接结构检查器，不能替代EPUBCheck。
- test/enhanced_cover_test.dart及其他增强模块测试源码。

## 验证事实
- Python检查器静态语法诊断无错误。
- 尚无本轮Dart编译或Flutter测试通过记录；环境此前flutter命令退出127。
- 无EPUBCheck、Apple Books、真机安装、系统保存/分享验收结果。
- 没有IPA产物；没有推送GitHub。

## 中断和恢复
早间子代理因应用停止中断，未视作完成。用户随后确认继续；19:51起恢复三项任务：EPUB引擎/测试、Flutter导出页面、独立审查/测试。

## 19:59 续作记录（代码已保存，未编译）
- UI代理已交付全部EPUB字段编辑器、默认恢复、严格ISO日期导入、卷和版权元数据、本地base64插图解码与限制。新增 epub_configuration_editor.dart / offline_epub_import.dart。
- EPUB代理完成代码与测试补充，资源路径公式检查不能算实际EPUB验证。
- 独立审查交付32项TXT/Store测试源码，未执行。
- 修复TXT标题二次展开：改为单次replaceAllMapped，不重新展开正文标题中的占位符。
- 修复文件名截断尾点：UTF8截断后再次清理尾点/空格。
- 修复CLI同名覆盖：分章文件改为独立 chapters.zip，不再与合并TXT使用同一个Map spread。
- CLI接入保存的书籍/默认封面；EPUB设置接入和设置失败单独报告已完成。
- 存储拒绝四字节伪JPEG，增加最小长度及结束标记检查；这是基本容器校验，不是完整解码。UI使用optimizeCover完整解码。
- Python结构检查器实际拒绝错误mimetype测试通过；未执行Dart导出测试。

## 尚需完成
1. 核对页面与引擎接口一致、封面优化调用、配置保存恢复。
2. 完成独立审查及测试补充，修复发现的问题。
3. 在Flutter/macOS环境运行编译、测试和EPUBCheck；现环境无法替代。
4. 整理功能边界（文件保存不等于系统分享；离线入口不等于新下载器），重新打包交付。
