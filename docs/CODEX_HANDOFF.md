# 猫番 v3 开发交接

开发分支 `dev/maofan-v3`。起点为远端 `82241bc4414e7f8debfb5502cfaa7891f3fe85b1`。保留 RC25 发布历史和 main。CI 固定 Flutter 3.38.3，使用已提交的 pubspec.lock。

## A · 恢复可验证基线

[失败日志](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51568162316) 中的四处 getter 错误来自 b51c23e 回退了 623db3a 的部分配套变更。按 93af468..623db3a 的五个文件差异恢复番茄 total 解析、预览参数、调用方和测试，保留 82241bc 新测试。七猫按来源顺序先限额再排列。折叠页第六条为评分时，上限 6 只请求两页，上限 7 继续请求第三页。番茄文字和评分共用配额和进度，明确结束且未截断、数量相符时保留来源结束状态。

本地 Python 结构检查 3 项和七猫工具 11 项通过。后续核对正式采集、异常行与来源总数、成品核验与恢复、诊断和移动端界面。真实来源需要已授权服务及脱敏契约样本。真机、Apple Books 和原生材质需单独验收。

A 提交 91674396dd12372f2721a6323d77952d57e56500 的 [CI 51570020288](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/runs/51570020288) 已通过。329 项 Flutter 测试通过、独立容量测试 1 项按配置跳过，4000 章补评、14 项 Python、六种普通及一种增量样本均通过 EPUBCheck 5.4.0（零错误、零警告）。在隔离的 82241bc 复现两项故障，修复后本地 46 项相关测试及分析通过。Windows 未启用开发人员模式，Flutter 插件符号链接创建失败，本地采用 dart pub get --offline --enforce-lockfile 和 flutter test/analyze --no-pub，锁文件无差异。CI 执行完整依赖门禁。

## B · 双来源收录

七猫自动预览、手动在线翻页及正式采集共用限额与数量校验，按首次有效记录计数，纯评分不会被挤出。番茄下载在后续请求失败时保留有效书评，冲突、总数异常、截断与来源结束分别处理。EPUB 在书评去重限额后才应用展示排序，段评仍按段落排序选取，已有补评内容优先保留。原先要求热度改变书评集合、来源报零但返回记录不告警的测试已按上述语义修正。超额返回样本的正常总数改为真实的 36，异常总数另测。未引入新来源或执行外部规则。阶段回归 114 项通过，含新增双来源混合记录、异常、部分导出回归，另一次含连续任务的 120 项通过，两组有重叠。

B 提交 76e2263a736788113a42bd30370353eebacd3b2d，静态分析通过。

## C · 成品、恢复与诊断

- 拒绝重复锚点、非链接返回元素和指向普通文本的段评入口。普通 EPUB 在重命名后再次流式核对长度与 SHA256。只清理本次生成的已知临时文件和空目录。
- 有摘要的历史文件在打开、另存、补评、删除前流式核验。两处摘要不一致时拒绝确认，旧记录沿用兼容逻辑。番茄批量遇到部分收录或未确认保存时停止，不覆盖提示。
- 记录响应条目及去重接受量，成品统计仍由 XHTML 审查产生。七猫响应量包含重放的缓存页，番茄附加的本地 JSON 不计入在线接受量。移除 ReviewDiagnostics 相关链路的书籍标识和原始格式异常文本，处理旧 JSONL 后再导出。未修改用户旧导出文件。
- 本地联合回归 149 项、诊断含旧文件回归 5 项通过。覆盖缺失、等长替换、重复恢复、部分完成、TXT、增量输出和诊断过滤。离线测试未模拟真实 iOS 进程被系统终止。

C 提交 4a8aeb42e3c641b369736f00ad35d1d911dbafcd，静态分析通过。

## D · 预览与移动端

预览区区分收到、已接受、来源报告和本次目标，保留未知状态。空结果和筛选为空分别提供返回详情和清除筛选。历史显示本轮收录、停止原因及实写统计。窄屏和大字号下统计自动换行，宽屏导航栏可滚动。高对比度、超大字号或桥接不可用时保留 Flutter 导航，切换时解除旧视图通道。原有主题和入口保留。界面及番茄服务回归 31 项通过，包含 320×600、844×390、1024×768 深色双倍字号预览与模拟 iOS 能力回退。

D 提交 2d8e05f9bfe5199208339322e21ac2a28aee0d6a。

## E · 集成验收与续接

- 本地额外运行 `flutter test --no-pub test/long_review_scale_test.dart --dart-define=LONG_REVIEW_SCALE=10000` 通过。Windows 合成 1 万条，SQLite 重开及 JSONL 逐行核对，输出 1 卷。仅代表独立工具此次运行。
- 最终版本的 [Flutter 门禁](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ci.yml?query=branch%3Adev%2Fmaofan-v3) 和 [iOS 26 开发候选](https://github.com/Darkspace-As/qimao-downloader-enhanced/actions/workflows/ios-development.yml?query=branch%3Adev%2Fmaofan-v3) 均按本次集成推送的 SHA 核对。复查命令为 `gh run list --commit "$(git rev-parse HEAD)"`。开发包不签名、不发布，检查其清单 commit 与 SHA256。
- 在获授权的 iPhone 和 iPad 签名安装同版本后，切换横竖屏、分屏、深浅色、高对比度、大字、VoiceOver，验证四个导航入口及 UIGlassEffect 实际呈现。验证后台、取消、断网恢复、保存后强制退出再核验，检查文件 App 另存与分享。
- 用 Apple Books 打开上传的普通六样本和增量样本，逐一核对封面、目录、正文、书评图片、气泡与脚注返回。记录机型、系统版本和 SHA。
- 联网另需获授权的七猫测试书籍、番茄自有服务及脱敏的首末页、折叠页、仅评分、拒绝响应样本。验证预览、任务、历史及实际成品，凭据只由用户在应用内提供。未依赖历史 JSON 规则。暂不扩大来源范围。
