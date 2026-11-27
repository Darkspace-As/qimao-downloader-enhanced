import 'dart:convert';
import 'package:crypto/crypto.dart';

enum AnchorStatus { exact, moved, ambiguous, unmatched }

class AnchorMatch {
  final AnchorStatus status;
  final int? index;
  final List<int> candidates;
  AnchorMatch(this.status, Iterable<int> candidates, {this.index})
      : candidates = List.unmodifiable(candidates);
}

class ReviewAnchor {
  final int index;
  final String text;
  final String hash;
  final String? previousText;
  final String? nextText;

  ReviewAnchor({required this.index, required this.text,
    this.previousText, this.nextText}) : hash = digest(text) {
    if (index < 0) throw ArgumentError.value(index, 'index');
  }

  static String normalize(String text) => text.replaceAll(
      RegExp(r'[\s\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+'), ' ').trim();
  static String digest(String text) => sha256.convert(utf8.encode(normalize(text))).toString();

  factory ReviewAnchor.capture(List<String> paragraphs, int index) {
    if (index < 0 || index >= paragraphs.length) {
      throw RangeError.index(index, paragraphs);
    }
    return ReviewAnchor(index: index, text: paragraphs[index],
      previousText: index > 0 ? paragraphs[index - 1] : null,
      nextText: index + 1 < paragraphs.length ? paragraphs[index + 1] : null);
  }

  factory ReviewAnchor.fromJson(Map<String, dynamic> json) {
    const keys = {'index', 'text', 'hash', 'previousText', 'nextText'};
    if (json.keys.any((k) => !keys.contains(k)) ||
        json['index'] is! int || (json['index'] as int) < 0 ||
        json['text'] is! String || json['hash'] is! String ||
        (json['previousText'] != null && json['previousText'] is! String) ||
        (json['nextText'] != null && json['nextText'] is! String)) {
      throw const FormatException('Invalid anchor fields');
    }
    final result = ReviewAnchor(index: json['index'] as int,
      text: json['text'] as String, previousText: json['previousText'] as String?,
      nextText: json['nextText'] as String?);
    if (result.hash != json['hash']) throw const FormatException('Anchor hash mismatch');
    return result;
  }

  Map<String, dynamic> toJson() => {'index': index, 'text': text, 'hash': hash,
    'previousText': previousText, 'nextText': nextText};

  AnchorMatch locate(List<String> paragraphs) {
    final target = normalize(text);
    // 空白段落没有足够的文本身份，不以位置猜测。
    if (target.isEmpty) return AnchorMatch(AnchorStatus.unmatched, []);
    final normalized = paragraphs.map(normalize).toList();
    final candidates = <int>[];
    for (var i = 0; i < normalized.length; i++) {
      if (normalized[i] == target && digest(paragraphs[i]) == hash) candidates.add(i);
    }
    if (candidates.isEmpty) return AnchorMatch(AnchorStatus.unmatched, []);
    var resolved = candidates;
    if (candidates.length > 1) {
      final before = previousText == null ? null : normalize(previousText!);
      final after = nextText == null ? null : normalize(nextText!);
      final hasBefore = before != null && before.isNotEmpty;
      final hasAfter = after != null && after.isNotEmpty;
      if (hasBefore || hasAfter) {
        resolved = candidates.where((i) =>
          (!hasBefore || (i > 0 && normalized[i - 1] == before)) &&
          (!hasAfter || (i + 1 < normalized.length && normalized[i + 1] == after))).toList();
      }
      if (resolved.length != 1) return AnchorMatch(AnchorStatus.ambiguous, candidates);
    }
    final found = resolved.single;
    return AnchorMatch(found == index ? AnchorStatus.exact : AnchorStatus.moved,
      candidates, index: found);
  }
}
