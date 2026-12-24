import 'package:material_ui/material_ui.dart';

/// User customisation of the theme. All values are concrete defaults so the UI
/// can edit them directly; the settings file persists them under stable keys.
const Color defaultMainLightBackground = Color(0xFFFFFFFF);
const Color defaultMainLightText = Color(0xFF212121);
const Color defaultMainDarkBackground = Color(0xFF2D2C2F);
const Color defaultMainDarkText = Color(0xFFC0BFC0);

const Color defaultLyricsLightBackground = Color(0xFFEEEEEE);
const Color defaultLyricsLightText = Color(0xFF212121);
const Color defaultLyricsDarkBackground = Color(0xFF2D2C2F);
const Color defaultLyricsDarkText = Color(0xFFE0E0E0);

const double defaultPastelRatio = 0.90;
const double minPastelRatio = 0.50;
const double maxPastelRatio = 1.0;

/// How much of the blurred cover shows through the vivid pastel wash. The old
/// 0.94-opaque wash flattened the whole page into one colour; 0.35 keeps it
/// bright while letting the artwork's colour variation read again.
const double defaultCoverBlend = 0.35;
const double minCoverBlend = 0.0;
const double maxCoverBlend = 0.65;

const double defaultAppTextScale = 1.0;
const double minAppTextScale = 0.85;
const double maxAppTextScale = 1.25;
const FontWeight defaultMainFontWeight = FontWeight.w400;

final mainLightBackgroundNotifier = ValueNotifier<Color>(
  defaultMainLightBackground,
);
final mainLightTextNotifier = ValueNotifier<Color>(defaultMainLightText);
final mainDarkBackgroundNotifier = ValueNotifier<Color>(
  defaultMainDarkBackground,
);
final mainDarkTextNotifier = ValueNotifier<Color>(defaultMainDarkText);

final lyricsLightBackgroundNotifier = ValueNotifier<Color>(
  defaultLyricsLightBackground,
);
final lyricsLightTextNotifier = ValueNotifier<Color>(defaultLyricsLightText);
final lyricsDarkBackgroundNotifier = ValueNotifier<Color>(
  defaultLyricsDarkBackground,
);
final lyricsDarkTextNotifier = ValueNotifier<Color>(defaultLyricsDarkText);

final mainVividPastelRatioNotifier = ValueNotifier<double>(defaultPastelRatio);
final lyricsVividPastelRatioNotifier = ValueNotifier<double>(
  defaultPastelRatio,
);
final mainVividCoverBlendNotifier = ValueNotifier<double>(defaultCoverBlend);
final lyricsVividCoverBlendNotifier = ValueNotifier<double>(defaultCoverBlend);
final mainTextScaleNotifier = ValueNotifier<double>(defaultAppTextScale);
final lyricsTextScaleNotifier = ValueNotifier<double>(defaultAppTextScale);
final mainFontWeightNotifier = ValueNotifier<FontWeight>(defaultMainFontWeight);

/// Bumped after any theme customisation edit so the MaterialApp shell rebuilds
/// its ThemeData with the new surface/text colours and text scale.
final themeCustomizationRevisionNotifier = ValueNotifier<int>(0);

Color? colorFromSetting(Object? raw) {
  if (raw is int) {
    return Color(raw);
  }
  if (raw is String) {
    final text = raw.replaceFirst('#', '');
    if (text.length == 6) {
      final value = int.tryParse(text, radix: 16);
      if (value != null) {
        return Color(0xFF000000 | value);
      }
    }
  }
  return null;
}

double _ratioFromSetting(Object? raw) {
  if (raw is num) {
    return raw.toDouble().clamp(minPastelRatio, maxPastelRatio);
  }
  return defaultPastelRatio;
}

double _blendFromSetting(Object? raw) {
  if (raw is num) {
    return raw.toDouble().clamp(minCoverBlend, maxCoverBlend);
  }
  return defaultCoverBlend;
}

double? _scaleFromSetting(Object? raw) {
  if (raw is num) {
    return raw.toDouble().clamp(minAppTextScale, maxAppTextScale);
  }
  return null;
}

FontWeight _fontWeightFromSetting(
  Object? raw, {
  FontWeight fallback = defaultMainFontWeight,
}) {
  if (raw is int) {
    for (final weight in FontWeight.values) {
      if (weight.value == raw) {
        return weight;
      }
    }
  }
  return fallback;
}

void loadThemeCustomization(Map<String, dynamic> json) {
  mainLightBackgroundNotifier.value =
      colorFromSetting(json['mainLightBackground']) ??
      defaultMainLightBackground;
  mainLightTextNotifier.value =
      colorFromSetting(json['mainLightText']) ?? defaultMainLightText;
  mainDarkBackgroundNotifier.value =
      colorFromSetting(json['mainDarkBackground']) ?? defaultMainDarkBackground;
  mainDarkTextNotifier.value =
      colorFromSetting(json['mainDarkText']) ?? defaultMainDarkText;
  lyricsLightBackgroundNotifier.value =
      colorFromSetting(json['lyricsLightBackground']) ??
      defaultLyricsLightBackground;
  lyricsLightTextNotifier.value =
      colorFromSetting(json['lyricsLightText']) ?? defaultLyricsLightText;
  lyricsDarkBackgroundNotifier.value =
      colorFromSetting(json['lyricsDarkBackground']) ??
      defaultLyricsDarkBackground;
  lyricsDarkTextNotifier.value =
      colorFromSetting(json['lyricsDarkText']) ?? defaultLyricsDarkText;
  mainVividPastelRatioNotifier.value = _ratioFromSetting(
    json['mainVividPastelRatio'],
  );
  lyricsVividPastelRatioNotifier.value = _ratioFromSetting(
    json['lyricsVividPastelRatio'],
  );
  mainVividCoverBlendNotifier.value = _blendFromSetting(
    json['mainVividCoverBlend'],
  );
  lyricsVividCoverBlendNotifier.value = _blendFromSetting(
    json['lyricsVividCoverBlend'],
  );
  // Older builds stored one global text scale; carry it into both page scopes
  // when the new per-page keys have not been written yet.
  final legacyScale = _scaleFromSetting(json['appTextScale']);
  mainTextScaleNotifier.value =
      _scaleFromSetting(json['mainTextScale']) ??
      legacyScale ??
      defaultAppTextScale;
  lyricsTextScaleNotifier.value =
      _scaleFromSetting(json['lyricsTextScale']) ??
      legacyScale ??
      defaultAppTextScale;
  mainFontWeightNotifier.value = _fontWeightFromSetting(json['mainFontWeight']);
}

Map<String, Object> themeCustomizationSettings() => {
  'mainLightBackground': mainLightBackgroundNotifier.value.toARGB32(),
  'mainLightText': mainLightTextNotifier.value.toARGB32(),
  'mainDarkBackground': mainDarkBackgroundNotifier.value.toARGB32(),
  'mainDarkText': mainDarkTextNotifier.value.toARGB32(),
  'lyricsLightBackground': lyricsLightBackgroundNotifier.value.toARGB32(),
  'lyricsLightText': lyricsLightTextNotifier.value.toARGB32(),
  'lyricsDarkBackground': lyricsDarkBackgroundNotifier.value.toARGB32(),
  'lyricsDarkText': lyricsDarkTextNotifier.value.toARGB32(),
  'mainVividPastelRatio': mainVividPastelRatioNotifier.value,
  'lyricsVividPastelRatio': lyricsVividPastelRatioNotifier.value,
  'mainVividCoverBlend': mainVividCoverBlendNotifier.value,
  'lyricsVividCoverBlend': lyricsVividCoverBlendNotifier.value,
  'mainTextScale': mainTextScaleNotifier.value,
  'lyricsTextScale': lyricsTextScaleNotifier.value,
  'mainFontWeight': mainFontWeightNotifier.value.value,
};

void resetThemeCustomization() {
  mainLightBackgroundNotifier.value = defaultMainLightBackground;
  mainLightTextNotifier.value = defaultMainLightText;
  mainDarkBackgroundNotifier.value = defaultMainDarkBackground;
  mainDarkTextNotifier.value = defaultMainDarkText;
  lyricsLightBackgroundNotifier.value = defaultLyricsLightBackground;
  lyricsLightTextNotifier.value = defaultLyricsLightText;
  lyricsDarkBackgroundNotifier.value = defaultLyricsDarkBackground;
  lyricsDarkTextNotifier.value = defaultLyricsDarkText;
  mainVividPastelRatioNotifier.value = defaultPastelRatio;
  lyricsVividPastelRatioNotifier.value = defaultPastelRatio;
  mainVividCoverBlendNotifier.value = defaultCoverBlend;
  lyricsVividCoverBlendNotifier.value = defaultCoverBlend;
  mainTextScaleNotifier.value = defaultAppTextScale;
  lyricsTextScaleNotifier.value = defaultAppTextScale;
  mainFontWeightNotifier.value = defaultMainFontWeight;
  themeCustomizationRevisionNotifier.value++;
}

void notifyThemeCustomizationChanged() {
  themeCustomizationRevisionNotifier.value++;
}
