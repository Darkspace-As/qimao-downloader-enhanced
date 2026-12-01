/// The existing supported ID/link formats, shared by search and batch import.
String? parseBookIdInput(String input) {
  final value = input.trim();
  if (RegExp(r'^\d{1,30}$').hasMatch(value)) return value;
  final uri = Uri.tryParse(value);
  if (uri == null || !['http', 'https'].contains(uri.scheme) ||
      uri.userInfo.isNotEmpty || uri.hasPort) {
    return null;
  }
  final pattern = switch (uri.host.toLowerCase()) {
    'www.qimao.com' => RegExp(r'^/shuku/(\d{1,30})/?$'),
    'app-share.wtzw.com' => RegExp(r'^/article-detail/(\d{1,30})/?$'),
    _ => null,
  };
  return pattern?.firstMatch(uri.path)?.group(1);
}

class BatchInput {
  const BatchInput(this.ids, this.invalid, this.duplicates);
  final List<String> ids, invalid;
  final int duplicates;

  factory BatchInput.parse(String input) {
    if (input.length > 24000) throw ArgumentError('输入内容过长');
    final ids = <String>{};
    final invalid = <String>[];
    var duplicates = 0;
    for (final value in input.split(RegExp(r'[\s,，;；、]+'))) {
      if (value.isEmpty) continue;
      final id = parseBookIdInput(value);
      if (id == null) { invalid.add(value); }
      else if (!ids.add(id)) { duplicates++; }
    }
    if (ids.length > 30 || invalid.length > 100) throw ArgumentError('每批最多 30 本有效书籍');
    return BatchInput(List.unmodifiable(ids), List.unmodifiable(invalid), duplicates);
  }
}
