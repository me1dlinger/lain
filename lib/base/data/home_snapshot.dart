import 'dart:convert';

/// A per-source copy of what the home page shows, written after the data has
/// loaded and read back before the first frame of the next launch.
///
/// A stream source (Navidrome, Emby, Feiniu) keeps its library in a database
/// that `Loader.load()` reads after `runApp`, so a cold start used to paint an
/// empty home page first and fill it in a moment later. This file is the copy
/// that lets the first frame draw the previous session's rows instead: the
/// network load still runs, and the live notifiers replace these rows as soon
/// as they have data.
///
/// It holds only what a home shelf needs to draw a card and, when tapped, ask
/// for the same song/album/playlist again: ids, the cover's key in the picture
/// cache, the texts, and the few numbers the cards show. Covers themselves are
/// never copied - they are already on disk under [MyPicture]'s own cache.
///
/// Everything here is plain data: reading is deliberately forgiving, because a
/// file half-written by a kill (or edited by hand) must never keep the app from
/// starting. A snapshot that does not belong to the active source is ignored.
class HomeSnapshot {
  /// Bumped when the shape below changes; an older file is simply ignored.
  static const int formatVersion = 1;

  /// How many songs one shelf keeps. The home page draws 3 per column and a
  /// phone shows a handful of columns, so this is more than one screen.
  static const int maxSongsPerRow = 30;

  static const int maxAlbums = 30;
  static const int maxPlaylists = 20;

  /// A playlist card also needs a cover; for a source without server-side
  /// playlist artwork that is its first songs' cover.
  static const int maxPlaylistSongs = 3;

  final int version;
  final String fingerprint;
  final DateTime savedAt;

  final List<HomeSongEntry> recentlyAdded;
  final List<HomeSongEntry> recentlyPlayed;
  final List<HomeSongEntry> frequentlyPlayed;
  final List<HomeSongEntry> rediscovery;
  final List<HomeSongEntry> randomSongs;

  final List<HomeAlbumEntry> albums;
  final List<HomePlaylistEntry> playlists;

  final HomeStatsEntry? stats;

  HomeSnapshot({
    this.version = formatVersion,
    required this.fingerprint,
    required this.savedAt,
    List<HomeSongEntry> recentlyAdded = const [],
    List<HomeSongEntry> recentlyPlayed = const [],
    List<HomeSongEntry> frequentlyPlayed = const [],
    List<HomeSongEntry> rediscovery = const [],
    List<HomeSongEntry> randomSongs = const [],
    List<HomeAlbumEntry> albums = const [],
    List<HomePlaylistEntry> playlists = const [],
    this.stats,
  }) : recentlyAdded = _take(recentlyAdded, maxSongsPerRow),
       recentlyPlayed = _take(recentlyPlayed, maxSongsPerRow),
       frequentlyPlayed = _take(frequentlyPlayed, maxSongsPerRow),
       rediscovery = _take(rediscovery, maxSongsPerRow),
       randomSongs = _take(randomSongs, maxSongsPerRow),
       albums = _take(albums, maxAlbums),
       playlists = _trimPlaylists(playlists, maxPlaylists);

  static List<T> _take<T>(List<T> list, int limit) => list.length <= limit
      ? List<T>.unmodifiable(list)
      : list.sublist(0, limit);

  static List<HomePlaylistEntry> _trimPlaylists(
    List<HomePlaylistEntry> list,
    int limit,
  ) {
    final selected = list.length <= limit ? list : list.sublist(0, limit);
    return List<HomePlaylistEntry>.unmodifiable([
      for (final entry in selected)
        entry.songs.length <= maxPlaylistSongs
            ? entry
            : HomePlaylistEntry(
                name: entry.name,
                id: entry.id,
                count: entry.count,
                songs: entry.songs.sublist(0, maxPlaylistSongs),
              ),
    ]);
  }

  /// Identity of the source this snapshot belongs to: the source type, the
  /// configured server (its stable id, not its address - the same server is
  /// reached through a LAN and a public address) and the account. A snapshot
  /// whose fingerprint differs is from another server or account and is
  /// dropped, so one source's rows can never appear on another's home page.
  static String fingerprintOf({
    required String sourceType,
    required String serverIdentity,
    required String username,
  }) => '$sourceType|$serverIdentity|$username';

  bool isValidFor(String fingerprint) =>
      version == formatVersion && this.fingerprint == fingerprint;

  /// Whether there is anything worth drawing. Nothing is written for a snapshot
  /// this empty, so a load that failed before the library was read cannot erase
  /// the rows a previous, good session left behind.
  bool get isEmpty =>
      recentlyAdded.isEmpty &&
      recentlyPlayed.isEmpty &&
      frequentlyPlayed.isEmpty &&
      rediscovery.isEmpty &&
      randomSongs.isEmpty &&
      albums.isEmpty &&
      playlists.isEmpty &&
      stats == null;

  Map<String, Object?> toJson() => {
    'v': version,
    'fingerprint': fingerprint,
    'savedAt': savedAt.toIso8601String(),
    'recentlyAdded': [for (final entry in recentlyAdded) entry.toJson()],
    'recentlyPlayed': [for (final entry in recentlyPlayed) entry.toJson()],
    'frequentlyPlayed': [for (final entry in frequentlyPlayed) entry.toJson()],
    'rediscovery': [for (final entry in rediscovery) entry.toJson()],
    'randomSongs': [for (final entry in randomSongs) entry.toJson()],
    'albums': [for (final entry in albums) entry.toJson()],
    'playlists': [for (final entry in playlists) entry.toJson()],
    if (stats != null) 'stats': stats!.toJson(),
  };

  String encode() => jsonEncode(toJson());

  /// Parses a stored snapshot, or null when the file is not a snapshot at all.
  ///
  /// Rows the reader cannot understand are dropped one by one (a single bad
  /// date inside one song must not throw away the rest), and the result is
  /// always capped to the sizes above.
  static HomeSnapshot? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final fingerprint = raw['fingerprint'];
    if (fingerprint is! String || fingerprint.isEmpty) {
      return null;
    }
    final savedAt =
        _date(raw['savedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);

    return HomeSnapshot(
      version: _int(raw['v']) ?? formatVersion,
      fingerprint: fingerprint,
      savedAt: savedAt,
      recentlyAdded: _songList(raw['recentlyAdded'], maxSongsPerRow),
      recentlyPlayed: _songList(raw['recentlyPlayed'], maxSongsPerRow),
      frequentlyPlayed: _songList(raw['frequentlyPlayed'], maxSongsPerRow),
      rediscovery: _songList(raw['rediscovery'], maxSongsPerRow),
      randomSongs: _songList(raw['randomSongs'], maxSongsPerRow),
      albums: _albumList(raw['albums'], maxAlbums),
      playlists: _playlistList(raw['playlists'], maxPlaylists),
      stats: HomeStatsEntry.fromJson(raw['stats']),
    );
  }

  static List<HomeSongEntry> _songList(Object? raw, int limit) {
    if (raw is! List) {
      return const [];
    }
    final entries = <HomeSongEntry>[];
    for (final item in raw) {
      if (entries.length >= limit) {
        break;
      }
      final entry = HomeSongEntry.fromJson(item);
      if (entry != null) {
        entries.add(entry);
      }
    }
    return entries;
  }

  static List<HomeAlbumEntry> _albumList(Object? raw, int limit) {
    if (raw is! List) {
      return const [];
    }
    final entries = <HomeAlbumEntry>[];
    for (final item in raw) {
      if (entries.length >= limit) {
        break;
      }
      final entry = HomeAlbumEntry.fromJson(item);
      if (entry != null) {
        entries.add(entry);
      }
    }
    return entries;
  }

  static List<HomePlaylistEntry> _playlistList(Object? raw, int limit) {
    if (raw is! List) {
      return const [];
    }
    final entries = <HomePlaylistEntry>[];
    for (final item in raw) {
      if (entries.length >= limit) {
        break;
      }
      final entry = HomePlaylistEntry.fromJson(item);
      if (entry != null) {
        entries.add(entry);
      }
    }
    return entries;
  }
}

/// One song as a home card needs it.
class HomeSongEntry {
  final String id;
  final String? coverId;
  final String? path;
  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? track;
  final int? disc;

  /// Duration in seconds, as the server reports it.
  final int? duration;
  final int? bitrate;
  final int? samplerate;
  final int playCount;
  final DateTime? lastPlayed;
  final DateTime? created;
  final int? size;
  final String? albumId;
  final String? artistId;

  const HomeSongEntry({
    required this.id,
    this.coverId,
    this.path,
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.track,
    this.disc,
    this.duration,
    this.bitrate,
    this.samplerate,
    this.playCount = 0,
    this.lastPlayed,
    this.created,
    this.size,
    this.albumId,
    this.artistId,
  });

  Map<String, Object?> toJson() => {
    'id': id,
    if (coverId != null) 'coverId': coverId,
    if (path != null) 'path': path,
    if (title != null) 'title': title,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    if (albumArtist != null) 'albumArtist': albumArtist,
    if (genre != null) 'genre': genre,
    if (year != null) 'year': year,
    if (track != null) 'track': track,
    if (disc != null) 'disc': disc,
    if (duration != null) 'duration': duration,
    if (bitrate != null) 'bitrate': bitrate,
    if (samplerate != null) 'samplerate': samplerate,
    if (playCount != 0) 'playCount': playCount,
    if (lastPlayed != null) 'lastPlayed': lastPlayed!.toIso8601String(),
    if (created != null) 'created': created!.toIso8601String(),
    if (size != null) 'size': size,
    if (albumId != null) 'albumId': albumId,
    if (artistId != null) 'artistId': artistId,
  };

  /// Null when the entry has no id - a row without one cannot be drawn or
  /// played, so it is skipped rather than kept as a blank card.
  static HomeSongEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = _string(raw['id']);
    if (id == null) {
      return null;
    }
    return HomeSongEntry(
      id: id,
      coverId: _string(raw['coverId']),
      path: _string(raw['path']),
      title: _string(raw['title']),
      artist: _string(raw['artist']),
      album: _string(raw['album']),
      albumArtist: _string(raw['albumArtist']),
      genre: _string(raw['genre']),
      year: _int(raw['year']),
      track: _int(raw['track']),
      disc: _int(raw['disc']),
      duration: _int(raw['duration']),
      bitrate: _int(raw['bitrate']),
      samplerate: _int(raw['samplerate']),
      playCount: _int(raw['playCount']) ?? 0,
      lastPlayed: _date(raw['lastPlayed']),
      created: _date(raw['created']),
      size: _int(raw['size']),
      albumId: _string(raw['albumId']),
      artistId: _string(raw['artistId']),
    );
  }
}

/// One album card: its name and one of its songs, which supplies the cover.
class HomeAlbumEntry {
  final String name;
  final int? year;
  final HomeSongEntry song;

  const HomeAlbumEntry({required this.name, this.year, required this.song});

  Map<String, Object?> toJson() => {
    'name': name,
    if (year != null) 'year': year,
    'song': song.toJson(),
  };

  static HomeAlbumEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final name = _string(raw['name']);
    final song = HomeSongEntry.fromJson(raw['song']);
    if (name == null || song == null) {
      return null;
    }
    return HomeAlbumEntry(name: name, year: _int(raw['year']), song: song);
  }
}

/// One playlist card. [songs] is only the first few, enough for the cover on a
/// source that has no server-side playlist artwork; [count] is the real size.
class HomePlaylistEntry {
  final String name;
  final String? id;
  final int? count;
  final List<HomeSongEntry> songs;

  const HomePlaylistEntry({
    required this.name,
    this.id,
    this.count,
    this.songs = const [],
  });

  Map<String, Object?> toJson() => {
    'name': name,
    if (id != null) 'id': id,
    if (count != null) 'count': count,
    'songs': [for (final song in songs) song.toJson()],
  };

  static HomePlaylistEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final name = _string(raw['name']);
    // A playlist name becomes a file name in the playlist store, so anything
    // that could step outside that directory is refused here.
    if (name == null || !_isSafePlaylistName(name)) {
      return null;
    }
    final songs = <HomeSongEntry>[];
    final rawSongs = raw['songs'];
    if (rawSongs is List) {
      for (final item in rawSongs) {
        if (songs.length >= HomeSnapshot.maxPlaylistSongs) {
          break;
        }
        final song = HomeSongEntry.fromJson(item);
        if (song != null) {
          songs.add(song);
        }
      }
    }
    return HomePlaylistEntry(
      name: name,
      id: _string(raw['id']),
      count: _int(raw['count']),
      songs: songs,
    );
  }

  static bool _isSafePlaylistName(String name) {
    if (name.isEmpty || name == '.' || name == '..') {
      return false;
    }
    return !name.contains('/') &&
        !name.contains('\\') &&
        !name.contains('\u0000');
  }
}

/// The six numbers on the home statistics card.
class HomeStatsEntry {
  final int? songCount;
  final int? albumCount;
  final int? artistCount;
  final int? folderCount;
  final int? totalSize;

  /// Total duration in seconds, as the stats card receives it.
  final int? totalDuration;

  const HomeStatsEntry({
    this.songCount,
    this.albumCount,
    this.artistCount,
    this.folderCount,
    this.totalSize,
    this.totalDuration,
  });

  bool get isEmpty =>
      songCount == null &&
      albumCount == null &&
      artistCount == null &&
      folderCount == null &&
      totalSize == null &&
      totalDuration == null;

  Map<String, Object?> toJson() => {
    if (songCount != null) 'songCount': songCount,
    if (albumCount != null) 'albumCount': albumCount,
    if (artistCount != null) 'artistCount': artistCount,
    if (folderCount != null) 'folderCount': folderCount,
    if (totalSize != null) 'totalSize': totalSize,
    if (totalDuration != null) 'totalDuration': totalDuration,
  };

  static HomeStatsEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final entry = HomeStatsEntry(
      songCount: _int(raw['songCount']),
      albumCount: _int(raw['albumCount']),
      artistCount: _int(raw['artistCount']),
      folderCount: _int(raw['folderCount']),
      totalSize: _int(raw['totalSize']),
      totalDuration: _int(raw['totalDuration']),
    );
    return entry.isEmpty ? null : entry;
  }
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

int? _int(Object? value) {
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}

DateTime? _date(Object? value) {
  if (value is! String || value.isEmpty) {
    return null;
  }
  return DateTime.tryParse(value);
}
