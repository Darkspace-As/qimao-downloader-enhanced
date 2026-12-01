import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/epub_configuration.dart';

Widget _titleField(String label, String text, ValueChanged<String> onChanged) =>
  TextFormField(key: ValueKey(label), initialValue: text, maxLength: 500, maxLines: 2,
    decoration: InputDecoration(labelText: label, counterText: ''), onChanged: onChanged);

Color _color(String value) => Color(int.parse('ff${value.substring(1)}', radix: 16));
Widget _slider(String label, double value, double min, double max, int divisions, ValueChanged<double> onChanged) => Column(
  crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('$label：${value.toStringAsFixed(1)}'),
    Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
  ]);

Future<DownloadEpubOptions?> showDownloadEpubOptions(BuildContext context, DownloadEpubOptions initial, {required bool sourceAvailable, bool settingsOnly = false}) async {
    var layout = initial.layout;
    var marker = initial.marker;
    var bookReviews = initial.bookReviews;
    var paragraphReviews = initial.paragraphReviews;
    var cover = initial.cover;
    var commentImages = initial.commentImages;
    var allowWithoutReviews = false;
    var bookReviewLimit = initial.bookReviewLimit;
    var paragraphReviewLimit = initial.paragraphReviewLimit;
    var sort = initial.sort;
    var fontSize = initial.customTypography.fontSize;
    var lineHeight = initial.customTypography.lineHeight;
    var spacing = initial.customTypography.paragraphSpacing;
    var indent = initial.customTypography.textIndent;
    var margin = initial.customTypography.marginLeft;
    var alignment = initial.customTypography.alignment;
    var markerColor = initial.markerColor;
    var markerScale = initial.markerScale;
    var customMarker = initial.customMarkerBase64;
    var illustrations = initial.illustrations;
    final initialTitle = initial.titlePage;
    var titleEnabled = initialTitle.enabled;
    var titleStyle = initialTitle.style;
    var titlePlatform = initialTitle.showPlatform;
    var titleCover = initialTitle.showCover;
    var titleMetadata = initialTitle.showMetadata;
    var titleContents = initialTitle.showInContents;
    var titleMessage = initialTitle.showMessage;
    var titleFooter = initialTitle.showFooter;
    var platform = initialTitle.platform;
    var message = initialTitle.message;
    var signature = initialTitle.signature;
    var footer1 = initialTitle.footer1;
    var footer2 = initialTitle.footer2;
    EpubTitlePageOptions titleOptions() => EpubTitlePageOptions(
      enabled: titleEnabled, style: titleStyle, showPlatform: titlePlatform,
      showCover: titleCover, showMetadata: titleMetadata, showInContents: titleContents,
      showMessage: titleMessage, showFooter: titleFooter, platform: platform,
      message: message, signature: signature, footer1: footer1, footer2: footer2);

    String? imageError;
    bool picking = false;
    return showDialog<DownloadEpubOptions>(context: context, builder: (context) =>
      StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('EPUB 下载设置'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('排版'),
          Wrap(spacing: 8, children: [
            for (final item in DownloadEpubLayout.values)
              ChoiceChip(label: Text(switch (item) {
                DownloadEpubLayout.sample => '样本风格',
                DownloadEpubLayout.compact => '紧凑',
                DownloadEpubLayout.loose => '宽松',
                DownloadEpubLayout.custom => '自定义',
              }), selected: layout == item, onSelected: (_) => update(() => layout = item)),
          ]),
          if (layout == DownloadEpubLayout.custom) ...[
            _slider('字号', fontSize, 12, 32, 20, (v) => update(() => fontSize = v)),
            _slider('行高', lineHeight, 1, 3, 20, (v) => update(() => lineHeight = v)),
            _slider('段距 em', spacing, 0, 2, 20, (v) => update(() => spacing = v)),
            _slider('首行缩进 em', indent, 0, 4, 8, (v) => update(() => indent = v)),
            _slider('页边距 %', margin, 0, 15, 15, (v) => update(() => margin = v)),
            Wrap(spacing: 8, children: [for (final item in ['start', 'justify', 'center'])
              ChoiceChip(label: Text(item == 'start' ? '左对齐' : item == 'justify' ? '两端对齐' : '居中'),
                selected: alignment == item, onSelected: (_) => update(() => alignment = item))]),
          ],
          const Divider(),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('封面前加入扉页'),
            subtitle: const Text('独立书籍展示页，位于正式封面之前'),
            value: titleEnabled, onChanged: (v) => update(() => titleEnabled = v)),
          if (titleEnabled) ...[
            Wrap(spacing: 8, children: [for (final item in TitlePageStyle.values)
              ChoiceChip(label: Text(switch (item) {
                TitlePageStyle.classic => '参考图风格',
                TitlePageStyle.simple => '简洁',
                TitlePageStyle.minimal => '极简',
              }), selected: titleStyle == item, onSelected: (_) => update(() => titleStyle = item))]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('显示平台文字标签'),
              value: titlePlatform, onChanged: (v) => update(() => titlePlatform = v)),
            if (titlePlatform) _titleField('平台名称', platform, (v) => update(() => platform = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('显示扉页封面'),
              value: titleCover, onChanged: (v) => update(() => titleCover = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('显示真实书籍信息'),
              subtitle: const Text('未知类型、上架日期、连载状态不编造'),
              value: titleMetadata, onChanged: (v) => update(() => titleMetadata = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('目录显示扉页'),
              value: titleContents, onChanged: (v) => update(() => titleContents = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('显示中间导语与署名'),
              value: titleMessage, onChanged: (v) => update(() => titleMessage = v)),
            if (titleMessage) ...[
              _titleField('中间导语', message, (v) => update(() => message = v)),
              _titleField('署名', signature, (v) => update(() => signature = v)),
            ],
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('显示底部说明'),
              value: titleFooter, onChanged: (v) => update(() => titleFooter = v)),
            if (titleFooter) ...[
              _titleField('底部第一行', footer1, (v) => update(() => footer1 = v)),
              _titleField('底部第二行', footer2, (v) => update(() => footer2 = v)),
            ],
            const Text('可使用 {title}、{author} 自动替换；留空则隐藏。请勿冒称未经授权的官方发行或作者留言。'),
          ],
          const Divider(),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('包含正文插图'),
            value: illustrations, onChanged: (v) => update(() => illustrations = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('包含封面'),
            value: cover, onChanged: (v) => update(() => cover = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('收录书评'),
            value: bookReviews, onChanged: (v) => update(() => bookReviews = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('收录段评'),
            value: paragraphReviews, onChanged: (v) => update(() => paragraphReviews = v)),
          if (bookReviews) ...[
            const Text('最大书评数量'),
            Wrap(spacing: 8, children: [for (final n in [10, 20, 50, 100])
              ChoiceChip(label: Text('$n 条'), selected: bookReviewLimit == n,
                onSelected: (_) => update(() => bookReviewLimit = n))]),
          ],
          if (paragraphReviews) ...[
            const Text('每段最大评论数'),
            Wrap(spacing: 8, children: [for (final n in [1, 3, 5, 10, 20])
              ChoiceChip(label: Text('$n 条'), selected: paragraphReviewLimit == n,
                onSelected: (_) => update(() => paragraphReviewLimit = n))]),
            const Text('段评气泡样式'),
            Wrap(spacing: 8, children: [
              for (final item in DownloadReviewMarker.values)
                ChoiceChip(label: Text(switch (item) {
                  DownloadReviewMarker.bubble => '气泡 3',
                  DownloadReviewMarker.topRight => '气泡 ³',
                  DownloadReviewMarker.bottomRight => '气泡 ₃',
                  DownloadReviewMarker.number => '[3]',
                  DownloadReviewMarker.text => '[段评 3]',
                  DownloadReviewMarker.customImage => '自定义 PNG',
                }), selected: marker == item, onSelected: (_) => update(() => marker = item)),
            ]),
            const Text('气泡颜色'),
            Wrap(spacing: 8, children: [for (final color in ['#9a9a9a', '#5b819b', '#4b8e87', '#b77c94', '#806a4a'])
              ChoiceChip(label: Text(color), avatar: CircleAvatar(backgroundColor: _color(color)),
                selected: markerColor == color, onSelected: (_) => update(() => markerColor = color))]),
            _slider('气泡大小', markerScale, .6, 1.8, 12, (v) => update(() => markerScale = v)),
            if (marker == DownloadReviewMarker.customImage) ...[
              OutlinedButton.icon(onPressed: picking ? null : () async {
                update(() { picking = true; imageError = null; });
                try {
                  final result = await FilePicker.platform.pickFiles(type: FileType.custom,
                    allowedExtensions: ['png'], withData: true);
                  if (!context.mounted) return;
                  final bytes = result?.files.single.bytes;
                  if (bytes == null) return;
                  final encoded = base64Encode(bytes);
                  DownloadEpubOptions(marker: DownloadReviewMarker.customImage, customMarkerBase64: encoded).validate();
                  final codec = await ui.instantiateImageCodec(bytes);
                  try {
                    final frame = await codec.getNextFrame();
                    frame.image.dispose();
                  } finally { codec.dispose(); }
                  if (!context.mounted) return;
                  update(() => customMarker = encoded);
                } catch (_) {
                  if (context.mounted) update(() => imageError = '无法使用该 PNG（最大 256 KiB、512×512）');
                } finally {
                  if (context.mounted) update(() => picking = false);
                }
              }, icon: const Icon(Icons.image), label: const Text('选择自定义 PNG')),
              if (imageError != null) Text(imageError!),
            ],
          ],
          if (bookReviews || paragraphReviews) ...[
            const Text('评论排序'),
            Wrap(spacing: 8, children: [for (final item in ReviewSort.values)
              ChoiceChip(label: Text(switch (item) {
                ReviewSort.original => '原始顺序', ReviewSort.hot => '热度', ReviewSort.newest => '最新',
              }), selected: sort == item, onSelected: (_) => update(() => sort = item))]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('内嵌评论图片'),
              value: commentImages, onChanged: (v) => update(() => commentImages = v)),
            if (!sourceAvailable) const Text('当前没有已验证授权的在线评论来源；图片仅能随合法来源的数据内嵌。'),
            CheckboxListTile(contentPadding: EdgeInsets.zero,
              title: const Text('允许评论不可用时仅生成可用内容（标记为部分完成）'),
              value: allowWithoutReviews, onChanged: (v) => update(() => allowWithoutReviews = v ?? false)),
          ],
          const Divider(),
          const Text('排版预览（示意，阅读器可能覆盖字体）'),
          Container(padding: const EdgeInsets.all(12), color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Center(child: Text('第一章　原创示例', style: TextStyle(fontWeight: FontWeight.bold))),
              const SizedBox(height: 12),
              Text('　　清晨，阳光落在窗前。', style: TextStyle(
                fontSize: layout == DownloadEpubLayout.custom ? fontSize : layout == DownloadEpubLayout.compact ? 15 : layout == DownloadEpubLayout.loose ? 18 : 16,
                height: layout == DownloadEpubLayout.custom ? lineHeight : 1.8)),
              SizedBox(height: (layout == DownloadEpubLayout.custom ? spacing : .6) * 16),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Text('　　他沿着河岸走向远方。'),
                if (paragraphReviews)
                  if (marker == DownloadReviewMarker.customImage && customMarker != null)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Image.memory(base64Decode(customMarker!), height: 16 * markerScale, errorBuilder: (_, _, _) => const Icon(Icons.broken_image)),
                      Text('3', style: TextStyle(color: _color(markerColor), fontSize: 10)),
                    ])
                  else Text(marker == DownloadReviewMarker.number ? '[3]' : marker == DownloadReviewMarker.text ? '[段评 3]' : '▢3',
                    style: TextStyle(color: _color(markerColor), fontSize: 14 * markerScale)),
              ]),
            ])),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(onPressed: picking || (marker == DownloadReviewMarker.customImage && customMarker == null) || (!settingsOnly && !sourceAvailable && (bookReviews || paragraphReviews) && !allowWithoutReviews)
            ? null : () => Navigator.pop(context, DownloadEpubOptions(layout: layout,
              marker: marker, bookReviews: bookReviews, paragraphReviews: paragraphReviews,
              cover: cover, commentImages: commentImages, allowWithoutReviews: allowWithoutReviews,
              bookReviewLimit: bookReviewLimit, paragraphReviewLimit: paragraphReviewLimit, sort: sort,
              markerColor: markerColor, markerScale: markerScale, customMarkerBase64: customMarker,
              illustrations: illustrations, titlePage: titleOptions(), customTypography: EpubConfiguration(fontSize: fontSize,
                lineHeight: lineHeight, paragraphSpacing: spacing, textIndent: indent, alignment: alignment,
                marginTop: margin, marginBottom: margin, marginLeft: margin, marginRight: margin))),
            child: Text(settingsOnly ? '保存默认设置' : '确认下载')),
        ],
      )));
  }

