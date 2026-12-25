import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/utils/font_weight_utils.dart';

void main() {
  test('weights snap to 50-unit steps and clamp to 100..900', () {
    expect(normalizeFontWeightValue(650), 650);
    expect(normalizeFontWeightValue(625), 625);
    expect(normalizeFontWeightValue(637), 625);
    expect(normalizeFontWeightValue(50), 500);
    expect(normalizeFontWeightValue(2000), 800);
    expect(normalizeFontWeightValue(null, fallback: 625), 625);
  });

  test('half steps keep exact wght variation with a static fallback', () {
    final style = withFontWeightValue(const TextStyle(), 650);
    expect(style.fontWeight, FontWeight.w700);
    expect(style.fontVariations?.single.axis, 'wght');
    expect(style.fontVariations?.single.value, 650);

    final derived = withFontWeightValue(const TextStyle(), 625);
    expect(derived.fontVariations?.single.value, 625);

    // Standard weights rely on fontWeight only, like the old working sliders.
    final standard = withFontWeightValue(const TextStyle(), 600);
    expect(standard.fontWeight, FontWeight.w600);
    expect(standard.fontVariations, isEmpty);
    expect(usesReducedListWeight(600), isFalse);
    expect(usesReducedListWeight(650), isTrue);
    expect(listTextWeight(650, focused: true), 650);
    expect(listTextWeight(650, focused: false), 625);
  });
}
