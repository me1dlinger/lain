import 'package:material_ui/material_ui.dart';

const int minFontWeightValue = 100;
const int maxFontWeightValue = 900;
const int fontWeightStep = 50;
const int defaultMainFontWeightValue = 400;
const int defaultLyricsFontWeightValue = 700;

/// All selectable weights, in 50-unit steps: 100, 150, ... 900.
const List<int> fontWeightValues = [
  100,
  150,
  200,
  250,
  300,
  350,
  400,
  450,
  500,
  550,
  600,
  650,
  700,
  750,
  800,
  850,
  900,
];

/// Clamps a stored weight to the supported range and snaps it to a 50 step.
int normalizeFontWeightValue(Object? raw, {int fallback = 400}) {
  if (raw is num) {
    final rounded =
        ((raw.toDouble().clamp(minFontWeightValue, maxFontWeightValue) /
                    fontWeightStep)
                .round() *
            fontWeightStep);
    return rounded.clamp(minFontWeightValue, maxFontWeightValue);
  }
  return fallback;
}

/// The nearest static [FontWeight], used by fonts without a variable weight
/// axis. 50-step values still get an accurate [FontVariation] when available.
FontWeight fontWeightForValue(int value) {
  final standard = ((value + 50) ~/ 100) * 100;
  final clamped = standard.clamp(100, 900);
  for (final weight in FontWeight.values) {
    if (weight.value == clamped) {
      return weight;
    }
  }
  return FontWeight.w400;
}

/// Applies a 50-step weight to a text style: the nearest standard weight is
/// the fallback, while `wght` carries the exact value (e.g. 650) on variable
/// fonts.
TextStyle withFontWeightValue(TextStyle style, int value) {
  final weight = normalizeFontWeightValue(
    value,
    fallback: style.fontWeight?.value ?? defaultMainFontWeightValue,
  );
  return style.copyWith(
    fontWeight: fontWeightForValue(weight),
    fontVariations: [FontVariation('wght', weight.toDouble())],
  );
}
