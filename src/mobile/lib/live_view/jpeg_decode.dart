import 'dart:typed_data';
import 'dart:ui' as ui;

/// Decode a JPEG on the engine decoder so the UI isolate is not blocked.
Future<void> decodeJpegOffUi(Uint8List jpeg) async {
  if (jpeg.length < 4 || jpeg[0] != 0xff || jpeg[1] != 0xd8) return;
  final codec = await ui.instantiateImageCodec(jpeg);
  final frame = await codec.getNextFrame();
  frame.image.dispose();
}
