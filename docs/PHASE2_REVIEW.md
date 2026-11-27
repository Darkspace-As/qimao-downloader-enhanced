# Phase 2 — TXT / Store / CLI 审查

审查日期：2026-11-24。按19:52后重新读取的实现确认；行号对应本次读取快照，后续协作修改可能移动。

## 范围与验证状态

只修改 `test/enhanced_store_test.dart`、`test/enhanced_txt_test.dart` 和本报告；未修改任何实现（含另一代理负责的 `epub_configuration.dart`）。修改前已通过 project-auto-backup 完整备份。

当前测试声明：Store 15 个、TXT 17 个，共32个（原8个，净增24个）。**未运行 Dart 编译、analyze 或 Flutter test，不宣称通过。** 静态推导有3个刻意保留、未跳过的缺陷回归应失败：标题替换、截断尾点、伪JPEG。

## 给主代理的明确缺陷

### P1：CLI文件Map构造会静默丢失合并TXT

`tool/export_local.dart:46–49` 先放入 `$name.txt`，再 spread 分章Map。若 filenameTemplate 为 `000001-同名` 且首章标题为 `同名`，二者键都为 `000001-同名.txt`，分章值直接替换合并值。Store接收到Map时重复键已消失，新增大小写重复检查无法捕获。单章时丢书籍元数据，多章时丢其余章节。建议合并/分章使用不同子目录或在合并Map之前检查冲突，禁止静默覆盖。本次未增加复制CLI逻辑的伪集成测试；应在可运行环境用真实CLI入口验证该输入。

### P2：TXT标题替换再次解释用户文本

`lib/enhanced/txt_exporter.dart:87–88` 连续 replaceAll 会再次处理刚插入的章节标题。标题 `原文{章节ID}`、ID `real-id`、默认模板会变成 `原文real-id`。序号占位符亦同。建议像EPUB formatTitle一样，对原模板一次 replaceAllMapped，不再扫描插入值。测试：`回归：标题字段值不得再次作为模板展开`。

### P2：UTF8截断后重新产生非法尾点/空格

`txt_exporter.dart:39–53` 在截断前 trim/remove尾点，截断后未再次规范化。`'a' * 179 + '.z'` 截到180字节后尾字符为点。`safeExportName` 的跨平台安全承诺不成立；当前CLI附加扩展名使这个特例未必导致落盘失败，但直接交给更严格Store会被拒绝。建议截断后再次去尾点/空格，并维持空值兜底。测试：`回归：截断后仍不得以点结尾`（已从旧100字符阈值更新到180字节）。

### P2：封面检查只验证魔数，不验证可解码图片

`export_store.dart:75–79` 接受4字节 `[255,216,255,0]` 为JPEG，也接受仅有PNG签名加填充的24字节数据。无有效尺寸、完整图片或结束结构保证；损坏数据可持久化并重新加载。建议明确采用可解码验证或至少结构校验；这不属于可靠的图片内容验证。测试：`回归：截断JPEG魔数不能冒充有效图片`。正常PNG夹具已更换为生成的1×1 RGBA PNG（原夹具IDAT CRC错误），避免将来加强验证产生误报。

### P2：CLI未使用新增持久化EPUB设置与封面

`tool/export_local.dart:31–45` 只loadTxt；没有loadEpub、loadPreferences、loadCover/loadDefaultCover。EPUB仍使用默认导出器/默认CSS或显式css，持久化排版与封面不生效。章节updated也没有传给TXT exporter。若CLI约定只支持自己的旧JSON字段，这是功能边界而非编译错误；若要求与UI一致，应明确补接这些设置。不要误报新增EPUB版本封装本身有缺陷。

### P2：CLI输出已提交后保存设置失败会误报整体失败

`tool/export_local.dart:46–54` 成功writeExport后saveTxt可能因权限/磁盘/rename失败抛错，CLI返回1且不报告已生成目录。产物仍在，调用方重试可能生成重复输出。建议将配置保存错误与导出结果分离，至少返回已创建目录和警告。

### 次要/待界定

- TXT fromJson使用直接类型转换：version正确但字段缺失/类型错误产生TypeError，不是统一FormatException。当前只记录契约不一致，不将其误判为接受非法数据。
- TXT模板校验只识别完整 `{字段}`；空模板或未配对大括号未拒绝。需先定义允许的文字/转义语法再加严格测试。
- Store `_readCover` 完整读入后才检查20MB；对已损坏的超大缓存不能提前限制内存。可先stat检查再读。
- 当前用例不覆盖真实磁盘满/rename失败的注入；不能把NUL文件名用例声称为“写入中途回滚测试”，因为最新实现已提前拒绝。已改名和精确异常断言。

## 已确认修复，不再列为当前缺陷

- safeExportName按Unicode标量计算UTF8字节、上限180；长中文分章名不再超过255字节。emoji旧“100字符”断言已改为45个emoji/180字节，另覆盖不能切断多字节字符。
- writeExport提前拒绝空名、首尾空格、尾点、控制字符、设备名、路径分隔符、240字节超限和大小写别名；新增边界与无落盘断言。
- EPUB设置保存为 `{version:1, configuration:...}`，读取拒绝未知版本/非法封装。新增默认值、重启往返、重复保存、无效配置不破坏旧值、错误类型与损坏JSON测试。

## 测试覆盖

TXT：目录顺序、去重、重复ID/空章、分章同名、BOM/CRLF、配置往返与非法参数、关闭元数据/去重、更新时间、零间距、模板字段校验、Unicode字节边界、安全命名、5000章目录及上述2个剩余缺陷。

Store：默认读取不落盘、TXT重启读取与重复保存、损坏不覆写、偏好嵌套JSON、EPUB版本封装、并发独立目录、路径拒绝与240字节边界、封面隔离/删除/超限，以及上述JPEG缺陷。未增加其他测试文件。

## 环境与编译阻塞

- 本机Python PATH探测 dart/flutter 均不存在，续审再次确认；Shell支持命令列表也没有Dart/Flutter。Python shutil对ssh的结果不代表Scripting原生SSH不可用，因此另查了SSH Manager。
- SSH Manager只读list实际返回 `success:true, servers:[], message:未配置任何服务器`。
- 已配置MCP只有snapnote数据源，没有发现已配置Dart/Flutter执行远端。没有把普通数据源端点当作可执行构建主机。
- 无已发现可用本机SDK或已配置构建远端，故记录为**编译/测试阻塞**；不是声称网络上绝无可用机器。未配置远端、未上传源码、未安装SDK、未重复无效安装。
- 本次只能静态审查、核对测试声明及用Python校验/生成PNG夹具；这些不等价于Dart语法和类型检查。

可用Flutter环境中的后续命令：

```sh
flutter pub get
flutter analyze
flutter test test/enhanced_store_test.dart test/enhanced_txt_test.dart
```

先修复3个未跳过的缺陷回归，再运行真实CLI冲突输入与正常输入集成验证。运行前确认另一代理的EPUB配置实现已稳定合并。
