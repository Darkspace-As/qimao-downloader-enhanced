# 猫番 MaoFan

正式名称：猫番（MaoFan）。用户最终指定 2026-12-02 上传的红橙渐变背景、番茄叶、白猫捧橙书图标，取代之前的浅粉白底图标。保持原仓库、Dart 包名、Bundle ID、applicationId、设置键和历史文件目录不变。旧品牌开发记录作为历史保留。

## 图标资源

当前仓库图标由指定 JPEG 原图缩放至 192×192，提取 24 色传输副本，经压缩数据 CRC32 3013433815 和像素 CRC32 4118955472 核验后重采样生成。已覆盖 iOS/iPadOS、Android、macOS、Windows、Web 及应用内 Logo；由于连接器不能直接传输本地全尺寸二进制文件，仓库副本有渐变和细节损失。原始 JPEG SHA-256：`5f5d4c0ff218c40ae80055cc8f8c72b10c87f4355b1b39e98abd1c51faf22e17`。使用原图生成全清晰度资源时，可运行 `python tool/generate_maofan_icons.py /path/to/original.jpeg`（需 Pillow），或将配套全清晰度资源 ZIP 解压覆盖仓库对应路径。不要在全清晰度资源上再次运行旧的 `node tool/generate_maofan_icons.mjs`（该脚本用于重建压缩传输副本）。

本次仅品牌资源修改；未执行 Flutter 工程测试、构建或发行。

用户已明确授权 RC13 预发行；发行构建使用仓库现有压缩图标资源，不声称已提交全清晰度原图资源。旧安装身份保持不变。
