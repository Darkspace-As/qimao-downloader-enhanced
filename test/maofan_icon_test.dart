import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  test(
    'each system icon matches its in-app preview and contains opaque pixels',
    () {
      final colors = <int>{};
      for (final name in [
        'AppIcon',
        'MaoFanTeal',
        'MaoFanMono',
        'MaoFanOcean',
      ]) {
        final path = 'ios/Runner/Assets.xcassets/$name.appiconset';
        final entries = jsonDecode(
          File('$path/Contents.json').readAsStringSync(),
        )['images'];
        final preview = im.decodePng(
          File('assets/icons/$name.png').readAsBytesSync(),
        )!;
        final color = preview.getPixel(0, 0);
        colors.add(
          (color.r.toInt() << 16) | (color.g.toInt() << 8) | color.b.toInt(),
        );
        for (final entry in entries) {
          final png = im.decodePng(
            File('$path/${entry['filename']}').readAsBytesSync(),
          )!;
          expect(
            png.width,
            (double.parse(entry['size'].split('x').first) *
                    int.parse((entry['scale'] ?? '1x').split('x').first))
                .round(),
          );
          expect(png.height, png.width);
          expect(png.numChannels, 3);
          expect(png.getPixel(0, 0).toList(), color.toList());
        }
      }
      expect(colors.length, 4);
    },
  );
}
