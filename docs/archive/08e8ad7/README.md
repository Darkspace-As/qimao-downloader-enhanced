# 猫番 · 08e8ad7 交付证据

[验收报告](../../../TEST_REPORT.md) · [构建与安装](../../BUILD.md) · [冻结交接](../../HANDOVER.md)

以下为 2026-12-25 对 [08e8ad7](https://github.com/Darkspace-As/qimao-downloader-enhanced/commit/08e8ad753ace5b10a2fc796655eb86c2208e0cfa) 的既有记录。冻结时仅整理文件。所有小说、评论和图片样本均来自离线验收。

| 文件 | 如何解读 |
| --- | --- |
| [manifest.json](manifest.json) · [交付清单](delivery-sha256.txt) | 本地交付目录中原始 IPA 的版本与摘要，以及原 13 项文件的 SHA-256。清单对应交付包，不能拿来校验本次归档后的仓库文档。 |
| [Windows-AOT.jsonl](Windows-AOT.jsonl) · [windows-body.jsonl](windows-body.jsonl) | 同机 AOT 主测及正文独立复测，分别 150 行和 60 行。按提交、模式和轮次区分，两轮配图共用一个进程。 |
| [media-audit.json](media-audit.json) · [extra-audit.json](extra-audit.json) | 两种配图读入路径、普通正文及三轮番茄样书的成品摘要与回读数量。 |
| [Apple Silicon](frames-51802992893.json) · [Intel](frames-51803010569.json) | 两批模拟器原图的分辨率、文件摘要、空白及重复检查。每批各 52 帧。首页四张截图取自前一批，原名分别为 `iPhone-qimao-detail.png`、`iPhone-typography-form.png`、`iPhone-review-report.png` 与 `iPad-coverage-report.png`。 |

## 本地验收资料

[qa](qa/) 将原交付包及工作区里的辅助脚本存为文本，供追溯检查方法。原测试入口保留在 [test](../../../test/) 和 [tool](../../../tool/)。不自动执行这些历史副本。已统一行尾，去除本机 AOT 目录，以 `<AOT_DIRECTORY>` 表示两个对照程序所在位置。

- `maofan_fourteen_frame_qa_test.dart` 原在项目 `build/` 下，用 Flutter 测试渲染器检查布局。`frames.py` 用于复核下载的模拟器截图，依赖 Pillow。
- `retain_fanqie14.dart` 与 `retain_rounds14.dart` 原在 `build/` 下，后者只保留相对 [原始基准脚本](../../../tool/benchmark_illustrated_supplement.dart) 的差异，避免维护第二份导出代码。
- `check_extra.py`、`check_rounds.py` 读取当时在 `../fourteen/` 留存的合成 EPUB。`paired.py` 和 `body-repeat.py` 记录对照顺序。配图依赖 `../nine/photos/` 的 800 张合成 PNG。

完整截图、合成样书、未签名 IPA 与原始交付压缩包保留在原交付位置。Git 内只收录精选截图与可追溯的文本记录。
