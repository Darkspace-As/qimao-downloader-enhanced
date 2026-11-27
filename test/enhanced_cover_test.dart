import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftcat_downloader/enhanced/cover_optimizer.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('封面无效输入明确失败', () async {
    await expectLater(optimizeCover(Uint8List(0)), throwsArgumentError);
    await expectLater(optimizeCover(Uint8List.fromList([1,2,3])), throwsA(anything));
  });
  test('封面按比例缩放且不超过设定边长', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(const ui.Rect.fromLTWH(0,0,400,200), ui.Paint()..color = const ui.Color(0xff224466));
    final picture = recorder.endRecording();
    final image = await picture.toImage(400,200);
    try {
      final source = await image.toByteData(format: ui.ImageByteFormat.png);
      final result = await optimizeCover(source!.buffer.asUint8List(), maxDimension:200);
      final codec = await ui.instantiateImageCodec(result);
      try {
        final frame = await codec.getNextFrame();
        expect(frame.image.width,200);
        expect(frame.image.height,100);
        frame.image.dispose();
      } finally { codec.dispose(); }
    } finally { image.dispose(); picture.dispose(); }
  });
}
