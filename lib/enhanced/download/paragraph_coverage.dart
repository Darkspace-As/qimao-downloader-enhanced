/// Compact, content-free metadata for a single task's selected chapter order.
/// A completed scope means the configured target was met, not all source rows.
class ParagraphCoverage {
  const ParagraphCoverage._(this.states);
  final String states;
  static const maxChapters = 10000;
  static const labels = <String, String>{
    'U': '尚未核验',
    'E': '来源或正文校验异常',
    'A': '存在未匹配或异常段落',
    'N': '已核验无段评',
    'P': '已核验，尚未收录完整',
    'C': '达到本次收录目标',
  };

  static ParagraphCoverage? parse(Object? value, {int? expectedChapters}) {
    if (value is! String || value.isEmpty || value.length > maxChapters ||
        (expectedChapters != null && value.length != expectedChapters) ||
        !RegExp(r'^[UEANPC]+$').hasMatch(value)) {
      return null;
    }
    return ParagraphCoverage._(value);
  }

  int count(String state) => states.split('').where((s) => s == state).length;
  bool get complete => !states.contains(RegExp(r'[UEAP]'));

  /// Recommend the earliest genuinely unfinished range in the saved snapshot.
  /// Ambiguous/error scopes are listed, but never recommended for automatic retry.
  (int, int)? suggestedRange({int max = 20}) {
    if (max < 1 || max > 100) throw ArgumentError('Invalid range limit');
    final start = states.indexOf(RegExp(r'[UP]'));
    if (start == -1) return null;
    var end = start + 1;
    while (end < states.length && end - start < max &&
        (states[end] == 'U' || states[end] == 'P')) {
      end++;
    }
    return (start + 1, end);
  }

  /// Group adjacent equal states, avoiding huge labels in the history dialog.
  Iterable<({int first, int last, String state})> get ranges sync* {
    var start = 0;
    while (start < states.length) {
      var end = start + 1;
      while (end < states.length && states[end] == states[start]) {
        end++;
      }
      yield (first: start + 1, last: end, state: states[start]);
      start = end;
    }
  }
}
