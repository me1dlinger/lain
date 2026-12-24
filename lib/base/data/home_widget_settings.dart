import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/services/color_manager.dart';

/// Which theme a home-screen player widget paints itself with.
enum HomeWidgetTheme { light, dark, vivid }

/// Which side the cover sits on inside the widget. The text column fills the
/// rest and the playback controls stay with it, so mirroring the cover keeps
/// the widget balanced in either direction.
enum HomeWidgetLayout { coverStart, coverEnd }

/// One widget size's complete look and visible elements. 2x2 and 4x2 each keep
/// their own copy, so tuning the compact widget never changes the wide one.
class HomeWidgetConfig {
  final HomeWidgetTheme theme;
  final HomeWidgetLayout layout;
  final bool showCover;
  final bool showTitle;
  final bool showArtist;
  final bool showLyric;
  final bool showControls;
  final double pastelRatio;
  final double coverBlend;

  const HomeWidgetConfig({
    this.theme = HomeWidgetTheme.light,
    this.layout = HomeWidgetLayout.coverStart,
    this.showCover = true,
    this.showTitle = true,
    this.showArtist = true,
    this.showLyric = true,
    this.showControls = true,
    this.pastelRatio = defaultPastelRatio,
    this.coverBlend = defaultCoverBlend,
  });

  HomeWidgetConfig copyWith({
    HomeWidgetTheme? theme,
    HomeWidgetLayout? layout,
    bool? showCover,
    bool? showTitle,
    bool? showArtist,
    bool? showLyric,
    bool? showControls,
    double? pastelRatio,
    double? coverBlend,
  }) {
    return HomeWidgetConfig(
      theme: theme ?? this.theme,
      layout: layout ?? this.layout,
      showCover: showCover ?? this.showCover,
      showTitle: showTitle ?? this.showTitle,
      showArtist: showArtist ?? this.showArtist,
      showLyric: showLyric ?? this.showLyric,
      showControls: showControls ?? this.showControls,
      pastelRatio: pastelRatio ?? this.pastelRatio,
      coverBlend: coverBlend ?? this.coverBlend,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetConfig &&
      other.theme == theme &&
      other.layout == layout &&
      other.showCover == showCover &&
      other.showTitle == showTitle &&
      other.showArtist == showArtist &&
      other.showLyric == showLyric &&
      other.showControls == showControls &&
      other.pastelRatio == pastelRatio &&
      other.coverBlend == coverBlend;

  @override
  int get hashCode => Object.hash(
    theme,
    layout,
    showCover,
    showTitle,
    showArtist,
    showLyric,
    showControls,
    pastelRatio,
    coverBlend,
  );
}

final homeWidgetCompactConfigNotifier = ValueNotifier<HomeWidgetConfig>(
  const HomeWidgetConfig(),
);
final homeWidgetWideConfigNotifier = ValueNotifier<HomeWidgetConfig>(
  const HomeWidgetConfig(),
);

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

HomeWidgetColors homeWidgetColorsFor(HomeWidgetConfig config, Color cover) {
  switch (config.theme) {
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
      final tint = vividCoverTint(cover, ratio: config.pastelRatio);
      // A soft two-stop wash: a lighter top-left and the cover tone mixed in
      // by the widget's own cover-blend setting at the bottom-right. Scaling
      // the blend to 40% keeps dark covers readable while still making the
      // slider visibly change the panel's colour depth.
      final mix = config.coverBlend.clamp(minCoverBlend, maxCoverBlend);
      final deep = Color.lerp(tint, cover, mix * 0.40)!;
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

HomeWidgetLayout _layoutFromName(Object? name) {
  for (final value in HomeWidgetLayout.values) {
    if (value.name == name) {
      return value;
    }
  }
  return HomeWidgetLayout.coverStart;
}

double _pastelRatioFromSetting(Object? value, {double? fallback}) {
  if (value is num) {
    return value.toDouble().clamp(minPastelRatio, maxPastelRatio);
  }
  return fallback ?? defaultPastelRatio;
}

double _coverBlendFromSetting(Object? value, {double? fallback}) {
  if (value is num) {
    return value.toDouble().clamp(minCoverBlend, maxCoverBlend);
  }
  return fallback ?? defaultCoverBlend;
}

bool _boolFromSetting(Object? value, {required bool fallback}) {
  return value is bool ? value : fallback;
}

HomeWidgetConfig _configFromJson(
  Map<String, dynamic> json,
  String prefix, {
  required HomeWidgetConfig legacy,
}) {
  return HomeWidgetConfig(
    theme: json.containsKey('homeWidget${prefix}Theme')
        ? _widgetThemeFromName(json['homeWidget${prefix}Theme'])
        : legacy.theme,
    layout: json.containsKey('homeWidget${prefix}Layout')
        ? _layoutFromName(json['homeWidget${prefix}Layout'])
        : legacy.layout,
    showCover: _boolFromSetting(
      json['homeWidget${prefix}ShowCover'],
      fallback: legacy.showCover,
    ),
    showTitle: _boolFromSetting(
      json['homeWidget${prefix}ShowTitle'],
      fallback: legacy.showTitle,
    ),
    showArtist: _boolFromSetting(
      json['homeWidget${prefix}ShowArtist'],
      fallback: legacy.showArtist,
    ),
    showLyric: _boolFromSetting(
      json['homeWidget${prefix}ShowLyric'],
      fallback: legacy.showLyric,
    ),
    showControls: _boolFromSetting(
      json['homeWidget${prefix}ShowControls'],
      fallback: legacy.showControls,
    ),
    pastelRatio: _pastelRatioFromSetting(
      json['homeWidget${prefix}PastelRatio'],
      fallback: legacy.pastelRatio,
    ),
    coverBlend: _coverBlendFromSetting(
      json['homeWidget${prefix}CoverBlend'],
      fallback: legacy.coverBlend,
    ),
  );
}

void loadHomeWidgetSettings(Map<String, dynamic> json) {
  // Older builds stored one shared widget configuration; carry it into both
  // sizes until the independent per-size keys have been written.
  final legacy = HomeWidgetConfig(
    theme: _widgetThemeFromName(json['homeWidgetTheme']),
    layout: _layoutFromName(json['homeWidgetLayout']),
    showCover: _boolFromSetting(json['homeWidgetShowCover'], fallback: true),
    showTitle: _boolFromSetting(json['homeWidgetShowTitle'], fallback: true),
    showArtist: _boolFromSetting(json['homeWidgetShowArtist'], fallback: true),
    showLyric: _boolFromSetting(json['homeWidgetShowLyric'], fallback: true),
    showControls: _boolFromSetting(
      json['homeWidgetShowControls'],
      fallback: true,
    ),
    pastelRatio: _pastelRatioFromSetting(json['homeWidgetPastelRatio']),
    coverBlend: _coverBlendFromSetting(json['homeWidgetCoverBlend']),
  );
  homeWidgetCompactConfigNotifier.value = _configFromJson(
    json,
    'Compact',
    legacy: legacy,
  );
  homeWidgetWideConfigNotifier.value = _configFromJson(
    json,
    'Wide',
    legacy: legacy,
  );
}

Map<String, Object> _configSettings(String prefix, HomeWidgetConfig config) => {
  'homeWidget${prefix}Theme': config.theme.name,
  'homeWidget${prefix}Layout': config.layout.name,
  'homeWidget${prefix}ShowCover': config.showCover,
  'homeWidget${prefix}ShowTitle': config.showTitle,
  'homeWidget${prefix}ShowArtist': config.showArtist,
  'homeWidget${prefix}ShowLyric': config.showLyric,
  'homeWidget${prefix}ShowControls': config.showControls,
  'homeWidget${prefix}PastelRatio': config.pastelRatio,
  'homeWidget${prefix}CoverBlend': config.coverBlend,
};

Map<String, Object> homeWidgetSettings() => {
  ..._configSettings('Compact', homeWidgetCompactConfigNotifier.value),
  ..._configSettings('Wide', homeWidgetWideConfigNotifier.value),
};
