import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/home_widget_settings.dart';
import 'package:lain/base/data/theme_customization.dart';

void main() {
  setUp(() {
    homeWidgetCompactConfigNotifier.value = const HomeWidgetConfig();
    homeWidgetWideConfigNotifier.value = const HomeWidgetConfig();
  });

  test(
    'widget size configurations stay independent and persist separately',
    () {
      loadHomeWidgetSettings({
        'homeWidgetCompactTheme': 'dark',
        'homeWidgetCompactLayout': 'coverEnd',
        'homeWidgetCompactShowLyric': false,
        'homeWidgetCompactPastelRatio': 0.7,
        'homeWidgetCompactCoverBlend': 0.5,
        'homeWidgetWideTheme': 'vivid',
        'homeWidgetWideLayout': 'coverStart',
        'homeWidgetWideShowLyric': false,
        'homeWidgetWidePastelRatio': 0.8,
        'homeWidgetWideCoverBlend': 0.2,
      });

      expect(homeWidgetCompactConfigNotifier.value.theme, HomeWidgetTheme.dark);
      expect(
        homeWidgetCompactConfigNotifier.value.layout,
        HomeWidgetLayout.coverEnd,
      );
      expect(homeWidgetCompactConfigNotifier.value.showLyric, isFalse);
      expect(homeWidgetCompactConfigNotifier.value.pastelRatio, 0.7);
      expect(homeWidgetCompactConfigNotifier.value.coverBlend, 0.5);
      expect(homeWidgetWideConfigNotifier.value.theme, HomeWidgetTheme.vivid);
      expect(homeWidgetWideConfigNotifier.value.showLyric, isFalse);
      expect(homeWidgetWideConfigNotifier.value.pastelRatio, 0.8);
      expect(homeWidgetWideConfigNotifier.value.coverBlend, 0.2);

      final saved = homeWidgetSettings();
      expect(saved['homeWidgetCompactTheme'], 'dark');
      expect(saved['homeWidgetCompactLayout'], 'coverEnd');
      expect(saved['homeWidgetCompactShowLyric'], false);
      expect(saved['homeWidgetCompactPastelRatio'], 0.7);
      expect(saved['homeWidgetWideTheme'], 'vivid');
      expect(saved['homeWidgetWideShowLyric'], false);
      expect(saved['homeWidgetWideCoverBlend'], 0.2);
    },
  );

  test('the old shared widget configuration migrates into both sizes', () {
    loadHomeWidgetSettings({
      'homeWidgetTheme': 'dark',
      'homeWidgetLayout': 'coverEnd',
      'homeWidgetShowLyric': false,
      'homeWidgetPastelRatio': 0.72,
      'homeWidgetCoverBlend': 0.4,
    });
    for (final config in [
      homeWidgetCompactConfigNotifier.value,
      homeWidgetWideConfigNotifier.value,
    ]) {
      expect(config.theme, HomeWidgetTheme.dark);
      expect(config.layout, HomeWidgetLayout.coverEnd);
      expect(config.showLyric, isFalse);
      expect(config.pastelRatio, 0.72);
      expect(config.coverBlend, 0.4);
    }
  });

  test('pastel widget colours depend on the per-size ratio and blend', () {
    const cover = Color(0xFF8B3A3A);
    final light = homeWidgetColorsFor(
      const HomeWidgetConfig(theme: HomeWidgetTheme.light),
      cover,
    );
    expect(light.backgroundStart.toARGB32(), 0xFFFFFFFF);

    final pastel = homeWidgetColorsFor(
      const HomeWidgetConfig(theme: HomeWidgetTheme.vivid),
      cover,
    );
    expect(pastel.backgroundStart.computeLuminance(), greaterThan(0.6));
    expect(pastel.vividTint, isNot(pastel.backgroundStart));

    homeWidgetCompactConfigNotifier.value = const HomeWidgetConfig(
      theme: HomeWidgetTheme.light,
    );
    homeWidgetWideConfigNotifier.value = const HomeWidgetConfig(
      theme: HomeWidgetTheme.vivid,
      pastelRatio: 0.65,
      coverBlend: 0.6,
    );
    final compact = homeWidgetColorsFor(
      homeWidgetCompactConfigNotifier.value,
      cover,
    );
    final wide = homeWidgetColorsFor(homeWidgetWideConfigNotifier.value, cover);
    expect(compact.backgroundStart, isNot(wide.backgroundStart));
    expect(
      wide.backgroundEnd,
      isNot(
        homeWidgetColorsFor(
          const HomeWidgetConfig(theme: HomeWidgetTheme.vivid),
          cover,
        ).backgroundEnd,
      ),
    );
    expect(defaultPastelRatio, 0.80);
  });
}
