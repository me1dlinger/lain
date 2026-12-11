import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/annual_report_stats.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/data/stats.dart';

StatsSong _song(String title, String artist, String album, int plays) {
  return StatsSong(
    title: title,
    artist: artist,
    album: album,
    plays: plays,
    millis: plays * 180000,
  );
}

StatsDay _day(int plays, int millis, Map<String, int> songs) {
  final day = StatsDay(plays: plays, millis: millis);
  day.songs.addAll(songs);
  return day;
}

JournalEvent _event(DateTime startedAt) {
  return JournalEvent(
    songId: 's',
    title: 'Alpha',
    artist: 'A',
    album: 'X',
    startedAt: startedAt,
    endedAt: startedAt.add(const Duration(minutes: 3)),
    playedMs: 180000,
    durationMs: 200000,
    endedBy: 'switch',
  );
}

void main() {
  late Map<String, StatsYear> years;
  late List<JournalEvent> events;

  setUp(() {
    final current = StatsYear();
    current.days['2026-01-01'] = _day(5, 900000, {'alpha|a': 4, 'beta|b': 1});
    current.days['2026-01-02'] = _day(8, 3200000, {'alpha|a': 8});
    current.days['2026-01-03'] = _day(10, 1800000, {
      'alpha|a': 3,
      'beta|b': 2,
      'gamma|c': 5,
    });
    current.days['2026-01-04'] = _day(3, 540000, {'alpha|a': 2, 'beta|b': 1});
    current.songs['alpha|a'] = _song('Alpha', 'A', 'X', 17);
    current.songs['beta|b'] = _song('Beta', 'B', 'X', 4);
    current.songs['gamma|c'] = _song('Gamma', 'C', 'Y', 5);
    current.artists.addAll({'A': 17, 'B': 4, 'C': 5});
    current.albums.addAll({'X': 21, 'Y': 5});

    final previous = StatsYear();
    previous.days['2025-05-01'] = _day(7, 1260000, {
      'alpha|a': 5,
      'delta|d': 2,
    });
    previous.songs['alpha|a'] = _song('Alpha', 'A', 'X', 5);
    previous.songs['delta|d'] = StatsSong(
      title: 'Delta',
      artist: 'D',
      album: 'Z',
      plays: 2,
      millis: 360000,
    );
    previous.artists.addAll({'A': 5, 'D': 2});
    previous.albums.addAll({'X': 5, 'Z': 2});

    years = {'2026': current, '2025': previous};

    // 24 journal events on three night hours, plus one from last year that
    // must not leak into this year's histogram.
    events = [
      for (var i = 0; i < 8; i++) _event(DateTime(2026, 1, 10, 22)),
      for (var i = 0; i < 8; i++) _event(DateTime(2026, 2, 10, 23)),
      for (var i = 0; i < 8; i++) _event(DateTime(2026, 3, 10, 0)),
      _event(DateTime(2025, 12, 31, 22)),
    ];
  });

  test('totals, day records and loop records come from the year data', () {
    final annual = AnnualReportStats.build(
      year: '2026',
      years: years,
      journalEvents: events,
    );

    expect(annual.totalPlays, 26);
    expect(annual.totalMillis, 6440000);
    expect(annual.activeDays, 4);
    expect(annual.distinctSongs, 3);
    expect(annual.distinctArtists, 3);
    expect(annual.distinctAlbums, 2);
    expect(annual.averagePlayMillis, 6440000 ~/ 26);
    expect(annual.playsPerSong, closeTo(26 / 3, 1e-9));

    expect(annual.longestDay, isNotNull);
    expect(annual.longestDay!.date, DateTime(2026, 1, 2));
    expect(annual.longestDay!.millis, 3200000);

    expect(annual.focusedDay, isNotNull);
    expect(annual.focusedDay!.date, DateTime(2026, 1, 3));
    expect(annual.focusedDay!.distinctSongs, 3);

    expect(annual.topSong!.title, 'Alpha');
    expect(annual.topSongShare, closeTo(17 / 26, 1e-9));

    expect(annual.loopSong, isNotNull);
    expect(annual.loopSong!.title, 'Alpha');
    expect(annual.loopSong!.plays, 8);
    expect(annual.loopSong!.date, DateTime(2026, 1, 2));

    expect(annual.loopAlbum, isNotNull);
    expect(annual.loopAlbum!.album, 'X');
    expect(annual.loopAlbum!.plays, 8);
    expect(annual.loopAlbum!.date, DateTime(2026, 1, 2));
  });

  test('hour persona needs a meaningful journal sample', () {
    final annual = AnnualReportStats.build(
      year: '2026',
      years: years,
      journalEvents: events,
    );

    expect(annual.hasHourly, isTrue);
    expect(annual.hourlySample, 24);
    expect(annual.peakHourStart, 22);
    expect(annual.peakWindowShare, 1.0);
    expect(annual.nightShare, 1.0);
    expect(annual.persona, ListeningPersona.nightOwl);

    final thin = AnnualReportStats.build(
      year: '2026',
      years: years,
      journalEvents: events.take(4),
    );
    expect(thin.hasHourly, isFalse);
    expect(thin.persona, isNull);
  });

  test('discovery compares against every earlier year', () {
    final annual = AnnualReportStats.build(
      year: '2026',
      years: years,
      journalEvents: events,
    );

    expect(annual.hasEarlierYears, isTrue);
    expect(annual.newArtistCount, 2);
    expect(annual.newSongCount, 2);
    expect(annual.returningArtistCount, 1);
    expect(annual.newArtistShare, closeTo(2 / 3, 1e-9));
    expect(annual.topNewArtist, isNotNull);
    expect(annual.topNewArtist!.key, 'C');
    expect(annual.topNewArtist!.value, 5);

    expect(annual.sameDayPair, isNotNull);
    expect(annual.sameDayPair!.first, 'A');
    expect(annual.sameDayPair!.second, 'B');
    expect(annual.sameDayPair!.days, 3);
  });

  test('the previous year produces the comparison block', () {
    final annual = AnnualReportStats.build(
      year: '2026',
      years: years,
      journalEvents: events,
    );

    final comparison = annual.comparison;
    expect(comparison, isNotNull);
    expect(comparison!.previousYear, 2025);
    expect(comparison.previousPlays, 7);
    expect(comparison.previousMillis, 1260000);
    expect(comparison.previousActiveDays, 1);
    expect(comparison.previousDistinctArtists, 2);
  });

  test('a lone first year hides discovery and comparison', () {
    final annual = AnnualReportStats.build(year: '2025', years: years);

    expect(annual.hasEarlierYears, isFalse);
    expect(annual.newArtistCount, 0);
    expect(annual.newArtistShare, 0);
    expect(annual.returningArtistCount, 0);
    expect(annual.topNewArtist, isNull);
    expect(annual.comparison, isNull);
    expect(annual.hasHourly, isFalse);
    expect(annual.persona, isNull);
  });

  test('a year without data stays empty instead of inventing values', () {
    final annual = AnnualReportStats.build(year: '2030', years: years);

    expect(annual.totalPlays, 0);
    expect(annual.activeDays, 0);
    expect(annual.topSong, isNull);
    expect(annual.longestDay, isNull);
    expect(annual.focusedDay, isNull);
    expect(annual.loopSong, isNull);
    expect(annual.loopAlbum, isNull);
    expect(annual.topSongShare, 0);
    expect(annual.averagePlayMillis, 0);
  });
}
