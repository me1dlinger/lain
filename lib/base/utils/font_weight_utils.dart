import 'package:material_ui/material_ui.dart';

const int minFontWeightValue = 500;
const int maxFontWeightValue = 800;
const int fontWeightStep = 25;
const int defaultMainFontWeightValue = 600;
const int defaultLyricsFontWeightValue = 650;

/// All selectable weights, in 25-unit steps: 500, 525, ... 800.
const List<int> fontWeightValues = [
  500,
  525,
  550,
  575,
  600,
  625,
  650,
  675,
  700,
  725,
  750,
  775,
  800,
];

/// Clamps a stored weight to the supported range and snaps it to a 25 step.
int normalizeFontWeightValue(Object? raw, {int fallback = 600}) {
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
/// axis. Quarter steps still get an accurate [FontVariation] when available.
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

/// Applies a 25-step weight to a text style.
///
/// Standard weights use only [TextStyle.fontWeight] so the platform's own
/// font matching stays reliable. Intermediate steps additionally pass the
/// exact value through the variable-font `wght` axis, falling back to the
/// nearest static weight when the font has no such axis.
TextStyle withFontWeightValue(TextStyle style, int value) {
  final weight = value.clamp(minFontWeightValue, maxFontWeightValue);
  final isStandard = weight % 100 == 0;
  return style.copyWith(
    fontWeight: fontWeightForValue(weight),
    fontVariations: isStandard
        ? const <FontVariation>[]
        : [FontVariation('wght', weight.toDouble())],
  );
}

/// When the main-page weight reaches 650 or more, list rows use X-25 so the
/// currently playing row can stand out at X instead of blending into bold text.
bool usesReducedListWeight(int mainWeight) => mainWeight >= 650;

int listTextWeight(int mainWeight, {required bool focused}) {
  final weight = focused ? mainWeight : mainWeight - 25;
  return weight.clamp(minFontWeightValue, maxFontWeightValue);
}
