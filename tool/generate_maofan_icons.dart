// Regenerate platform assets from the common monochrome master.
import 'dart:convert';
import 'dart:io';
import 'package:image/image.dart' as im;

void main() {
  final source = im.decodePng(File('tool/maofan-glyph.png').readAsBytesSync())!;
  const sets = {
    'AppIcon': (0x101114, 0xfffef9),
    'MaoFanMono': (0xf8f5eb, 0x191a1c),
    'MaoFanTeal': (0x086e63, 0xf3fffa),
    'MaoFanOcean': (0x516d8a, 0xf8fbff),
  };
  for (final entry in sets.entries) {
    final (a, b) = entry.value;
    void save(String path, int size) {
      final mask = im.copyResize(
        source,
        width: size,
        height: size,
        interpolation: im.Interpolation.average,
      );
      final image = im.Image(width: size, height: size);
      for (final pixel in mask) {
        final t = ((pixel.luminance - 14) / 227).clamp(0, 1);
        int channel(int shift) =>
            (((a >> shift) & 255) * (1 - t) + ((b >> shift) & 255) * t).round();
        image.setPixelRgb(
          pixel.x,
          pixel.y,
          channel(16),
          channel(8),
          channel(0),
        );
      }
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(
        path.endsWith('.ico') ? im.encodeIco(image) : im.encodePng(image),
      );
    }

    void catalog(String platform) {
      final dir = '$platform/Runner/Assets.xcassets/${entry.key}.appiconset';
      final data = jsonDecode(File('$dir/Contents.json').readAsStringSync());
      for (final row in data['images']) {
        if (row['filename'] == null) continue;
        final size = double.parse(row['size'].split('x').first);
        final scale = int.parse((row['scale'] ?? '1x').split('x').first);
        save('$dir/${row["filename"]}', (size * scale).round());
      }
    }

    catalog('ios');
    save('assets/icons/${entry.key}.png', 192);
    if (entry.key != 'AppIcon') continue;
    catalog('macos');
    save('assets/logo.png', 1024);
    save('windows/runner/resources/app_icon.ico', 64);
    save('web/favicon.png', 32);
    for (final dim in [192, 512]) {
      for (final prefix in ['Icon', 'Icon-maskable']) {
        save('web/icons/$prefix-$dim.png', dim);
      }
    }
    for (final e in {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    }.entries) {
      save(
        'android/app/src/main/res/mipmap-${e.key}/launcher_icon.png',
        e.value,
      );
    }
  }
}
