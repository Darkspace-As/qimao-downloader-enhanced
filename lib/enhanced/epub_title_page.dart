/// Configurable, reflowable front matter. All user text is plain text.
/// Defaults identify a personal export, not an official publisher edition.
enum TitlePageStyle { classic, simple, minimal }

/// Shared geometry for the fixed 600 × 1300 title page and Flutter preview.
/// The ranges reserve non-overlapping vertical regions even at extreme settings.
class TitlePageLayout {
  const TitlePageLayout() : _values = const {};
  TitlePageLayout._(Map<String, int> values) : _values = Map.unmodifiable(values);
  final Map<String, int> _values;

  // (minimum, default, maximum)
  static const limits = <String, (int, int, int)>{
    'platformSize': (18, 22, 28), 'titleSize': (22, 30, 32),
    'authorSize': (14, 18, 22), 'valueSize': (16, 22, 24),
    'labelSize': (12, 15, 18), 'messageSize': (16, 21, 24),
    'signatureSize': (16, 21, 24), 'footerSize': (13, 17, 20),
    'upperOffset': (-20, 0, 30), 'metadataOffset': (-15, 0, 15),
    'messageOffset': (-20, 0, 20), 'footerOffset': (-20, 0, 20),
    'coverGap': (12, 22, 32), 'authorGap': (6, 12, 18),
    'metadataGap': (12, 22, 32), 'messageHeight': (190, 210, 230),
    'footerAlign': (0, 1, 2),
    'titleBold': (0, 0, 1), 'authorBold': (0, 0, 1),
    'valueBold': (0, 1, 1), 'labelBold': (0, 1, 1),
    'messageBold': (0, 0, 1), 'signatureBold': (0, 0, 1), 'footerBold': (0, 0, 1),
    'topLineStyle': (0, 0, 4), 'bottomLineStyle': (0, 0, 4),
    'topLineColor': (0, 0xaaaaaa, 0xffffff), 'bottomLineColor': (0, 0xaaaaaa, 0xffffff),
    'topLineWidth': (1, 1, 3), 'bottomLineWidth': (1, 1, 3),
    'topLineLength': (40, 100, 100), 'bottomLineLength': (40, 100, 100),
  };
  static const fontKeys = ['platformSize', 'titleSize', 'authorSize', 'valueSize',
    'labelSize', 'messageSize', 'signatureSize', 'footerSize'];

  static const positionKeys = ['upperOffset', 'metadataOffset', 'messageOffset', 'footerOffset',
    'coverGap', 'authorGap', 'metadataGap', 'messageHeight'];
  static const boldKeys = <String, String>{
    'titleBold': '书名', 'authorBold': '作者', 'valueBold': '三栏数值', 'labelBold': '三栏说明',
    'messageBold': '中间导语', 'signatureBold': '署名', 'footerBold': '底部说明',
  };
  String get footerAlignment => ['left', 'center', 'right'][this['footerAlign']];
  bool bold(String region) => switch (region) {
    'platform-label' => true, 'title' => this['titleBold'] == 1, 'author' => this['authorBold'] == 1,
    'meta-value' => this['valueBold'] == 1, 'meta-label' => this['labelBold'] == 1,
    'message-text' => this['messageBold'] == 1, 'signature' => this['signatureBold'] == 1,
    'footer-line' => this['footerBold'] == 1, _ => false,
  };
  String lineStyle(String edge, TitlePageStyle template) => switch (this['${edge}LineStyle']) {
    0 => template == TitlePageStyle.classic ? 'dashed' : 'none',
    1 => 'none', 2 => 'solid', 3 => 'dashed', _ => 'dotted',
  };
  String lineColor(String edge) => '#${this['${edge}LineColor'].toRadixString(16).padLeft(6, '0')}';
  String cssWeight(String region) => bold(region) ? '600' : 'normal';

  int operator [](String key) => _values[key] ?? limits[key]!.$2;
  Map<String, int> toJson() => {for (final key in limits.keys) key: this[key]};

  factory TitlePageLayout.fromJson(Map<String, dynamic> json) {
    final values = <String, int>{};
    for (final e in limits.entries) {
      if (!json.containsKey(e.key)) continue;
      final v = json[e.key];
      if (v is! int || v < e.value.$1 || v > e.value.$3) {
        throw ArgumentError('扉页参数超出范围：${e.key}');
      }
      values[e.key] = v;
    }
    return TitlePageLayout._(values);
  }

  TitlePageLayout withValue(String key, int value) {
    if (!limits.containsKey(key)) throw ArgumentError('Unknown title layout parameter');
    return TitlePageLayout.fromJson({...toJson(), key: value});
  }

  TitlePageLayout withFontPreset(double scale) {
    final values = toJson();
    for (final key in fontKeys) {
      final range = limits[key]!;
      values[key] = (range.$2 * scale).round().clamp(range.$1, range.$3).toInt();
    }
    return TitlePageLayout.fromJson(values);
  }

  int get platformTop => 55 + this['upperOffset'];
  int get coverTop => 153 + this['upperOffset'];
  int get titleTop => coverTop + 260 + this['coverGap'];
  int get authorTop => titleTop + 80 + this['authorGap'];
  int get metadataTop => authorTop + 56 + (this['metadataGap'] + this['metadataOffset']).clamp(4, 47).toInt();
  int get messageTop => 810 + this['messageOffset'];
  int get footerTop => 1120 + this['footerOffset'];
  int get messageLines => ((this['messageHeight'] - 46 - 2 * this['signatureSize'] * 1.25) /
      (this['messageSize'] * 1.25)).floor().clamp(1, 4).toInt();

  /// Conservative text budget, shared by preview and export. Actual glyph metrics
  /// vary by font/reader; CSS and Flutter also bound each text region.
  String fit(String value, String region) {
    final (size, width, lines) = switch (region) {
      'platform-label' => (this['platformSize'], 480, 2),
      'title' => (this['titleSize'], 504, 2),
      'author' => (this['authorSize'], 504, 2),
      'meta-value' => (this['valueSize'], 162, 2),
      'meta-label' => (this['labelSize'], 162, 2),
      'message-text' => (this['messageSize'], 450, messageLines),
      'signature' => (this['signatureSize'], 450, 2),
      'footer-line' => (this['footerSize'], 504, 2),
      _ => (18, 450, 2),
    };
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    final budget = width / size * lines * .94;
    var used = 0.0;
    final chars = <int>[];
    for (final c in text.runes) {
      final weight = c < 128 ? .60 : 1.0;
      if (used + weight > budget - 1) {
        return '${String.fromCharCodes(chars)}…';
      }
      chars.add(c);
      used += weight;
    }
    return text;
  }
}

class EpubTitlePageOptions {
  const EpubTitlePageOptions({
    this.enabled = true, this.fixedLayout = false, this.style = TitlePageStyle.classic,
    this.showPlatform = true, this.showCover = true, this.showMetadata = true,
    this.showInContents = true, this.showMessage = true, this.showFooter = true,
    this.platform = '七猫小说', this.message = '感谢阅读，请支持正版作品。',
    this.signature = '作者：{author}',
    this.footer1 = '来源：七猫小说 · 个人电子书导出',
    this.footer2 = '请尊重原作者及权利人的合法权益。',
    this.tagBookId, this.selectedTags = const [],
    this.layout = const TitlePageLayout(),
  });
  final bool fixedLayout;
  final bool enabled, showPlatform, showCover, showMetadata, showInContents, showMessage, showFooter;
  final TitlePageStyle style;
  final TitlePageLayout layout;
  final String platform, message, signature, footer1, footer2;
  // A tag override belongs to exactly one book, never to unrelated downloads.
  final String? tagBookId;
  final List<String> selectedTags;
  static const canvasWidth = 600;
  static const canvasHeight = 1300;

  List<String> tagsFor(String bookId, String original) => tagBookId == bookId
      ? List.unmodifiable(selectedTags) : parseTags(original);
  static List<String> parseTags(String text) => text.split(RegExp(r'[,，、;；]+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();

  String render(String text, {required String title, required String author}) =>
    text.replaceAllMapped(RegExp(r'\{(title|author)\}'), (m) => m[1] == 'title' ? title : author);

  void validate() {
    if ((tagBookId?.length ?? 0) > 120 || selectedTags.length > 8 || selectedTags.toSet().length != selectedTags.length || selectedTags.any((s) => s.trim().isEmpty || s.length > 16)) {
      throw ArgumentError('标签最多 8 个，每个最多 16 字');
    }
    for (final text in [platform, message, signature, footer1, footer2, ...selectedTags]) {
      if (text.length > 500 || text.runes.any((c) => !(c == 9 || c == 10 || c == 13 ||
        (c >= 32 && c <= 0xd7ff) || (c >= 0xe000 && c <= 0xfffd) ||
        (c >= 0x10000 && c <= 0x10ffff)))) {
        throw ArgumentError('扉页文案过长或包含非法字符');
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled, 'fixedLayout':fixedLayout, 'style': style.name, 'showPlatform': showPlatform,
    'showCover': showCover, 'showMetadata': showMetadata, 'showInContents': showInContents,
    'showMessage': showMessage, 'showFooter': showFooter,
    'platform': platform, 'message': message, 'signature': signature,
    'footer1': footer1, 'footer2': footer2,
    'tagBookId': tagBookId, 'selectedTags': selectedTags, 'layout': layout.toJson(),
  };

  factory EpubTitlePageOptions.fromJson(Map<String, dynamic> json) {
    final defaults = const EpubTitlePageOptions().toJson();
    T read<T>(String key) => (json.containsKey(key) ? json[key] : defaults[key]) as T;
    final result = EpubTitlePageOptions(enabled: read<bool>('enabled'),
      // Existing saved layouts used an explicitly positioned 600x1300 canvas.
      fixedLayout: json.containsKey('fixedLayout') ? read<bool>('fixedLayout') : true,
      style: TitlePageStyle.values.byName(read<String>('style')),
      showPlatform: read<bool>('showPlatform'), showCover: read<bool>('showCover'),
      showMetadata: read<bool>('showMetadata'), showInContents: read<bool>('showInContents'),
      showMessage: read<bool>('showMessage'), showFooter: read<bool>('showFooter'),
      platform: read<String>('platform'), message: read<String>('message'),
      signature: read<String>('signature'), footer1: read<String>('footer1'), footer2: read<String>('footer2'),
      layout: TitlePageLayout.fromJson(read<Map<String, dynamic>>('layout')),
      tagBookId: read<String?>('tagBookId'), selectedTags: List<String>.unmodifiable(read<List<dynamic>>('selectedTags').cast<String>()));
    result.validate();
    return result;
  }
}
