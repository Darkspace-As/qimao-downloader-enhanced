import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/download/paragraph_coverage.dart';

void main() {
  test('scope expansion leaves chapters outside the selected range unobserved', () {
    final scope = ParagraphCoverage.parse('CP')!;
    final expanded = scope.expanded(first: 3, total: 5);
    expect(expanded.states, 'UUCPU');
    expect(ParagraphCoverage.parse('NCUUU')!.updatedBy(expanded).states, 'NCCPU');
    expect(() => scope.expanded(first: 5, total: 5), throwsRangeError);
  });

  test('historical source observations use latest non-U state without double counting', () {
    final first = ParagraphCoverage.parse('CNPUEA')!;
    final second = ParagraphCoverage.parse('UUECUP')!;
    final merged = first.updatedBy(second);
    expect(merged.states, 'CNECEP');
    expect(merged.count('U'), 0);
    expect(merged.count('C'), 2);
    expect(merged.slice(2, 4).states, 'NEC');
    expect(merged.suggestedRange(), (6, 6));
    expect(() => merged.updatedBy(ParagraphCoverage.parse('C')!), throwsArgumentError);
  });

  test('coverage inheritance requires exact EPUB, scope, target and sort', () {
    final metrics = <String, Object?>{
      'outputEpubSha256': 'original',
      'paragraphLimit': 2,
      'reviewSort': 'hot',
      'paragraphCoverageV1': 'CPU',
      'historicalParagraphCoverageV1': 'CNU',
    };
    ParagraphCoverage? read({String digest = 'original', int chapters = 3,
      int limit = 2, String sort = 'hot'}) => ParagraphCoverage.fromHistory(metrics,
        digest: digest, chapters: chapters, limit: limit, sort: sort);
    expect(read()?.states, 'CNU');
    expect(read(digest: 'other'), isNull);
    expect(read(chapters: 2), isNull);
    expect(read(limit: 3), isNull);
    expect(read(sort: 'newest'), isNull);
    metrics.remove('outputEpubSha256');
    expect(read(), isNull);
  });
}
