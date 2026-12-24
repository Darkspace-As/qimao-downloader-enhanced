import '../reviews/review.dart';

/// Conservative normalization shared by explicitly authorized review sources.
/// Never turn arbitrary JSON objects or display-only dates into identities.
class ReviewSourceFields {
  static String? text(Object? value, {int max = 20000, bool allowEmpty = false}) {
    if (value is! String || value.length > max ||
        (!allowEmpty && value.trim().isEmpty)) {
      return null;
    }
    if (value.runes.any((c) => (c < 32 && c != 9 && c != 10 && c != 13) ||
        c == 0xfffe || c == 0xffff || (c >= 0xd800 && c <= 0xdfff))) {
      return null;
    }
    return value;
  }

  static String? stableId(Object? value) {
    if (value is int && value >= 0) return value.toString();
    if (value is! String || value.trim() != value ||
        RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(value)) {
      return null;
    }
    return text(value, max: 200);
  }

  static int? nonnegativeCount(Object? value) {
    final raw = value is int ? value.toString() : value;
    if (raw is! String || !RegExp(r'^\d{1,15}$').hasMatch(raw)) return null;
    return int.tryParse(raw);
  }

  /// Reuse the model's strict calendar/ISO timezone parser. Do not interpret
  /// a partial date, relative age, epoch without declared unit or reply time.
  static DateTime? explicitCreationTime(Object? value) {
    if (value is! String || value.length > 40) return null;
    try {
      return Review.fromJson({'type': 'book', 'time': value}).time;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}
