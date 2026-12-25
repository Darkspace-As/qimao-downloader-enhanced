import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

/// Ignore the changing clock and home indicator. Check actual pixels instead
/// of PNG metadata. The same page saved twice is still the same screen.
String frameKey(img.Image image) {
  if (image.width < 300 || image.height < 300) {
    throw const FormatException('Invalid frame size');
  }
  final pixels = BytesBuilder(copy: false);
  var sum = 0.0, squares = 0.0, count = 0;
  for (var y = image.height ~/ 10; y < image.height * 19 ~/ 20; y += 5) {
    for (var x = 4; x < image.width; x += 5) {
      final p = image.getPixel(x, y);
      final light = (p.r + 2 * p.g + p.b) / 4;
      pixels
        ..addByte(p.r.toInt())
        ..addByte(p.g.toInt())
        ..addByte(p.b.toInt());
      sum += light;
      squares += light * light;
      count++;
    }
  }
  if (squares / count - (sum / count) * (sum / count) <= 25) {
    throw const FormatException('Blank simulator frame');
  }
  return sha256.convert(pixels.takeBytes()).toString();
}

void main(List<String> args) {
  final file = File(args.single);
  if (file.lengthSync() > 32 * 1024 * 1024) throw const FormatException();
  final frame = img.decodePng(file.readAsBytesSync());
  if (frame == null) throw const FormatException('Invalid screenshot');
  stdout.writeln(frameKey(frame));
}
