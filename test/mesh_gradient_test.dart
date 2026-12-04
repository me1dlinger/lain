import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';

void main() {
  test('the palette keeps the cover hue but stays dark enough for lyrics', () {
    final palette = meshGradientPalette(const Color(0xFFFFE066));
    expect(palette, hasLength(4));
    for (final color in palette) {
      final hsl = HSLColor.fromColor(color);
      expect(hsl.lightness, lessThanOrEqualTo(0.5));
      expect(hsl.lightness, greaterThanOrEqualTo(0.08));
    }
    final base = HSLColor.fromColor(const Color(0xFFFFE066));
    final second = HSLColor.fromColor(palette[1]);
    final expectedHue = (base.hue + 36) % 360;
    expect((second.hue - expectedHue).abs(), lessThan(0.5));
  });

  test('a dark cover still yields four distinct colours', () {
    final palette = meshGradientPalette(const Color(0xFF101820));
    expect(palette.toSet(), hasLength(4));
  });
}
