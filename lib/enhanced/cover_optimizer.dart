import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decode locally and re-encode PNG; no upload, external API or extra dependency.
/// Pixel limits prevent accidentally decoding very large camera images at full size.
Future<Uint8List> optimizeCover(Uint8List source, {int maxDimension = 1600}) async {
  if (source.isEmpty || source.length > 20 * 1024 * 1024) {
    throw ArgumentError('封面为空或超过20MB');
  }
  if (maxDimension < 128 || maxDimension > 4096) {
    throw ArgumentError('封面边长须为128–4096');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    if (width <= 0 || height <= 0 || width * height > 100000000) {
      throw const FormatException('封面尺寸无效或超过1亿像素');
    }
    final longest = width > height ? width : height;
    final factor = longest > maxDimension ? maxDimension / longest : 1.0;
    final targetWidth = (width * factor).round().clamp(1, maxDimension).toInt();
    final targetHeight = (height * factor).round().clamp(1, maxDimension).toInt();
    codec = await descriptor.instantiateCodec(targetWidth: targetWidth, targetHeight: targetHeight);
    final frame = await codec.getNextFrame();
    image = frame.image;
    final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
    if (encoded == null) throw StateError('无法编码封面');
    return encoded.buffer.asUint8List(encoded.offsetInBytes, encoded.lengthInBytes);
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
