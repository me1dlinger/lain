import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/widgets/album_timeline_page.dart';
import 'package:lain/base/widgets/annual_report_page.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/session_diary_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';

enum _RankTab { songs, artists, albums }

/// Local listening report: a yearly heatmap, the day's ranking, the year's
/// totals and the top songs / artists / albums. Everything comes from
/// [ListeningStats], so all music sources contribute to the same figures; every
/// section is drawn even when it has no data yet.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  String? selectedYear;
  String? _selectedHeatKey;
  _RankTab _rankTab = _RankTab.songs;
  bool _rankExpanded = false;
  bool _todayExpanded = false;

  /// Drives the heatmap's horizontal position: the page opens on the month in
  /// progress rather than on January.
  final _heatController = ScrollController();

  /// Year the grid was last lined up for, so that a rebuild (a theme change,
  /// say) does not drag the view back to it.
  int? _heatAnchoredFor;

  /// Library covers keyed by title|artist, used when a stats song matches an
  /// active library entry.
  final Map<String, MyPicture> _pictures = {};

  /// lowercased artist -> a cover of one of their library songs.
  final Map<String, MyPicture> _artistPictures = {};

  NumberFormat? _countFormat;
  String? _countLocale;

  /// Kept for the lifetime of the page. Building a new `ensureLoaded()` future
  /// on every setState briefly flips the FutureBuilder back to waiting, which
  /// tears down the list and sends the scroll position back to the top.
  late final Future<void> _statsLoaded;

  @override
  void initState() {
    super.initState();
    _statsLoaded = stats.ensureLoaded();
    // A local library may still be resolving its added times; the album
    // timeline section listens to the library, so the fill-in refreshes it.
    if (isLocalLibrary) {
      unawaited(library.ensureCreatedTimes());
    }
    for (final song in library.songList) {
      final key = _songKey(song.title ?? '', song.artist ?? '');
      _pictures.putIfAbsent(key, () => song.picture);
      final artist = (song.artist ?? '').toLowerCase().trim();
      if (artist.isNotEmpty) {
        _artistPictures.putIfAbsent(artist, () => song.picture);
      }
    }
  }

  @override
  void dispose() {
    _heatController.dispose();
    super.dispose();
  }

  static const _cell = 12.0;
  static const _cellGap = 3.0;
  static const _heatPitch = _cell + _cellGap;
  static const _heatLevels = [0, 3, 8, 16, 20];
  static const _monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // The panel colour is translucent by design (it sits over the app's
    // cover-art background); on a pushed page that would show the dark
    // navigator underneath, so composite it into an opaque colour instead.
    return ListenableBuilder(
      listenable: Listenable.merge([
        layersManager.backgroundChangeNotifier,
        panelColor.valueNotifier,
        pageBackgroundColor.valueNotifier,
        textColor.valueNotifier,
        highlightTextColor.valueNotifier,
      ]),
      builder: (context, child) {
        return settingsPageSurface(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: FutureBuilder(
                // Keep one stable future across rebuilds so toggling a list
                // section does not rebuild the page from its loading state.
                future: _statsLoaded,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return Column(
                    children: [
                      _header(context, l10n),
                      Expanded(child: _content(context, l10n)),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  // ---- colours -------------------------------------------------------------

  Color get _textColor => colorManager.getSpecificTextColor();
  Color get _highlightColor => colorManager.getSpecificHighlightTextColor();
  Color get _primaryInk => _highlightColor.computeLuminance() > .4
      ? const Color(0xFF141414)
      : Colors.white;

  Color _ink(double alpha) => _textColor.withAlpha((alpha * 255).round());

  Color get _surface => _textColor.withAlpha(20);
  Color get _surface2 => _textColor.withAlpha(36);
  Color get _line => _textColor.withAlpha(24);

  Color _cellColor(int plays) {
    if (plays <= 0) {
      return _textColor.withAlpha(20);
    }
    if (plays <= 3) {
      return _highlightColor.withAlpha(62);
    }
    if (plays <= 8) {
      return _highlightColor.withAlpha(122);
    }
    if (plays <= 16) {
      return _highlightColor.withAlpha(184);
    }
    return _highlightColor;
  }

  // ---- chrome --------------------------------------------------------------

  Widget _header(BuildContext context, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded, color: _textColor),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              l10n.listeningReport,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: _textColor,
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.clear,
            icon: Icon(Icons.delete_sweep_outlined, color: _textColor),
            onPressed: () => _clearStats(context, l10n),
          ),
        ],
      ),
    );
  }

  Future<void> _clearStats(BuildContext context, AppLocalizations l10n) async {
    if (!await showConfirmDialog(context, l10n.clear)) {
      return;
    }
    if (!mounted) {
      return;
    }
    await stats.clear();
    if (!mounted) {
      return;
    }
    setState(() {
      selectedYear = null;
      _selectedHeatKey = null;
      _rankTab = _RankTab.songs;
      _rankExpanded = false;
      _todayExpanded = false;
      _heatAnchoredFor = null;
    });
  }

  Widget _content(BuildContext context, AppLocalizations l10n) {
    final years = stats.availableYears;
    final now = DateTime.now();
    final currentYear = now.year.toString();
    final year = selectedYear ?? (years.isEmpty ? currentYear : years.first);
    final data = stats.year(year);
    final yearNumber = int.tryParse(year) ?? now.year;
    final rankDate = DateTime(yearNumber, now.month, now.day);
    final rankDayKey = _dayKey(rankDate);
    final selectedHeatKey =
        _selectedHeatKey != null && _selectedHeatKey!.startsWith('$year-')
        ? _selectedHeatKey!
        : _defaultHeatKey(yearNumber, now);
    final activeDays = data.days.values.where((day) => day.plays > 0).length;

    return ListView(
      key: const PageStorageKey('stats-list'),
      padding: EdgeInsets.only(bottom: contentBottomInset(context, base: 34)),
      children: [
        _yearRow(l10n, years, year),
        _sectionHeader(
          l10n.yearlyActivity,
          '01',
          note:
              '${_formatCount(l10n, activeDays)} / 365 ${l10n.annualDaysMusic}',
          top: 0,
        ),
        _heatCard(l10n, yearNumber, data, selectedHeatKey),
        _sectionHeader(
          l10n.dailyPlayRanking,
          '02',
          note: _rankDateLabel(l10n, rankDate, now),
          top: 26,
        ),
        _dayRankingCard(l10n, data, rankDayKey),
        _sectionHeader(l10n.yearlyStats, '03', top: 26),
        _statsCard(l10n, data),
        _sectionHeader(l10n.topCharts, '04', top: 26),
        _rankTabs(l10n),
        _rankCard(l10n, year, data),
        _sectionHeader(l10n.moreRecords, '05', top: 26),
        _moreRecordsCard(l10n),
      ],
    );
  }

  Widget _sectionHeader(
    String title,
    String index, {
    String? note,
    double top = 26,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              index,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: .5,
                color: _ink(.48),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.15,
                      letterSpacing: -.25,
                      fontWeight: FontWeight.w700,
                      color: _textColor,
                    ),
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(width: 10),
                  Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      color: _ink(.58),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: padding,
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _empty(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          l10n.noData,
          style: TextStyle(fontSize: 13, color: _ink(.56)),
        ),
      ),
    );
  }

  // ---- year row and annual entry --------------------------------------------

  Widget _yearRow(AppLocalizations l10n, List<String> years, String current) {
    final pills = years.isEmpty
        ? null
        : Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: _surface2,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final year in years)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (year == current) {
                        return;
                      }
                      tryVibrateLight();
                      _selectYear(year);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: year == current
                            ? _highlightColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        year,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: year == current ? _primaryInk : _ink(.55),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
      child: Row(
        children: [
          if (pills != null)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Align(alignment: Alignment.centerLeft, child: pills),
              ),
            )
          else
            const Spacer(),
          if (pills != null) const SizedBox(width: 8),
          _annualLink(l10n, current),
        ],
      ),
    );
  }

  void _selectYear(String year) {
    final now = DateTime.now();
    setState(() {
      selectedYear = year;
      _selectedHeatKey = _defaultHeatKey(int.tryParse(year) ?? now.year, now);
      _rankExpanded = false;
      _todayExpanded = false;
      _heatAnchoredFor = null;
    });
  }

  Widget _annualLink(AppLocalizations l10n, String year) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: () {
          tryVibrateLight();
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => AnnualReportPage(year: year),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 5, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bar_chart_rounded, size: 16, color: _ink(.56)),
              const SizedBox(width: 4),
              Text(
                '$year ${l10n.annualReport}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _ink(.75),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: _ink(.48)),
            ],
          ),
        ),
      ),
    );
  }

  // ---- heatmap -------------------------------------------------------------

  String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  String _defaultHeatKey(int year, DateTime now) =>
      _dayKey(DateTime(year, now.month, now.day));

  String _monthLabel(AppLocalizations l10n, int month) {
    final index = month.clamp(1, 12) - 1;
    if (l10n.localeName.startsWith('zh')) {
      return '${index + 1}月';
    }
    return _monthsEn[index];
  }

  String _dayLabel(AppLocalizations l10n, DateTime date) {
    if (l10n.localeName.startsWith('zh')) {
      return '${date.month}月${date.day}日';
    }
    return '${_monthsEn[date.month - 1]} ${date.day}';
  }

  String _rankDateLabel(AppLocalizations l10n, DateTime date, DateTime now) {
    final label = _dayLabel(l10n, date);
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return '${l10n.dailyMixToday} · $label';
    }
    return label;
  }

  Widget _heatCard(
    AppLocalizations l10n,
    int year,
    StatsYear data,
    String selectedKey,
  ) {
    final first = DateTime(year);
    final last = DateTime(year + 1, 1, 0);
    final start = first.subtract(Duration(days: first.weekday % 7));
    final cells = <DateTime?>[];
    for (
      var day = start;
      !day.isAfter(last);
      day = day.add(const Duration(days: 1))
    ) {
      cells.add(day);
    }
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final weeks = cells.length ~/ 7;

    // Which month each week column belongs to, so the labels above the grid
    // span exactly the columns of their month.
    final columnMonth = <int>[];
    var previousMonth = first.month;
    for (var week = 0; week < weeks; week++) {
      var month = previousMonth;
      for (var weekday = 0; weekday < 7; weekday++) {
        final day = cells[week * 7 + weekday];
        if (day != null && day.year == year) {
          month = day.month;
          break;
        }
      }
      columnMonth.add(month);
      previousMonth = month;
    }

    final now = DateTime.now();
    final labels = <Widget>[];
    var index = 0;
    while (index < weeks) {
      final month = columnMonth[index];
      var span = 1;
      while (index + span < weeks && columnMonth[index + span] == month) {
        span++;
      }
      final focus = month == now.month;
      labels.add(
        SizedBox(
          width: _heatPitch * span,
          child: Text(
            _monthLabel(l10n, month),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              fontWeight: focus ? FontWeight.w700 : FontWeight.w500,
              color: focus ? _textColor : _ink(.58),
              height: 1,
            ),
          ),
        ),
      );
      index += span;
    }

    // Opening the report in November used to show January, leaving the recent
    // weeks a swipe away. Line the grid up on the month in progress: its first
    // column ends up leftmost, and the days around today stay in view.
    if (year != _heatAnchoredFor) {
      _heatAnchoredFor = year;
      final anchor = columnMonth.indexOf(now.month);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_heatController.hasClients) {
          return;
        }
        final target = anchor <= 0 ? 0.0 : anchor * _heatPitch;
        _heatController.jumpTo(
          target
              .clamp(0.0, _heatController.position.maxScrollExtent)
              .toDouble(),
        );
      });
    }

    return _card(
      padding: const EdgeInsets.fromLTRB(13, 15, 13, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Scrollbar(
            controller: _heatController,
            thickness: 4,
            radius: const Radius.circular(99),
            child: SingleChildScrollView(
              controller: _heatController,
              scrollDirection: Axis.horizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: labels),
                  const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var week = 0; week < weeks; week++)
                        Column(
                          children: [
                            for (var weekday = 0; weekday < 7; weekday++)
                              _heatCell(
                                l10n,
                                cells[week * 7 + weekday],
                                year,
                                data,
                                selectedKey,
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              _heatLegend(l10n),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.heatSwipeHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 10.5, color: _ink(.58)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _heatDetail(l10n, year, data, selectedKey, now),
        ],
      ),
    );
  }

  Widget _heatCell(
    AppLocalizations l10n,
    DateTime? day,
    int year,
    StatsYear data,
    String selectedKey,
  ) {
    if (day == null || day.year != year) {
      return const SizedBox(width: _heatPitch, height: _heatPitch);
    }
    final key = _dayKey(day);
    final plays = data.days[key]?.plays ?? 0;
    final selected = key == selectedKey;
    return SizedBox(
      width: _heatPitch,
      height: _heatPitch,
      child: Center(
        child: Semantics(
          button: true,
          selected: selected,
          label: '${_dayLabel(l10n, day)} · $plays ${l10n.timesUnit}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (selected) {
                return;
              }
              tryVibrateLight();
              setState(() => _selectedHeatKey = key);
            },
            child: Container(
              width: selected ? 14 : _cell,
              height: selected ? 14 : _cell,
              decoration: BoxDecoration(
                color: _cellColor(plays),
                borderRadius: BorderRadius.circular(selected ? 3 : 2.5),
                border: selected
                    ? Border.all(color: _highlightColor, width: 1.4)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heatLegend(AppLocalizations l10n) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.heatLess, style: TextStyle(fontSize: 10, color: _ink(.55))),
        const SizedBox(width: 5),
        for (final plays in _heatLevels) ...[
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: _cellColor(plays),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 3),
        ],
        Text(l10n.heatMore, style: TextStyle(fontSize: 10, color: _ink(.55))),
      ],
    );
  }

  Widget _heatDetail(
    AppLocalizations l10n,
    int year,
    StatsYear data,
    String selectedKey,
    DateTime now,
  ) {
    final day = data.days[selectedKey];
    final date = DateTime.tryParse(selectedKey);
    if (date == null) {
      return const SizedBox.shrink();
    }
    final plays = day?.plays ?? 0;
    final millis = day?.millis ?? 0;
    final songs = day?.songs.length ?? 0;
    final favorite = day == null
        ? null
        : stats.topSongsOfDay(year.toString(), day, 1).firstOrNull;
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;

    Widget metric(String value, String label, {int flex = 2}) {
      return Expanded(
        flex: flex,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _textColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 9.5, color: _ink(.55)),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: _surface2,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isToday ? l10n.dailyMixToday : _dayLabel(l10n, date),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selectedKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        color: _ink(.58),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              metric(_formatCount(l10n, plays), l10n.playCountLabel),
              const SizedBox(width: 8),
              metric(_durationLabel(l10n, millis), l10n.duration, flex: 3),
              const SizedBox(width: 8),
              metric(_formatCount(l10n, songs), l10n.songUnit),
            ],
          ),
        ),
        if (favorite != null) ...[
          const SizedBox(height: 9),
          Row(
            children: [
              Icon(Icons.music_note_rounded, size: 14, color: _ink(.58)),
              const SizedBox(width: 5),
              Text(
                '${l10n.heatDayFavorite} · ',
                style: TextStyle(fontSize: 11, color: _ink(.58)),
              ),
              Expanded(
                child: Text(
                  favorite.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _ink(.8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  // ---- daily ranking ---------------------------------------------------------

  List<_DayRank> _dayRanks(StatsYear data, String dayKey, int limit) {
    final day = data.days[dayKey];
    if (day == null || day.songs.isEmpty) {
      return const [];
    }
    final entries = day.songs.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final result = <_DayRank>[];
    for (final entry in entries) {
      if (result.length >= limit) {
        break;
      }
      final song = data.songs[entry.key];
      if (song != null) {
        result.add(_DayRank(song, entry.value));
      }
    }
    return result;
  }

  Widget _dayRankingCard(AppLocalizations l10n, StatsYear data, String dayKey) {
    final day = data.days[dayKey];
    final ranks = _dayRanks(data, dayKey, 8);
    final totalPlays = day?.plays ?? 0;
    final totalMillis = day?.millis ?? 0;
    final averageMillis = totalPlays > 0 ? totalMillis ~/ totalPlays : 0;
    final visible = _todayExpanded ? ranks : ranks.take(4).toList();

    return _card(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatCount(l10n, totalPlays),
                style: TextStyle(
                  fontSize: 42,
                  height: .95,
                  letterSpacing: -1.8,
                  fontWeight: FontWeight.w800,
                  color: _textColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 3, bottom: 4),
                child: Text(
                  l10n.timesUnit,
                  style: TextStyle(fontSize: 11, color: _ink(.58)),
                ),
              ),
              if (totalPlays > 0) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${_durationLabel(l10n, totalMillis)} · '
                      '${l10n.annualAverageListen} '
                      '${_durationLabel(l10n, averageMillis)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: _ink(.58),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          Container(
            height: 1,
            margin: const EdgeInsets.only(top: 12),
            color: _line,
          ),
          if (ranks.isEmpty)
            _empty(l10n)
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              _dayRow(l10n, data, visible[i], i),
              if (i < visible.length - 1) Container(height: 1, color: _line),
            ],
            if (ranks.length > 4)
              _moreButton(
                label: _todayExpanded
                    ? l10n.dailyRankingLess
                    : l10n.dailyRankingMore(ranks.length),
                expanded: _todayExpanded,
                onTap: () {
                  tryVibrateLight();
                  setState(() => _todayExpanded = !_todayExpanded);
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _dayRow(
    AppLocalizations l10n,
    StatsYear data,
    _DayRank rank,
    int index,
  ) {
    final song = rank.song;
    final number = (index + 1).toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              number,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: _ink(.48),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 10),
          _StatCover(picture: _songPicture(song), size: 40, borderRadius: 10),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _ink(.92),
                  ),
                ),
                if (song.artist.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: _ink(.58)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _formatCount(l10n, rank.plays),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                TextSpan(
                  text: ' ${l10n.timesUnit}',
                  style: TextStyle(fontSize: 9.5, color: _ink(.52)),
                ),
              ],
            ),
            maxLines: 1,
          ),
        ],
      ),
    );
  }

  // ---- yearly totals ---------------------------------------------------------

  Widget _statsCard(AppLocalizations l10n, StatsYear data) {
    final days = data.days.values.where((day) => day.plays > 0).length;
    final duration = _durationParts(l10n, data.millis);

    return _card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _metricLabel(l10n.listeningTime),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      duration.value,
                      style: _numberStyle(43, letterSpacing: -2.2),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 5),
                      child: Text(
                        duration.unit,
                        style: TextStyle(fontSize: 11, color: _ink(.58)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          _horizontalRule(),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _statCell(
                    l10n.playTimes,
                    _formatCount(l10n, data.plays),
                  ),
                ),
                _verticalRule(),
                Expanded(
                  child: _statCell(
                    l10n.listeningDays,
                    _formatCount(l10n, days),
                  ),
                ),
              ],
            ),
          ),
          _horizontalRule(),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _statCell(
                    l10n.songsTotal,
                    _formatCount(l10n, data.songs.length),
                  ),
                ),
                _verticalRule(),
                Expanded(
                  child: _statCell(
                    l10n.albumsTotal,
                    _formatCount(l10n, data.albums.length),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCell(String label, String value) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metricLabel(label),
          const SizedBox(height: 7),
          Text(value, style: _numberStyle(27, letterSpacing: -1.1)),
        ],
      ),
    );
  }

  Widget _metricLabel(String label) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, color: _ink(.6)),
    );
  }

  Widget _horizontalRule() => Container(height: 1, color: _line);

  Widget _verticalRule() => Container(width: 1, color: _line);

  // ---- popular charts --------------------------------------------------------

  Widget _rankTabs(AppLocalizations l10n) {
    final tabs = <(_RankTab, String)>[
      (_RankTab.songs, l10n.rankTabSongs),
      (_RankTab.artists, l10n.rankTabArtists),
      (_RankTab.albums, l10n.rankTabAlbums),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: _textColor.withAlpha(24),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            for (final tab in tabs)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (tab.$1 == _rankTab) {
                      return;
                    }
                    tryVibrateLight();
                    setState(() {
                      _rankTab = tab.$1;
                      _rankExpanded = false;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: tab.$1 == _rankTab
                          ? _highlightColor.withAlpha(42)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      tab.$2,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: tab.$1 == _rankTab
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: tab.$1 == _rankTab ? _textColor : _ink(.55),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<_RankEntry> _rankEntries(
    AppLocalizations l10n,
    String year,
    StatsYear data,
  ) {
    final total = data.plays;
    double shareOf(int count) => total <= 0 ? 0 : count / total;

    if (_rankTab == _RankTab.songs) {
      return [
        for (final song in stats.topSongs(year, 20))
          _RankEntry(
            title: song.title,
            subtitle: [
              if (song.artist.isNotEmpty) song.artist,
              if (song.album.isNotEmpty) song.album,
            ].join(' · '),
            count: song.plays,
            share: shareOf(song.plays),
            picture: _songPicture(song),
          ),
      ];
    }

    if (_rankTab == _RankTab.artists) {
      final songsByArtist = <String, int>{};
      for (final song in data.songs.values) {
        final artist = song.artist.toLowerCase().trim();
        if (artist.isEmpty) {
          continue;
        }
        songsByArtist[artist] = (songsByArtist[artist] ?? 0) + 1;
      }
      return [
        for (final artist in stats.topOf(data.artists, 20))
          _RankEntry(
            title: artist.key,
            subtitle: l10n.songCount(
              songsByArtist[artist.key.toLowerCase().trim()] ?? 0,
            ),
            count: artist.value,
            share: shareOf(artist.value),
            picture: _artistPicture(artist.key, data),
          ),
      ];
    }

    final artistByAlbum = <String, String>{};
    for (final song in data.songs.values) {
      final album = song.album.toLowerCase().trim();
      if (album.isNotEmpty && song.artist.isNotEmpty) {
        artistByAlbum.putIfAbsent(album, () => song.artist);
      }
    }
    return [
      for (final album in stats.topOf(data.albums, 20))
        _RankEntry(
          title: album.key,
          subtitle: artistByAlbum[album.key.toLowerCase().trim()] ?? '',
          count: album.value,
          share: shareOf(album.value),
          picture: _albumPicture(album.key, data),
        ),
    ];
  }

  Widget _rankCard(AppLocalizations l10n, String year, StatsYear data) {
    final entries = _rankEntries(l10n, year, data);
    final visible = _rankExpanded ? entries : entries.take(6).toList();
    return _card(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      child: Column(
        children: [
          if (entries.isEmpty)
            _empty(l10n)
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              _rankRow(l10n, visible[i], i),
              if (i < visible.length - 1) Container(height: 1, color: _line),
            ],
            if (entries.length > 6)
              _moreButton(
                label: _rankExpanded
                    ? l10n.chartCollapse
                    : l10n.chartExpand(entries.length),
                expanded: _rankExpanded,
                onTap: () {
                  tryVibrateLight();
                  setState(() => _rankExpanded = !_rankExpanded);
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _rankRow(AppLocalizations l10n, _RankEntry entry, int index) {
    final first = index == 0;
    final number = (index + 1).toString().padLeft(2, '0');
    final share = entry.share > 0
        ? '${(entry.share * 100).toStringAsFixed(1)}%'
        : '';
    final subline = [
      if (entry.subtitle.isNotEmpty) entry.subtitle,
      if (share.isNotEmpty) share,
    ].join(' · ');

    return Padding(
      padding: EdgeInsets.fromLTRB(8, first ? 6 : 9, 8, first ? 6 : 9),
      child: Row(
        children: [
          SizedBox(
            width: first ? 32 : 24,
            child: Text(
              number,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: first ? 19 : 11,
                height: 1,
                fontWeight: first ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: first ? -.6 : 0,
                color: first ? _textColor : _ink(.5),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _StatCover(
            picture: entry.picture,
            size: first ? 56 : 44,
            borderRadius: first ? 14 : 11,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: first ? 15 : 12.5,
                    fontWeight: first ? FontWeight.w700 : FontWeight.w600,
                    color: _textColor,
                  ),
                ),
                if (subline.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: _ink(.58)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _formatCount(l10n, entry.count),
                  style: TextStyle(
                    fontSize: first ? 17 : 14,
                    fontWeight: FontWeight.w700,
                    color: _textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                TextSpan(
                  text: ' ${l10n.timesUnit}',
                  style: TextStyle(fontSize: 9.5, color: _ink(.52)),
                ),
              ],
            ),
            maxLines: 1,
          ),
        ],
      ),
    );
  }

  // ---- more records ----------------------------------------------------------

  Widget _moreRecordsCard(AppLocalizations l10n) {
    return _card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _linkRow(
            icon: Icons.history_rounded,
            title: l10n.sessionDiary,
            subtitle: l10n.sessionDiaryHint,
            onTap: () {
              tryVibrateLight();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SessionDiaryPage(),
                ),
              );
            },
          ),
          if (isLocalLibrary) ...[
            _horizontalRule(),
            _linkRow(
              icon: Icons.timeline_rounded,
              title: l10n.albumTimeline,
              subtitle: l10n.albumTimelineHint,
              onTap: () {
                tryVibrateLight();
                Navigator.of(context).push(
                  settingsPageRoute<void>(() => const AlbumTimelinePage()),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _linkRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _surface2,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: _ink(.8)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: _ink(.58)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 18, color: _ink(.48)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moreButton({
    required String label,
    required bool expanded,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: SizedBox(
        width: double.infinity,
        child: Material(
          color: _surface2,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: _ink(.78)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: _ink(.58),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---- pictures --------------------------------------------------------------

  static String _songKey(String title, String artist) =>
      '${title.toLowerCase().trim()}|${artist.toLowerCase().trim()}';

  MyPicture? _songPicture(StatsSong? song) {
    if (song == null) {
      return null;
    }
    return _pictures[_songKey(song.title, song.artist)] ?? _cachedPicture(song);
  }

  /// A song played from another source is not in the active library, but its
  /// cover may still be in that source's picture cache. The stats entry keeps
  /// the cover id and source for exactly this case.
  MyPicture? _cachedPicture(StatsSong song) {
    final id = song.coverId;
    final source = SourceType.values.asNameMap()[song.source ?? ''];
    if (id == null || id.isEmpty || source == null) {
      return null;
    }
    final path = '${getPicturesPath(source)}/${md5.convert(utf8.encode(id))}';
    if (!File(path).existsSync()) {
      return null;
    }
    return MyPicture(id, explicitPath: path);
  }

  MyPicture? _albumPicture(String album, StatsYear data) {
    final wanted = album.toLowerCase().trim();
    if (wanted.isEmpty) {
      return null;
    }
    for (final song in library.songList) {
      if ((song.album ?? '').toLowerCase().trim() == wanted) {
        return song.picture;
      }
    }
    for (final song in data.songs.values) {
      if (song.album.toLowerCase().trim() == wanted) {
        final picture = _cachedPicture(song);
        if (picture != null) {
          return picture;
        }
      }
    }
    return null;
  }

  MyPicture? _artistPicture(String artist, StatsYear data) {
    final wanted = artist.toLowerCase().trim();
    if (wanted.isEmpty) {
      return null;
    }
    final libraryPicture = _artistPictures[wanted];
    if (libraryPicture != null) {
      return libraryPicture;
    }
    for (final song in data.songs.values) {
      if (song.artist.toLowerCase().trim() == wanted) {
        final picture = _cachedPicture(song);
        if (picture != null) {
          return picture;
        }
      }
    }
    return null;
  }

  // ---- text helpers ----------------------------------------------------------

  String _formatCount(AppLocalizations l10n, int value) {
    if (_countFormat == null || _countLocale != l10n.localeName) {
      _countLocale = l10n.localeName;
      _countFormat = NumberFormat.decimalPattern(l10n.localeName);
    }
    return _countFormat!.format(value);
  }

  String _durationLabel(AppLocalizations l10n, int millis) {
    final hours = millis ~/ 3600000;
    final minutes = (millis % 3600000) ~/ 60000;
    final seconds = (millis % 60000) ~/ 1000;
    if (hours > 0) {
      return minutes > 0
          ? l10n.annualHourMinute(hours, minutes)
          : l10n.annualHourOnly(hours);
    }
    if (minutes > 0) {
      return l10n.annualMinuteSecond(minutes, seconds);
    }
    return l10n.annualSecondOnly(seconds);
  }

  ({String value, String unit}) _durationParts(
    AppLocalizations l10n,
    int millis,
  ) {
    final hours = millis / 3600000;
    if (hours >= 1) {
      return (value: hours.toStringAsFixed(1), unit: l10n.hoursUnit);
    }
    return (value: (millis / 60000).round().toString(), unit: l10n.minutesUnit);
  }

  TextStyle _numberStyle(double size, {double letterSpacing = -1}) {
    return TextStyle(
      fontSize: size,
      height: 1,
      fontWeight: FontWeight.w800,
      letterSpacing: letterSpacing,
      color: _textColor,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}

class _StatCover extends StatelessWidget {
  final MyPicture? picture;
  final double size;
  final double borderRadius;

  const _StatCover({
    required this.picture,
    required this.size,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    if (picture != null) {
      return CoverArtWidget(
        picture: picture,
        size: size,
        borderRadius: borderRadius,
      );
    }
    // Old stats may have no cover id yet. Keep the row rhythm with a toned
    // placeholder instead of a transparent slot, and let the icon follow the
    // active theme rather than painting the bundled white note on a light page.
    final textColor = colorManager.getSpecificTextColor();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: textColor.withAlpha(26),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: textColor.withAlpha(22)),
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: size * .42,
        color: textColor.withAlpha(120),
      ),
    );
  }
}

class _RankEntry {
  final String title;
  final String subtitle;
  final int count;
  final double share;
  final MyPicture? picture;

  const _RankEntry({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.share,
    required this.picture,
  });
}

class _DayRank {
  final StatsSong song;
  final int plays;

  const _DayRank(this.song, this.plays);
}
