import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/theme_customization.dart';

void main() {
  tearDown(resetThemeCustomization);

  test('theme customisation keeps defaults when the settings are empty', () {
    loadThemeCustomization(const {});
    expect(mainLightBackgroundNotifier.value, defaultMainLightBackground);
    expect(mainLightTextNotifier.value, defaultMainLightText);
    expect(mainDarkBackgroundNotifier.value, defaultMainDarkBackground);
    expect(mainDarkTextNotifier.value, defaultMainDarkText);
    expect(lyricsLightBackgroundNotifier.value, defaultLyricsLightBackground);
    expect(lyricsDarkBackgroundNotifier.value, defaultLyricsDarkBackground);
    expect(mainVividPastelRatioNotifier.value, defaultPastelRatio);
    expect(lyricsVividPastelRatioNotifier.value, defaultPastelRatio);
    expect(mainVividCoverBlendNotifier.value, defaultCoverBlend);
    expect(lyricsVividCoverBlendNotifier.value, defaultCoverBlend);
    expect(mainTextScaleNotifier.value, defaultAppTextScale);
    expect(lyricsTextScaleNotifier.value, defaultAppTextScale);
    expect(mainFontWeightNotifier.value, defaultMainFontWeight);
  });

  test('theme customisation loads colours, ratios and clamps the ranges', () {
    loadThemeCustomization({
      'mainLightBackground': 0xFFF4F1EA,
      'mainLightText': '#334455',
      'mainDarkBackground': '#101214',
      'lyricsDarkText': 0xFFE8E8E8,
      'mainVividPastelRatio': 2.0,
      'lyricsVividPastelRatio': 0.1,
      'mainVividCoverBlend': 2.0,
      'lyricsVividCoverBlend': -1.0,
      'mainTextScale': 3.0,
      'lyricsTextScale': 0.1,
      'mainFontWeight': 700,
    });

    expect(mainLightBackgroundNotifier.value.toARGB32(), 0xFFF4F1EA);
    expect(mainLightTextNotifier.value.toARGB32(), 0xFF334455);
    expect(mainDarkBackgroundNotifier.value.toARGB32(), 0xFF101214);
    expect(lyricsDarkTextNotifier.value.toARGB32(), 0xFFE8E8E8);
    expect(mainVividPastelRatioNotifier.value, maxPastelRatio);
    expect(lyricsVividPastelRatioNotifier.value, minPastelRatio);
    expect(mainVividCoverBlendNotifier.value, maxCoverBlend);
    expect(lyricsVividCoverBlendNotifier.value, minCoverBlend);
    expect(mainTextScaleNotifier.value, maxAppTextScale);
    expect(lyricsTextScaleNotifier.value, minAppTextScale);
    expect(mainFontWeightNotifier.value, FontWeight.w700);
  });

  test(
    'the legacy shared text scale feeds both pages until split keys exist',
    () {
      loadThemeCustomization({'appTextScale': 1.1});
      expect(mainTextScaleNotifier.value, 1.1);
      expect(lyricsTextScaleNotifier.value, 1.1);

      loadThemeCustomization({
        'appTextScale': 1.1,
        'mainTextScale': 1.2,
        'lyricsTextScale': 0.9,
      });
      expect(mainTextScaleNotifier.value, 1.2);
      expect(lyricsTextScaleNotifier.value, 0.9);
    },
  );

  test('theme customisation is written back to the settings map', () {
    mainLightBackgroundNotifier.value = const Color(0xFFF2F4F7);
    lyricsVividPastelRatioNotifier.value = 0.72;
    mainVividCoverBlendNotifier.value = 0.5;
    lyricsVividCoverBlendNotifier.value = 0.2;
    mainTextScaleNotifier.value = 1.1;
    lyricsTextScaleNotifier.value = 0.95;
    mainFontWeightNotifier.value = FontWeight.w600;

    final saved = themeCustomizationSettings();
    expect(saved['mainLightBackground'], 0xFFF2F4F7);
    expect(saved['lyricsVividPastelRatio'], 0.72);
    expect(saved['mainVividCoverBlend'], 0.5);
    expect(saved['lyricsVividCoverBlend'], 0.2);
    expect(saved['mainTextScale'], 1.1);
    expect(saved['lyricsTextScale'], 0.95);
    expect(saved['mainFontWeight'], 600);
  });
}
