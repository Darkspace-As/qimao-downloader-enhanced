// SSLA v1.0 or later; non-commercial.
class ReadingState {
  const ReadingState({required this.chapterId, this.offset = 0,
    this.fontSize = 20, this.lineHeight = 1.7, this.background = 'system',
    this.font = 'system', this.showComments = true, this.bookmarks = const {}});
  final String chapterId, background, font;
  final double offset, fontSize, lineHeight;
  final bool showComments;
  final Map<String, double> bookmarks;

  Map<String, dynamic> toJson() => {
    'chapterId': chapterId, 'offset': offset, 'fontSize': fontSize,
    'lineHeight': lineHeight, 'background': background, 'font': font,
    'showComments': showComments, 'bookmarks': bookmarks,
  };

  factory ReadingState.fromJson(Map<String, dynamic> json) {
    double number(Object? value, double min, double max) {
      if (value is! num || !value.isFinite || value < min || value > max) {
        throw const FormatException('阅读位置或外观数值无效');
      }
      return value.toDouble();
    }
    final chapter = json['chapterId'];
    final bg = json['background'];
    final font = json['font'];
    final marks = json['bookmarks'];
    if (chapter is! String || chapter.trim().isEmpty ||
        !['system', 'paper', 'dark'].contains(bg) ||
        !['system', 'serif', 'sans-serif'].contains(font) ||
        json['showComments'] is! bool || marks is! Map<String, dynamic> ||
        marks.length > 5000) {
      throw const FormatException('阅读设置无效');
    }
    return ReadingState(chapterId: chapter, offset: number(json['offset'], 0, 1e9),
      fontSize: number(json['fontSize'], 14, 32), lineHeight: number(json['lineHeight'], 1.2, 2.4),
      background: bg as String, font: font as String, showComments: json['showComments'] as bool,
      bookmarks: Map.unmodifiable(marks.map((key, value) => MapEntry(key, number(value, 0, 1e9)))));
  }
}
