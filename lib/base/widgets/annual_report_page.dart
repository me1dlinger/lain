import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/cover_palette.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// A story-like review of one year of listening: the totals, the top artist,
/// the top songs and albums, and the monthly rhythm. Data comes from the same
/// [ListeningStats] store as the report page.
///
/// The page is painted from the cover of the year's representative record:
/// every page takes its backdrop and card tints from that artwork, so two
/// years never look alike and the report belongs to the music it describes.
class AnnualReportPage extends StatefulWidget {
  final String year;

  const AnnualReportPage({super.key, required this.year});

  @override
  State<AnnualReportPage> createState() => _AnnualReportPageState();
}

class _AnnualReportPageState extends State<AnnualReportPage> {
  static const _pageCount = 4;

  final _pages = PageController();
  int _page = 0;

  /// song key -> cover of the active library song with that title/artist.
  final Map<String, MyPicture> _pictures = {};

  /// lowercased artist -> a cover of one of their library songs, used as the
  /// artist portrait when no artist image exists.
  final Map<String, MyPicture> _artistPictures = {};

  /// page role -> palette decoded from that page's representative cover.
  final Map<String, CoverPalette> _palettes = {};

  late final StatsYear _data;
  late final List<int> _months;
  late final List<StatsSong> _topSongs;
  late final List<MapEntry<String, int>> _topArtists;
  late final MapEntry<String, int>? _topAlbum;
  late final int _activeDays;
  late final int _streak;

  /// 1-based month with the most plays; 0 when the year has no data.
  late final int _bestMonth;
  late final MyPicture? _overviewPicture;
  late final MyPicture? _artistHeroPicture;
  late final MyPicture? _songHeroPicture;
  late final MyPicture? _albumHeroPicture;
  late final MyPicture? _monthPicture;

  /// Distinct songs by the top artist this year, counted from the same song
  /// table as the plays so the card cannot drift from the totals.
  late final int _topArtistSongs;

  bool get _hasData => _data.plays > 0;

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
    _activeDays = _data.days.values.where((day) => day.plays > 0).length;
    _streak = _longestStreak(_data);
    _bestMonth = _hasData ? _peakMonth(_months) : 0;

    final topArtist = _topArtists.firstOrNull;
    final topSong = _topSongs.firstOrNull;
    _albumHeroPicture = _topAlbum == null ? null : _albumPicture(_topAlbum.key);
    _songHeroPicture = _songPicture(topSong);
    _overviewPicture = _albumHeroPicture ?? _songHeroPicture;
    _artistHeroPicture = topArtist == null
        ? null
        : _artistPicture(topArtist.key) ?? _songPicture(topSong);
    _monthPicture = _bestMonthPicture();
    _topArtistSongs = topArtist == null
        ? 0
        : _data.songs.values
              .where(
                (song) =>
                    song.artist.toLowerCase().trim() ==
                    topArtist.key.toLowerCase().trim(),
              )
              .length;

    if (_hasData) {
      _loadPalette('overview', _overviewPicture);
      _loadPalette('artist', _artistHeroPicture ?? _overviewPicture);
      _loadPalette('song', _songHeroPicture ?? _overviewPicture);
      _loadPalette('album', _albumHeroPicture ?? _overviewPicture);
      _loadPalette('month', _monthPicture ?? _overviewPicture);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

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

  /// The cover of the song played most during the best month, so the month
  /// page is tinted by the record that defined that month rather than by a
  /// generic accent.
  MyPicture? _bestMonthPicture() {
    if (_bestMonth == 0) {
      return null;
    }
    final counts = <String, int>{};
    for (final entry in _data.days.entries) {
      final date = DateTime.tryParse(entry.key);
      if (date == null || date.month != _bestMonth) {
        continue;
      }
      entry.value.songs.forEach((key, plays) {
        counts[key] = (counts[key] ?? 0) + plays;
      });
    }
    final ranked = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in ranked) {
      final song = _data.songs[entry.key];
      if (song == null) {
        continue;
      }
      final picture = _songPicture(song);
      if (picture != null) {
        return picture;
      }
    }
    return _overviewPicture;
  }

  /// Decodes the palette off the frame, so the first build can paint with the
  /// synchronous accent fallback instead of waiting on file IO.
  Future<void> _loadPalette(String role, MyPicture? picture) async {
    final palette = await coverPaletteFor(picture);
    if (!mounted) {
      return;
    }
    setState(() => _palettes[role] = palette);
  }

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

  String _hours(int millis) {
    final hours = millis / 3600000;
    if (hours < 10) {
      return hours.toStringAsFixed(1);
    }
    final rounded = hours.round();
    return rounded >= 1000 ? _format(rounded) : '$rounded';
  }

  String _rank(int index) => '${index + 1}'.padLeft(2, '0');

  TextStyle _eyebrowStyle() => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.8,
    color: Colors.white.withAlpha(130),
  );

  Widget _eyebrow(String text) =>
      Text(text.toUpperCase(), style: _eyebrowStyle());

  TextStyle _numberStyle(
    double size, {
    FontWeight weight = FontWeight.w800,
    Color? color,
    double letterSpacing = -1.2,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      height: 1,
      letterSpacing: letterSpacing,
      color: color ?? Colors.white,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  BoxDecoration _cardDecoration(CoverPalette palette, {double radius = 24}) {
    final field = palette.colors.first;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(field, palette.base, 0.55)!.withAlpha(120),
          Color.lerp(palette.base, Colors.black, 0.28)!.withAlpha(190),
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withAlpha(22)),
      boxShadow: [
        BoxShadow(
          color: field.withAlpha(24),
          blurRadius: 28,
          offset: const Offset(0, 12),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Until the cover palettes are decoded (or when the year has no artwork)
    // the report is painted from the app accent, so the layout never waits.
    final fallback = paletteFromBaseColor(
      colorManager.getSpecificButtonColor(),
    );
    final screenWidth = MediaQuery.sizeOf(context).width;
    final contentWidth = math.min(
      math.max(screenWidth - 32, 280.0),
      screenWidth >= 900 ? 720.0 : 560.0,
    );
    CoverPalette palette(String role) => _palettes[role] ?? fallback;

    return Scaffold(
      backgroundColor: const Color(0xFF07070A),
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView(
              controller: _pages,
              onPageChanged: (page) {
                if (mounted) {
                  setState(() => _page = page);
                }
              },
              children: [
                _pageOverview(l10n, palette('overview'), contentWidth),
                _pageArtist(l10n, palette('artist'), contentWidth),
                _pageSongs(
                  l10n,
                  palette('song'),
                  palette('album'),
                  contentWidth,
                ),
                _pageMonths(l10n, palette('month'), contentWidth),
              ],
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, child: _header(context)),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: _indicator(palette('overview')),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 14, 0),
        child: Row(
          children: [
            Material(
              color: Colors.white.withAlpha(20),
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ),
            const Spacer(),
            // The overview page already headlines the year; the pill only
            // appears once the story has moved past it.
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _page == 0 ? 0 : 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(20),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withAlpha(26)),
                ),
                child: Text(
                  widget.year,
                  style: TextStyle(
                    color: Colors.white.withAlpha(210),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.6,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _indicator(CoverPalette palette) {
    final active = Color.lerp(palette.colors.first, Colors.white, 0.55)!;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withAlpha(58),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withAlpha(20)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _pageCount; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 22 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _page ? active : Colors.white.withAlpha(45),
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: i == _page
                          ? [
                              BoxShadow(
                                color: active.withAlpha(90),
                                blurRadius: 8,
                              ),
                            ]
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The per-page backdrop: a cover-tinted base that darkens downwards plus
  /// two soft light fields near the top, which is what keeps the page from
  /// reading as another flat black screen.
  Widget _shell({
    required CoverPalette palette,
    required double contentWidth,
    required List<Widget> children,
  }) {
    final base = palette.base;
    final fields = palette.colors;
    final topField = fields.first;
    final bottomField = fields.length > 1 ? fields[1] : fields.first;
    const duration = Duration(milliseconds: 650);

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(base, topField, 0.18)!,
                Color.lerp(base, Colors.black, 0.45)!,
                const Color(0xFF07070A),
              ],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
        Positioned(
          top: -200,
          left: -140,
          right: -140,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              height: 560,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.1),
                  radius: 0.7,
                  colors: [
                    topField.withAlpha(92),
                    topField.withAlpha(24),
                    topField.withAlpha(0),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -200,
          left: -160,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: 440,
              height: 440,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [bottomField.withAlpha(64), bottomField.withAlpha(0)],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: 70, bottom: 84),
            child: Center(
              child: SizedBox(
                width: contentWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _empty(AppLocalizations l10n) {
    return Text(
      l10n.annualNoData,
      style: TextStyle(
        color: Colors.white.withAlpha(170),
        fontSize: 15,
        height: 1.5,
      ),
    );
  }

  // ---- page 1: the year in numbers -----------------------------------------

  Widget _pageOverview(
    AppLocalizations l10n,
    CoverPalette palette,
    double contentWidth,
  ) {
    final wide = contentWidth >= 520;
    final yearSize = wide ? 108.0 : 84.0;
    final heroSize = wide ? 92.0 : 76.0;
    final averageMillis = _activeDays == 0 ? 0 : _data.millis ~/ _activeDays;

    return _shell(
      palette: palette,
      contentWidth: contentWidth,
      children: [
        const SizedBox(height: 4),
        Text(
          widget.year,
          style: _numberStyle(
            yearSize,
            letterSpacing: -4,
          ).copyWith(height: 0.86),
        ),
        const SizedBox(height: 12),
        _eyebrow(l10n.annualReport),
        if (!_hasData) ...[
          const SizedBox(height: 40),
          _empty(l10n),
        ] else ...[
          const SizedBox(height: 48),
          _eyebrow(l10n.listeningTime),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _hours(_data.millis),
                style: _numberStyle(heroSize, letterSpacing: -3),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 10, bottom: 12),
                child: Text(
                  l10n.hoursUnit,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 1,
                    color: Colors.white.withAlpha(160),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_activeDays > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(20),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${_hours(averageMillis)} ${l10n.hoursUnit} / ${l10n.daysUnit}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.2,
                  color: Colors.white.withAlpha(170),
                ),
              ),
            ),
          const SizedBox(height: 38),
          _statStrip(l10n),
          const SizedBox(height: 30),
          _yearClosing(l10n),
        ],
      ],
    );
  }

  Widget _statStrip(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white.withAlpha(16), Colors.white.withAlpha(7)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Row(
        children: [
          _statCell(l10n.playTimes, _format(_data.plays)),
          _statDivider(),
          _statCell(l10n.annualDaysMusic, _format(_activeDays)),
          _statDivider(),
          _statCell(l10n.songsTotal, _format(_data.songs.length)),
        ],
      ),
    );
  }

  Widget _statCell(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: _numberStyle(26, letterSpacing: -0.8)),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.2,
              color: Colors.white.withAlpha(140),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statDivider() {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: Colors.white.withAlpha(22),
    );
  }

  /// Closes the overview with totals that are not repeated in the strip: how
  /// many artists and albums the year actually spans.
  Widget _yearClosing(AppLocalizations l10n) {
    return Row(
      children: [
        Container(width: 18, height: 1, color: Colors.white.withAlpha(70)),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            '${l10n.artists} ${_format(_data.artists.length)}'
            '  ·  '
            '${l10n.albums} ${_format(_data.albums.length)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.3,
              color: Colors.white.withAlpha(150),
            ),
          ),
        ),
      ],
    );
  }

  // ---- page 2: the top artist ----------------------------------------------

  Widget _pageArtist(
    AppLocalizations l10n,
    CoverPalette palette,
    double contentWidth,
  ) {
    final topArtist = _topArtists.firstOrNull;
    final others = _topArtists.skip(1).toList();

    return _shell(
      palette: palette,
      contentWidth: contentWidth,
      children: [
        _eyebrow(l10n.annualTopArtist),
        const SizedBox(height: 20),
        if (topArtist == null)
          _empty(l10n)
        else
          _artistHero(l10n, palette, topArtist, contentWidth),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 34),
          _eyebrow(l10n.topArtists),
          for (var i = 0; i < others.length; i++)
            _artistRankRow(l10n, palette, i + 1, others[i]),
        ],
      ],
    );
  }

  Widget _artistHero(
    AppLocalizations l10n,
    CoverPalette palette,
    MapEntry<String, int> topArtist,
    double contentWidth,
  ) {
    final wide = contentWidth >= 520;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(palette),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              CoverArtWidget(
                size: wide ? 108 : 88,
                borderRadius: 20,
                picture: _artistHeroPicture,
                useResize: false,
              ),
              Positioned(left: 8, top: 8, child: _rankBadge('01')),
            ],
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topArtist.key,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withAlpha(242),
                    fontSize: wide ? 26 : 23,
                    height: 1.12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _format(topArtist.value),
                          style: _numberStyle(22, letterSpacing: -0.6),
                        ),
                        const SizedBox(width: 5),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            l10n.timesUnit,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withAlpha(155),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_topArtistSongs > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 1),
                        child: Text(
                          l10n.songCount(_topArtistSongs),
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withAlpha(155),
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
    );
  }

  Widget _artistRankRow(
    AppLocalizations l10n,
    CoverPalette palette,
    int index,
    MapEntry<String, int> artist,
  ) {
    final best = _topArtists.first.value;
    final ratio = best <= 0 ? 0.0 : artist.value / best;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              _rank(index),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: Colors.white.withAlpha(110),
              ),
            ),
          ),
          CoverArtWidget(
            size: 40,
            borderRadius: 10,
            picture: _artistPicture(artist.key),
            useResize: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        artist.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_format(artist.value)} ${l10n.timesUnit}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.white.withAlpha(150),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 2.5,
                    backgroundColor: Colors.white.withAlpha(16),
                    valueColor: AlwaysStoppedAnimation(
                      Color.lerp(palette.colors.first, Colors.white, 0.2)!,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- page 3: the records of the year -------------------------------------

  Widget _pageSongs(
    AppLocalizations l10n,
    CoverPalette songPalette,
    CoverPalette albumPalette,
    double contentWidth,
  ) {
    final topSong = _topSongs.firstOrNull;
    final topAlbum = _topAlbum;
    final others = _topSongs.skip(1).toList();

    return _shell(
      palette: songPalette,
      contentWidth: contentWidth,
      children: [
        _eyebrow(l10n.annualTopSong),
        const SizedBox(height: 18),
        if (topSong == null)
          _empty(l10n)
        else
          _songHero(l10n, songPalette, topSong),
        if (topAlbum != null) ...[
          const SizedBox(height: 26),
          _eyebrow(l10n.annualTopAlbum),
          const SizedBox(height: 12),
          _albumHero(l10n, albumPalette, topAlbum),
        ],
        if (others.isNotEmpty) ...[
          const SizedBox(height: 30),
          _eyebrow(l10n.popularSongs),
          const SizedBox(height: 4),
          for (var i = 0; i < others.length; i++)
            _songRankRow(l10n, i + 1, others[i]),
        ],
      ],
    );
  }

  Widget _songHero(
    AppLocalizations l10n,
    CoverPalette palette,
    StatsSong topSong,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(palette),
      child: Row(
        children: [
          Stack(
            children: [
              CoverArtWidget(
                size: 96,
                borderRadius: 18,
                picture: _songHeroPicture,
                useResize: false,
              ),
              Positioned(left: 6, top: 6, child: _rankBadge('01')),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topSong.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withAlpha(240),
                    fontSize: 20,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  topSong.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withAlpha(155),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _format(topSong.plays),
                      style: _numberStyle(20, letterSpacing: -0.5),
                    ),
                    const SizedBox(width: 5),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        l10n.timesUnit,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withAlpha(150),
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
    );
  }

  Widget _albumHero(
    AppLocalizations l10n,
    CoverPalette palette,
    MapEntry<String, int> topAlbum,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration(palette, radius: 20),
      child: Row(
        children: [
          CoverArtWidget(
            size: 76,
            borderRadius: 16,
            picture: _albumHeroPicture,
            useResize: false,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topAlbum.key,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withAlpha(235),
                    fontSize: 17,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_format(topAlbum.value)} ${l10n.timesUnit}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withAlpha(155),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _songRankRow(AppLocalizations l10n, int index, StatsSong song) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              _rank(index),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: Colors.white.withAlpha(110),
              ),
            ),
          ),
          CoverArtWidget(
            size: 40,
            borderRadius: 10,
            picture: _songPicture(song),
            useResize: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withAlpha(130),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${_format(song.plays)} ${l10n.timesUnit}',
            style: TextStyle(
              fontSize: 11.5,
              color: Colors.white.withAlpha(150),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rankBadge(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(140),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withAlpha(36)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: Colors.white.withAlpha(225),
        ),
      ),
    );
  }

  // ---- page 4: the monthly rhythm ------------------------------------------

  Widget _pageMonths(
    AppLocalizations l10n,
    CoverPalette palette,
    double contentWidth,
  ) {
    final bestPlays = _bestMonth == 0 ? 0 : _months[_bestMonth - 1];
    final countSize = contentWidth >= 520 ? 32.0 : 28.0;

    return _shell(
      palette: palette,
      contentWidth: contentWidth,
      children: [
        _eyebrow(l10n.annualMonthly),
        if (!_hasData) ...[
          const SizedBox(height: 24),
          _empty(l10n),
        ] else ...[
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.annualBestMonth,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withAlpha(150),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _monthName(l10n, _bestMonth),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 40,
                        height: 1,
                        letterSpacing: -1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _format(bestPlays),
                      style: _numberStyle(countSize, letterSpacing: -1),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        l10n.timesUnit,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withAlpha(160),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          _monthChart(l10n, palette),
          const SizedBox(height: 28),
          _streakCard(l10n, palette),
        ],
      ],
    );
  }

  Widget _monthChart(AppLocalizations l10n, CoverPalette palette) {
    final max = _months.isEmpty ? 0 : _months.reduce(math.max);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(9),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withAlpha(16)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 150,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var line = 0; line < 3; line++)
                        Container(
                          height: 1,
                          color: Colors.white.withAlpha(line == 2 ? 26 : 12),
                        ),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 12; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: _monthBar(
                              plays: _months[i],
                              max: max,
                              palette: palette,
                              best: i + 1 == _bestMonth,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 12; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      '${i + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: i + 1 == _bestMonth
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: i + 1 == _bestMonth
                            ? Color.lerp(
                                palette.colors.first,
                                Colors.white,
                                0.4,
                              )
                            : Colors.white.withAlpha(105),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _monthBar({
    required int plays,
    required int max,
    required CoverPalette palette,
    required bool best,
  }) {
    final ratio = max <= 0 ? 0.0 : plays / max;
    final height = plays <= 0 ? 2.0 : 118 * ratio + 2;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (best)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              _format(plays),
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: Color.lerp(palette.colors.first, Colors.white, 0.45),
              ),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: best
                ? LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      palette.colors.first,
                      Color.lerp(palette.colors.first, Colors.white, 0.35)!,
                    ],
                  )
                : null,
            color: best ? null : Colors.white.withAlpha(plays <= 0 ? 18 : 34),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(4),
              bottom: Radius.circular(2),
            ),
            boxShadow: best
                ? [
                    BoxShadow(
                      color: palette.colors.first.withAlpha(80),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
        ),
      ],
    );
  }

  /// The closing line of the report: the one number the year's habit produced,
  /// read as a sentence in the footer position.
  Widget _streakCard(AppLocalizations l10n, CoverPalette palette) {
    final fields = palette.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 18, 16),
      decoration: _cardDecoration(palette, radius: 22),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  fields.first,
                  Color.lerp(
                    fields.length > 1 ? fields[1] : fields.first,
                    Colors.black,
                    0.25,
                  )!,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: fields.first.withAlpha(70),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(
              Icons.local_fire_department_rounded,
              color: Colors.white,
              size: 25,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              l10n.annualStreak(_streak),
              style: TextStyle(
                fontSize: 15,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: Colors.white.withAlpha(235),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- data ----------------------------------------------------------------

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

  String _monthName(AppLocalizations l10n, int month) {
    if (l10n.localeName.startsWith('zh')) {
      const months = [
        '一月',
        '二月',
        '三月',
        '四月',
        '五月',
        '六月',
        '七月',
        '八月',
        '九月',
        '十月',
        '十一月',
        '十二月',
      ];
      return months[(month - 1).clamp(0, 11)];
    }
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return months[(month - 1).clamp(0, 11)];
  }
}
