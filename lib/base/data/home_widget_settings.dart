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
  final bool showLyric;
  final double pastelRatio;
  final double coverBlend;

  const HomeWidgetConfig({
    this.theme = HomeWidgetTheme.light,
    this.layout = HomeWidgetLayout.coverStart,
    this.showLyric = true,
    this.pastelRatio = defaultPastelRatio,
    this.coverBlend = defaultCoverBlend,
  });

  HomeWidgetConfig copyWith({
    HomeWidgetTheme? theme,
    HomeWidgetLayout? layout,
    bool? showLyric,
    double? pastelRatio,
    double? coverBlend,
  }) {
    return HomeWidgetConfig(
      theme: theme ?? this.theme,
      layout: layout ?? this.layout,
      showLyric: showLyric ?? this.showLyric,
      pastelRatio: pastelRatio ?? this.pastelRatio,
      coverBlend: coverBlend ?? this.coverBlend,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetConfig &&
      other.theme == theme &&
      other.layout == layout &&
      other.showLyric == showLyric &&
      other.pastelRatio == pastelRatio &&
      other.coverBlend == coverBlend;

  @override
  int get hashCode =>
      Object.hash(theme, layout, showLyric, pastelRatio, coverBlend);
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
    required this.vividTint,
    required this.coverBlend,
  });

  final Color backgroundStart;
  final Color backgroundEnd;
  final Color textPrimary;
  final Color textSecondary;
  final Color buttonFill;
  final Color buttonGlyph;
  final Color coverPlaceholder;
  final Color vividTint;
  final double coverBlend;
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
        vividTint: Color(0xFFFFFFFF),
        coverBlend: 0,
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
        vividTint: Color(0xFF343338),
        coverBlend: 0,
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
        vividTint: tint,
        coverBlend: mix,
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
    showLyric: _boolFromSetting(
      json['homeWidget${prefix}ShowLyric'],
      fallback: legacy.showLyric,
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
    showLyric: _boolFromSetting(json['homeWidgetShowLyric'], fallback: true),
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
  'homeWidget${prefix}ShowLyric': config.showLyric,
  'homeWidget${prefix}PastelRatio': config.pastelRatio,
  'homeWidget${prefix}CoverBlend': config.coverBlend,
};

Map<String, Object> homeWidgetSettings() => {
  ..._configSettings('Compact', homeWidgetCompactConfigNotifier.value),
  ..._configSettings('Wide', homeWidgetWideConfigNotifier.value),
};
