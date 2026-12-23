import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/cover_shadow_cache.dart';

void main() {
  testWidgets('prepare rasterises the cover shadow with room around it', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const size = 120.0;
      const radius = 5.0;
      expect(CoverShadowCache.instance.imageFor(size, radius), isNull);

      final image = await CoverShadowCache.instance.prepare(size, radius);
      expect(image, isNotNull);
      final side =
          ((size + CoverShadowCache.padding * 2) *
                  CoverShadowCache.resolution)
              .ceil();
      expect(image!.width, side);
      expect(image.height, side);
      expect(
        identical(CoverShadowCache.instance.imageFor(size, radius), image),
        true,
      );

      final bytes = await image.toByteData();
      int alphaAt(int x, int y) => bytes!.getUint8((y * side + x) * 4 + 3);
      final scale = CoverShadowCache.resolution;
      final pad = (CoverShadowCache.padding * scale).toInt();
      final cover = (size * scale).toInt();
      // Far corner is clear, just under the cover there is shadow.
      expect(alphaAt(0, 0), 0);
      expect(alphaAt(pad + cover ~/ 2, pad + cover + (30 * scale).round()),
          greaterThan(0));

      // A slightly different reported size reuses the prepared shadow.
      final nearby = CoverShadowCache.instance.imageFor(size + 0.6, radius);
      expect(identical(nearby, image), true);

      // A different size is a separate entry.
      expect(CoverShadowCache.instance.imageFor(size, radius + 1), isNull);
      final second = await CoverShadowCache.instance.prepare(size, radius + 1);
      expect(second, isNotNull);
      expect(identical(second, image), false);
    });
  });
}