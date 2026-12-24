import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/services/color_manager.dart';

/// Which theme the Android home-screen player widget paints itself with.
enum HomeWidgetTheme { light, dark, vivid }

final homeWidgetThemeNotifier = ValueNotifier<HomeWidgetTheme>(
  HomeWidgetTheme.light,
);
final homeWidgetShowCoverNotifier = ValueNotifier<bool>(true);
final homeWidgetShowTitleNotifier = ValueNotifier<bool>(true);
final homeWidgetShowArtistNotifier = ValueNotifier<bool>(true);
final homeWidgetShowLyricNotifier = ValueNotifier<bool>(true);
final homeWidgetShowControlsNotifier = ValueNotifier<bool>(true);

/// The concrete palette pushed to the Android widget and painted in the live
/// preview, so both sides always show the same thing.
class HomeWidgetColors {
  const HomeWidgetColors({
    required this.backgroundStart,
    required this.backgroundEnd,
    required this.textPrimary,
    required this.textSecondary,
    required this.buttonFill,
    required this.buttonGlyph,
    required this.coverPlaceholder,
  });

  final Color backgroundStart;
  final Color backgroundEnd;
  final Color textPrimary;
  final Color textSecondary;
  final Color buttonFill;
  final Color buttonGlyph;
  final Color coverPlaceholder;
}

HomeWidgetColors homeWidgetColorsFor(HomeWidgetTheme theme, Color cover) {
  switch (theme) {
    case HomeWidgetTheme.light:
      return const HomeWidgetColors(
        backgroundStart: Color(0xFFFFFFFF),
        backgroundEnd: Color(0xFFF4F3F6),
        textPrimary: Color(0xFF000000),
        textSecondary: Color(0xFF8E8E93),
        buttonFill: Color(0xFF1C1B1F),
        buttonGlyph: Color(0xFFFFFFFF),
        coverPlaceholder: Color(0xFFF2F2F7),
      );
    case HomeWidgetTheme.dark:
      return const HomeWidgetColors(
        backgroundStart: Color(0xFF343338),
        backgroundEnd: Color(0xFF232225),
        textPrimary: Color(0xFFECEBEE),
        textSecondary: Color(0xFFA4A3A9),
        buttonFill: Color(0xFFE0DFE2),
        buttonGlyph: Color(0xFF1C1B1F),
        coverPlaceholder: Color(0xFF3A393D),
      );
    case HomeWidgetTheme.vivid:
      final tint = vividCoverTint(
        cover,
        ratio: mainVividPastelRatioNotifier.value,
      );
      // A soft two-stop wash: a lighter top-left and the cover's pastel tone at
      // the bottom-right. It follows the current song's cover without becoming
      // too saturated for text.
      final deep = Color.lerp(tint, cover, 0.12)!;
      return HomeWidgetColors(
        backgroundStart: Color.lerp(tint, Colors.white, 0.28)!,
        backgroundEnd: Color.lerp(deep, Colors.white, 0.04)!,
        textPrimary: const Color(0xFF1A1A1C),
        textSecondary: const Color(0x99000000),
        buttonFill: const Color(0xFF1C1B1F),
        buttonGlyph: Colors.white,
        coverPlaceholder: Color.lerp(tint, Colors.white, 0.55)!,
      );
  }
}

HomeWidgetTheme _widgetThemeFromName(Object? name) {
  for (final value in HomeWidgetTheme.values) {
    if (value.name == name) {
      return value;
    }
  }
  return HomeWidgetTheme.light;
}

bool _boolFromSetting(Object? value, {required bool fallback}) {
  return value is bool ? value : fallback;
}

void loadHomeWidgetSettings(Map<String, dynamic> json) {
  homeWidgetThemeNotifier.value = _widgetThemeFromName(json['homeWidgetTheme']);
  homeWidgetShowCoverNotifier.value = _boolFromSetting(
    json['homeWidgetShowCover'],
    fallback: true,
  );
  homeWidgetShowTitleNotifier.value = _boolFromSetting(
    json['homeWidgetShowTitle'],
    fallback: true,
  );
  homeWidgetShowArtistNotifier.value = _boolFromSetting(
    json['homeWidgetShowArtist'],
    fallback: true,
  );
  homeWidgetShowLyricNotifier.value = _boolFromSetting(
    json['homeWidgetShowLyric'],
    fallback: true,
  );
  homeWidgetShowControlsNotifier.value = _boolFromSetting(
    json['homeWidgetShowControls'],
    fallback: true,
  );
}

Map<String, Object> homeWidgetSettings() => {
  'homeWidgetTheme': homeWidgetThemeNotifier.value.name,
  'homeWidgetShowCover': homeWidgetShowCoverNotifier.value,
  'homeWidgetShowTitle': homeWidgetShowTitleNotifier.value,
  'homeWidgetShowArtist': homeWidgetShowArtistNotifier.value,
  'homeWidgetShowLyric': homeWidgetShowLyricNotifier.value,
  'homeWidgetShowControls': homeWidgetShowControlsNotifier.value,
};
