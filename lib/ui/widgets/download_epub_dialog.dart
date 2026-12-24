import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:file_picker/file_picker.dart';
import '../../enhanced/download/download_epub.dart';
import '../../enhanced/download/paragraph_collection_plan.dart';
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
    var continuousRequests = initial.continuousRequests;
    var continuousStrategy=initial.continuousStrategy;
    var continuousExportPartial=initial.continuousExportPartial;
    var sort = initial.sort;
    var fontSize = initial.customTypography.fontSize;
    var lineHeight = initial.customTypography.lineHeight;
    var spacing = initial.customTypography.paragraphSpacing;
    var indent = initial.customTypography.textIndent;
    var margin = initial.customTypography.marginLeft;
    var alignment = initial.customTypography.alignment;
    var markerColor = initial.markerColor;
    var markerScale = initial.markerScale;
    var paragraphCountMode = initial.paragraphCountMode;
    var customMarker = initial.customMarkerBase64;
    var illustrations = initial.illustrations;
    var preserveVolumes = initial.preserveVolumes;
    var unvolumedMode = initial.unvolumedMode;
    var chaptersPerVolume = initial.chaptersPerVolume;
    var chapterInputRevision = 0, characterInputRevision = 0;
    var charactersPerVolume = initial.charactersPerVolume;
    final initialTitle = initial.titlePage;
    var titleLayout = initialTitle.layout;
    var titleEnabled = initialTitle.enabled;
    var fixedTitle = initialTitle.fixedLayout;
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
    final sourceTags = EpubTitlePageOptions.parseTags(book?.tags ?? '').where((s) => s.length <= 16).toList();
    var tagOverride = book != null && initialTitle.tagBookId == book.bookId;
    final selectedTags = <String>{...initialTitle.tagsFor(book?.bookId ?? '', book?.tags ?? '').where((s) => s.length <= 16).take(8)};
    final availableTags = <String>{...sourceTags, ...selectedTags};
    EpubConfiguration customConfig() => EpubConfiguration(fontSize: fontSize,
      lineHeight: lineHeight, paragraphSpacing: spacing, textIndent: indent, alignment: alignment,
      marginTop: margin, marginBottom: margin, marginLeft: margin, marginRight: margin);
    EpubConfiguration effectiveConfig() => DownloadEpubOptions(layout: layout, customTypography: customConfig()).typography;
    EpubTitlePageOptions titleOptions() => EpubTitlePageOptions(
      enabled: titleEnabled, fixedLayout:fixedTitle, style: titleStyle, layout: titleLayout, showPlatform: titlePlatform,
      showCover: titleCover, showMetadata: titleMetadata, showInContents: titleContents,
      showMessage: titleMessage, showFooter: titleFooter, platform: platform,
      message: message, signature: signature, footer1: footer1, footer2: footer2,
      tagBookId: book == null ? initialTitle.tagBookId : tagOverride ? book.bookId : null,
      selectedTags: book == null ? initialTitle.selectedTags : tagOverride ? selectedTags.toList() : const []);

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
          const SizedBox(height: 16),
          _TypographyPreview(config: effectiveConfig()),
          const SizedBox(height: 20),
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
            SwitchListTile.adaptive(contentPadding: EdgeInsets.zero,title:const Text('可重排扉页'),
              subtitle:Text(fixedTitle?'当前使用固定版式，BookCraft 无法编辑整本 EPUB。':'适合 BookCraft 编辑。字号和分页随阅读器调整。'),
              value:!fixedTitle,onChanged:(v)=>update(()=>fixedTitle=!v)),
            if(fixedTitle)const Text('整页预览 · 长文会缩短显示，完整书名及资料保留在书籍信息页。'),
            const SizedBox(height: 12),
            _TitlePreview(options: titleOptions(), book: book),
            TextButton.icon(onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
              backgroundColor: Colors.white, appBar: AppBar(title: const Text('全屏扉页预览'), backgroundColor: Colors.white),
              body: SafeArea(child: Center(child: _TitlePreview(options: titleOptions(), book: book, fullScreen: true))),
            ))), icon: const Icon(Icons.fullscreen), label: const Text('全屏预览')),
            const SizedBox(height: 12),
            Card(child: ListTile(leading: const Icon(Icons.format_size),
              title: const Text('扉页文字与布局'),
              subtitle: Text('书名 ${titleLayout['titleSize']} · 导语 ${titleLayout['messageSize']} · 底部 ${titleLayout['footerSize']} px'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final result = await Navigator.of(context).push<TitlePageLayout>(MaterialPageRoute(builder: (_) =>
                  _TitleLayoutScreen(options: titleOptions(), book: book)));
                if (!context.mounted || result == null) return;
                update(() => titleLayout = result);
              })),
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
            if (titleMetadata && book != null) ...[
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('自选扉页标签'),
                subtitle: const Text('只影响当前书籍；关闭则使用来源类型或标签'),
                value: tagOverride, onChanged: (v) => update(() => tagOverride = v)),
              if (tagOverride) ...[
                Text('已选 ${selectedTags.length}/8 · 可多选'),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final tag in availableTags)
                    FilterChip(label: Text(tag), selected: selectedTags.contains(tag),
                      onSelected: (v) => update(() {
                        if (v && selectedTags.length < 8) { selectedTags.add(tag); }
                        if (!v) { selectedTags.remove(tag); }
                      })),
                ]),
                TextButton.icon(onPressed: selectedTags.length >= 8 ? null : () async {
                  var input = '';
                  final tag = await showDialog<String>(context: context, builder: (context) => AlertDialog(
                    title: const Text('添加自定义标签'),
                    content: TextField(maxLength: 16, autofocus: true, onChanged: (v) => input = v,
                      decoration: const InputDecoration(hintText: '输入一个标签')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(context, input.trim()), child: const Text('添加')),
                    ],
                  ));
                  if (!context.mounted || tag == null || tag.isEmpty || tag.length > 16) return;
                  update(() { availableTags.add(tag); selectedTags.add(tag); });
                }, icon: const Icon(Icons.add), label: const Text('自定义标签')),
              ],
            ],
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
          SwitchListTile(title: const Text('导出 EPUB 时保留卷目录分组'), value: preserveVolumes, onChanged: (v) => update(() => preserveVolumes = v)),
          if (preserveVolumes) ...[
            const Text('原书无分卷时'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final item in UnvolumedBookMode.values)
                ChoiceChip(label: Text(switch (item) {
                  UnvolumedBookMode.body => '正文',
                  UnvolumedBookMode.byChapters => '按章数分卷',
                  UnvolumedBookMode.byCharacters => '按字数分卷',
                  UnvolumedBookMode.flat => '不分组',
                }), selected: unvolumedMode == item, onSelected: (_) => update(() => unvolumedMode = item)),
            ]),
            if (unvolumedMode == UnvolumedBookMode.byChapters) ...[
              Text('每卷最多 $chaptersPerVolume 章'),
              Wrap(spacing: 8, children: [for (final n in [20, 50, 100, 200, 500])
                ChoiceChip(label: Text('$n 章'), selected: chaptersPerVolume == n,
                  onSelected: (_) => update(() { chaptersPerVolume = n; chapterInputRevision++; }))]),
              TextFormField(key: ValueKey('chaptersPerVolume-$chapterInputRevision'), initialValue: '$chaptersPerVolume',
                keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '自定义每卷章数（1–1000）'),
                onChanged: (v) => update(() => chaptersPerVolume = int.tryParse(v) ?? 0)),
            ],
            if (unvolumedMode == UnvolumedBookMode.byCharacters) ...[
              Text('每卷约 $charactersPerVolume 字（不拆章节，忽略空白）'),
              Wrap(spacing: 8, children: [for (final n in [50000, 100000, 200000, 500000])
                ChoiceChip(label: Text('${n ~/ 10000} 万字'), selected: charactersPerVolume == n,
                  onSelected: (_) => update(() { charactersPerVolume = n; characterInputRevision++; }))]),
              TextFormField(key: ValueKey('charactersPerVolume-$characterInputRevision'), initialValue: '$charactersPerVolume',
                keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '自定义每卷字数（1000–5000000）'),
                onChanged: (v) => update(() => charactersPerVolume = int.tryParse(v) ?? 0)),
            ],
            const Text('已有原始卷目录的小说不重新分卷。'),
          ],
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
            if (!kIsWeb) ...[
              const Divider(),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('自动连续采集评论'),
                subtitle: const Text('统一任务，暂停不生成文件，最终仅导出一次'),
                value: continuousRequests > 0, onChanged: (v) => update(() => continuousRequests = v ? 1000 : 0)),
              if (continuousRequests == 0) const Text('普通单轮最多1000次新增网络请求、30分钟。'),
              if (continuousRequests > 0) ...[
                const Text('本任务新增网络请求总额度（须符合来源授权）'),
                Wrap(spacing: 8, children: [for (final n in [100, 500, 1000])
                  ChoiceChip(label: Text('$n 次'), selected: continuousRequests == n,
                    onSelected: (_) => update(() => continuousRequests = n))]),
                const Text('顺序访问，不并发；连续模式按额度分批（最多80/180/250次），共用总额度，不自动刷新。'),
                Wrap(spacing:8,children:[for(final item in ParagraphCollectionStrategy.values)
                  ChoiceChip(label:Text(switch(item){ParagraphCollectionStrategy.coverage=>'全书覆盖',ParagraphCollectionStrategy.popular=>'热门优先',ParagraphCollectionStrategy.complete=>'完整优先',ParagraphCollectionStrategy.custom=>'章节顺序'}),
                    selected:continuousStrategy==item,onSelected:(_)=>update(()=>continuousStrategy=item))]),
                SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('采集结束时自动导出部分收录版'),
                  subtitle:const Text('预算耗尽、网络中断或来源停止时可导出已验证内容；主动暂停不自动导出'),
                  value:continuousExportPartial,onChanged:(v)=>update(()=>continuousExportPartial=v)),
              ],
            ],
            const Text('每段最大评论数'),
            Wrap(spacing: 8, children: [for (final n in [1, 3, 5, 10, 20])
              ChoiceChip(label: Text('$n 条'), selected: paragraphReviewLimit == n,
                onSelected: (_) => update(() => paragraphReviewLimit = n))]),
          ],
          ],
          if (section == 'marker' || section == 'all') ...[
            const Text('气泡数字显示'),
            Wrap(spacing: 8, children: [
              for (final item in ParagraphCountMode.values)
                ChoiceChip(label: Text(item == ParagraphCountMode.source ? '来源实际段评数' : '本次导出段评数'),
                  selected: paragraphCountMode == item, onSelected: (_) => update(() => paragraphCountMode = item)),
            ]),
            const Text('来源数量以已核验气泡为准；未获得来源总数时显示已导出数量。点击气泡只展示真正收录的评论。'),
            const SizedBox(height: 12),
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
            if (!sourceAvailable) const Text('在应用设置中统一授权自动评论；来源及段落匹配可能失败，图片仅能随合法来源的数据内嵌。'),
            if (!settingsOnly && section == 'all') CheckboxListTile(contentPadding: EdgeInsets.zero,
              title: const Text('允许评论不可用时仅生成可用内容（标记为部分完成）'),
              value: allowWithoutReviews, onChanged: (v) => update(() => allowWithoutReviews = v ?? false)),
          ],
        ])),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: 
          FilledButton(onPressed: picking || chaptersPerVolume < 1 || chaptersPerVolume > 1000 || charactersPerVolume < 1000 || charactersPerVolume > 5000000 || (marker == DownloadReviewMarker.customImage && customMarker == null) || (!settingsOnly && section == 'all' && !sourceAvailable && (bookReviews || paragraphReviews) && !allowWithoutReviews)
            ? null : () => Navigator.pop(context, DownloadEpubOptions(layout: layout,
              marker: marker, paragraphCountMode: paragraphCountMode,
              bookReviews: bookReviews, paragraphReviews: paragraphReviews,
              cover: cover, commentImages: commentImages, allowWithoutReviews: allowWithoutReviews,
              bookReviewLimit: bookReviewLimit, paragraphReviewLimit: paragraphReviewLimit, sort: sort,
              continuousRequests: continuousRequests,continuousStrategy:continuousStrategy,continuousExportPartial:continuousExportPartial,
              markerColor: markerColor, markerScale: markerScale, customMarkerBase64: customMarker,
              illustrations: illustrations, preserveVolumes: preserveVolumes,
              unvolumedMode: unvolumedMode, chaptersPerVolume: chaptersPerVolume, charactersPerVolume: charactersPerVolume, titlePage: titleOptions(), customTypography: customConfig())),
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

class _TitleLayoutScreen extends StatefulWidget {
  const _TitleLayoutScreen({required this.options, this.book});
  final EpubTitlePageOptions options;
  final Book? book;
  @override
  State<_TitleLayoutScreen> createState() => _TitleLayoutScreenState();
}

class _TitleLayoutScreenState extends State<_TitleLayoutScreen> {
  late TitlePageLayout layout = widget.options.layout;
  EpubTitlePageOptions get options => EpubTitlePageOptions.fromJson({
    ...widget.options.toJson(), 'layout': layout.toJson(),
  });
  static const labels = <String, String>{
    'platformSize': '平台名称字号', 'titleSize': '书名字号', 'authorSize': '作者字号',
    'valueSize': '三栏数值字号', 'labelSize': '三栏说明字号',
    'messageSize': '中间导语字号', 'signatureSize': '署名字号', 'footerSize': '底部两行字号',
    'upperOffset': '上半区上下偏移', 'metadataOffset': '三栏资料上下偏移',
    'messageOffset': '中间导语上下偏移', 'footerOffset': '底部说明上下偏移',
    'coverGap': '封面到书名间距', 'authorGap': '书名到作者间距',
    'metadataGap': '作者到三栏间距', 'messageHeight': '导语区域高度',
  };
  Widget control(String key) {
    final range = TitlePageLayout.limits[key]!;
    return _slider(labels[key]!, layout[key].toDouble(), range.$1.toDouble(), range.$3.toDouble(),
      range.$3 - range.$1, (v) => setState(() => layout = layout.withValue(key, v.round())));
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('扉页文字与布局')),
      body: SafeArea(child: Column(children: [
        Flexible(flex: 5, child: Container(color: Colors.white, width: double.infinity,
          child: _TitlePreview(options: options, book: widget.book, fullScreen: true))),
        const Divider(height: 1),
        Flexible(flex: 5, child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('文字大小', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final item in [('小', .85), ('标准', 1.0), ('大', 1.15)])
              ChoiceChip(label: Text(item.$1), selected: TitlePageLayout.fontKeys.every((k) =>
                layout[k] == layout.withFontPreset(item.$2)[k]),
                onSelected: (_) => setState(() => layout = layout.withFontPreset(item.$2))),
          ]),
          const SizedBox(height: 8),
          Text(options.fixedLayout?'正数向下，负数向上。调整只影响扉页，不影响正文。长文可能缩短以保持单页。':'可重排扉页使用相对字号，保留完整文案。'),
          ExpansionTile(title: const Text('高级字号'), children: [for (final key in TitlePageLayout.fontKeys) control(key)]),
          if(options.fixedLayout)ExpansionTile(title: const Text('区域位置与间距'), children: [
            for (final key in TitlePageLayout.positionKeys) control(key),
          ]),
          ExpansionTile(title: const Text('字体加重与底部对齐'), children: [
            for (final entry in TitlePageLayout.boldKeys.entries)
              SwitchListTile(title: Text('${entry.value}加粗'), value: layout[entry.key] == 1,
                onChanged: (v) => setState(() => layout = layout.withValue(entry.key, v ? 1 : 0))),
            const Text('底部说明对齐'),
            Wrap(spacing: 8, children: [
              for (final item in [(0, '左对齐'), (1, '居中'), (2, '右对齐')])
                ChoiceChip(label: Text(item.$2), selected: layout['footerAlign'] == item.$1,
                  onSelected: (_) => setState(() => layout = layout.withValue('footerAlign', item.$1))),
            ]),
          ]),
          for (final edge in ['top', 'bottom'])
            ExpansionTile(title: Text(edge == 'top' ? '导语上方分隔线' : '导语下方分隔线'), children: [
              Wrap(spacing: 6, children: [
                for (final item in [(0, '随模板'), (1, '隐藏'), (2, '实线'), (3, '虚线'), (4, '点线')])
                  ChoiceChip(label: Text(item.$2), selected: layout['${edge}LineStyle'] == item.$1,
                    onSelected: (_) => setState(() => layout = layout.withValue('${edge}LineStyle', item.$1))),
              ]),
              Wrap(spacing: 8, children: [
                for (final value in [0xaaaaaa, 0x333333, 0x777777, 0x8d5149, 0x527c78, 0x536e9a])
                  ChoiceChip(label: Text('#${value.toRadixString(16).padLeft(6, '0')}'),
                    avatar: CircleAvatar(backgroundColor: Color(0xff000000 | value)),
                    selected: layout['${edge}LineColor'] == value,
                    onSelected: (_) => setState(() => layout = layout.withValue('${edge}LineColor', value))),
              ]),
              _slider('粗细', layout['${edge}LineWidth'].toDouble(), 1, 3, 2,
                (v) => setState(() => layout = layout.withValue('${edge}LineWidth', v.round()))),
              _slider('长度 %', layout['${edge}LineLength'].toDouble(), 40, 100, 12,
                (v) => setState(() => layout = layout.withValue('${edge}LineLength', v.round()))),
            ]),
          TextButton(onPressed: () => setState(() => layout = const TitlePageLayout()), child: const Text('恢复默认布局')),
        ])),
      ])),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(16), child:
        FilledButton(onPressed: () => Navigator.pop(context, layout), child: const Text('应用扉页布局')))),
    );
  }
}

class _TitlePreview extends StatelessWidget {
  const _TitlePreview({required this.options, this.book, this.fullScreen = false});
  final EpubTitlePageOptions options;
  final Book? book;
  final bool fullScreen;
  @override
  Widget build(BuildContext context) {
    final l = options.layout;
    if(!options.fixedLayout){
      Widget rule(String edge)=>FractionallySizedBox(widthFactor:l['${edge}LineLength']/100,child:_line(edge));
      Widget line(String text,String region,String size,{TextAlign align=TextAlign.center})=>
        Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Text(text,textAlign:align,style:TextStyle(
          fontSize:l[size].toDouble(),fontWeight:l.bold(region)?FontWeight.w600:FontWeight.normal,color:const Color(0xff292929))));
      final page=ColoredBox(color:Colors.white,child:Padding(padding:const EdgeInsets.symmetric(vertical:18,horizontal:16),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(options.showPlatform)line(_render(options.platform),'platform-label','platformSize'),
          if(options.showCover)Padding(padding:const EdgeInsets.symmetric(vertical:12),
            child:book?.imgUrl.startsWith('https://')==true?Image.network(book!.imgUrl,height:144,cacheWidth:320,fit:BoxFit.contain,
              errorBuilder:(_,_,_)=>const Icon(Icons.menu_book_outlined,size:52,color:Color(0xff527c78))):
              const Icon(Icons.menu_book_outlined,size:52,color:Color(0xff527c78))),
          line(book?.title??'星光下的旅行','title','titleSize'),
          line(book?.author??'示例作者','author','authorSize'),
          if(options.showMetadata)Wrap(alignment:WrapAlignment.center,spacing:18,children:[
            for(final entry in _metadata)Column(mainAxisSize:MainAxisSize.min,children:[
              line(entry.$1,'meta-value','valueSize'),line(entry.$2,'meta-label','labelSize')])
          ]),
          if(options.showMessage)...[
            const SizedBox(height:12),rule('top'),
            if(options.message.trim().isNotEmpty)line(_render(options.message),'message-text','messageSize',align:TextAlign.left),
            if(options.signature.trim().isNotEmpty)line(_render(options.signature),'signature','signatureSize',align:TextAlign.right),
            rule('bottom'),const SizedBox(height:12)
          ],
          if(options.showFooter)for(final text in [options.footer1,options.footer2])
            if(text.trim().isNotEmpty)line(_render(text),'footer-line','footerSize',align:switch(l.footerAlignment){
              'left'=>TextAlign.left,'right'=>TextAlign.right,_=>TextAlign.center}),
        ])));
      return fullScreen?SingleChildScrollView(child:page):page;
    }
    final page = FittedBox(fit: BoxFit.contain, child: Container(width: 600, height: 1300,
      color: Colors.white, child: Stack(children: [
        if (options.showPlatform && options.platform.trim().isNotEmpty) Positioned(top: l.platformTop.toDouble(), left: 60, width: 480,
          child: _text(_render(options.platform), 'platform-label', 'platformSize', color: options.style == TitlePageStyle.minimal ? const Color(0xff555555) : const Color(0xff8d5149))),
        if (options.showCover) Positioned(top: l.coverTop.toDouble(), left: 203, width: 194, height: 260,
          child: Container(color: const Color(0xffdce7e5), alignment: Alignment.center,
            child: book?.imgUrl.isNotEmpty == true ? Image.network(book!.imgUrl, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.menu_book_outlined, size: 72)) : const Icon(Icons.menu_book_outlined, size: 72, color: Color(0xff527c78)))),
        Positioned(top: l.titleTop.toDouble(), left: 48, width: 504, child: _text(book?.title ?? '星光下的旅行', 'title', 'titleSize')),
        Positioned(top: l.authorTop.toDouble(), left: 48, width: 504, child: _text(book?.author ?? '示例作者', 'author', 'authorSize')),
        if (options.showMetadata) Positioned(top: l.metadataTop.toDouble(), left: 36, width: 528, child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            for (final pair in _metadata) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 7),
              child: _text(pair.$1, 'meta-value', 'valueSize'))),
          ]),
          const SizedBox(height: 7),
          Row(children: [
            for (final pair in _metadata) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 7),
              child: _text(pair.$2, 'meta-label', 'labelSize', color: const Color(0xff555555)))),
          ]),
        ])),
        if (options.showMessage && (options.message.trim().isNotEmpty || options.signature.trim().isNotEmpty))
          Positioned(top: l.messageTop.toDouble(), left: 75, width: 450,
            child: Container(constraints: BoxConstraints(maxHeight: l['messageHeight'].toDouble()),
              clipBehavior: Clip.hardEdge, decoration: const BoxDecoration(),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _line('top'),
                const SizedBox(height: 14),
                if (options.message.trim().isNotEmpty) _text(_render(options.message), 'message-text', 'messageSize',
                  align: TextAlign.left, maxLines: l.messageLines),
                if (options.signature.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerRight, child: _text(_render(options.signature), 'signature', 'signatureSize', align: TextAlign.right)),
                ],
                const SizedBox(height: 14),
                _line('bottom'),
              ]))),
        if (options.showFooter) Positioned(top: l.footerTop.toDouble(), left: 48, width: 504, child: Column(children: [
          if (options.footer1.trim().isNotEmpty) ...[_text(_render(options.footer1), 'footer-line', 'footerSize'), const SizedBox(height: 6)],
          if (options.footer2.trim().isNotEmpty) _text(_render(options.footer2), 'footer-line', 'footerSize'),
        ])),
      ])));
    return fullScreen ? SizedBox.expand(child: page) : AspectRatio(aspectRatio: 600 / 1300, child: page);
  }
  List<(String, String)> get _metadata {
    final current = book;
    if (current == null) return [('科幻', '类型'), ('未知', '上架'), ('231.3', '万字 / 完结')];
    return downloadTitleMetadata(current, options).entries.map((e) => (e.value, e.key)).toList();
  }
  String _render(String value) => options.render(value, title: book?.title ?? '星光下的旅行', author: book?.author ?? '示例作者');
  Widget _text(String value, String region, String key, {Color color = const Color(0xff292929), TextAlign align = TextAlign.center, int maxLines = 2}) =>
    SizedBox(width: region == 'footer-line' ? 504 : null, child:
    Text(options.layout.fit(value, region), textScaler: TextScaler.noScaling,
      textAlign: region == 'footer-line' ? switch (options.layout.footerAlignment) {
        'left' => TextAlign.left, 'right' => TextAlign.right, _ => TextAlign.center,
      } : align, maxLines: maxLines, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: options.layout[key].toDouble(), color: color, height: 1.25,
        fontWeight: options.layout.bold(region) ? FontWeight.w600 : FontWeight.normal)));
  Widget _line(String edge) {
    final layout = options.layout;
    final style = layout.lineStyle(edge, options.style);
    if (style == 'none') return const SizedBox(height: 1);
    final width = 450.0 * layout['${edge}LineLength'] / 100;
    final thickness = layout['${edge}LineWidth'].toDouble();
    final color = Color(0xff000000 | layout['${edge}LineColor']);
    return CustomPaint(size: Size(width, thickness), painter: _TitleLinePainter(style, color, thickness));
  }
}

class _TitleLinePainter extends CustomPainter {
  const _TitleLinePainter(this.style, this.color, this.thickness);
  final String style;
  final Color color;
  final double thickness;
  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()..color = color..strokeWidth = thickness;
    final dash = style == 'solid' ? size.width : style == 'dotted' ? thickness : thickness * 4;
    for (var x = 0.0; x < size.width; x += dash + thickness * 2) {
      canvas.drawLine(Offset(x, size.height / 2), Offset((x + dash).clamp(0.0, size.width).toDouble(), size.height / 2), brush);
    }
  }
  @override
  bool shouldRepaint(_TitleLinePainter oldDelegate) =>
    style != oldDelegate.style || color != oldDelegate.color || thickness != oldDelegate.thickness;
}

class _TypographyPreview extends StatelessWidget {
  const _TypographyPreview({required this.config});
  final EpubConfiguration config;
  @override
  Widget build(BuildContext context) {
    final size = config.fontSize;
    final align = switch (config.alignment) {
      'center' => TextAlign.center, 'justify' => TextAlign.justify,
      'right' => TextAlign.right, _ => TextAlign.left,
    };
    return Card(color: const Color(0xfffaf7f0), child: LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Padding(padding: EdgeInsets.fromLTRB(width * config.marginLeft / 100, 18,
        width * config.marginRight / 100, 18), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('实时预览 · ${size.toStringAsFixed(0)} px / 行高 ${config.lineHeight}',
            key: const ValueKey('typography-preview-summary'), style: const TextStyle(fontSize: 12, color: Color(0xff6b665c))),
          const SizedBox(height: 12),
          Text('第一章　夜色', textAlign: TextAlign.center, textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: size * 1.2, color: const Color(0xff292929))),
          SizedBox(height: size * 1.2),
          for (final paragraph in const [
            '夜色渐深，风吹过窗外的树梢。她低头翻开书页，灯光落在纸面上。',
            '远处的街道逐渐安静下来，只有微风与细雨相伴。她继续读着那段熟悉的故事。',
            '每一次翻页，都像是走进另一个世界。'
          ]) Padding(padding: EdgeInsets.symmetric(vertical: size * config.paragraphSpacing / 2),
            child: Text.rich(TextSpan(children: [
              WidgetSpan(child: SizedBox(width: (size * config.textIndent).clamp(0.0, width * .5).toDouble())),
              TextSpan(text: paragraph),
            ]), textAlign: align, textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: size, height: config.lineHeight, color: const Color(0xff292929)))),
          const SizedBox(height: 8),
          const Text('同一组导出参数；阅读器可能覆盖字号或字体。', style: TextStyle(fontSize: 11, color: Color(0xff6b665c))),
        ],
      ));
    }));
  }
}
