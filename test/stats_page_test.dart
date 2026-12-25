import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/stats_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

String _key(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

void main() {
  testWidgets('report keeps scroll when expanding and right-aligns note', (
    tester,
  ) async {
    appSupportDir = Directory.systemTemp.createTempSync('lain_stats_scroll');
    mainPageThemeNotifier.value = ThemeType.dark;
    colorManager.updateColors();
    await tester.runAsync(stats.ensureLoaded);
    stats.years.clear();

    final now = DateTime.now();
    final year = '${now.year}';
    final data = StatsYear();
    final day = StatsDay(plays: 36, millis: 6800000);
    for (var i = 0; i < 10; i++) {
      final title = 'Song $i';
      final artist = 'Artist $i';
      final key = '${title.toLowerCase()}|${artist.toLowerCase()}';
      data.songs[key] = StatsSong(
        title: title,
        artist: artist,
        album: 'Album $i',
        plays: 100 - i * 5,
        millis: 180000,
      );
      data.artists[artist] = 100 - i * 5;
      data.albums['Album $i'] = 100 - i * 5;
      if (i < 8) {
        day.songs[key] = 8 - i;
      }
    }
    data.days[_key(now)] = day;
    stats.years[year] = data;

    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      stats.years.clear();
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(brightness: Brightness.dark),
        home: const StatsPage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.getRect(find.textContaining('/ 365 days with music')).right,
      closeTo(340, .5),
    );
    expect(
      tester.getRect(find.textContaining('Today ·')).right,
      closeTo(340, .5),
    );

    final list = find.byType(Scrollable).first;
    double offset() => tester.state<ScrollableState>(list).position.pixels;

    // Day ranking: expand and check the page itself did not return to the top.
    await tester.scrollUntilVisible(
      find.text('Show full ranking · 8 songs'),
      400,
      scrollable: list,
    );
    await tester.pump(const Duration(milliseconds: 200));
    final beforeDay = offset();
    await tester.tap(find.text('Show full ranking · 8 songs'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Show less'), findsOneWidget);
    expect(offset(), closeTo(beforeDay, 1));

    // Popular chart tabs: switching should not rebuild the page either.
    await tester.scrollUntilVisible(
      find.text('Artists'),
      400,
      scrollable: list,
    );
    await tester.pump(const Duration(milliseconds: 200));
    final beforeTab = offset();
    await tester.tap(find.text('Artists'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(offset(), closeTo(beforeTab, 1));

    await tester.scrollUntilVisible(
      find.text('Show full chart · 10 entries'),
      400,
      scrollable: list,
    );
    await tester.pump(const Duration(milliseconds: 200));
    final beforeChart = offset();
    await tester.tap(find.text('Show full chart · 10 entries'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(offset(), closeTo(beforeChart, 1));
  });
}
