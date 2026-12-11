import 'playback_journal.dart';
import 'stats.dart';

/// The time-of-day personality derived from the hour histogram.
enum ListeningPersona { nightOwl, earlyBird, daytime, evening }

/// One day worth calling out in the year-in-review.
class AnnualDay {
  final DateTime date;
  final int plays;
  final int millis;
  final int distinctSongs;

  const AnnualDay({
    required this.date,
    required this.plays,
    required this.millis,
    required this.distinctSongs,
  });
}

/// A song that was played over and over inside a single day.
class LoopRecord {
  final String songKey;
  final String title;
  final String artist;
  final int plays;
  final DateTime date;

  const LoopRecord({
    required this.songKey,
    required this.title,
    required this.artist,
    required this.plays,
    required this.date,
  });
}

/// An album that dominated a single day.
class AlbumLoopRecord {
  final String album;
  final int plays;
  final DateTime date;

  const AlbumLoopRecord({
    required this.album,
    required this.plays,
    required this.date,
  });
}

/// Two artists that showed up together on the most days.
class ArtistPair {
  final String first;
  final String second;
  final int days;

  const ArtistPair({
    required this.first,
    required this.second,
    required this.days,
  });
}

/// How this year stacks up against the previous one.
class AnnualComparison {
  final int previousYear;
  final int previousPlays;
  final int previousMillis;
  final int previousActiveDays;
  final int previousDistinctArtists;

  const AnnualComparison({
    required this.previousYear,
    required this.previousPlays,
    required this.previousMillis,
    required this.previousActiveDays,
    required this.previousDistinctArtists,
  });
}

/// Everything the annual report needs beyond the raw [StatsYear] totals.
///
/// Every value is computed from the recorded aggregates or the playback
/// journal; nothing is estimated or invented. Optional values stay `null`
/// when the underlying data cannot support them, so the UI can drop the
/// corresponding block.
class AnnualReportStats {
  final String year;
  final int totalPlays;
  final int totalMillis;
  final int activeDays;
  final int distinctSongs;
  final int distinctArtists;
  final int distinctAlbums;

  /// Average wall-clock length of one listen, in milliseconds.
  final int averagePlayMillis;

  /// Average plays per distinct song in the year.
  final double playsPerSong;

  final AnnualDay? longestDay;
  final AnnualDay? focusedDay;

  final StatsSong? topSong;
  final double topSongShare;

  final LoopRecord? loopSong;
  final AlbumLoopRecord? loopAlbum;

  /// Hour histogram from the playback journal (index = local hour).
  final List<int> hourlyPlays;
  final bool hasHourly;
  final int hourlySample;
  final int peakHourStart;
  final double peakWindowShare;
  final double nightShare;
  final ListeningPersona? persona;

  /// Discovery against every earlier year that has data.
  final bool hasEarlierYears;
  final int newArtistCount;
  final int newSongCount;
  final double newArtistShare;
  final double newSongShare;

  /// Most played artist that never appeared before this year.
  final MapEntry<String, int>? topNewArtist;

  final ArtistPair? sameDayPair;

  final AnnualComparison? comparison;

  const AnnualReportStats({
    required this.year,
    required this.totalPlays,
    required this.totalMillis,
    required this.activeDays,
    required this.distinctSongs,
    required this.distinctArtists,
    required this.distinctAlbums,
    required this.averagePlayMillis,
    required this.playsPerSong,
    required this.longestDay,
    required this.focusedDay,
    required this.topSong,
    required this.topSongShare,
    required this.loopSong,
    required this.loopAlbum,
    required this.hourlyPlays,
    required this.hasHourly,
    required this.hourlySample,
    required this.peakHourStart,
    required this.peakWindowShare,
    required this.nightShare,
    required this.persona,
    required this.hasEarlierYears,
    required this.newArtistCount,
    required this.newSongCount,
    required this.newArtistShare,
    required this.newSongShare,
    required this.topNewArtist,
    required this.sameDayPair,
    required this.comparison,
  });

  int get returningArtistCount =>
      hasEarlierYears ? distinctArtists - newArtistCount : 0;

  factory AnnualReportStats.build({
    required String year,
    required Map<String, StatsYear> years,
    Iterable<JournalEvent> journalEvents = const [],
  }) {
    final data = years[year] ?? StatsYear();
    final yearInt = int.tryParse(year);

    var totalPlays = 0;
    var totalMillis = 0;
    var activeDays = 0;

    AnnualDay? longestDay;
    AnnualDay? focusedDay;
    LoopRecord? loopSong;
    AlbumLoopRecord? loopAlbum;
    final pairDays = <String, int>{};
    final pairDisplay = <String, List<String>>{};

    for (final entry in data.days.entries) {
      final date = DateTime.tryParse(entry.key);
      final day = entry.value;
      if (date == null || day.plays <= 0) {
        continue;
      }
      totalPlays += day.plays;
      totalMillis += day.millis;
      activeDays++;

      final distinct = day.songs.length;
      final candidate = AnnualDay(
        date: date,
        plays: day.plays,
        millis: day.millis,
        distinctSongs: distinct,
      );
      if (longestDay == null ||
          day.millis > longestDay.millis ||
          (day.millis == longestDay.millis && date.isBefore(longestDay.date))) {
        longestDay = candidate;
      }
      if (focusedDay == null ||
          distinct > focusedDay.distinctSongs ||
          (distinct == focusedDay.distinctSongs &&
              date.isBefore(focusedDay.date))) {
        focusedDay = candidate;
      }

      // The most looped song of this single day.
      final albumPlays = <String, int>{};
      final artistPlays = <String, int>{};
      final artistDisplay = <String, String>{};
      for (final songEntry in day.songs.entries) {
        final count = songEntry.value;
        if (count <= 0) {
          continue;
        }
        final key = songEntry.key;
        final song = data.songs[key];
        final split = key.indexOf('|');
        final title =
            song?.title ?? (split >= 0 ? key.substring(0, split) : key);
        final artist =
            song?.artist ?? (split >= 0 ? key.substring(split + 1) : '');

        if (loopSong == null ||
            count > loopSong.plays ||
            (count == loopSong.plays && date.isBefore(loopSong.date))) {
          loopSong = LoopRecord(
            songKey: key,
            title: title,
            artist: artist,
            plays: count,
            date: date,
          );
        }

        final album = song?.album.trim() ?? '';
        if (album.isNotEmpty) {
          albumPlays[album] = (albumPlays[album] ?? 0) + count;
        }
        final artistKey = artist.trim().toLowerCase();
        if (artistKey.isNotEmpty) {
          artistDisplay.putIfAbsent(artistKey, () => artist.trim());
          artistPlays[artistKey] = (artistPlays[artistKey] ?? 0) + count;
        }
      }

      for (final albumEntry in albumPlays.entries) {
        if (loopAlbum == null ||
            albumEntry.value > loopAlbum.plays ||
            (albumEntry.value == loopAlbum.plays &&
                date.isBefore(loopAlbum.date))) {
          loopAlbum = AlbumLoopRecord(
            album: albumEntry.key,
            plays: albumEntry.value,
            date: date,
          );
        }
      }

      // Cap the per-day artist set so a very eclectic day stays cheap.
      final topArtists = artistPlays.entries.toList()
        ..sort((a, b) {
          final byPlays = b.value.compareTo(a.value);
          return byPlays != 0 ? byPlays : a.key.compareTo(b.key);
        });
      final limited = topArtists.length > 30
          ? topArtists.sublist(0, 30)
          : topArtists;
      for (var i = 0; i < limited.length; i++) {
        for (var j = i + 1; j < limited.length; j++) {
          final a = limited[i].key;
          final b = limited[j].key;
          final pairKey = a.compareTo(b) < 0 ? '$a|$b' : '$b|$a';
          pairDays[pairKey] = (pairDays[pairKey] ?? 0) + 1;
          final firstKey = a.compareTo(b) < 0 ? a : b;
          final secondKey = a.compareTo(b) < 0 ? b : a;
          pairDisplay.putIfAbsent(
            pairKey,
            () => [
              artistDisplay[firstKey] ?? firstKey,
              artistDisplay[secondKey] ?? secondKey,
            ],
          );
        }
      }
    }

    if (longestDay != null && longestDay.millis <= 0) {
      longestDay = null;
    }
    if (focusedDay != null && focusedDay.distinctSongs <= 0) {
      focusedDay = null;
    }

    ArtistPair? sameDayPair;
    for (final entry in pairDays.entries) {
      final days = entry.value;
      if (days < 2) {
        continue;
      }
      final names = pairDisplay[entry.key];
      if (names == null) {
        continue;
      }
      if (sameDayPair == null ||
          days > sameDayPair.days ||
          (days == sameDayPair.days &&
              names.first.compareTo(sameDayPair.first) < 0)) {
        sameDayPair = ArtistPair(first: names[0], second: names[1], days: days);
      }
    }

    StatsSong? topSong;
    for (final song in data.songs.values) {
      if (song.plays <= 0) {
        continue;
      }
      if (topSong == null ||
          song.plays > topSong.plays ||
          (song.plays == topSong.plays &&
              song.title.compareTo(topSong.title) < 0)) {
        topSong = song;
      }
    }

    var distinctSongs = 0;
    for (final song in data.songs.values) {
      if (song.plays > 0) {
        distinctSongs++;
      }
    }
    var distinctArtists = 0;
    data.artists.forEach((_, plays) {
      if (plays > 0) {
        distinctArtists++;
      }
    });
    var distinctAlbums = 0;
    data.albums.forEach((_, plays) {
      if (plays > 0) {
        distinctAlbums++;
      }
    });

    // Hour-of-day coverage comes from the playback journal, which keeps only
    // the most recent sessions; require a meaningful sample before showing a
    // persona.
    final hourly = List<int>.filled(24, 0);
    var hourlySample = 0;
    final distinctHours = <int>{};
    if (yearInt != null) {
      for (final event in journalEvents) {
        if (event.playedMs <= 0 || event.startedAt.year != yearInt) {
          continue;
        }
        final hour = event.startedAt.hour;
        hourly[hour]++;
        distinctHours.add(hour);
        hourlySample++;
      }
    }

    var peakHourStart = 0;
    var peakWindow = 0;
    if (hourlySample > 0) {
      for (var start = 0; start < 24; start++) {
        var window = 0;
        for (var offset = 0; offset < 3; offset++) {
          window += hourly[(start + offset) % 24];
        }
        if (window > peakWindow) {
          peakWindow = window;
          peakHourStart = start;
        }
      }
    }
    final hasHourly = hourlySample >= 20 && distinctHours.length >= 3;
    final peakWindowShare = hourlySample > 0 ? peakWindow / hourlySample : 0.0;
    final night =
        hourly[22] +
        hourly[23] +
        hourly[0] +
        hourly[1] +
        hourly[2] +
        hourly[3] +
        hourly[4];
    final nightShare = hourlySample > 0 ? night / hourlySample : 0.0;

    ListeningPersona? persona;
    if (hasHourly) {
      final center = (peakHourStart + 1) % 24;
      if (center >= 23 || center <= 3) {
        persona = ListeningPersona.nightOwl;
      } else if (center <= 8) {
        persona = ListeningPersona.earlyBird;
      } else if (center <= 16) {
        persona = ListeningPersona.daytime;
      } else {
        persona = ListeningPersona.evening;
      }
    }

    // Discovery: compare against every earlier year with data.
    final earlierYears = <String, StatsYear>{};
    for (final entry in years.entries) {
      final other = int.tryParse(entry.key);
      if (other != null &&
          yearInt != null &&
          other < yearInt &&
          entry.value.plays > 0) {
        earlierYears[entry.key] = entry.value;
      }
    }
    final earlierArtistKeys = <String>{};
    final earlierSongKeys = <String>{};
    for (final earlier in earlierYears.values) {
      earlierArtistKeys.addAll(
        earlier.artists.entries
            .where((entry) => entry.value > 0)
            .map((entry) => entry.key.trim().toLowerCase()),
      );
      earlierSongKeys.addAll(
        earlier.songs.entries
            .where((entry) => entry.value.plays > 0)
            .map((entry) => entry.key),
      );
    }
    final hasEarlierYears = earlierYears.isNotEmpty;

    var newArtistCount = 0;
    MapEntry<String, int>? topNewArtist;
    if (hasEarlierYears) {
      for (final entry in data.artists.entries) {
        if (entry.value <= 0 ||
            earlierArtistKeys.contains(entry.key.trim().toLowerCase())) {
          continue;
        }
        newArtistCount++;
        if (topNewArtist == null ||
            entry.value > topNewArtist.value ||
            (entry.value == topNewArtist.value &&
                entry.key.compareTo(topNewArtist.key) < 0)) {
          topNewArtist = MapEntry(entry.key, entry.value);
        }
      }
    }

    var newSongCount = 0;
    if (hasEarlierYears) {
      for (final entry in data.songs.entries) {
        if (entry.value.plays > 0 && !earlierSongKeys.contains(entry.key)) {
          newSongCount++;
        }
      }
    }

    AnnualComparison? comparison;
    if (yearInt != null) {
      final previous = years['${yearInt - 1}'];
      if (previous != null && previous.plays > 0) {
        var previousActiveDays = 0;
        previous.days.forEach((_, day) {
          if (day.plays > 0) {
            previousActiveDays++;
          }
        });
        var previousArtists = 0;
        previous.artists.forEach((_, plays) {
          if (plays > 0) {
            previousArtists++;
          }
        });
        comparison = AnnualComparison(
          previousYear: yearInt - 1,
          previousPlays: previous.plays,
          previousMillis: previous.millis,
          previousActiveDays: previousActiveDays,
          previousDistinctArtists: previousArtists,
        );
      }
    }

    return AnnualReportStats(
      year: year,
      totalPlays: totalPlays,
      totalMillis: totalMillis,
      activeDays: activeDays,
      distinctSongs: distinctSongs,
      distinctArtists: distinctArtists,
      distinctAlbums: distinctAlbums,
      averagePlayMillis: totalPlays > 0 ? totalMillis ~/ totalPlays : 0,
      playsPerSong: distinctSongs > 0 ? totalPlays / distinctSongs : 0,
      longestDay: longestDay,
      focusedDay: focusedDay,
      topSong: topSong,
      topSongShare: topSong != null && totalPlays > 0
          ? topSong.plays / totalPlays
          : 0,
      loopSong: loopSong,
      loopAlbum: loopAlbum,
      hourlyPlays: hourly,
      hasHourly: hasHourly,
      hourlySample: hourlySample,
      peakHourStart: peakHourStart,
      peakWindowShare: peakWindowShare,
      nightShare: nightShare,
      persona: persona,
      hasEarlierYears: hasEarlierYears,
      newArtistCount: newArtistCount,
      newSongCount: newSongCount,
      newArtistShare: hasEarlierYears && distinctArtists > 0
          ? newArtistCount / distinctArtists
          : 0,
      newSongShare: hasEarlierYears && distinctSongs > 0
          ? newSongCount / distinctSongs
          : 0,
      topNewArtist: topNewArtist,
      sameDayPair: sameDayPair,
      comparison: comparison,
    );
  }
}
