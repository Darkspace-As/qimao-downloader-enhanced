import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../tool/check_simulator_frame.dart';

void main() {
  test('blank frames and duplicate content with changing status bars fail', () {
    final frame = img.Image(width: 360, height: 740);
    for (final fill in [0, 255]) {
      img.fill(frame, color: img.ColorRgb8(fill, fill, fill));
      expect(() => frameKey(frame), throwsFormatException);
    }
    img.fillRect(
      frame,
      x1: 24,
      x2: 160,
      y1: 120,
      y2: 280,
      color: img.ColorRgb8(10, 100, 60),
    );
    final key = frameKey(frame);
    img.fillRect(
      frame,
      x1: 0,
      x2: 100,
      y1: 0,
      y2: 24,
      color: img.ColorRgb8(0, 0, 0),
    );
    expect(frameKey(frame), key);
    img.fillRect(
      frame,
      x1: 165,
      x2: 200,
      y1: 120,
      y2: 280,
      color: img.ColorRgb8(0, 0, 0),
    );
    expect(frameKey(frame), isNot(key));
  });
}
