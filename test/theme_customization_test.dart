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
    expect(appTextScaleNotifier.value, defaultAppTextScale);
  });

  test(
    'theme customisation loads colours and ratios and clamps the ranges',
    () {
      loadThemeCustomization({
        'mainLightBackground': 0xFFF4F1EA,
        'mainLightText': '#334455',
        'mainDarkBackground': '#101214',
        'lyricsDarkText': 0xFFE8E8E8,
        'mainVividPastelRatio': 2.0,
        'lyricsVividPastelRatio': 0.1,
        'appTextScale': 3.0,
      });

      expect(mainLightBackgroundNotifier.value.toARGB32(), 0xFFF4F1EA);
      expect(mainLightTextNotifier.value.toARGB32(), 0xFF334455);
      expect(mainDarkBackgroundNotifier.value.toARGB32(), 0xFF101214);
      expect(lyricsDarkTextNotifier.value.toARGB32(), 0xFFE8E8E8);
      expect(mainVividPastelRatioNotifier.value, maxPastelRatio);
      expect(lyricsVividPastelRatioNotifier.value, minPastelRatio);
      expect(appTextScaleNotifier.value, maxAppTextScale);
    },
  );

  test('theme customisation is written back to the settings map', () {
    mainLightBackgroundNotifier.value = const Color(0xFFF2F4F7);
    lyricsVividPastelRatioNotifier.value = 0.72;
    mainVividCoverBlendNotifier.value = 0.5;
    lyricsVividCoverBlendNotifier.value = 0.2;
    appTextScaleNotifier.value = 1.1;

    final saved = themeCustomizationSettings();
    expect(saved['mainLightBackground'], 0xFFF2F4F7);
    expect(saved['lyricsVividPastelRatio'], 0.72);
    expect(saved['mainVividCoverBlend'], 0.5);
    expect(saved['lyricsVividCoverBlend'], 0.2);
    expect(saved['appTextScale'], 1.1);
  });
}
