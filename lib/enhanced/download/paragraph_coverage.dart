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

  /// Recover source observations only for the exact previously exported EPUB
  /// and unchanged paragraph target/sort. Never combine independent files.
  static ParagraphCoverage? fromHistory(Map<dynamic, dynamic> metrics, {
    required String digest, required int chapters, required int limit,
    required String sort,
  }) {
    if (metrics['outputEpubSha256'] != digest ||
        metrics['paragraphLimit'] != limit || metrics['reviewSort'] != sort) {
      return null;
    }
    return parse(metrics['historicalParagraphCoverageV1'] ?? metrics['paragraphCoverageV1'],
      expectedChapters: chapters);
  }

  /// A newer observed result replaces the older one, including errors.
  /// U means no new observation, not that earlier evidence vanished.
  ParagraphCoverage updatedBy(ParagraphCoverage current) {
    if (states.length != current.states.length) throw ArgumentError('Coverage scope mismatch');
    return ParagraphCoverage._(List.generate(states.length,
      (i) => current.states[i] == 'U' ? states[i] : current.states[i]).join());
  }

  ParagraphCoverage slice(int first, int last) {
    if (first < 1 || last < first || last > states.length) throw RangeError('Invalid coverage range');
    return ParagraphCoverage._(states.substring(first - 1, last));
  }

  /// Place a scoped observation in the full output catalog; unobserved chapters stay U.
  ParagraphCoverage expanded({required int first, required int total}) {
    if (first < 1 || total > maxChapters || first - 1 + states.length > total) {
      throw RangeError('Invalid expanded coverage range');
    }
    return ParagraphCoverage._('U' * (first - 1) + states +
      'U' * (total - first + 1 - states.length));
  }

  int count(String state) => states.split('').where((s) => s == state).length;

  /// Bounded summary of observed states, not a claim of source completeness.
  Map<String, int> get counts => _countsBetween(0, states.length);

  Map<String, int> _countsBetween(int start, int end) {
    final result = {for (final state in labels.keys) state: 0};
    for (var i = start; i < end; i++) {
      final state = states[i];
      result[state] = result[state]! + 1;
    }
    return Map.unmodifiable(result);
  }

  /// Consecutive chapter ranges retain all mixed states rather than selecting
  /// a majority color that might conceal gaps or errors.
  Iterable<({int first, int last, Map<String, int> counts})> buckets({int maxBuckets = 60}) sync* {
    if (maxBuckets < 1 || maxBuckets > 120) throw ArgumentError('Invalid coverage bucket limit');
    final size = (states.length + maxBuckets - 1) ~/ maxBuckets;
    for (var start = 0; start < states.length; start += size) {
      final end = start + size < states.length ? start + size : states.length;
      yield (first: start + 1, last: end, counts: _countsBetween(start, end));
    }
  }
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
