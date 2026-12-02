# 长篇评论离线容量基准：2026-12-02

执行环境：Linux x86_64，Python 3.13.5，SQLite 3.46.1。使用原创合成短文本，不访问任何网络来源。此参考实验使用简化的 SQLite 表结构及 Python 批量插入、分页 JSONL、XML ZIP 流式写入；不等同于 Dart 实现、移动设备性能或 EPUBCheck。

| 累计记录 | 本阶段增量插入（秒） | JSONL 流式导出（秒） | 数据库 MiB | JSONL MiB | 进程累计峰值 RSS MiB |
|---:|---:|---:|---:|---:|---:|
| 10000 | 0.14 | 0.01 | 4.34 | 1.52 | 106.41 |
| 100000 | 1.63 | 0.11 | 43.75 | 15.43 | 108.44 |
| 400000 | 7.10 | 0.50 | 175.33 | 62.35 | 108.71 |
| 4000000 | 132.76 | 7.07 | 1755.29 | 631.12 | 108.71 |

每档关闭重开数据库，核对累计记录数及流式输出 SHA256，均通过。400 万条 JSONL SHA256：`98eac2e2a57ca09de3587df18b2de8a8a68da70720a0c03f89222cb395ae6bce`。

另外将 400 万条原创短文本流式写成 40 个 XML 成员的参考 ZIP（不是 EPUB），计数与 CRC 验证通过，189.68 MiB，15.33 秒，进程累计峰值 RSS 108.71 MiB。

复现（Linux，临时目录自动清理，需要数 GiB 剩余磁盘）：

```bash
python3 tool/benchmark_review_storage_reference.py
```

实际执行使用等价的临时目录脚本；仓库版本增加命令行临时目录选项和清理保护。插入时间是每阶段增量，不是从零总耗时；RSS 是整个 Python 进程累计峰值，不包括系统文件缓存。记录远短于许多真实长评论，数据库结构也较 Dart 归档简化，不能据此保证所有设备都可存 400 万条。

Dart 工程已增加小样回归及 opt-in 规模测试：

```bash
flutter test test/long_review_store_test.dart test/streaming_long_review_epub_test.dart test/epub_source_snapshot_test.dart
flutter test test/long_review_scale_test.dart --dart-define=LONG_REVIEW_SCALE=10000
# 同样可设置 100000 / 400000 / 4000000
```

当前执行环境无 Flutter/Dart SDK，以上 Dart 测试和 EPUBCheck 尚未运行；未构建或发行 IPA。不能将 Python 参考基准视为 App 百万级验收通过。
