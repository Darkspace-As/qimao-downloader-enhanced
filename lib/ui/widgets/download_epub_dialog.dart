import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/epub_configuration.dart';
import '../../models/book.dart';

Widget _titleField(String label, String text, ValueChanged<String> onChanged) =>
  TextFormField(key: ValueKey(label), initialValue: text, maxLength: switch (label) {
    '平台名称' => 28, '中间导语' => 100, '署名' => 40, _ => 52,
  }, maxLines: 2,
    decoration: InputDecoration(labelText: label, counterText: ''), onChanged: onChanged);

Color _color(String value) => Color(int.parse('ff${value.substring(1)}', radix: 16));
Widget _slider(String label, double value, double min, double max, int divisions, ValueChanged<double> onChanged) => Column(
  crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('$label：${value.toStringAsFixed(1)}'),
    Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
  ]);

Future<DownloadEpubOptions?> showDownloadEpubOptions(BuildContext context, DownloadEpubOptions initial, {required bool sourceAvailable, bool settingsOnly = false, String section = 'all', Book? book}) async {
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
    return Navigator.of(context).push<DownloadEpubOptions>(MaterialPageRoute(
      builder: (context) => StatefulBuilder(builder: (context, update) => Scaffold(
        appBar: AppBar(title: Text(switch (section) {
          'layout' => '正文排版', 'title' => '扉页与书籍资料',
          'content' => '内容收录', 'marker' => '段评气泡', _ => '本次下载设置',
        })),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
          if (section == 'layout' || section == 'all') ...[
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
          ],
          if (section == 'title' || section == 'all') ...[
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('封面前加入扉页'),
            subtitle: const Text('独立书籍展示页，位于正式封面之前'),
            value: titleEnabled, onChanged: (v) => update(() => titleEnabled = v)),
          if (titleEnabled) ...[
            const Text('整页预览 · 长文会缩短显示，完整书名及资料保留在书籍信息页。'),
            const SizedBox(height: 12),
            Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: _TitlePreview(options: titleOptions(), book: book))),
            const SizedBox(height: 16),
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
          ],
          if (section == 'content' || section == 'all') ...[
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
          ],
          ],
          if (section == 'marker' || section == 'all') ...[
            const Text('段评气泡样式'),
            Wrap(spacing: 8, children: [
              for (final item in DownloadReviewMarker.values)
                ChoiceChip(label: Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(height: 30, child: Center(child: _MarkerPreview(marker: item, color: _color(markerColor), scale: 1, png: customMarker))), Text(switch (item) {
                  DownloadReviewMarker.bubble => '气泡 3',
                  DownloadReviewMarker.topRight => '气泡 ³',
                  DownloadReviewMarker.bottomRight => '气泡 ₃',
                  DownloadReviewMarker.number => '[3]',
                  DownloadReviewMarker.text => '[段评 3]',
                  DownloadReviewMarker.customImage => '自定义 PNG',
                })]), selected: marker == item, onSelected: (_) => update(() => marker = item)),
            ]),
            const Text('气泡颜色'),
            Wrap(spacing: 8, children: [for (final color in ['#9a9a9a', '#5b819b', '#4b8e87', '#b77c94', '#806a4a'])
              ChoiceChip(label: _MarkerPreview(marker: marker, color: _color(color), scale: 1, png: customMarker), avatar: CircleAvatar(backgroundColor: _color(color)),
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
            const SizedBox(height: 16),
            Card(child: Padding(padding: const EdgeInsets.all(20), child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('他沿着河岸走向远方。'),
              _MarkerPreview(marker: marker, color: _color(markerColor), scale: markerScale, png: customMarker),
            ]))),
          ],
          if ((section == 'content' || section == 'all') && (bookReviews || paragraphReviews)) ...[
            const Text('评论排序'),
            Wrap(spacing: 8, children: [for (final item in ReviewSort.values)
              ChoiceChip(label: Text(switch (item) {
                ReviewSort.original => '原始顺序', ReviewSort.hot => '热度', ReviewSort.newest => '最新',
              }), selected: sort == item, onSelected: (_) => update(() => sort = item))]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('内嵌评论图片'),
              value: commentImages, onChanged: (v) => update(() => commentImages = v)),
            if (!sourceAvailable) const Text('当前没有已验证授权的在线评论来源；图片仅能随合法来源的数据内嵌。'),
            if (!settingsOnly && section == 'all') CheckboxListTile(contentPadding: EdgeInsets.zero,
              title: const Text('允许评论不可用时仅生成可用内容（标记为部分完成）'),
              value: allowWithoutReviews, onChanged: (v) => update(() => allowWithoutReviews = v ?? false)),
          ],
        ])),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: 
          FilledButton(onPressed: picking || (marker == DownloadReviewMarker.customImage && customMarker == null) || (!settingsOnly && section == 'all' && !sourceAvailable && (bookReviews || paragraphReviews) && !allowWithoutReviews)
            ? null : () => Navigator.pop(context, DownloadEpubOptions(layout: layout,
              marker: marker, bookReviews: bookReviews, paragraphReviews: paragraphReviews,
              cover: cover, commentImages: commentImages, allowWithoutReviews: allowWithoutReviews,
              bookReviewLimit: bookReviewLimit, paragraphReviewLimit: paragraphReviewLimit, sort: sort,
              markerColor: markerColor, markerScale: markerScale, customMarkerBase64: customMarker,
              illustrations: illustrations, titlePage: titleOptions(), customTypography: EpubConfiguration(fontSize: fontSize,
                lineHeight: lineHeight, paragraphSpacing: spacing, textIndent: indent, alignment: alignment,
                marginTop: margin, marginBottom: margin, marginLeft: margin, marginRight: margin))),
            child: Text(settingsOnly ? '保存默认设置' : '应用本次设置')),
        )),
      ))));
  }


class _MarkerPreview extends StatelessWidget {
  const _MarkerPreview({required this.marker, required this.color, required this.scale, this.png});
  final DownloadReviewMarker marker;
  final Color color;
  final double scale;
  final String? png;
  @override
  Widget build(BuildContext context) {
    final size = 22.0 * scale;
    if (marker == DownloadReviewMarker.customImage && png != null) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Image.memory(base64Decode(png!), height: size, width: size, fit: BoxFit.contain),
        Text('³', style: TextStyle(color: color)),
      ]);
    }
    if (marker == DownloadReviewMarker.number || marker == DownloadReviewMarker.text) {
      return Text(marker == DownloadReviewMarker.number ? '[3]' : '[段评 3]', style: TextStyle(color: color, fontSize: 12 * scale));
    }
    return CustomPaint(size: Size(size * 1.35, size), painter: _BubblePainter(color, marker));
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.color, this.marker);
  final Color color;
  final DownloadReviewMarker marker;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 32, size.height / 24);
    final path = Path()..moveTo(4, 2)..lineTo(22, 2)..quadraticBezierTo(25, 2, 25, 5)
      ..lineTo(25, 15)..quadraticBezierTo(25, 18, 22, 18)..lineTo(12, 18)
      ..lineTo(6, 22)..lineTo(6, 18)..lineTo(4, 18)..quadraticBezierTo(1, 18, 1, 15)
      ..lineTo(1, 5)..quadraticBezierTo(1, 2, 4, 2)..close();
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.5);
    final number = TextPainter(text: TextSpan(text: '3', style: TextStyle(color: color, fontSize: 10)),
      textDirection: TextDirection.ltr)..layout();
    number.paint(canvas, marker == DownloadReviewMarker.topRight ? const Offset(26, 0)
      : marker == DownloadReviewMarker.bottomRight ? const Offset(26, 12) : const Offset(10, 3));
    canvas.restore();
  }
  @override
  bool shouldRepaint(_BubblePainter oldDelegate) => oldDelegate.color != color || oldDelegate.marker != marker;
}

class _TitlePreview extends StatelessWidget {
  const _TitlePreview({required this.options, this.book});
  final EpubTitlePageOptions options;
  final Book? book;
  @override
  Widget build(BuildContext context) => Center(child: AspectRatio(aspectRatio: .6,
    child: FittedBox(fit: BoxFit.contain, child: Container(width: 600, height: 1000,
      color: const Color(0xfffafafa), child: Stack(children: [
        if (options.showPlatform) Positioned(top: 22, left: 60, width: 480,
          child: _text(options.platform, 17, color: const Color(0xff8d5149))),
        if (options.showCover) Positioned(top: 88, left: 210, width: 180, height: 242,
          child: Container(color: const Color(0xffdce7e5), alignment: Alignment.center,
            child: book?.imgUrl.isNotEmpty == true ? Image.network(book!.imgUrl, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.menu_book_outlined, size: 72)) : const Icon(Icons.menu_book_outlined, size: 72, color: Color(0xff527c78)))),
        Positioned(top: 350, left: 48, width: 504, child: _text(book?.title ?? '星光下的旅行', 27)),
        Positioned(top: 420, left: 48, width: 504, child: _text(book?.author ?? '示例作者', 17)),
        if (options.showMetadata) Positioned(top: 485, left: 36, width: 528, child: Row(children: [
          for (final pair in _metadata)
            Expanded(child: Column(children: [SizedBox(height: 42, child: Center(child: _text(pair.$1, 15))), const SizedBox(height: 7), _text(pair.$2, 12)])),
        ])),
        if (options.showMessage) Positioned(top: 620, left: 75, width: 450, child: Column(children: [
          if (options.style == TitlePageStyle.classic) const Divider(),
          _text(_render(options.message), 18, align: TextAlign.left, maxLines: 4),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: _text(_render(options.signature), 18)),
          if (options.style == TitlePageStyle.classic) const Divider(),
        ])),
        if (options.showFooter) Positioned(top: 885, left: 48, width: 504, child: Column(children: [
          _text(_render(options.footer1), 13, maxLines: 2), const SizedBox(height: 6),
          _text(_render(options.footer2), 13, maxLines: 2),
        ])),
      ])))));
  List<(String, String)> get _metadata {
    final current = book;
    if (current == null) return [('科幻', '类型'), ('未知', '上架'), ('231.3', '万字 / 完结')];
    final knownCategory = current.category?.trim().isNotEmpty == true;
    return [
      (knownCategory ? current.category! : current.tags.isEmpty ? '未知' : current.tags, knownCategory ? '类型' : '标签'),
      (current.publishedDate?.trim().isNotEmpty == true ? current.publishedDate! : '未知', '上架'),
      (current.wordsNum <= 0 ? '未知' : current.wordsNum >= 10000 ? (current.wordsNum / 10000).toStringAsFixed(1) : '${current.wordsNum}',
        '${current.wordsNum >= 10000 ? "万字" : "字数"} / ${current.publicationStatus?.trim().isNotEmpty == true ? current.publicationStatus! : "未知"}'),
    ];
  }
  String _render(String value) => options.render(value, title: book?.title ?? '星光下的旅行', author: book?.author ?? '示例作者');
  Widget _text(String value, double size, {Color color = const Color(0xff292929), TextAlign align = TextAlign.center, int maxLines = 2}) =>
    Text(value, textScaler: TextScaler.noScaling, textAlign: align, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, color: color, height: 1.4));
}
