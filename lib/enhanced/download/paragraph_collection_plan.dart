import '../reviews/review.dart';
import 'paragraph_coverage.dart';

enum ParagraphCollectionStrategy { coverage, popular, complete, custom }

/// Per-round planning. This index is never serialized and contains no bodies.
class ParagraphCollectionPlan {
  ParagraphCollectionPlan({this.strategy = ParagraphCollectionStrategy.coverage,
    this.scanOnly = false, this.prior, Iterable<Review> preserved = const []}) {
    for (final row in preserved) {
      final anchor = row.anchor;
      final id = row.id;
      if (row.type == ReviewType.paragraph && row.source == 'qimao-response' &&
          row.bookId != null && row.chapterId != null && anchor != null &&
          id != null && id.isNotEmpty) {
        _ids.putIfAbsent((row.bookId!,row.chapterId!,anchor.index,anchor.hash), () => <String>{}).add(id);
      }
    }
  }
  final ParagraphCollectionStrategy strategy;
  final bool scanOnly;
  final ParagraphCoverage? prior;
  final _ids = <(String,String,int,String),Set<String>>{};
  Set<String> existing(String bookId, String chapterId, ReviewAnchor anchor) =>
    Set.unmodifiable(_ids[(bookId,chapterId,anchor.index,anchor.hash)] ?? const <String>{});
  int gap(int source, int target, int existing) {
    final need = source < target ? source : target;
    return existing >= need ? 0 : need - existing;
  }
  List<int> chapterOrder(int total) {
    final order = List.generate(total,(i)=>i);
    if (prior?.states.length != total || strategy == ParagraphCollectionStrategy.custom) return order;
    int rank(String value) => switch (value) {
      'U' => strategy == ParagraphCollectionStrategy.complete ? 1 : 0,
      'P' => strategy == ParagraphCollectionStrategy.complete ? 0 : 1,
      'C' || 'N' => 2,
      _ => 3,
    };
    order.sort((a,b) {
      final diff = rank(prior!.states[a]).compareTo(rank(prior!.states[b]));
      return diff == 0 ? a.compareTo(b) : diff;
    });
    return order;
  }
  int bubbleBudget(int remaining, int total) {
    if (remaining <= 0 || scanOnly) return remaining < 0 ? 0 : remaining;
    if (prior?.states.length != total) return (remaining + 1) ~/ 2;
    final unknown = prior!.count('U');
    final partial = prior!.count('P');
    final percent = unknown * 2 > total ? 70 : partial > unknown ? 25 : 50;
    return (remaining * percent + 99) ~/ 100;
  }
}
