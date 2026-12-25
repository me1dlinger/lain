import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/annual_report_stats.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';

/// A single scrolling review of one year of listening: the totals, the songs
/// and artists that defined it, monthly rhythm, listening habits, notable days,
/// new discoveries and a comparison with the year before.
///
/// The page is built from the same theme tokens as the report page: flat
/// surfaces derived from the active text colour, a filled hero using the
/// highlight colour, and no cover-derived gradients. Two years therefore keep
/// their data identities without inventing a separate visual language.
class AnnualReportPage extends StatefulWidget {
  final String year;

  const AnnualReportPage({super.key, required this.year});

  @override
  State<AnnualReportPage> createState() => _AnnualReportPageState();
}

class _AnnualReportPageState extends State<AnnualReportPage> {
  /// song key -> cover of the active library song with that title/artist.
  final Map<String, MyPicture> _pictures = {};

  /// lowercased artist -> a cover of one of their library songs.
  final Map<String, MyPicture> _artistPictures = {};

  late final StatsYear _data;
  late final List<int> _months;
  late final List<StatsSong> _topSongs;
  late final List<MapEntry<String, int>> _topArtists;
  late final MapEntry<String, int>? _topAlbum;
  late final int _streak;
  late final int _bestMonth;

  late AnnualReportStats _annual;

  int? _selectedMonth;
  int? _selectedHour;

  bool get _hasData => _annual.totalPlays > 0;

  @override
  void initState() {
    super.initState();
    for (final song in library.songList) {
      final key = _songKey(song.title ?? '', song.artist ?? '');
      _pictures.putIfAbsent(key, () => song.picture);
      final artist = (song.artist ?? '').toLowerCase().trim();
      if (artist.isNotEmpty) {
        _artistPictures.putIfAbsent(artist, () => song.picture);
      }
    }

    _data = stats.year(widget.year);
    _months = _monthlyPlays(_data);
    _topSongs = stats.topSongs(widget.year, 5);
    _topArtists = stats.topOf(_data.artists, 5);
    _topAlbum = stats.topOf(_data.albums, 1).firstOrNull;
    _streak = _longestStreak(_data);
    _annual = AnnualReportStats.build(year: widget.year, years: stats.years);
    _bestMonth = _hasData ? _peakMonth(_months) : 0;
    _selectedMonth = _bestMonth > 0 ? _bestMonth : null;

    if (_hasData) {
      unawaited(_loadJournal());
    }
  }

  /// The stats file has no clock time; the journal does, but keeps only the
  /// latest sessions. Loading it after the first frame keeps opening the page
  /// immediate, and the habit section then swaps in a real sample.
  Future<void> _loadJournal() async {
    try {
      await playbackJournal.ensureLoaded();
    } catch (_) {
      return;
    }
    if (!mounted) {
      return;
    }
    final events = <JournalEvent>[
      for (final session in playbackJournal.sessions) ...session.events,
    ];
    final annual = AnnualReportStats.build(
      year: widget.year,
      years: stats.years,
      journalEvents: events,
    );
    if (!mounted) {
      return;
    }
    setState(() => _annual = annual);
  }

  // ---- theme ---------------------------------------------------------------

  Color get _textColor => colorManager.getSpecificTextColor();
  Color get _highlightColor => colorManager.getSpecificHighlightTextColor();
  Color get _primaryInk => _highlightColor.computeLuminance() > .4
      ? const Color(0xFF141414)
      : Colors.white;

  Color _ink(double alpha) => _textColor.withAlpha((alpha * 255).round());

  Color get _surface => _textColor.withAlpha(20);
  Color get _surface2 => _textColor.withAlpha(36);
  Color get _line => _textColor.withAlpha(24);

  BoxDecoration get _cardDecoration => BoxDecoration(
    color: _surface,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: _line),
  );

  // ---- shell ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        layersManager.backgroundChangeNotifier,
        mainPageThemeNotifier,
        panelColor.valueNotifier,
        pageBackgroundColor.valueNotifier,
        textColor.valueNotifier,
        highlightTextColor.valueNotifier,
      ]),
      builder: (context, _) {
        return settingsPageSurface(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Column(
                children: [
                  _header(context, l10n),
                  Expanded(
                    child: _hasData
                        ? _content(context, l10n)
                        : _emptyPage(l10n),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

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
              '${widget.year} ${l10n.annualReport}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: _textColor,
              ),
            ),
          ),
          const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _emptyPage(AppLocalizations l10n) {
    return ListView(
      padding: EdgeInsets.only(bottom: contentBottomInset(context, base: 34)),
      children: [
        const SizedBox(height: 24),
        _card(
          padding: const EdgeInsets.fromLTRB(22, 42, 22, 42),
          child: Column(
            children: [
              Icon(Icons.insights_rounded, size: 36, color: _ink(.45)),
              const SizedBox(height: 12),
              Text(
                l10n.annualNoData,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: _ink(.6)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: padding,
      decoration: _cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: child,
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

  Widget _content(BuildContext context, AppLocalizations l10n) {
    final topSong = _annual.topSong ?? _topSongs.firstOrNull;
    final topArtist = _topArtists.firstOrNull;
    final topAlbum = _topAlbum;
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
        child: _heroCard(l10n),
      ),
    ];

    var sectionNumber = 0;
    String nextIndex() {
      sectionNumber += 1;
      return sectionNumber.toString().padLeft(2, '0');
    }

    if (topSong != null) {
      children.add(_sectionHeader(l10n.annualTopSong, nextIndex()));
      children.add(_topSongCard(l10n, topSong));
      if (topArtist != null || topAlbum != null) {
        children.add(_topPair(l10n, topArtist, topAlbum));
      }
    }

    if (_months.any((value) => value > 0)) {
      final best = _bestMonth > 0 ? _bestMonth : _peakMonth(_months);
      children.add(
        _sectionHeader(
          l10n.annualMonthly,
          nextIndex(),
          note:
              '${_monthLabel(l10n, best)} · '
              '${_format(_months[best - 1])} ${l10n.timesUnit}',
        ),
      );
      children.add(_monthCard(l10n));
    }

    if (_annual.hasHourly && _annual.persona != null) {
      children.add(_sectionHeader(l10n.annualHabits, nextIndex()));
      children.add(_habitsCard(l10n));
    }

    final marks = _marks(l10n);
    if (marks.isNotEmpty) {
      children.add(_sectionHeader(l10n.annualMarks, nextIndex()));
      children.add(_marksCard(marks));
    }

    if (_annual.hasEarlierYears) {
      children.add(_sectionHeader(l10n.annualYearlyDiscovery, nextIndex()));
      children.add(_discoveryCard(l10n));
    }

    final comparison = _annual.comparison;
    if (comparison != null) {
      children.add(
        _sectionHeader(
          l10n.annualComparisonWithYear('${comparison.previousYear}'),
          nextIndex(),
        ),
      );
      children.add(_comparisonCard(l10n, comparison));
    }

    return ListView(
      key: const PageStorageKey('annual-report-list'),
      padding: EdgeInsets.only(bottom: contentBottomInset(context, base: 34)),
      children: children,
    );
  }

  // ---- hero ----------------------------------------------------------------

  TextStyle get _heroNumberStyle => TextStyle(
    fontSize: 60,
    height: .9,
    fontWeight: FontWeight.w800,
    letterSpacing: -3,
    color: _primaryInk,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  TextStyle get _heroUnitStyle => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    color: _primaryInk.withAlpha(165),
  );

  Widget _heroCard(AppLocalizations l10n) {
    final annual = _annual;
    final totalMinutes = (annual.totalMillis / 60000).round();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    final days = (annual.totalMillis / 86400000).toStringAsFixed(1);
    final topArtist = _topArtists.firstOrNull?.key;
    final tagWidgets = <Widget>[
      if (annual.persona != null)
        _heroTag(_personaLabel(l10n, annual.persona!)),
      if (_streak > 0) _heroTag(l10n.annualStreak(_streak)),
      if (topArtist != null && topArtist.isNotEmpty)
        _heroTag('${l10n.annualTopArtist} $topArtist'),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        color: _highlightColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.year} · ${l10n.annualReport}',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              color: _primaryInk.withAlpha(150),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            l10n.annualHeroTitle,
            style: TextStyle(
              fontSize: 25,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -.7,
              color: _primaryInk,
            ),
          ),
          const SizedBox(height: 24),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: _format(hours), style: _heroNumberStyle),
                  TextSpan(text: ' ${l10n.hoursUnit}  ', style: _heroUnitStyle),
                  TextSpan(
                    text: minutes.toString().padLeft(2, '0'),
                    style: _heroNumberStyle,
                  ),
                  TextSpan(text: ' ${l10n.minutesUnit}', style: _heroUnitStyle),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.annualEquivalentDays(days),
            style: TextStyle(fontSize: 11.5, color: _primaryInk.withAlpha(160)),
          ),
          Container(
            margin: const EdgeInsets.only(top: 18),
            padding: const EdgeInsets.only(top: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: _primaryInk.withAlpha(48))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _heroStat(_format(annual.totalPlays), l10n.playTimes),
                ),
                _heroDivider(),
                const SizedBox(width: 14),
                Expanded(
                  child: _heroStat(
                    _format(annual.activeDays),
                    l10n.annualDaysMusic,
                  ),
                ),
                _heroDivider(),
                const SizedBox(width: 14),
                Expanded(
                  child: _heroStat(
                    _format(annual.distinctSongs),
                    l10n.songsTotal,
                  ),
                ),
              ],
            ),
          ),
          if (tagWidgets.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Wrap(spacing: 6, runSpacing: 6, children: tagWidgets),
            ),
        ],
      ),
    );
  }

  Widget _heroStat(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: _primaryInk,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: _primaryInk.withAlpha(160)),
        ),
      ],
    );
  }

  Widget _heroDivider() => SizedBox(
    width: 1,
    height: 32,
    child: ColoredBox(color: _primaryInk.withAlpha(40)),
  );

  Widget _heroTag(String text) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: _primaryInk.withAlpha(24),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            color: _primaryInk,
          ),
        ),
      ),
    );
  }

  // ---- top song, artist and album -------------------------------------------

  Widget _topSongCard(AppLocalizations l10n, StatsSong song) {
    final share = _annual.totalPlays > 0
        ? song.plays / _annual.totalPlays
        : 0.0;
    return _card(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          _ReportCover(picture: _songPicture(song), size: 96, borderRadius: 16),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    letterSpacing: -.3,
                    color: _textColor,
                  ),
                ),
                if (song.artist.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: _ink(.62)),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  '${_format(song.plays)} ${l10n.timesUnit} · '
                  '${_percent(share)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _ink(.8),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topPair(
    AppLocalizations l10n,
    MapEntry<String, int>? topArtist,
    MapEntry<String, int>? topAlbum,
  ) {
    final cards = <Widget>[
      if (topArtist != null)
        _miniTop(
          label: l10n.annualTopArtist,
          name: topArtist.key,
          meta: '${_format(topArtist.value)} ${l10n.timesUnit}',
          picture: _artistPicture(topArtist.key),
        ),
      if (topAlbum != null)
        _miniTop(
          label: l10n.annualTopAlbum,
          name: topAlbum.key,
          meta: '${_format(topAlbum.value)} ${l10n.timesUnit}',
          picture: _albumPicture(topAlbum.key),
        ),
    ];
    if (cards.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: cards[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniTop({
    required String label,
    required String name,
    required String meta,
    required MyPicture? picture,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: _ink(.58)),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              _ReportCover(picture: picture, size: 42, borderRadius: 10),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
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
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10, color: _ink(.58)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- monthly rhythm -------------------------------------------------------

  Widget _monthCard(AppLocalizations l10n) {
    final maxValue = _months.reduce(math.max);
    final axisMax = _axisTop(maxValue);
    final selected = (_selectedMonth ?? _bestMonth).clamp(1, 12);
    final selectedPlays = _months[selected - 1];

    return _card(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 32,
                height: 160,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final tick in [
                      axisMax,
                      axisMax * 2 ~/ 3,
                      axisMax ~/ 3,
                      0,
                    ])
                      Text(
                        _format(tick),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 8.5,
                          color: _ink(.46),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: 160,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              for (var line = 0; line < 4; line++)
                                Container(height: 1, color: _line),
                            ],
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < 12; i++)
                                _monthBar(
                                  l10n,
                                  i,
                                  _months[i],
                                  axisMax,
                                  i + 1 == selected,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (var i = 0; i < 12; i++)
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _monthLabel(l10n, i + 1),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: i + 1 == selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i + 1 == selected
                                      ? _textColor
                                      : _ink(.58),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _monthLabel(l10n, selected),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _textColor,
                  ),
                ),
                TextSpan(
                  text: ' · ${_format(selectedPlays)} ${l10n.timesUnit}',
                  style: TextStyle(color: _ink(.58)),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _monthBar(
    AppLocalizations l10n,
    int index,
    int plays,
    int axisMax,
    bool selected,
  ) {
    final height = plays <= 0
        ? 2.0
        : (plays / axisMax * 152).clamp(2.0, 152.0).toDouble();
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label:
            '${_monthLabel(l10n, index + 1)} · '
            '${_format(plays)} ${l10n.timesUnit}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            tryVibrateLight();
            setState(() => _selectedMonth = index + 1);
          },
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: double.infinity,
                height: height,
                decoration: BoxDecoration(
                  color: selected
                      ? _highlightColor
                      : _highlightColor.withAlpha(70),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(4),
                    bottom: Radius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  int _axisTop(int value) {
    if (value <= 0) {
      return 3;
    }
    return ((value + 2) ~/ 3) * 3;
  }

  // ---- listening habits -----------------------------------------------------

  String _personaLabel(AppLocalizations l10n, ListeningPersona persona) {
    switch (persona) {
      case ListeningPersona.nightOwl:
        return l10n.annualPersonaNightOwl;
      case ListeningPersona.earlyBird:
        return l10n.annualPersonaEarlyBird;
      case ListeningPersona.daytime:
        return l10n.annualPersonaDaytime;
      case ListeningPersona.evening:
        return l10n.annualPersonaEvening;
    }
  }

  Widget _habitsCard(AppLocalizations l10n) {
    final annual = _annual;
    final selected = _selectedHour ?? annual.peakHourStart;
    final value = annual.hourlyPlays[selected];
    final metrics = <_MetricCell>[
      _MetricCell(
        value: _percent(annual.peakWindowShare),
        label: l10n.annualPeakWindowShare,
      ),
      _MetricCell(
        value: _percent(annual.nightShare),
        label: l10n.annualNightShare,
      ),
      _MetricCell(
        value: _durationLabel(l10n, annual.averagePlayMillis),
        label: l10n.annualAverageListen,
      ),
      _MetricCell(
        value: annual.playsPerSong.toStringAsFixed(1),
        label: l10n.annualPerSong,
      ),
    ];

    return _card(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _personaLabel(l10n, annual.persona!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: _textColor,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _clockRange(annual.peakHourStart),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.annualPeakHours,
                    style: TextStyle(fontSize: 10, color: _ink(.58)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 248,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: _HourlyPolarChart(
                    hourly: annual.hourlyPlays,
                    peakHourStart: annual.peakHourStart,
                    selectedHour: selected,
                    barColor: _highlightColor,
                    mutedBarColor: _highlightColor.withAlpha(78),
                    trackColor: _textColor.withAlpha(22),
                    labelColor: _ink(.46),
                    onSelect: (hour) {
                      tryVibrateLight();
                      setState(() => _selectedHour = hour);
                    },
                  ),
                ),
                IgnorePointer(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _format(value),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 22,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.7,
                          color: _textColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${selected.toString().padLeft(2, '0')}:00–'
                        '${(selected + 1) % 24 < 10 ? '0' : ''}'
                        '${(selected + 1) % 24}:00',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: _ink(.58),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.annualHourlyNote(annual.hourlySample),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: _ink(.58)),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                l10n.annualHourlyHint,
                maxLines: 1,
                style: TextStyle(fontSize: 10, color: _ink(.58)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(height: 1, color: _line),
          _metricsGrid(metrics),
        ],
      ),
    );
  }

  // ---- marks -----------------------------------------------------------------

  List<_MetricCell> _marks(AppLocalizations l10n) {
    final annual = _annual;
    final marks = <_MetricCell>[];
    final longest = annual.longestDay;
    if (longest != null) {
      marks.add(
        _MetricCell(
          label: l10n.annualLongestDay,
          value: _dayLabel(l10n, longest.date),
          note:
              '${_durationLabel(l10n, longest.millis)} · '
              '${_format(longest.plays)} ${l10n.timesUnit}',
        ),
      );
    }
    final focused = annual.focusedDay;
    if (focused != null) {
      marks.add(
        _MetricCell(
          label: l10n.annualFocusedDay,
          value: _dayLabel(l10n, focused.date),
          note:
              '${l10n.songCount(focused.distinctSongs)} · '
              '${_format(focused.plays)} ${l10n.timesUnit}',
        ),
      );
    }
    final loopSong = annual.loopSong;
    if (loopSong != null) {
      marks.add(
        _MetricCell(
          label: l10n.annualMostRepeated,
          value: loopSong.title,
          note:
              '${_dayLabel(l10n, loopSong.date)} · '
              '${_format(loopSong.plays)} ${l10n.timesUnit}',
        ),
      );
    }
    final loopAlbum = annual.loopAlbum;
    if (loopAlbum != null) {
      marks.add(
        _MetricCell(
          label: l10n.annualAlbumLoop,
          value: loopAlbum.album,
          note:
              '${_dayLabel(l10n, loopAlbum.date)} · '
              '${_format(loopAlbum.plays)} ${l10n.timesUnit}',
        ),
      );
    }
    return marks;
  }

  Widget _marksCard(List<_MetricCell> marks) {
    final rows = <Widget>[];
    for (var i = 0; i < marks.length; i += 2) {
      if (rows.isNotEmpty) {
        rows.add(Container(height: 1, color: _line));
      }
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _markTile(marks[i])),
              if (i + 1 < marks.length) ...[
                Container(width: 1, color: _line),
                Expanded(child: _markTile(marks[i + 1])),
              ],
            ],
          ),
        ),
      );
    }
    return _card(
      padding: EdgeInsets.zero,
      child: Column(children: rows),
    );
  }

  Widget _markTile(_MetricCell mark) {
    return Container(
      constraints: const BoxConstraints(minHeight: 94),
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mark.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: _ink(.58)),
          ),
          const SizedBox(height: 7),
          Text(
            mark.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _textColor,
            ),
          ),
          if (mark.note != null) ...[
            const SizedBox(height: 4),
            Text(
              mark.note!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, height: 1.45, color: _ink(.58)),
            ),
          ],
        ],
      ),
    );
  }

  // ---- discoveries -----------------------------------------------------------

  Widget _discoveryCard(AppLocalizations l10n) {
    final annual = _annual;
    final rows = <Widget>[
      if (annual.topNewArtist != null)
        _discoveryRow(
          leading: _ReportCover(
            picture: _artistPicture(annual.topNewArtist!.key),
            size: 44,
            borderRadius: 11,
          ),
          label: l10n.annualTopNewArtist,
          title: annual.topNewArtist!.key,
          meta: '${_format(annual.topNewArtist!.value)} ${l10n.timesUnit}',
        ),
      if (annual.sameDayPair != null)
        _discoveryRow(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _surface2,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.group_rounded, size: 19, color: _ink(.8)),
          ),
          label: l10n.annualSameDayPair,
          title: l10n.annualPairValue(
            annual.sameDayPair!.first,
            annual.sameDayPair!.second,
          ),
          meta: l10n.annualPairDays(annual.sameDayPair!.days),
        ),
    ];

    return Column(
      children: [
        _card(
          padding: EdgeInsets.zero,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _discoveryCell(
                    label: l10n.annualNewArtists,
                    count: annual.newArtistCount,
                    share: annual.newArtistShare,
                    shareLabel: l10n.annualNewArtistShare,
                  ),
                ),
                Container(width: 1, color: _line),
                Expanded(
                  child: _discoveryCell(
                    label: l10n.annualNewSongs,
                    count: annual.newSongCount,
                    share: annual.newSongShare,
                    shareLabel: l10n.annualNewSongShare,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _card(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) Container(height: 1, color: _line),
                    rows[i],
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _discoveryCell({
    required String label,
    required int count,
    required double share,
    required String shareLabel,
  }) {
    final value = share.clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, color: _ink(.58)),
          ),
          const SizedBox(height: 5),
          Text(
            _format(count),
            maxLines: 1,
            style: TextStyle(
              fontSize: 31,
              height: 1.1,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
              color: _textColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 6,
              backgroundColor: _textColor.withAlpha(20),
              valueColor: AlwaysStoppedAnimation<Color>(_highlightColor),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${_percent(share)} · $shareLabel',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: _ink(.72),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _discoveryRow({
    required Widget leading,
    required String label,
    required String title,
    String? meta,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: _ink(.58)),
                ),
                const SizedBox(height: 3),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _textColor,
                  ),
                ),
                if (meta != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: _ink(.58)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- comparison ------------------------------------------------------------

  Widget _comparisonCard(AppLocalizations l10n, AnnualComparison comparison) {
    final annual = _annual;
    final rows = <Widget>[
      _compareRow(
        l10n.playTimes,
        _format(comparison.previousPlays),
        _format(annual.totalPlays),
        _change(annual.totalPlays, comparison.previousPlays),
      ),
      _compareRow(
        l10n.listeningTime,
        '${_hoursValue(comparison.previousMillis)} ${l10n.hoursUnit}',
        '${_hoursValue(annual.totalMillis)} ${l10n.hoursUnit}',
        _change(annual.totalMillis, comparison.previousMillis),
      ),
      _compareRow(
        l10n.annualDaysMusic,
        _format(comparison.previousActiveDays),
        _format(annual.activeDays),
        _change(annual.activeDays, comparison.previousActiveDays),
      ),
      _compareRow(
        l10n.artists,
        _format(comparison.previousDistinctArtists),
        _format(annual.distinctArtists),
        _change(annual.distinctArtists, comparison.previousDistinctArtists),
      ),
    ];

    return _card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Row(
              children: [
                Text(
                  '${comparison.previousYear}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: _ink(.58),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 12,
                    color: _ink(.42),
                  ),
                ),
                Text(
                  widget.year,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: _textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: _line),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: 1, color: _line),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _compareRow(
    String label,
    String previous,
    String current,
    double? change,
  ) {
    final positive = change != null && change > 0;
    final changeLabel = change == null
        ? '—'
        : '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}%';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: _ink(.74)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 5,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    previous,
                    style: TextStyle(
                      fontSize: 11,
                      color: _ink(.55),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 11,
                      color: _ink(.42),
                    ),
                  ),
                  Text(
                    current,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _textColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 46,
            child: Text(
              changeLabel,
              maxLines: 1,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: positive ? FontWeight.w700 : FontWeight.w600,
                color: positive ? _textColor : _ink(.58),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- metrics tiles ---------------------------------------------------------

  Widget _metricsGrid(List<_MetricCell> metrics) {
    final rows = <Widget>[];
    for (var i = 0; i < metrics.length; i += 2) {
      if (rows.isNotEmpty) {
        rows.add(Container(height: 1, color: _line));
      }
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _metricTile(metrics[i], first: true)),
              if (i + 1 < metrics.length) ...[
                Container(width: 1, color: _line),
                Expanded(child: _metricTile(metrics[i + 1], first: false)),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _metricTile(_MetricCell metric, {required bool first}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(first ? 0 : 14, 12, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              metric.value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: _textColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            metric.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: _ink(.58)),
          ),
        ],
      ),
    );
  }

  // ---- pictures and helpers --------------------------------------------------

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

  MyPicture? _albumPicture(String album) {
    final wanted = album.toLowerCase().trim();
    if (wanted.isEmpty) {
      return null;
    }
    for (final song in library.songList) {
      if ((song.album ?? '').toLowerCase().trim() == wanted) {
        return song.picture;
      }
    }
    for (final song in _data.songs.values) {
      if (song.album.toLowerCase().trim() == wanted) {
        final picture = _cachedPicture(song);
        if (picture != null) {
          return picture;
        }
      }
    }
    return null;
  }

  MyPicture? _artistPicture(String artist) {
    final wanted = artist.toLowerCase().trim();
    if (wanted.isEmpty) {
      return null;
    }
    final libraryPicture = _artistPictures[wanted];
    if (libraryPicture != null) {
      return libraryPicture;
    }
    for (final song in _data.songs.values) {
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

  String _format(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer(value < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// Whole-hour figure for comparison rows: keep one decimal below ten hours,
  /// stay whole once the number is larger.
  String _hoursValue(int millis) {
    final hours = millis / 3600000;
    if (hours < 10) {
      return hours.toStringAsFixed(1);
    }
    final rounded = hours.round();
    return rounded >= 1000 ? _format(rounded) : '$rounded';
  }

  /// A listen length as hours/minutes/seconds, localized and never padded with
  /// empty leading units.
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
    return '${_monthLabel(l10n, date.month)} ${date.day}';
  }

  /// Whole-hour window label for the peak listening hours.
  String _clockRange(int start) {
    String clock(int hour) {
      final padded = '${hour % 24}'.padLeft(2, '0');
      return '$padded:00';
    }

    return '${clock(start)}–${clock(start + 3)}';
  }

  /// Relative change in percent; `null` when the previous value is unknown.
  double? _change(num current, num previous) {
    if (previous <= 0) {
      return null;
    }
    return (current - previous) * 100 / previous;
  }

  /// A share that never rounds a nonzero percentage down to 0%.
  String _percent(double share) {
    final percent = share * 100;
    if (percent > 0 && percent < 0.5) {
      return '<1%';
    }
    return '${percent.round()}%';
  }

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

  // ---- data ------------------------------------------------------------------

  List<int> _monthlyPlays(StatsYear data) {
    final months = List<int>.filled(12, 0);
    for (final entry in data.days.entries) {
      final date = DateTime.tryParse(entry.key);
      if (date == null || date.month < 1 || date.month > 12) {
        continue;
      }
      months[date.month - 1] += entry.value.plays;
    }
    return months;
  }

  int _peakMonth(List<int> months) {
    var best = 0;
    for (var i = 1; i < months.length; i++) {
      if (months[i] > months[best]) {
        best = i;
      }
    }
    return best + 1;
  }

  int _longestStreak(StatsYear data) {
    final days = [
      for (final key in data.days.keys)
        if ((data.days[key]?.plays ?? 0) > 0) DateTime.tryParse(key),
    ].whereType<DateTime>().toList()..sort();
    var best = 0;
    var run = 0;
    DateTime? previous;
    for (final day in days) {
      if (previous != null && day.difference(previous).inDays == 1) {
        run++;
      } else {
        run = 1;
      }
      if (run > best) {
        best = run;
      }
      previous = day;
    }
    return best;
  }
}

class _MetricCell {
  final String value;
  final String label;
  final String? note;

  const _MetricCell({required this.value, required this.label, this.note});
}

/// A cover that still has a readable, themed placeholder when the stats record
/// has no cover id yet.
class _ReportCover extends StatelessWidget {
  final MyPicture? picture;
  final double size;
  final double borderRadius;

  const _ReportCover({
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

/// 24 radial bars for the listening-hour histogram, with the peak window and
/// the selected hour kept visually distinct. It is a plain Canvas chart: no
/// SVG assets and no HTML component are involved.
class _HourlyPolarChart extends StatelessWidget {
  final List<int> hourly;
  final int peakHourStart;
  final int selectedHour;
  final Color barColor;
  final Color mutedBarColor;
  final Color trackColor;
  final Color labelColor;
  final ValueChanged<int> onSelect;

  const _HourlyPolarChart({
    required this.hourly,
    required this.peakHourStart,
    required this.selectedHour,
    required this.barColor,
    required this.mutedBarColor,
    required this.trackColor,
    required this.labelColor,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final labelStyle =
        (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
          fontSize: 9.5,
          height: 1,
          color: labelColor,
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, 248);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            final center = Offset(size.width / 2, size.height / 2);
            final delta = details.localPosition - center;
            final radius = math.min(size.width, size.height) / 2 - 22;
            final distance = delta.distance;
            if (distance < radius * .34 || distance > radius + 6) {
              return;
            }
            var angle = math.atan2(delta.dy, delta.dx) + math.pi / 2;
            if (angle < 0) {
              angle += math.pi * 2;
            }
            final hour = (angle / (math.pi * 2 / 24)).floor() % 24;
            onSelect(hour);
          },
          child: CustomPaint(
            size: size,
            painter: _HourlyPolarPainter(
              hourly: hourly,
              peakHourStart: peakHourStart,
              selectedHour: selectedHour,
              barColor: barColor,
              mutedBarColor: mutedBarColor,
              trackColor: trackColor,
              labelStyle: labelStyle,
              textDirection: Directionality.of(context),
            ),
          ),
        );
      },
    );
  }
}

class _HourlyPolarPainter extends CustomPainter {
  final List<int> hourly;
  final int peakHourStart;
  final int selectedHour;
  final Color barColor;
  final Color mutedBarColor;
  final Color trackColor;
  final TextStyle labelStyle;
  final TextDirection textDirection;

  const _HourlyPolarPainter({
    required this.hourly,
    required this.peakHourStart,
    required this.selectedHour,
    required this.barColor,
    required this.mutedBarColor,
    required this.trackColor,
    required this.labelStyle,
    required this.textDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outer = math.min(size.width, size.height) / 2 - 22;
    final inner = outer * .34;
    final maxValue = hourly.reduce(math.max);

    canvas.drawCircle(
      center,
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = trackColor,
    );

    final barPaint = Paint()..strokeCap = StrokeCap.round;
    for (var hour = 0; hour < 24; hour++) {
      final count = hour < hourly.length ? hourly[hour] : 0;
      if (count <= 0 || maxValue <= 0) {
        continue;
      }
      final selected = hour == selectedHour;
      final inPeak = (hour - peakHourStart + 24) % 24 < 3;
      final angle = -math.pi / 2 + (hour + .5) * math.pi * 2 / 24;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final length = inner + 5 + (count / maxValue) * (outer - inner - 5);
      barPaint
        ..color = selected || inPeak ? barColor : mutedBarColor
        ..strokeWidth = selected ? 10 : 8;
      canvas.drawLine(
        center + direction * inner,
        center + direction * length,
        barPaint,
      );
    }

    const labels = [(0, '00'), (6, '06'), (12, '12'), (18, '18')];
    for (final (hour, text) in labels) {
      final angle = -math.pi / 2 + hour * math.pi * 2 / 24;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final textPainter = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: textDirection,
      )..layout();
      final position =
          center +
          direction * (outer + 13) -
          Offset(textPainter.width / 2, textPainter.height / 2);
      textPainter.paint(canvas, position);
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyPolarPainter oldDelegate) =>
      oldDelegate.hourly != hourly ||
      oldDelegate.peakHourStart != peakHourStart ||
      oldDelegate.selectedHour != selectedHour ||
      oldDelegate.barColor != barColor ||
      oldDelegate.mutedBarColor != mutedBarColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.labelStyle != labelStyle;
}
