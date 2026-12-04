import '../reviews/review.dart';
import 'paragraph_coverage.dart';

enum ParagraphCollectionStrategy { coverage, popular, complete, custom }

/// Per-round planning. This index is never serialized and contains no bodies.
class ParagraphCollectionPlan {
  ParagraphCollectionPlan({this.strategy = ParagraphCollectionStrategy.coverage,
    this.scanOnly = false, this.prior, this.scanned, this.knownGapScopes, Iterable<Review> preserved = const []}) {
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
  final int? knownGapScopes;
  final ParagraphCoverage? prior, scanned;
  final _ids = <(String,String,int,String),Set<String>>{};
  Set<String> existing(String bookId, String chapterId, ReviewAnchor anchor) =>
    Set.unmodifiable(_ids[(bookId,chapterId,anchor.index,anchor.hash)] ?? const <String>{});
  int gap(int source, int target, int existing) {
    final need = source < target ? source : target;
    return existing >= need ? 0 : need - existing;
  }
  /// A scan is a planning hint, not proof of current completeness.
  /// Do not replace real source observations with a bubble-only state.
  ParagraphCoverage? planningCoverage(int total) {
    final previous = prior?.states.length == total ? prior!.states : null;
    final hints = scanned?.states.length == total ? scanned!.states : null;
    if (previous == null && hints == null) return null;
    return ParagraphCoverage.parse(List.generate(total,(i) {
      final known = previous?[i] ?? 'U';
      if (known != 'U') return known;
      final hint = hints?[i] ?? 'U';
      return hint == 'C' ? 'P' : hint;
    }).join());
  }

  (int,int)? suggestedRange(int total, {int max = 20}) {
    if (max < 1 || max > 100) throw ArgumentError('Invalid range size');
    final coverage = planningCoverage(total);
    if (coverage == null || strategy == ParagraphCollectionStrategy.custom) return null;
    final first = chapterOrder(total).where((i)=>'UP'.contains(coverage.states[i])).firstOrNull;
    if (first == null) return null;
    var last=first+1;
    while (last < total && last-first < max && 'UP'.contains(coverage.states[last])) {
      last++;
    }
    return (first+1,last);
  }

  List<int> chapterOrder(int total) {
    final order = List.generate(total,(i)=>i);
    final coverage = planningCoverage(total);
    if (coverage == null || strategy == ParagraphCollectionStrategy.custom) return order;
    int rank(String value) => switch (value) {
      'U' => strategy == ParagraphCollectionStrategy.complete ? 1 : 0,
      'P' => strategy == ParagraphCollectionStrategy.complete ? 0 : 1,
      'C' || 'N' => 2,
      _ => 3,
    };
    order.sort((a,b) {
      final diff = rank(coverage.states[a]).compareTo(rank(coverage.states[b]));
      return diff == 0 ? a.compareTo(b) : diff;
    });
    return order;
  }
  int bubbleBudget(int remaining, int total) {
    if (remaining <= 0 || scanOnly) return remaining < 0 ? 0 : remaining;
    final coverage = planningCoverage(total);
    if (coverage == null) return (remaining + 1) ~/ 2;
    final unknown = coverage.count('U');
    final partial = coverage.count('P');
    // Use actual verified deficit scopes when the scheduler knows them.
    // Preserve previous behavior for standalone callers without evidence.
    final gaps=knownGapScopes;
    if(gaps!=null){
      if(gaps>=remaining)return (remaining+3)~/4;
      if(gaps>0){final target=remaining-gaps;return target.clamp((remaining+3)~/4,(remaining*6+9)~/10).toInt();}
      return (remaining+1)~/2;
    }
    final percent = unknown * 2 > total ? 70 : partial > unknown ? 25 : 50;
    return (remaining * percent + 99) ~/ 100;
  }
}
