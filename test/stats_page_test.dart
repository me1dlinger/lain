import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/auto_reveal_scrollbar.dart';
import 'package:lain/base/widgets/stats_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

String _key(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Pumps a one-day report (today) with ten songs, eight of them played today,
/// at the same 360x800 size the report is tuned for.
Future<void> _pumpReport(WidgetTester tester) async {
  // `appSupportDir` is a late final shared by the whole test isolate, so it
  // can only be pointed at a support dir once.
  if (!_supportDirReady) {
    appSupportDir = Directory.systemTemp.createTempSync('lain_stats_scroll');
    _supportDirReady = true;
  }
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
}

bool _supportDirReady = false;

void main() {
  testWidgets('report keeps scroll when expanding and right-aligns note', (
    tester,
  ) async {
    await _pumpReport(tester);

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

  testWidgets('heat detail aligns left, ranking drops average duration, '
      'heat scrollbar waits for a drag', (tester) async {
    await _pumpReport(tester);

    // The day ranking no longer repeats "duration · average per play".
    expect(find.textContaining('Average per play'), findsNothing);
    expect(find.textContaining('1 h 53 min ·'), findsNothing);

    // Date block and all three metric columns share one left edge.
    final detailRow = find
        .ancestor(of: find.text('Play Count'), matching: find.byType(Row))
        .first;
    Finder inDetail(String text) =>
        find.descendant(of: detailRow, matching: find.text(text));

    void expectValueAligned(String label, String value) {
      expect(
        tester.getRect(inDetail(value)).left,
        closeTo(tester.getRect(inDetail(label)).left, .5),
        reason: '$value should align with $label',
      );
    }

    expectValueAligned('Play Count', '36');
    expectValueAligned('Duration', '1 h 53 min');
    expectValueAligned('Songs', '8');
    expect(
      tester.getRect(inDetail('Today')).left,
      lessThan(tester.getRect(inDetail('36')).left),
    );

    // The heat scrollbar starts hidden: the post-frame jump to today must not
    // reveal it. Only a user drag shows the thumb.
    final autoBar = find.byType(AutoRevealScrollbar);
    expect(autoBar, findsOneWidget);
    final heatBar = find.descendant(
      of: autoBar,
      matching: find.byType(RawScrollbar),
    );
    double thumbAlpha() =>
        tester.widget<RawScrollbar>(heatBar).thumbColor?.a ?? 0;
    expect(
      tester.widget<AutoRevealScrollbar>(autoBar).controller!.offset,
      greaterThan(0),
      reason: 'the page should have jumped to today',
    );
    expect(thumbAlpha(), 0);

    final strip = find.descendant(
      of: autoBar,
      matching: find.byType(SingleChildScrollView),
    );
    final ctrl = tester.widget<AutoRevealScrollbar>(autoBar).controller!;
    // The report opens anchored on December, which is the far end of the
    // year, so drag back towards January to have room to scroll.
    final beforeDrag = ctrl.offset;
    expect(beforeDrag, greaterThan(0));
    final gesture = await tester.startGesture(tester.getCenter(strip));
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(ctrl.offset, lessThan(beforeDrag - 20));
    expect(thumbAlpha(), greaterThan(0.3));
  });
}
