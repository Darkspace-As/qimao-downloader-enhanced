/// Structured source outcomes. No raw URL, credentials or response body.
enum ReviewNetworkKind {
  connectTimeout, sendTimeout, receiveTimeout, streamTimeout, totalTimeout,
  transport, cancelled, httpDenied, rateLimited, sourceRejected, unknown
}

class ReviewNetworkException implements Exception {
  const ReviewNetworkException(this.kind,{this.statusCode,this.retryAfter});
  final ReviewNetworkKind kind;
  final int? statusCode;
  final Duration? retryAfter;
  bool get isSoft => const {ReviewNetworkKind.connectTimeout,ReviewNetworkKind.sendTimeout,
    ReviewNetworkKind.receiveTimeout,ReviewNetworkKind.streamTimeout,ReviewNetworkKind.totalTimeout,
    ReviewNetworkKind.transport,ReviewNetworkKind.cancelled}.contains(kind);
  @override String toString()=> '评论来源：${kind.name}';
}
