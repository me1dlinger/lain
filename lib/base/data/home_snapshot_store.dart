import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lain/base/app.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/home_snapshot.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/data/server_stats.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/stream_client.dart';

/// The home page's copy of the last session.
///
/// Every source reads its library inside [Loader.load], which runs after
/// `runApp`: on a cold start the home page used to be empty until that read
/// (and, for a stream source, the network refresh) finished. This store keeps
/// a small JSON copy of the rows the home page shows and hands it to the
/// shelves while the real load is in flight, so the first frame already has
/// content. When the load finishes the overlay is dropped and the live
/// notifiers draw the fresh rows; the network refresh is never awaited for
/// this.
///
/// A local or WebDAV library is cached too: it is read from disk just like a
/// stream library, and its songs keep their `path`, so a row drawn from the
/// snapshot can even start playing before the rescan finishes. Other sources
/// have nothing to prepare at launch and keep the plain path.
final homeSnapshot = HomeSnapshotStore();

class HomeSnapshotStore {
  /// Bumped whenever what the shelves should draw changes: a snapshot was
  /// restored (after the first frame, if the read was slow), the live load
  /// finished, or the source was switched.
  final ValueNotifier<int> changeNotifier = ValueNotifier(0);

  HomeSnapshot? _snapshot;

  List<MyAudioMetadata> _recentlyAdded = const [];
  List<MyAudioMetadata> _recentlyPlayed = const [];
  List<MyAudioMetadata> _frequentlyPlayed = const [];
  List<MyAudioMetadata> _rediscovery = const [];
  List<MyAudioMetadata> _randomSongs = const [];
  List<Album> _albums = const [];
  List<Playlist> _playlists = const [];
  HomeStatsEntry? _stats;

  /// True between [beginLoading] and [finishLoading]: live rows are still being
  /// read, so the shelves draw the snapshot instead.
  bool _awaitingLive = false;

  Future<void>? _restoring;
  bool _capturing = false;
  bool _captureAgain = false;
  Future<void> _captureFuture = Future<void>.value();
  String? _lastWritten;

  /// Whether the shelves should draw the restored rows right now.
  bool get overlayActive => _awaitingLive && _snapshot != null;

  List<MyAudioMetadata> get overlayRecentlyAdded =>
      overlayActive ? _recentlyAdded : const [];
  List<MyAudioMetadata> get overlayRecentlyPlayed =>
      overlayActive ? _recentlyPlayed : const [];
  List<MyAudioMetadata> get overlayFrequentlyPlayed =>
      overlayActive ? _frequentlyPlayed : const [];
  List<MyAudioMetadata> get overlayRediscovery =>
      overlayActive ? _rediscovery : const [];
  List<MyAudioMetadata> get overlayRandomSongs =>
      overlayActive ? _randomSongs : const [];
  List<Album> get overlayAlbums => overlayActive ? _albums : const [];
  List<Playlist> get overlayPlaylists => overlayActive ? _playlists : const [];

  /// The stats card can start from the stored numbers even when the overlay is
  /// off: a FutureBuilder shows [initialData] until the server answers.
  ServerLibraryStats? get stats => _stats == null ? null : _statsOf(_stats!);

  /// Sources whose home rows are read inside [Loader.load] and therefore
  /// benefit from being drawn from the last session first. Everything else
  /// (e.g. FnMusic) has nothing to prepare at launch.
  bool get _snapshotSources =>
      isStreamSource || sourceType == .local || sourceType == .webdav;

  String get _fingerprint {
    if (!_snapshotSources) {
      return '';
    }
    // The server's stable id, not its address: the same server is reached
    // through a LAN and a public URL and failover moves the client between
    // them, which must not look like another source. The fallback to the
    // address only covers a legacy config without an id.
    final id = (config.activeServerId ?? '').trim();
    final identity = id.isNotEmpty ? id : (streamClient?.baseUrl ?? '');
    return HomeSnapshot.fingerprintOf(
      sourceType: sourceType.name,
      serverIdentity: identity,
      // A local/WebDAV account is the device itself; only a stream source has
      // a console username to keep apart.
      username: isStreamSource ? (streamClient?.username ?? '') : '',
    );
  }

  File get _file =>
      File('${appSupportDir.path}/home_snapshot_${sourceType.name}.json');

  /// Reads the stored snapshot for the active source. Awaiting this before
  /// `runApp` would delay the first frame, so it is called from the end of
  /// [Loader.init] and, when the read happens after a source switch, from
  /// [beginLoading] - both before any shelf needs it.
  Future<void> restore() {
    final running = _restoring;
    if (running != null) {
      return running;
    }
    final future = _restoreOnce();
    _restoring = future;
    return future.whenComplete(() => _restoring = null);
  }

  Future<void> _restoreOnce() async {
    final fingerprint = _fingerprint;
    if (fingerprint.isEmpty) {
      _install(null);
      return;
    }

    HomeSnapshot? snapshot;
    try {
      final file = _file;
      if (!await file.exists()) {
        _install(null);
        return;
      }
      final decoded = HomeSnapshot.fromJson(
        jsonDecode(await file.readAsString()),
      );
      // The source can be switched while the read is in flight; installing
      // then would put another source's rows on the new home page.
      if (decoded != null &&
          decoded.isValidFor(fingerprint) &&
          _fingerprint == fingerprint) {
        snapshot = decoded;
      }
    } catch (error) {
      // A half-written or hand-edited file must never keep the app from
      // starting: fall back to the normal empty-then-load behaviour.
      logger.output('[home-snapshot] read failed: $error');
    }

    try {
      _install(snapshot);
    } catch (error) {
      logger.output('[home-snapshot] unusable snapshot: $error');
      _install(null);
    }
  }

  /// Called at the start of a library load. Restores the snapshot when the
  /// source changed, then lets the shelves draw it until [finishLoading].
  Future<void> beginLoading() async {
    if (!_snapshotSources) {
      if (_snapshot != null || _awaitingLive) {
        _install(null);
      }
      return;
    }
    if (_snapshot == null || _snapshot!.fingerprint != _fingerprint) {
      await restore();
    }
    if (!_awaitingLive) {
      _awaitingLive = true;
      changeNotifier.value++;
    }
  }

  /// Called when the library load finished (also on failure): the live
  /// notifiers now have what they will have, so the overlay is dropped and a
  /// new snapshot is written in the background.
  void finishLoading() {
    if (_awaitingLive) {
      _awaitingLive = false;
      changeNotifier.value++;
    }
    unawaited(capture());
  }

  /// Writes the rows the home page currently shows, so the next cold start can
  /// draw them before the library is read.
  ///
  /// Everything is best-effort: a source that answered nothing keeps the
  /// previous file, and a write failure is logged and ignored.
  Future<void> capture() {
    if (!_snapshotSources) {
      return Future<void>.value();
    }
    if (_capturing) {
      // A newer row set is being written already; ask it to run one more pass
      // once it finishes, because the caller may have just refreshed data.
      _captureAgain = true;
      return _captureFuture;
    }
    _capturing = true;
    final future = _runCapture();
    _captureFuture = future;
    return future;
  }

  Future<void> _runCapture() async {
    try {
      do {
        _captureAgain = false;
        await _captureOnce();
      } while (_captureAgain);
    } catch (error) {
      logger.output('[home-snapshot] capture failed: $error');
    } finally {
      _capturing = false;
    }
  }

  Future<void> _captureOnce() async {
    final fingerprint = _fingerprint;
    if (fingerprint.isEmpty) {
      return;
    }

    final albums = <HomeAlbumEntry>[];
    for (final album in artistAlbumManager.albumList) {
      if (albums.length >= HomeSnapshot.maxAlbums) {
        break;
      }
      if (album.songList.isEmpty) {
        continue;
      }
      // `Album.picture` is its first song's cover, so keep a song whose cover
      // is actually on disk; the home card can then draw it on the next launch.
      final song = album.songList.firstWhere(
        (song) => song.picture.isExist,
        orElse: () => album.songList.first,
      );
      albums.add(
        HomeAlbumEntry(
          name: album.name,
          year: album.year,
          song: _entryOf(song),
        ),
      );
    }

    final playlists = <HomePlaylistEntry>[];
    for (final playlist in playlistManager.playlists) {
      if (playlists.length >= HomeSnapshot.maxPlaylists) {
        break;
      }
      final previous = _previousPlaylist(playlist.name);
      final songs = playlist.songList.isEmpty
          ? previous?.songs ?? const <HomeSongEntry>[]
          : _entriesOf(playlist.songList, HomeSnapshot.maxPlaylistSongs);
      playlists.add(
        HomePlaylistEntry(
          name: playlist.name,
          id: playlist.id,
          count: playlist.songList.isEmpty
              ? previous?.count
              : playlist.totalCount,
          songs: songs,
        ),
      );
    }

    final snapshot = HomeSnapshot(
      fingerprint: fingerprint,
      savedAt: DateTime.now(),
      recentlyAdded: _entriesOf(
        library.recentlyAddedSongList,
        HomeSnapshot.maxSongsPerRow,
      ),
      recentlyPlayed: _entriesOf(
        history.recentlySongList,
        HomeSnapshot.maxSongsPerRow,
      ),
      frequentlyPlayed: _entriesOf(
        history.frequentlySongList,
        HomeSnapshot.maxSongsPerRow,
      ),
      rediscovery: _entriesOf(
        history.rediscoverySongList,
        HomeSnapshot.maxSongsPerRow,
      ),
      randomSongs: randomSongsNotifier.value.isEmpty
          // Random songs need the network; keeping the previous draw means an
          // offline cold start still has a row instead of losing it.
          ? _snapshot?.randomSongs ?? const <HomeSongEntry>[]
          : _entriesOf(randomSongsNotifier.value, HomeSnapshot.maxSongsPerRow),
      albums: albums,
      playlists: playlists,
      stats: await _statsEntry(),
    );

    if (snapshot.isEmpty) {
      return;
    }
    // The stats request above can take a while; if the source was switched
    // meanwhile, this row set belongs to the previous one and must not land in
    // the new source's file.
    if (fingerprint != _fingerprint) {
      return;
    }
    final content = snapshot.encode();
    if (content == _lastWritten) {
      return;
    }
    if (await _write(content)) {
      _lastWritten = content;
    }
  }

  Future<HomeStatsEntry?> _statsEntry() async {
    final client = streamClient;
    HomeStatsEntry? entry;
    if (client != null && (sourceType == .navidrome || sourceType == .emby)) {
      try {
        final stats = await client.libraryStats();
        if (stats != null) {
          entry = HomeStatsEntry(
            songCount: stats.songCount,
            albumCount: stats.albumCount,
            artistCount: stats.artistCount,
            folderCount: stats.folderCount,
            totalSize: stats.totalSize,
            totalDuration: stats.totalDuration,
          );
          if (entry.isEmpty) {
            entry = null;
          }
        }
      } catch (error) {
        logger.output('[home-snapshot] stats failed: $error');
      }
    }
    return entry ?? _snapshot?.stats;
  }

  Future<bool> _write(String content) async {
    final file = _file;
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.parent.create(recursive: true);
      await tmp.writeAsString(content, flush: true);
      // Rename replaces the file in one step, so a kill mid-write can only
      // leave an old snapshot or the temp file - never half a JSON document.
      await tmp.rename(file.path);
      return true;
    } catch (error) {
      logger.output('[home-snapshot] write failed: $error');
      try {
        if (await tmp.exists()) {
          await tmp.delete();
        }
      } catch (_) {}
      return false;
    }
  }

  HomePlaylistEntry? _previousPlaylist(String name) {
    for (final playlist
        in _snapshot?.playlists ?? const <HomePlaylistEntry>[]) {
      if (playlist.name == name) {
        return playlist;
      }
    }
    return null;
  }

  List<HomeSongEntry> _entriesOf(List<MyAudioMetadata> songs, int limit) {
    final entries = <HomeSongEntry>[];
    for (final song in songs) {
      if (entries.length >= limit) {
        break;
      }
      entries.add(_entryOf(song));
    }
    return entries;
  }

  HomeSongEntry _entryOf(MyAudioMetadata song) => HomeSongEntry(
    id: song.id,
    coverId: song.coverId,
    path: song.path,
    title: song.title,
    artist: song.artist,
    album: song.album,
    albumArtist: song.albumArtist,
    genre: song.genre,
    year: song.year,
    track: song.track,
    disc: song.disc,
    duration: song.duration?.inSeconds,
    bitrate: song.bitrate,
    samplerate: song.samplerate,
    playCount: song.playCount,
    lastPlayed: song.lastPlayed,
    created: song.created,
    size: song.size,
    albumId: song.albumId,
    artistId: song.artistId,
  );

  void _install(HomeSnapshot? snapshot) {
    _snapshot = snapshot;
    _recentlyAdded = _songsOf(snapshot?.recentlyAdded);
    _recentlyPlayed = _songsOf(snapshot?.recentlyPlayed);
    _frequentlyPlayed = _songsOf(snapshot?.frequentlyPlayed);
    _rediscovery = _songsOf(snapshot?.rediscovery);
    _randomSongs = _songsOf(snapshot?.randomSongs);
    _albums = _albumsOf(snapshot?.albums);
    _playlists = _playlistsOf(snapshot?.playlists);
    _stats = snapshot?.stats;
    _awaitingLive = snapshot != null;
    changeNotifier.value++;
  }

  List<MyAudioMetadata> _songsOf(List<HomeSongEntry>? entries) {
    if (entries == null || entries.isEmpty) {
      return const [];
    }
    final songs = <MyAudioMetadata>[];
    for (final entry in entries) {
      try {
        songs.add(_songOf(entry));
      } catch (error) {
        logger.output('[home-snapshot] skip song ${entry.id}: $error');
      }
    }
    return songs;
  }

  MyAudioMetadata _songOf(HomeSongEntry entry) => MyAudioMetadata(
    AudioMetadata(
      title: entry.title,
      artist: entry.artist,
      album: entry.album,
      albumArtist: entry.albumArtist,
      genre: entry.genre,
      year: entry.year,
      track: entry.track,
      disc: entry.disc,
      bitrate: entry.bitrate,
      samplerate: entry.samplerate,
      duration: entry.duration == null
          ? null
          : Duration(seconds: entry.duration!),
    ),
    id: entry.id,
    coverId: entry.coverId,
    path: entry.path,
    created: entry.created,
    playCount: entry.playCount,
    lastPlayed: entry.lastPlayed,
    size: entry.size,
    albumId: entry.albumId,
    artistId: entry.artistId,
  );

  List<Album> _albumsOf(List<HomeAlbumEntry>? entries) {
    if (entries == null || entries.isEmpty) {
      return const [];
    }
    final albums = <Album>[];
    for (final entry in entries) {
      try {
        final album = Album(name: entry.name)..year = entry.year;
        album.songList.add(_songOf(entry.song));
        albums.add(album);
      } catch (error) {
        logger.output('[home-snapshot] skip album ${entry.name}: $error');
      }
    }
    return albums;
  }

  List<Playlist> _playlistsOf(List<HomePlaylistEntry>? entries) {
    if (entries == null || entries.isEmpty) {
      return const [];
    }
    final playlists = <Playlist>[];
    for (final entry in entries) {
      try {
        final playlist = Playlist(name: entry.name, id: entry.id);
        playlist.songList.addAll(_songsOf(entry.songs));
        playlists.add(playlist);
      } catch (error) {
        logger.output('[home-snapshot] skip playlist ${entry.name}: $error');
      }
    }
    return playlists;
  }

  ServerLibraryStats? _statsOf(HomeStatsEntry entry) {
    // The stats card only reads the six counts; latency and the server details
    // are not part of the home page.
    return ServerLibraryStats(
      latency: Duration.zero,
      sourceType: sourceType.name,
      songCount: entry.songCount,
      albumCount: entry.albumCount,
      artistCount: entry.artistCount,
      folderCount: entry.folderCount,
      totalSize: entry.totalSize,
      totalDuration: entry.totalDuration,
    );
  }
}
