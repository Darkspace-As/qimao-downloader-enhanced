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

/// Ignore clock, home indicator and sub-pixel changes to the parent.
bool sheetChanged(img.Image parent, img.Image current) {
  if (parent.width != current.width || parent.height != current.height) {
    return false;
  }
  var samples = 0, changed = 0;
  for (var y = current.height ~/ 8; y < current.height * 9 ~/ 10; y += 8) {
    for (var x = current.width ~/ 8; x < current.width * 7 ~/ 8; x += 8) {
      final a = parent.getPixel(x, y);
      final b = current.getPixel(x, y);
      final delta = (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
      if (delta > 48) changed++;
      samples++;
    }
  }
  return samples > 0 && changed * 50 >= samples;
}

img.Image _load(String path) {
  final file = File(path);
  if (file.lengthSync() > 32 * 1024 * 1024) throw const FormatException();
  final frame = img.decodePng(file.readAsBytesSync());
  if (frame == null) throw const FormatException('Invalid screenshot');
  return frame;
}

void main(List<String> args) {
  final image = _load(args.first);
  final key = frameKey(image);
  if (args.length == 2 && !sheetChanged(_load(args.last), image)) {
    stderr.writeln('Native sheet has not replaced its parent frame');
    exitCode = 2;
    return;
  }
  stdout.writeln(key);
}
