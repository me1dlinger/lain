import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/color_manager.dart';

void main() {
  test('a dark cover becomes a bright pastel, keeping its hue', () {
    const dark = Color(0xFF3A2A22); // dark brown
    final tint = vividCoverTint(dark);
    expect(tint.computeLuminance(), greaterThan(0.75));
    final sourceHue = HSLColor.fromColor(dark).hue;
    final tintHue = HSLColor.fromColor(tint).hue;
    final distance = (sourceHue - tintHue).abs();
    expect(math.min(distance, 360 - distance), lessThan(12));
    expect(HSLColor.fromColor(tint).saturation, lessThanOrEqualTo(0.34));
  });

  test('a bright cover stays bright and lightly tinted', () {
    const bright = Color(0xFFE8C8A0);
    final tint = vividCoverTint(bright);
    expect(tint.computeLuminance(), greaterThan(0.75));
    expect(HSLColor.fromColor(tint).lightness, greaterThan(0.85));
  });

  test('an achromatic cover gets a neutral cool tint, not pure grey noise', () {
    final tint = vividCoverTint(const Color(0xFF202020));
    expect(tint.computeLuminance(), greaterThan(0.75));
    expect(HSLColor.fromColor(tint).saturation, lessThan(0.10));
  });
}
