import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lain/base/services/cover_backdrop_cache.dart';
import 'package:lain/base/services/picture_service.dart';

void main() {
  testWidgets('prepare blurs a cover into a ready, opaque 96px bitmap', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('cover_backdrop');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/cover.png');
      final source = img.Image(width: 64, height: 64);
      img.fill(source, color: img.ColorRgb8(200, 30, 60));
      await file.writeAsBytes(img.encodePng(source));

      final picture = MyPicture('cover-backdrop-test', explicitPath: file.path);
      expect(CoverBackdropCache.instance.imageFor(picture), isNull);

      final image = await CoverBackdropCache.instance.prepare(picture);
      expect(image, isNotNull);
      expect(image!.width, 96);
      expect(image.height, 96);
      expect(
        identical(CoverBackdropCache.instance.imageFor(picture), image),
        true,
      );

      // The blurred layer extends past the output, so even the corners stay
      // fully opaque when the bitmap is stretched to the full screen.
      final bytes = await image.toByteData();
      expect(bytes!.getUint8(3), 255);

      // A refreshed cover gets a new key and is prepared again.
      picture.changeNotifier.value++;
      expect(CoverBackdropCache.instance.imageFor(picture), isNull);
      final refreshed = await CoverBackdropCache.instance.prepare(picture);
      expect(refreshed, isNotNull);
      expect(identical(refreshed, image), false);
    });
  });
}