# 段评数量入口与分组脚注

目标：段末只显示一个数量入口，同段多条评论分组展示。EPUB提供脚注语义而不是自行实现阅读器弹窗，不保证圆角、箭头、尺寸和截图一致。

## 模式
新增 `ReviewEpubMode.groupedFootnotes`，原 disabled/appendix/linked 保留。
- 只把可靠定位、bookId一致、XML可用的段评计入段末数量。
- 同段一个入口，数字是实际导入的有效记录数量，不是平台评论总数。
- 标准 noteref 链接指向同一章 XHTML 的 footnote；条目包括已有昵称/点赞/正文，分隔线和返回正文链接。
- 歧义或未定位段评仍收入附录，不错误挂到段落。
- 重复评论ID不自动去重，计数按实际保留记录。
- 无JS；脚注内容不靠display:none隐藏，阅读器不弹窗时可以跳转阅读。

## 运行
```sh
flutter pub get
flutter test test/enhanced_review_epub_test.dart test/review_tools_ui_test.dart
dart run tool/export_local.dart test/fixtures/local_book_grouped_reviews.json ./grouped-output
python3 tool/check_epub.py <实际生成的epub路径>
```
输入夹具为明确标注的自有测试评论。CLI通过枚举名称解析reviewMode，无需更改已有命令入口。

## 阅读器实测清单（尚未执行）
1. Apple Books导入实际Dart生成的EPUB，目录、中文、封面等仍正常。
2. 同段两条评论只出现一个数量2入口；别段不受影响。
3. 点击入口：记录是弹窗还是跳转；能否看到全部长评论、昵称和点赞。
4. 关闭弹窗或点返回正文，阅读位置正确。
5. 深色模式/大字号/横竖屏；评论分隔和长文本可读。
6. 另一EPUB阅读器无弹窗时仍可章末查看与返回。
7. 无评论、错误评论文件、未定位评论均不破坏正文。

## 验证边界
Python检查器新增noteref目标存在且具有footnote语义的检查。`python3 tool/test_check_epub.py`的3项检查器测试已实际通过；这些是专用于检查器的合成ZIP，不是Dart导出器验证，不是EPUBCheck。
本机缺Flutter/Dart/Xcode，尚未编译或运行Flutter测试，也未通过EPUBCheck/Apple Books验收。在线七猫评论来源仍未验证，默认unsupported。
