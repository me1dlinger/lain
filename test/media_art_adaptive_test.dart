import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lain/base/app.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/media_art.dart';

void main() {
  setUpAll(() async {
    appSupportDir = Directory.systemTemp.createTempSync('lain_media_art');
    await logger.init();
  });

  Uint8List gradientJpeg(int width, int height) {
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        image.setPixelRgb(x, y, x * 255 ~/ width, y * 255 ~/ height, 128);
      }
    }
    return img.encodeJpg(image, quality: 95);
  }

  test('a large cover is downscaled to the broadcast side and fits the budget',
      () async {
    final bytes = gradientJpeg(1600, 1600);
    final path = '${appSupportDir.path}/large.jpg';
    File(path).writeAsBytesSync(bytes);
    final small = await mediaArt.smallFromBytes(path, bytes);
    expect(small, isNotNull);
    final decoded = img.decodeImage(File(small!).readAsBytesSync())!;
    expect(decoded.width, MediaArt.broadcastSide);
    expect(decoded.height, MediaArt.broadcastSide);
    expect(File(small).lengthSync(), lessThanOrEqualTo(
      MediaArt.maxBroadcastBytes,
    ));
  });

  test('a small cover keeps its own size instead of being upscaled',
      () async {
    final bytes = gradientJpeg(220, 180);
    final path = '${appSupportDir.path}/small.jpg';
    File(path).writeAsBytesSync(bytes);
    final small = await mediaArt.smallFromBytes(path, bytes);
    expect(small, isNotNull);
    final decoded = img.decodeImage(File(small!).readAsBytesSync())!;
    expect(decoded.width, 220);
    expect(decoded.height, 180);
    expect(File(small).lengthSync(), lessThanOrEqualTo(
      MediaArt.maxBroadcastBytes,
    ));
  });
}
