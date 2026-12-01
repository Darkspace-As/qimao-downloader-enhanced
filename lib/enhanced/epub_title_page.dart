/// Configurable, reflowable front matter. All user text is plain text.
/// Defaults identify a personal export, not an official publisher edition.
enum TitlePageStyle { classic, simple, minimal }

class EpubTitlePageOptions {
  const EpubTitlePageOptions({
    this.enabled = true, this.style = TitlePageStyle.classic,
    this.showPlatform = true, this.showCover = true, this.showMetadata = true,
    this.showInContents = true, this.showMessage = true, this.showFooter = true,
    this.platform = '七猫小说', this.message = '感谢阅读，请支持正版作品。',
    this.signature = '作者：{author}',
    this.footer1 = '来源：七猫小说 · 个人电子书导出',
    this.footer2 = '请尊重原作者及权利人的合法权益。',
    this.tagBookId, this.selectedTags = const [],
  });
  final bool enabled, showPlatform, showCover, showMetadata, showInContents, showMessage, showFooter;
  final TitlePageStyle style;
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
    'enabled': enabled, 'style': style.name, 'showPlatform': showPlatform,
    'showCover': showCover, 'showMetadata': showMetadata, 'showInContents': showInContents,
    'showMessage': showMessage, 'showFooter': showFooter,
    'platform': platform, 'message': message, 'signature': signature,
    'footer1': footer1, 'footer2': footer2,
    'tagBookId': tagBookId, 'selectedTags': selectedTags,
  };

  factory EpubTitlePageOptions.fromJson(Map<String, dynamic> json) {
    final defaults = const EpubTitlePageOptions().toJson();
    T read<T>(String key) => (json.containsKey(key) ? json[key] : defaults[key]) as T;
    final result = EpubTitlePageOptions(enabled: read<bool>('enabled'),
      style: TitlePageStyle.values.byName(read<String>('style')),
      showPlatform: read<bool>('showPlatform'), showCover: read<bool>('showCover'),
      showMetadata: read<bool>('showMetadata'), showInContents: read<bool>('showInContents'),
      showMessage: read<bool>('showMessage'), showFooter: read<bool>('showFooter'),
      platform: read<String>('platform'), message: read<String>('message'),
      signature: read<String>('signature'), footer1: read<String>('footer1'), footer2: read<String>('footer2'),
      tagBookId: read<String?>('tagBookId'), selectedTags: List<String>.unmodifiable(read<List<dynamic>>('selectedTags').cast<String>()));
    result.validate();
    return result;
  }
}
