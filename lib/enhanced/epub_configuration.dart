/// Portable EPUB typography. Units: fontSize px, spacing/indent em, margins %.
class EpubConfiguration {
  final double fontSize, lineHeight, paragraphSpacing, textIndent;
  final double marginTop, marginRight, marginBottom, marginLeft;
  final String alignment, titleTemplate;
  final bool pageBreakBeforeChapter, showVolumeTitle, showIllustrations;
  final bool showUpdated, showDescription, showCopyright;

  const EpubConfiguration({
    this.fontSize = 16, this.lineHeight = 1.8,
    this.paragraphSpacing = 0.5, this.textIndent = 2,
    this.marginTop = 5, this.marginRight = 5,
    this.marginBottom = 5, this.marginLeft = 5,
    this.alignment = 'start', this.titleTemplate = '{title}',
    this.pageBreakBeforeChapter = true, this.showVolumeTitle = true,
    this.showIllustrations = true, this.showUpdated = true,
    this.showDescription = true, this.showCopyright = true,
  });

  static const standard = EpubConfiguration();
  static const compact = EpubConfiguration(fontSize: 15, lineHeight: 1.5,
      paragraphSpacing: 0.25, marginTop: 3, marginRight: 3,
      marginBottom: 3, marginLeft: 3);
  static const loose = EpubConfiguration(fontSize: 18, lineHeight: 2,
      paragraphSpacing: 0.8, marginTop: 7, marginRight: 7,
      marginBottom: 7, marginLeft: 7);

  /// Throws ArgumentError; constructors remain const and validate at export.
  void validate() {
    void range(String name, double value, double min, double max) {
      if (!value.isFinite || value < min || value > max) {
        throw ArgumentError.value(value, name, 'Expected $min..$max');
      }
    }
    range('fontSize', fontSize, 8, 72);
    range('lineHeight', lineHeight, 1, 4);
    range('paragraphSpacing', paragraphSpacing, 0, 5);
    range('textIndent', textIndent, 0, 10);
    for (final entry in {'marginTop': marginTop, 'marginRight': marginRight,
      'marginBottom': marginBottom, 'marginLeft': marginLeft}.entries) {
      range(entry.key, entry.value, 0, 40);
    }
    if (!['start', 'left', 'right', 'center', 'justify'].contains(alignment)) {
      throw ArgumentError.value(alignment, 'alignment');
    }
    final remainder = titleTemplate.replaceAll(
        RegExp(r'\{(title|index|volume)\}'), '');
    if (titleTemplate.trim().isEmpty || remainder.contains('{') ||
        remainder.contains('}')) {
      throw ArgumentError('titleTemplate supports {title}, {index}, {volume}');
    }
    for (final r in titleTemplate.runes) {
      if (!(r == 9 || r == 10 || r == 13 ||
          (r >= 32 && r <= 0xd7ff) || (r >= 0xe000 && r <= 0xfffd) ||
          (r >= 0x10000 && r <= 0x10ffff))) {
        throw ArgumentError('Invalid XML character in titleTemplate');
      }
    }
  }

  String formatTitle(String title, int index, String? volume) =>
      titleTemplate.replaceAllMapped(RegExp(r'\{(title|index|volume)\}'),
          (m) => {'title': title, 'index': '$index', 'volume': volume ?? ''}[m[1]]!);

  Map<String, dynamic> toJson() => {
    'fontSize': fontSize, 'lineHeight': lineHeight,
    'paragraphSpacing': paragraphSpacing, 'textIndent': textIndent,
    'marginTop': marginTop, 'marginRight': marginRight,
    'marginBottom': marginBottom, 'marginLeft': marginLeft,
    'alignment': alignment, 'titleTemplate': titleTemplate,
    'pageBreakBeforeChapter': pageBreakBeforeChapter,
    'showVolumeTitle': showVolumeTitle, 'showIllustrations': showIllustrations,
    'showUpdated': showUpdated, 'showDescription': showDescription,
    'showCopyright': showCopyright,
  };

  /// Missing keys use standard defaults; unknown keys and wrong types fail.
  factory EpubConfiguration.fromJson(Map<String, dynamic> json) {
    final defaults = standard.toJson();
    for (final key in json.keys) {
      if (!defaults.containsKey(key)) throw ArgumentError('Unknown key: $key');
    }
    T read<T>(String key) {
      final value = json.containsKey(key) ? json[key] : defaults[key];
      if (value is! T) throw ArgumentError('Invalid type for $key');
      return value;
    }
    final result = EpubConfiguration(
      fontSize: read<num>('fontSize').toDouble(),
      lineHeight: read<num>('lineHeight').toDouble(),
      paragraphSpacing: read<num>('paragraphSpacing').toDouble(),
      textIndent: read<num>('textIndent').toDouble(),
      marginTop: read<num>('marginTop').toDouble(),
      marginRight: read<num>('marginRight').toDouble(),
      marginBottom: read<num>('marginBottom').toDouble(),
      marginLeft: read<num>('marginLeft').toDouble(),
      alignment: read<String>('alignment'), titleTemplate: read<String>('titleTemplate'),
      pageBreakBeforeChapter: read<bool>('pageBreakBeforeChapter'),
      showVolumeTitle: read<bool>('showVolumeTitle'),
      showIllustrations: read<bool>('showIllustrations'),
      showUpdated: read<bool>('showUpdated'),
      showDescription: read<bool>('showDescription'),
      showCopyright: read<bool>('showCopyright'),
    );
    result.validate();
    return result;
  }

  String toCss() {
    validate();
    return '''
body { font-size: ${fontSize}px; line-height: $lineHeight; margin: $marginTop% $marginRight% $marginBottom% $marginLeft%; text-align: $alignment; }
p { margin: ${paragraphSpacing}em 0; text-indent: ${textIndent}em; }
.chapter { break-before: ${pageBreakBeforeChapter ? 'page' : 'auto'}; page-break-before: ${pageBreakBeforeChapter ? 'always' : 'auto'}; }
.illustration { text-align: center; margin: 1em 0; }
.illustration img { max-width: 100%; height: auto; object-fit: contain; }
.updated, .volume-title { text-indent: 0; }
''';
  }
}
