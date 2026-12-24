import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/home_widget_settings.dart';

void main() {
  setUp(() {
    homeWidgetThemeNotifier.value = HomeWidgetTheme.light;
    homeWidgetShowCoverNotifier.value = true;
    homeWidgetShowTitleNotifier.value = true;
    homeWidgetShowArtistNotifier.value = true;
    homeWidgetShowLyricNotifier.value = true;
    homeWidgetShowControlsNotifier.value = true;
  });

  test('widget appearance defaults and persists element switches', () {
    loadHomeWidgetSettings(const {});
    expect(homeWidgetThemeNotifier.value, HomeWidgetTheme.light);
    expect(homeWidgetShowCoverNotifier.value, isTrue);
    expect(homeWidgetShowControlsNotifier.value, isTrue);

    loadHomeWidgetSettings({
      'homeWidgetTheme': 'dark',
      'homeWidgetShowCover': false,
      'homeWidgetShowTitle': false,
      'homeWidgetShowArtist': false,
      'homeWidgetShowLyric': false,
      'homeWidgetShowControls': false,
    });
    expect(homeWidgetThemeNotifier.value, HomeWidgetTheme.dark);
    expect(homeWidgetShowCoverNotifier.value, isFalse);
    expect(homeWidgetShowTitleNotifier.value, isFalse);
    expect(homeWidgetShowArtistNotifier.value, isFalse);
    expect(homeWidgetShowLyricNotifier.value, isFalse);
    expect(homeWidgetShowControlsNotifier.value, isFalse);

    final saved = homeWidgetSettings();
    expect(saved['homeWidgetTheme'], 'dark');
    expect(saved['homeWidgetShowCover'], false);
    expect(saved['homeWidgetShowControls'], false);
  });

  test('pastel widget colours follow the cover while light stays neutral', () {
    final light = homeWidgetColorsFor(HomeWidgetTheme.light, Colors.red);
    expect(light.backgroundStart.toARGB32(), 0xFFFFFFFF);

    final pastelRed = homeWidgetColorsFor(
      HomeWidgetTheme.vivid,
      const Color(0xFF8B3A3A),
    );
    final pastelBlue = homeWidgetColorsFor(
      HomeWidgetTheme.vivid,
      const Color(0xFF2F5D8A),
    );
    expect(pastelRed.backgroundStart, isNot(pastelBlue.backgroundStart));
    expect(pastelRed.backgroundStart.computeLuminance(), greaterThan(0.6));
    expect(pastelBlue.backgroundStart.computeLuminance(), greaterThan(0.6));
  });
}
