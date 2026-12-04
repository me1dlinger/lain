import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';

void main() {
  test('the base stays dark for the lyrics and the fields are saturated', () {
    final palette = meshGradientPalette(const Color(0xFFFFE066));
    expect(palette, hasLength(5));
    // HSL -> RGB -> HSL round-trips by a fraction of a percent.
    expect(
      HSLColor.fromColor(palette.first).lightness,
      lessThanOrEqualTo(0.28),
    );
    for (final color in palette.skip(1)) {
      final hsl = HSLColor.fromColor(color);
      expect(hsl.lightness, greaterThan(0.3));
      expect(hsl.lightness, lessThanOrEqualTo(0.6));
      expect(hsl.saturation, greaterThanOrEqualTo(0.45));
    }
  });

  test('the accent hues follow the cover hue', () {
    const cover = Color(0xFFFFE066);
    final palette = meshGradientPalette(cover);
    final baseHue = HSLColor.fromColor(cover).hue;
    final secondHue = HSLColor.fromColor(palette[1]).hue;
    expect((secondHue - (baseHue + 26) % 360).abs(), lessThan(0.5));
  });

  test('a grey cover falls back to a blue anchor instead of a grey mesh', () {
    final palette = meshGradientPalette(Colors.grey);
    final secondHue = HSLColor.fromColor(palette[1]).hue;
    expect((secondHue - (205 + 26) % 360).abs(), lessThan(0.5));
    expect(palette.toSet(), hasLength(5));
  });
}
