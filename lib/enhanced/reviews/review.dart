import 'dart:convert';
import 'review_anchor.dart';

export 'review_anchor.dart';

enum ReviewType { book, chapter, paragraph }

class Review {
  final ReviewType type;
  final String? id, source, bookId, chapterId, body, nickname, parentId;
  final double? rating;
  final int? likes;
  final DateTime? time;
  final ReviewAnchor? anchor;

  /// A source evaluation without written text, not a fabricated comment.
  /// Shared by ordinary and incremental publication, before applying quotas.
  bool get hasExportableContent => body?.trim().isNotEmpty == true || isRatingOnly;

  bool get isRatingOnly => type == ReviewType.book &&
    (body == null || body!.trim().isEmpty) && rating != null &&
    const [1.0, 2.0, 3.0].contains(rating);
  String get evaluationLabel => '来源评价等级：${rating?.toStringAsFixed(0) ?? "未知"}';

  Review({required this.type, this.id, this.source, this.bookId,
    this.chapterId, this.body, this.nickname, this.rating, this.likes,
    this.time, this.parentId, this.anchor}) {
    if (rating != null && !rating!.isFinite) throw ArgumentError('Non-finite rating');
    if (likes != null && likes! < 0) throw ArgumentError('Negative likes');
    if (type == ReviewType.book && chapterId != null) throw ArgumentError('Book chapterId');
    if (type != ReviewType.paragraph && anchor != null) throw ArgumentError('Non-paragraph anchor');
  }

  factory Review.fromJson(Map<String, dynamic> json) {
    const strings = {'id', 'source', 'bookId', 'chapterId', 'body', 'nickname', 'parentId'};
    const keys = {...strings, 'type', 'rating', 'likes', 'time', 'anchor'};
    if (json.keys.any((k) => !keys.contains(k))) throw const FormatException('Unknown review field');
    for (final key in strings) {
      if (json[key] != null && json[key] is! String) throw FormatException('$key must be string or null');
    }
    final type = ReviewType.values.where((v) => v.name == json['type']).firstOrNull;
    if (type == null) throw const FormatException('Invalid review type');
    final rating = json['rating'];
    final likes = json['likes'];
    if (rating != null && (rating is! num || !rating.isFinite)) throw const FormatException('Invalid rating');
    if (likes != null && (likes is! int || likes < 0)) throw const FormatException('Invalid likes');
    DateTime? time;
    if (json['time'] != null) {
      final value = json['time'];
      final pattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$');
      final match = value is String ? pattern.firstMatch(value) : null;
      if (match == null) throw const FormatException('Time requires ISO8601 and timezone');
      final y = int.parse(match[1]!);
      final m = int.parse(match[2]!);
      final d = int.parse(match[3]!);
      final h = int.parse(match[4]!);
      final min = int.parse(match[5]!);
      final sec = int.parse(match[6]!);
      final zone = match[7]!;
      if (m < 1 || m > 12 || d < 1 || d > DateTime.utc(y, m + 1, 0).day ||
          h > 23 || min > 59 || sec > 59 ||
          (zone != 'Z' && (int.parse(zone.substring(1, 3)) > 23 || int.parse(zone.substring(4)) > 59))) {
        throw const FormatException('Invalid calendar time');
      }
      time = DateTime.parse(value as String).toUtc();
    }
    final rawAnchor = json['anchor'];
    if (rawAnchor != null && rawAnchor is! Map<String, dynamic>) throw const FormatException('Invalid anchor');
    return Review(type: type, id: json['id'] as String?, source: json['source'] as String?,
      bookId: json['bookId'] as String?, chapterId: json['chapterId'] as String?,
      body: json['body'] as String?, nickname: json['nickname'] as String?,
      parentId: json['parentId'] as String?, rating: (rating as num?)?.toDouble(),
      likes: likes as int?, time: time,
      anchor: rawAnchor == null ? null : ReviewAnchor.fromJson(rawAnchor as Map<String, dynamic>));
  }

  Map<String, dynamic> toJson() => {'type': type.name, 'id': id, 'source': source,
    'bookId': bookId, 'chapterId': chapterId, 'body': body, 'nickname': nickname,
    'rating': rating, 'likes': likes, 'time': time?.toUtc().toIso8601String(),
    'parentId': parentId, 'anchor': anchor?.toJson()};
}

class ReviewImportIssue {
  final int? index;
  final String message;
  const ReviewImportIssue(this.index, this.message);

  @override
  String toString() => '${index == null ? 'document' : 'reviews[$index]'}: '
      '${message.replaceAll(RegExp(r'[\r\n\t]'), ' ')}';
}

class ReviewBatch {
  final List<Review> reviews;
  final List<ReviewImportIssue> issues;
  ReviewBatch(Iterable<Review> reviews, Iterable<ReviewImportIssue> issues)
    : reviews = List.unmodifiable(reviews), issues = List.unmodifiable(issues);

  static ReviewBatch importJson(String input) {
    dynamic root;
    try { root = jsonDecode(input); }
    on FormatException catch (_) {
      return ReviewBatch([], [const ReviewImportIssue(null, 'Invalid JSON')]);
    }
    if (root is! Map<String, dynamic> || root.length != 2 ||
        root['version'] is! int || root['version'] != 1 || root['reviews'] is! List) {
      return ReviewBatch([], [const ReviewImportIssue(null, 'Expected version 1 reviews envelope')]);
    }
    final reviews = <Review>[];
    final issues = <ReviewImportIssue>[];
    final rows = root['reviews'] as List;
    for (var i = 0; i < rows.length; i++) {
      try {
        final row = rows[i];
        if (row is! Map<String, dynamic>) throw const FormatException('Review must be object');
        reviews.add(Review.fromJson(row));
      } on FormatException catch (e) {
        issues.add(ReviewImportIssue(i, e.message));
      } on ArgumentError catch (e) {
        issues.add(ReviewImportIssue(i, e.message.toString()));
      }
    }
    return ReviewBatch(reviews, issues);
  }
}

enum ReviewProviderStatus { supported, unsupported }

class ReviewProviderResult {
  final ReviewProviderStatus status;
  final List<Review> reviews;
  final String? message;
  ReviewProviderResult({required this.status, Iterable<Review> reviews = const [], this.message})
    : reviews = List.unmodifiable(reviews) {
    if (status == ReviewProviderStatus.unsupported && this.reviews.isNotEmpty) {
      throw ArgumentError('Unsupported provider cannot return reviews');
    }
  }
}

abstract class ReviewProvider {
  Future<ReviewProviderResult> fetch({required String bookId, String? chapterId});
}

class UnsupportedReviewProvider implements ReviewProvider {
  const UnsupportedReviewProvider();
  @override
  Future<ReviewProviderResult> fetch({required String bookId, String? chapterId}) async =>
    ReviewProviderResult(status: ReviewProviderStatus.unsupported,
      message: '当前来源未提供评论接口');
}
