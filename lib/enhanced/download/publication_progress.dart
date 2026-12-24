/// These counts describe one phase only. Download history and platform
/// callbacks transport plain text, including legacy messages without totals.
enum PublicationProgress {
  stage('正在整理配图，已暂存', '张'),
  compress('正在写入 EPUB，已压缩', '章'),
  merge('正在增量合并，已处理', '章'),
  verify('正在核验 EPUB，已检查', '章');

  const PublicationProgress(this.label, this.unit);
  final String label, unit;

  String message(int done, int total) => '$label $done/$total $unit';

  // At most about 50 updates for a large job. Always announce the endpoints.
  bool shouldReport(int done, int total) =>
      total > 0 &&
      done > 0 &&
      done <= total &&
      (done == 1 || done == total || done % ((total + 49) ~/ 50) == 0);

  static double? fraction(String text) {
    for (final phase in values) {
      if (text.length < phase.label.length + phase.unit.length + 5 ||
          !text.startsWith('${phase.label} ') ||
          !text.endsWith(' ${phase.unit}')) {
        continue;
      }
      final parts = text
          .substring(
            phase.label.length + 1,
            text.length - phase.unit.length - 1,
          )
          .split('/');
      if (parts.length != 2) return null;
      final done = int.tryParse(parts.first), total = int.tryParse(parts.last);
      if (done != null &&
          total != null &&
          done >= 0 &&
          done <= total &&
          total > 0) {
        return done / total;
      }
    }
    return null;
  }
}
