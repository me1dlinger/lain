import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/database.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/cache_download_settings.dart';
import 'package:lain/base/data/folder_scan_settings.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/extensions/metadata_extension.dart';
import 'package:lain/base/services/background_task_service.dart';
import 'package:lain/base/services/file_time.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/tag_reader.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/lyric_index.dart';
import 'package:lain/base/services/media_art.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/services/picture_load_scheduler.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/webdav_client.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/data/folder.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:pool/pool.dart';

Library library = Library();

final ValueNotifier<double> cacheSizeNotifier = ValueNotifier(0);

enum CacheKind { song, cover, lyric, list }

/// One file inside the source's cache directories, with the song it belongs to
/// when that can be resolved (cache files are named after the md5 of a song or
/// cover id).
class CacheEntry {
  final CacheKind kind;
  final String path;
  final int size;
  final DateTime modified;
  final MyAudioMetadata? song;

  const CacheEntry({
    required this.kind,
    required this.path,
    required this.size,
    required this.modified,
    this.song,
  });

  String get fileName {
    final index = path.lastIndexOf(Platform.pathSeparator);
    return index == -1 ? path : path.substring(index + 1);
  }
}

/// Everything currently on disk, largest first.
final ValueNotifier<List<CacheEntry>> cacheEntriesNotifier = ValueNotifier([]);

/// How far a precache run has got, or null when none is running: (done, total).
final precacheProgressNotifier = ValueNotifier<(int, int)?>(null);

/// The cached files of one song, as a single row: its audio, its cover and its
/// lyrics are three files on disk, but one entry to the user.
class CachedSong {
  final MyAudioMetadata song;
  final CacheEntry? audio;
  final CacheEntry? cover;
  final CacheEntry? lyric;

  const CachedSong({required this.song, this.audio, this.cover, this.lyric});

  bool get hasAudio => audio != null;
  bool get hasCover => cover != null;
  bool get hasLyric => lyric != null;

  int get size => (audio?.size ?? 0) + (cover?.size ?? 0) + (lyric?.size ?? 0);

  List<CacheEntry> get files =>
      [audio, cover, lyric].whereType<CacheEntry>().toList();

  DateTime get modified {
    var newest = DateTime.fromMillisecondsSinceEpoch(0);
    for (final entry in files) {
      if (entry.modified.isAfter(newest)) {
        newest = entry.modified;
      }
    }
    return newest;
  }

  CachedSong withPart(CacheKind kind, CacheEntry entry) {
    return CachedSong(
      song: song,
      audio: kind == CacheKind.song ? entry : audio,
      cover: kind == CacheKind.cover ? entry : cover,
      lyric: kind == CacheKind.lyric ? entry : lyric,
    );
  }
}

/// Groups the raw cache files per song, largest first, so the cache view shows
/// one row per song with the parts that are actually on disk.
List<CachedSong> groupCacheBySong(List<CacheEntry> entries) {
  final bySong = <String, CachedSong>{};
  final order = <String>[];

  for (final entry in entries) {
    final song = entry.song;
    if (song == null) {
      continue;
    }
    final existing = bySong[song.id];
    if (existing == null) {
      bySong[song.id] = CachedSong(song: song).withPart(entry.kind, entry);
      order.add(song.id);
    } else {
      bySong[song.id] = existing.withPart(entry.kind, entry);
    }
  }

  final songs = [for (final id in order) bySong[id]!];
  songs.sort((a, b) => b.size.compareTo(a.size));
  return songs;
}

/// A metadata stand-in for a local audio file whose tags could not be read.
///
/// Returns null when the file is missing or empty, so a broken entry in a
/// scanned folder does not become a library row.
MyAudioMetadata? localPlaceholderSong(
  String path,
  DateTime modified, {
  DateTime? created,
}) {
  try {
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      return null;
    }
    final name = path.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    final title = dot > 0 ? name.substring(0, dot) : name;
    final song = MyAudioMetadata(
      AudioMetadata(title: title, duration: null),
      id: path,
      path: path,
      modified: modified,
      created: created,
    )..size = file.lengthSync();
    return song;
  } catch (_) {
    return null;
  }
}

class Library {
  MetadataDB? _metadataDB;

  Map<String, MyAudioMetadata> id2Song = {};
  List<MyAudioMetadata> songList = [];

  /// Local files left out of the library because their title/artist/album tags
  /// are incomplete. The metadata-completion tool still lists them; a later
  /// scan puts a completed file back into [songList].
  final List<MyAudioMetadata> incompleteTagSongs = [];

  /// Offline cached mode: keep only songs whose audio is already on disk. The
  /// metadata database still holds the full server library, so leaving the mode
  /// needs no resync.
  bool cachedOnly = false;

  final changeNotifier = ValueNotifier(0);

  File? _folderIdListFile;
  List<Folder> folderList = [];
  final folderListChangeNotifier = ValueNotifier(0);

  /// Local files the listener took out of the library. The file stays on
  /// disk, so a later scan would find it again; this set is what keeps it out
  /// until the user adds the folder anew or clears the exclusion.
  final Set<String> _excludedSongIds = {};
  File? _excludedSongsFile;

  /// Songs the listener chose to hide from normal library lists. Unlike a
  /// removed local file they stay on the source and in the metadata database,
  /// so a sync keeps recognising them and a later restore needs no refetch.
  /// The ids live per library scope, just like the metadata database.
  final Set<String> _hiddenSongIds = {};
  final List<MyAudioMetadata> hiddenSongList = [];
  final Map<String, MyAudioMetadata> hiddenId2Song = {};
  final hiddenChangeNotifier = ValueNotifier(0);

  bool canModify = false;

  /// Newest songs first, by the creation time of a local file or the `created`
  /// value a server reported: the home page's shelf, and the page it opens.
  List<MyAudioMetadata> get recentlyAddedSongList {
    final songs = List<MyAudioMetadata>.from(songList);
    songs.sort((a, b) {
      final aTime = a.created ?? a.modified ?? DateTime(1970);
      final bTime = b.created ?? b.modified ?? DateTime(1970);
      return bTime.compareTo(aTime);
    });
    return songs.take(30).toList();
  }

  Library() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _metadataDB = MetadataDB(
      openMetadataDB('${getLibraryScope(sourceType)}/metadata.db'),
    );
    if (isNotStreamSource) {
      _folderIdListFile = File(
        "${getFolderConfigPath(sourceType)}/folder_id_list.json",
      );
      initFile(_folderIdListFile!, true);
      _excludedSongsFile = File(
        "${getFolderConfigPath(sourceType)}/excluded_songs.json",
      );
      initFile(_excludedSongsFile!, false);
      try {
        final json = readJsonMapFileSync(_excludedSongsFile!);
        final ids = json['ids'];
        if (ids is List) {
          for (final id in ids) {
            if (id is String && id.isNotEmpty) {
              _excludedSongIds.add(id);
            }
          }
        }
      } catch (_) {
        // A missing exclusion file simply excludes nothing.
      }
    }
    _loadHiddenSongIds();
  }

  File get _hiddenSongsFile => File(
    '${appSupportDir.path}/${getLibraryScope(sourceType)}/hidden_songs.json',
  );

  void _loadHiddenSongIds() {
    try {
      final file = _hiddenSongsFile;
      if (!file.existsSync()) {
        return;
      }
      final raw = jsonDecode(file.readAsStringSync());
      final ids = raw is Map ? raw['ids'] : raw;
      if (ids is List) {
        for (final id in ids) {
          if (id is String && id.isNotEmpty) {
            _hiddenSongIds.add(id);
          }
        }
      }
    } catch (e) {
      logger.output('[library] load hidden songs: $e');
    }
  }

  Future<void> _saveHiddenSongIds() async {
    try {
      final file = _hiddenSongsFile;
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({'version': 1, 'ids': _hiddenSongIds.toList()}),
        flush: true,
      );
      await tmp.rename(file.path);
    } catch (e) {
      logger.output('[library] save hidden songs: $e');
    }
  }

  bool isHiddenSong(String id) => _hiddenSongIds.contains(id);

  /// Returns the shared object for a streamed song id. Hidden songs live in
  /// their own map, so a server fetch (random, search, playlist sync) cannot
  /// put them back into the visible library.
  MyAudioMetadata obtainStreamSong(
    String id,
    MyAudioMetadata Function() create,
  ) {
    if (_hiddenSongIds.contains(id)) {
      return hiddenId2Song.putIfAbsent(id, create);
    }
    return id2Song.putIfAbsent(id, create);
  }

  void _addHiddenSong(MyAudioMetadata song) {
    if (!hiddenId2Song.containsKey(song.id)) {
      hiddenSongList.add(song);
    } else {
      final index = hiddenSongList.indexWhere((item) => item.id == song.id);
      if (index >= 0) {
        hiddenSongList[index] = song;
      }
    }
    hiddenId2Song[song.id] = song;
  }

  /// Takes [songs] out of every normal library list without touching the
  /// source or the metadata database. A sync recognises their ids and keeps
  /// them in the hidden list instead of putting them back into the library.
  Future<void> hideSongs(Iterable<MyAudioMetadata> songs) async {
    final changed = <String>{};
    for (final song in songs) {
      if (_hiddenSongIds.add(song.id)) {
        changed.add(song.id);
      }
      _addHiddenSong(song);
      id2Song.remove(song.id);
      songList.removeWhere((item) => item.id == song.id);
      incompleteTagSongs.removeWhere((item) => item.id == song.id);
    }
    if (changed.isEmpty) {
      return;
    }
    // Open album/artist pages hold the objects from before the reclassify;
    // drop the hidden songs from them too so the page updates in place.
    for (final album in artistAlbumManager.albumList) {
      album.songList.removeWhere((song) => changed.contains(song.id));
    }
    for (final artist in artistAlbumManager.artistList) {
      final before = artist.songList.length;
      artist.songList.removeWhere((song) => changed.contains(song.id));
      if (artist.songList.length != before) {
        artist.changeNotifier.value++;
      }
    }
    await _saveHiddenSongIds();
    if (isNotStreamSource) {
      unawaited(_saveMetadata());
    }
    for (final folder in folderList) {
      unawaited(folder.hideSongs(changed));
    }
    artistAlbumManager.classify();
    playlistManager.resolveAfterLibraryLoad();
    history.removeSongs(changed);
    removeHiddenFromRandomSongs();
    _notifyViewChanged();
    hiddenChangeNotifier.value++;
  }

  /// Puts hidden songs back into the normal library lists. Their rows are
  /// still in the metadata database, so restoring needs no scan or download.
  Future<void> restoreHiddenSongs(Iterable<MyAudioMetadata> songs) async {
    final restoredIds = <String>{};
    final restored = <MyAudioMetadata>[];
    for (final song in songs) {
      if (!_hiddenSongIds.remove(song.id)) {
        continue;
      }
      restoredIds.add(song.id);
      hiddenId2Song.remove(song.id);
      hiddenSongList.removeWhere((item) => item.id == song.id);
      if (!id2Song.containsKey(song.id)) {
        id2Song[song.id] = song;
        songList.add(song);
        restored.add(song);
      }
    }
    if (restoredIds.isEmpty) {
      return;
    }
    await _saveHiddenSongIds();
    if (isNotStreamSource) {
      unawaited(_saveMetadata());
    }
    for (final folder in folderList) {
      await folder.restoreSongs(restoredIds);
    }
    artistAlbumManager.classify();
    playlistManager.resolveAfterLibraryLoad();
    if (restored.isNotEmpty) {
      unawaited(refreshRandomSongs(force: true));
    }
    _notifyViewChanged();
    hiddenChangeNotifier.value++;
  }

  void _notifyViewChanged() {
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  Future<bool> updateFolders(List<String> idList) async {
    bool needUpdate = false;
    if (idList.length == folderList.length) {
      for (int i = 0; i < idList.length; i++) {
        if (idList[i] != folderList[i].id) {
          needUpdate = true;
          break;
        }
      }
    } else {
      needUpdate = true;
    }

    if (!needUpdate) {
      return false;
    }

    List<Folder> newFolderList = [];
    for (int i = 0; i < idList.length; i++) {
      String id = idList[i];
      bool exist = false;
      for (final folder in folderList) {
        if (id == folder.id) {
          newFolderList.add(folder);
          exist = true;
          break;
        }
      }
      if (!exist) {
        newFolderList.add(await Folder.create(id, sourceType == .webdav));
      }
    }

    for (final folder in folderList) {
      if (newFolderList.contains(folder)) {
        continue;
      }
      folder.delete();
      layersManager.removeLayerIfNeed(folder);
    }

    folderList = newFolderList;
    await _folderIdListFile!.writeAsString(
      jsonEncode(folderList.map((e) => e.id).toList()),
    );

    folderListChangeNotifier.value++;
    return true;
  }

  Folder? getFolderById(String id) {
    for (final folder in folderList) {
      if (folder.id == id) {
        return folder;
      }
    }

    return null;
  }

  Future<void> initFolders() async {
    // must execute before loading metadata(set ios path)
    for (final id in await readJsonListFile(_folderIdListFile!)) {
      final folder = await Folder.from(id, sourceType == .webdav);
      folderList.add(folder);
    }
  }

  Future<void> load() async {
    if (isNotStreamSource) {
      await initFolders();
    }

    hiddenSongList.clear();
    hiddenId2Song.clear();
    var offset = 0;
    do {
      final rows = await (_metadataDB!.select(
        _metadataDB!.metadataItems,
      )..limit(1000, offset: offset)).get();

      if (rows.isEmpty) {
        break;
      }
      offset += rows.length;

      for (final row in rows) {
        if (sourceType == .local && _excludedSongIds.contains(row.id)) {
          continue;
        }
        final song = row.toMetadata();
        if (_hiddenSongIds.contains(row.id)) {
          _addHiddenSong(song);
          continue;
        }
        id2Song.putIfAbsent(row.id, () => song);
        songList.add(song);
      }

      if (songList.length == 1000 || songList.length % 10000 == 0) {
        changeNotifier.value++;
        layersManager.updateBackground();
      }
    } while (true);

    canModify = true;
    changeNotifier.value++;
    layersManager.updateBackground();

    if (sourceType == .local) {
      await _restoreCreatedTimes();
    } else {
      await _restoreServerCreatedTimes();
    }

    for (final folder in folderList) {
      await folder.load();
    }

    await _accumulateCache();

    if (cachedOnly) {
      songList.removeWhere((song) => !song.cacheExist);
      changeNotifier.value++;
    }

    // Warm the playlist-level lists (a few hundred songs at most) so the media
    // session has artwork and lyrics ready without the user asking. Phones only:
    // it exists for what a head unit shows, and a desktop has nothing to feed.
    // Idempotent, so it costs nothing the second time round.
    if (isMobile &&
        isStreamSource &&
        !cachedOnly &&
        autoCachePlaylistsNotifier.value) {
      unawaited(precachePlaylists());
    }
  }

  /// A server's `created` value is not part of the metadata database either;
  /// restore it from the file written during the last sync, so sorting by added
  /// time still works after the app is restarted.
  Future<void> _restoreServerCreatedTimes() async {
    await serverCreatedTimes.ensureLoaded();
    for (final song in [...songList, ...hiddenSongList]) {
      song.created ??= serverCreatedTimes.at(song.id);
    }
  }

  /// "Added time" is not part of the metadata database. Restore it from the
  /// creation-time cache written during the last scan, then resolve whatever is
  /// still unknown in the background, so an existing library sorts correctly
  /// without a manual rescan. Songs that stay unresolved fall back to their
  /// modified time in the comparator.
  Future<void> _restoreCreatedTimes() async {
    String pathOf(MyAudioMetadata song) =>
        Platform.isIOS ? revertIOSPath(song.id) : song.id;

    void apply(Map<String, DateTime> times) {
      if (times.isEmpty) {
        return;
      }
      var changed = false;
      for (final song in [...songList, ...hiddenSongList]) {
        if (song.created == null) {
          final time = times[pathOf(song)];
          if (time != null) {
            song.created = time;
            changed = true;
          }
        }
      }
      // The album timeline groups by these times, so it has to hear about the
      // asynchronous fill-in; without this it kept showing only the songs whose
      // times were already cached.
      if (changed) {
        changeNotifier.value++;
      }
    }

    apply(await fileCreationTimes.cached());

    final unknown = [
      for (final song in [...songList, ...hiddenSongList])
        if (song.created == null) pathOf(song),
    ];
    if (unknown.isEmpty) {
      return;
    }

    unawaited(
      fileCreationTimes.resolve(unknown).then((times) {
        apply(times);
      }),
    );
  }

  /// Resolves the local added times that are still unknown, in the background.
  ///
  /// The listening report asks for this when it opens on a local library: the
  /// album timeline must not wait for the next full scan to have dates.
  Future<void> ensureCreatedTimes() async {
    if (sourceType != .local) {
      return;
    }
    await _restoreCreatedTimes();
  }

  Future<void> _accumulateCache() async {
    final entries = <CacheEntry>[];
    var totalBytes = 0;
    int totalOf() => totalBytes;

    // Cache files are named md5(song id) / md5(cover id), so map them back to
    // the songs: a cover belongs to every song that uses it, and the first one
    // is the row it is shown on (the total is still counted once).
    final byHash = <String, MyAudioMetadata>{};
    final byCover = <String, MyAudioMetadata>{};
    for (final song in songList) {
      byHash.putIfAbsent(
        md5.convert(utf8.encode(song.id)).toString(),
        () => song,
      );
      final coverId = song.picture.id;
      if (coverId.isNotEmpty) {
        byCover.putIfAbsent(
          md5.convert(utf8.encode(coverId)).toString(),
          () => song,
        );
      }
    }

    Future<void> collect(
      String dirPath,
      CacheKind kind, [
      Map<String, MyAudioMetadata>? index,
    ]) async {
      final dir = Directory(dirPath);
      if (!await dir.exists()) {
        return;
      }
      final lookup = index ?? byHash;
      await for (final file in dir.list()) {
        if (file is! File || file.path.endsWith('.part')) {
          continue;
        }
        final stat = await file.stat();
        totalBytes += stat.size;
        final name = file.path.substring(
          file.path.lastIndexOf(Platform.pathSeparator) + 1,
        );
        entries.add(
          CacheEntry(
            kind: kind,
            path: file.path,
            size: stat.size,
            modified: stat.modified,
            song: lookup[name],
          ),
        );
      }
    }

    await collect(getCachesPath(sourceType), CacheKind.song);
    await collect(getPicturesPath(sourceType), CacheKind.cover, byCover);
    await collect(getLrcPath(sourceType), CacheKind.lyric);

    // And the lists themselves: the database the library, artist, album and
    // playlist pages are built from, plus the sidecars holding a playlist's
    // songs, the folder list and the servers' added times. Opening a list reads
    // these; the server is only asked during a sync.
    final sourceDir = Directory('${appSupportDir.path}/${sourceType.name}');
    // The library files of a streamed source sit one directory deeper, in a
    // folder per server (`<kind>/<server>/metadata.db`). Cache folders are
    // already collected above and are not walked again here.
    const cacheFolders = {'pictures', 'caches', 'lyrics'};
    final sourceDirs = <Directory>[sourceDir];
    if (await sourceDir.exists()) {
      await for (final entity in sourceDir.list()) {
        final name = entity.path.substring(
          entity.path.lastIndexOf(Platform.pathSeparator) + 1,
        );
        if (entity is Directory && !cacheFolders.contains(name)) {
          sourceDirs.add(entity);
        }
      }
    }
    for (final dir in sourceDirs) {
      if (!await dir.exists()) {
        continue;
      }
      await for (final file in dir.list()) {
        if (file is! File) {
          continue;
        }
        final name = file.path.substring(
          file.path.lastIndexOf(Platform.pathSeparator) + 1,
        );
        // `metadata.db` is a SQLite database: its write-ahead files belong to it.
        if (name.startsWith('metadata.db') || name == 'created_times.json') {
          if (file.path.endsWith('.part')) {
            continue;
          }
          final stat = await file.stat();
          totalBytes += stat.size;
          entries.add(
            CacheEntry(
              kind: CacheKind.list,
              path: file.path,
              size: stat.size,
              modified: stat.modified,
            ),
          );
        }
      }
    }
    await collect(getPlaylistConfigPath(sourceType), CacheKind.list);
    await collect(getFolderConfigPath(sourceType), CacheKind.list);

    entries.sort((a, b) => b.size.compareTo(a.size));
    cacheEntriesNotifier.value = entries;
    cacheSizeNotifier.value = totalOf() / (1024 * 1024);
  }

  /// Removes a single cached file and keeps the song's state in sync.
  Future<void> refreshCache() => _accumulateCache();

  /// Merges songs fetched straight from the server into the library: a song
  /// the last sync missed joins the list itself (so the recently-added shelf
  /// and its page show it), and its added time is remembered the way a sync
  /// would. Known songs only have their dynamic fields refreshed by the
  /// client; their list entry is untouched.
  Future<void> mergeFreshSongs(List<MyAudioMetadata> songs) async {
    final newSongs = <MyAudioMetadata>[];
    for (final song in songs) {
      if (!songList.contains(song)) {
        songList.insert(0, song);
        newSongs.add(song);
      }
      if (song.created != null) {
        serverCreatedTimes.record(song.id, song.created);
      }
    }
    if (newSongs.isEmpty) {
      return;
    }
    unawaited(serverCreatedTimes.flush());
    if (isStreamSource) {
      // The metadata database is what the next launch reads; without this the
      // merged songs would be gone again until the next full sync.
      try {
        await _saveBatchMetadata(newSongs);
      } catch (e) {
        logger.output('[library] merge fresh songs: $e');
      }
    }
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  /// Trims the cache back under [cacheLimitGbNotifier] by dropping the least
  /// recently written cached songs first. The song that is playing now is kept
  /// even if it is the oldest entry.
  Future<void> enforceCacheLimit({String? protectedSongId}) async {
    final limitGb = cacheLimitGbNotifier.value;
    if (limitGb <= 0) {
      return;
    }
    final limitMb = (limitGb * 1024).toDouble();
    if (cacheSizeNotifier.value <= limitMb) {
      return;
    }
    if (cacheEntriesNotifier.value.isEmpty) {
      await _accumulateCache();
    }
    final candidates =
        cacheEntriesNotifier.value
            .where((entry) => entry.kind == CacheKind.song)
            .toList()
          ..sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in candidates) {
      if (cacheSizeNotifier.value <= limitMb) {
        break;
      }
      if (protectedSongId != null && entry.song?.id == protectedSongId) {
        continue;
      }
      await deleteCacheEntry(entry);
    }
  }

  Future<void> deleteCacheEntry(CacheEntry entry) async {
    final file = File(entry.path);
    if (await file.exists()) {
      final size = await file.length();
      await file.delete();
      cacheSizeNotifier.value = (cacheSizeNotifier.value - size / (1024 * 1024))
          .clamp(0, double.infinity);
    }
    if (entry.kind == CacheKind.song) {
      entry.song?.cacheExist = false;
    } else if (entry.kind == CacheKind.lyric) {
      entry.song?.parsedLyrics = null;
    } else if (entry.kind == CacheKind.list) {
      _forgetSyncIfListsAreGone(entry);
    }
    await _accumulateCache();
  }

  /// The metadata database is what a streamed source shows at launch; with it
  /// gone the app must fetch again, and that is exactly what the marker file
  /// `synced.keep` suppresses. Dropping this file has to drop the marker with
  /// it, or the next launch would come up with an empty library instead.
  void _forgetSyncIfListsAreGone(CacheEntry entry) {
    final name = entry.fileName;
    final isTheLibrary =
        name.startsWith('metadata.db') || name.startsWith('created_times');
    if (!isTheLibrary) {
      return;
    }

    final marker = File(getSyncedFilePath(sourceType));
    if (marker.existsSync()) {
      marker.deleteSync();
    }
  }

  /// Removes every cached file of one song - its audio, cover and lyrics - as
  /// one action, since the cache view shows them as a single row.
  Future<void> deleteCachedSong(CachedSong cached) async {
    for (final entry in cached.files) {
      final file = File(entry.path);
      if (await file.exists()) {
        final size = await file.length();
        await file.delete();
        cacheSizeNotifier.value =
            (cacheSizeNotifier.value - size / (1024 * 1024)).clamp(
              0,
              double.infinity,
            );
      }
      if (entry.kind == CacheKind.song) {
        entry.song?.cacheExist = false;
      } else if (entry.kind == CacheKind.lyric) {
        entry.song?.parsedLyrics = null;
      } else if (entry.kind == CacheKind.list) {
        _forgetSyncIfListsAreGone(entry);
      }
    }

    // The downscaled copy belongs to the cover it was made from.
    final cover = cached.cover;
    if (cover != null) {
      final small = File(mediaArt.targetPathFor(cover.path));
      if (await small.exists()) {
        await small.delete();
      }
    }

    await _accumulateCache();
  }

  /// Removes one song's cached lyric, leaving its audio and cover in place.
  ///
  /// The lyric cache is what a streamed source keeps when the user replaces a
  /// line-level LRC with a TTML; deleting it here makes the next play refetch.
  Future<void> deleteCachedLyrics(MyAudioMetadata song) async {
    final path = song.lrcPath;
    if (path == null || path.isEmpty) {
      return;
    }
    final file = File(path);
    if (await file.exists()) {
      final size = await file.length();
      await file.delete();
      cacheSizeNotifier.value = (cacheSizeNotifier.value - size / (1024 * 1024))
          .clamp(0, double.infinity);
    }
    song.parsedLyrics = null;
    await _accumulateCache();
  }

  /// Fetches the artwork and lyrics of [songs] and writes the downscaled cover
  /// copies the media session publishes.
  ///
  /// Idempotent: a cover already on disk and lyrics already parsed are skipped,
  /// so repeating a run - or running it over a list that overlaps an earlier
  /// one - costs nothing.
  Future<void> precacheSongs(Iterable<MyAudioMetadata> songs) async {
    // Only a streamed source has something to cache: local covers are read
    // from the files themselves and there is no audio to keep offline.
    if (!isStreamSource) {
      return;
    }
    final list = songs.toList();
    if (list.isEmpty) {
      return;
    }
    precacheProgressNotifier.value = (0, list.length);
    try {
      for (var i = 0; i < list.length; i++) {
        final song = list[i];
        try {
          if (!song.picture.isLoaded) {
            await loadPictureSafe(song.picture);
          }
          await setParsedLyrics(song);
          final path = song.picture.path;
          if (path.isNotEmpty && File(path).existsSync()) {
            await mediaArt.smallFor(path);
          }
        } catch (e) {
          logger.output('[cache] precache failed for ${song.id}: $e');
        }
        precacheProgressNotifier.value = (i + 1, list.length);
      }
    } finally {
      precacheProgressNotifier.value = null;
      await _accumulateCache();
    }
  }

  /// The default precache: the songs of the playlists, favourites included -
  /// a few hundred at most - so playing from a list needs no waiting. Run after
  /// a sync; the whole library is only cached when the user asks for it.
  Future<void> precachePlaylists() async {
    final songs = <MyAudioMetadata>{};
    for (final playlist in playlistManager.playlists) {
      songs.addAll(playlist.songList);
    }
    if (songs.isEmpty) {
      return;
    }
    await precacheSongs(songs);
  }

  /// Songs whose audio is being fetched right now. Playback and a batch
  /// download share the same fetch instead of writing the same `.part` twice.
  final Map<String, Future<bool>> _cacheInFlight = {};

  /// Downloads one song's audio into the offline cache.
  ///
  /// Returns true when the song is on disk afterwards. [cancelToken] aborts the
  /// request; the partial file is deleted, so a later retry starts from the
  /// beginning rather than resuming.
  Future<bool> tryAddCache(MyAudioMetadata song, {CancelToken? cancelToken}) {
    if (sourceType == .local || song.cacheExist) {
      return Future.value(true);
    }
    final running = _cacheInFlight[song.id];
    if (running != null) {
      return running;
    }
    final task = _downloadSongToCache(song, cancelToken);
    _cacheInFlight[song.id] = task;
    unawaited(
      task
          .then<void>((_) {}, onError: (Object _, StackTrace _) {})
          .whenComplete(() => _cacheInFlight.remove(song.id)),
    );
    return task;
  }

  Future<bool> _downloadSongToCache(
    MyAudioMetadata song,
    CancelToken? cancelToken,
  ) async {
    final savePath = "${song.cachePath!}.part";
    var success = false;

    // iOS only: request background execution time so the download is not
    // suspended halfway when the app is backgrounded.
    final backgroundTask = await BackgroundTaskService.begin();
    try {
      if (sourceType == .webdav) {
        success =
            await webdavClient?.download(
              remotePath: song.path!,
              localPath: savePath,
              cancelToken: cancelToken,
            ) ??
            false;
      } else {
        success =
            await streamClient?.downloadSong(
              song.id,
              savePath,
              cancelToken: cancelToken,
            ) ??
            false;
      }
      final tmp = File(savePath);
      if (await tmp.exists()) {
        if (success) {
          cacheSizeNotifier.value += await tmp.length() / (1024 * 1024);
          await tmp.rename(song.cachePath!);
          song.cacheExist = true;
          changeNotifier.value++;
          unawaited(enforceCacheLimit(protectedSongId: song.id));
        }
      }
      return success;
    } finally {
      // A failed or canceled download leaves a fragment behind. Without resume
      // support it is useless, and the cache view must not have to explain it.
      final tmp = File(savePath);
      if (!success && await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      await BackgroundTaskService.end(backgroundTask);
    }
  }

  Future<void> clearCache() async {
    Directory cacheDir = Directory(getCachesPath(sourceType));
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }

    cacheSizeNotifier.value = 0;
    cacheEntriesNotifier.value = [];
    for (final song in library.id2Song.values) {
      song.cacheExist = false;
    }
  }

  Future<void> clearPicture() async {
    Directory pictureDir = Directory(getPicturesPath(sourceType));
    if (await pictureDir.exists()) {
      await pictureDir.delete(recursive: true);
    }
    pictureLoadScheduler.clear();
    mediaArt.clear();
    for (final picture in globalPictureList) {
      picture.reset();
    }

    final imageCache = PaintingBinding.instance.imageCache;
    imageCache.clear();
    imageCache.clearLiveImages();
  }

  Future<void> clearLrcCache() async {
    Directory cacheDir = Directory(getLrcPath(sourceType));
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
    for (final song in library.id2Song.values) {
      song.parsedLyrics = null;
    }
  }

  Future<void> _saveMetadata() async {
    final db = _metadataDB!;

    // A save rewrites every row from the in-memory songs. After a rescan those
    // objects can be fresh ones, whose play count and last-played are zero -
    // writing them as they are wiped the listening history on every scan.
    // Carry the stored values over first.
    final stored = await db.select(db.metadataItems).get();
    final stats = {
      for (final row in stored) row.id: (row.playCount, row.lastPlayed),
    };
    final allSongs = [...songList, ...hiddenSongList];
    for (final song in allSongs) {
      final saved = stats[song.id];
      if (saved == null) {
        continue;
      }
      if (song.playCount < saved.$1) {
        song.playCount = saved.$1;
      }
      if (saved.$2 != null) {
        final savedAt = DateTime.fromMillisecondsSinceEpoch(saved.$2!);
        if (song.lastPlayed == null || savedAt.isAfter(song.lastPlayed!)) {
          song.lastPlayed = savedAt;
        }
      }
    }

    await db.transaction(() async {
      await db.delete(db.metadataItems).go();

      await db.batch((batch) {
        batch.insertAll(
          db.metadataItems,
          allSongs.map((e) => e.toCompanion()).toList(),
        );
      });
    });
  }

  Future<void> _saveBatchMetadata(List<MyAudioMetadata> songs) async {
    final db = _metadataDB!;
    await db.transaction(() async {
      await db.batch((batch) {
        batch.insertAll(
          db.metadataItems,
          songs.map((e) => e.toCompanion()).toList(),
        );
      });
    });
  }

  Future<void> _clearMetadata() async {
    final db = _metadataDB!;
    db.transaction(() async {
      await db.delete(db.metadataItems).go();
    });
  }

  Future<void> updatePlayCount(MyAudioMetadata song) async {
    final db = _metadataDB!;
    final updated =
        await (db.update(
          db.metadataItems,
        )..where((t) => t.id.equals(song.id))).write(
          MetadataItemsCompanion(
            playCount: Value(song.playCount),
            lastPlayed: Value(song.lastPlayed!.millisecondsSinceEpoch),
          ),
        );
    // The row can be missing - a library that was never saved, or a song played
    // before its scan finished. Writing the whole row keeps the play count and
    // the "last played" from being dropped on the floor.
    if (updated == 0) {
      await db
          .into(db.metadataItems)
          .insertOnConflictUpdate(song.toCompanion());
    }
  }

  Future<void> updateLyricsTimeOffset(MyAudioMetadata song) async {
    final db = _metadataDB!;
    await (db.update(
      db.metadataItems,
    )..where((t) => t.id.equals(song.id))).write(
      MetadataItemsCompanion(lyricsTimeOffset: Value(song.lyricsTimeOffset)),
    );
  }

  Future<void> updateMetadata(MyAudioMetadata song) async {
    final db = _metadataDB!;
    await (db.update(
      db.metadataItems,
    )..where((t) => t.id.equals(song.id))).write(
      MetadataItemsCompanion(
        title: Value(song.title),
        artist: Value(song.artist),
        album: Value(song.album),
        // The album artist belongs to the tags the editor and the scraper
        // write; without it here the value lived only in memory and was gone
        // after a restart.
        albumArtist: Value(song.albumArtist),
        genre: Value(song.genre),
        lyrics: Value(song.lyrics),
        year: Value(song.year),
        track: Value(song.track),
        disc: Value(song.disc),
      ),
    );
  }

  /// Moves one song's stored row to its new id, in one transaction.
  ///
  /// Renaming a file changes a local song's identity (its path is the id), so
  /// the row cannot simply be updated by its old key: the new row is written
  /// with everything the song carries, and the old one removed. Both happen in
  /// one transaction so a failure leaves exactly one of them behind.
  Future<void> applyRename(MyAudioMetadata song, String oldId) async {
    if (song.id == oldId) {
      return;
    }
    final db = _metadataDB!;
    await db.transaction(() async {
      await db
          .into(db.metadataItems)
          .insertOnConflictUpdate(song.toCompanion());
      await (db.delete(
        db.metadataItems,
      )..where((t) => t.id.equals(oldId))).go();
    });
  }

  /// Moves a stored row from one id to another, copying every column.
  ///
  /// Used by the startup recovery of an interrupted file move, which runs
  /// before the library itself is loaded and so has no song object to write.
  Future<void> renameStoredRow(String fromId, String toId) async {
    if (fromId == toId) {
      return;
    }
    final db = _metadataDB!;
    await db.transaction(() async {
      final rows = await (db.select(
        db.metadataItems,
      )..where((t) => t.id.equals(fromId))).get();
      if (rows.isEmpty) {
        return;
      }
      final row = rows.first;
      await db
          .into(db.metadataItems)
          .insertOnConflictUpdate(
            row.toCompanion(true).copyWith(id: Value(toId)),
          );
      await (db.delete(
        db.metadataItems,
      )..where((t) => t.id.equals(fromId))).go();
    });
  }

  void shuffle() {
    songList.shuffle();
    update();
  }

  void update() {
    lyricIndex.schedule();
    changeNotifier.value++;
    layersManager.updateBackground();
    if (isNotStreamSource) {
      _saveMetadata();
    }
  }

  /// Whether [id] names a local file the user removed from the library.
  ///
  /// A scan keeps skipping it, so anything that presents "what a sync will add"
  /// has to skip it too or it will be offered as new on every visit.
  bool isExcludedSong(String id) =>
      sourceType == .local && _excludedSongIds.contains(id);

  /// Takes a local song out of the library without touching its file. The id
  /// is remembered, so a scan of the same folder does not put it back.
  Future<void> removeSongFromLibrary(MyAudioMetadata song) async {
    if (sourceType == .local) {
      _excludedSongIds.add(song.id);
      try {
        _excludedSongsFile?.writeAsStringSync(
          jsonEncode({'ids': _excludedSongIds.toList()}),
        );
      } catch (e) {
        logger.output('[library] save exclusions: $e');
      }
    }
    final db = _metadataDB;
    if (db != null) {
      await (db.delete(
        db.metadataItems,
      )..where((t) => t.id.equals(song.id))).go();
    }
    unawaited(lyricIndex.removeSong(song.id));
    songList.remove(song);
    id2Song.remove(song.id);
    // The song is gone from the library, so it must not linger in a playlist
    // or the favourites list. This also clears its stored id for good.
    await playlistManager.forgetSong(song);
    artistAlbumManager.updateNotifier.value++;
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  void _syncNotify() {
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  Future<MyAudioMetadata?> _parseMetadataIfNeed(
    String id,
    String path,
    DateTime modified, {
    DateTime? created,
  }) async {
    if (sourceType == .local && _excludedSongIds.contains(id)) {
      return null;
    }
    MyAudioMetadata? song = library.id2Song[id] ?? hiddenId2Song[id];
    // A song stored before its tags could be read (or read by a build whose
    // native tag reader missed an ID3v2.4 file) stays "incomplete" forever
    // because the modified-time shortcut skips it. Repair those once.
    final needsTagRepair =
        sourceType == .local && song != null && songHasMissingTags(song);

    if (needsTagRepair ||
        (song?.modified?.difference(modified).inSeconds.abs() ?? 2) > 1) {
      String readPath = path;
      Map<String, String>? headers;
      bool isWebdav = path.startsWith('http://') || path.startsWith('https://');
      if (isWebdav) {
        final tmpPath = await covertToRedirectPathIfNeed(path);
        if (tmpPath == null) {
          headers = webdavClient?.headers;
          // The id is a decoded URL; the tag reader parses it as a URL, so a
          // `#` or `?` in a file name has to be encoded first.
          readPath = WebDavClient.encodeRemoteUrl(path);
        } else {
          readPath = tmpPath;
        }
      }
      AudioMetadata? tmp;
      try {
        tmp = sourceType == .local
            ? await readLocalAudioMetadata(readPath)
            : await readMetadataAsync(readPath, false, headers: headers);
      } catch (e) {
        logger.output("$path: $e");
      }

      if (tmp != null) {
        final previous = library.id2Song[id] ?? hiddenId2Song[id];
        song = MyAudioMetadata(
          tmp,
          id: id,
          path: path,
          modified: modified,
          created: created,
        );
        // Re-reading the tags must not reset what the listener has already
        // done with the song.
        if (previous != null) {
          song.playCount = previous.playCount;
          song.lastPlayed = previous.lastPlayed;
        }
      } else if (sourceType == .local) {
        // A readable-to-the-filesystem music file whose tags could not be read
        // used to be dropped silently, so the scan offered it as "new" forever.
        // A file that already had tags keeps them (a transient read failure
        // must not rename it); a new one gets a file-name title, and its old
        // modified time is kept so the next scan tries the tags again.
        song =
            library.id2Song[id] ??
            localPlaceholderSong(path, modified, created: created);
      } else {
        song = null;
      }
    }
    if (song != null) {
      // Local libraries can leave very short clips out entirely.
      if (sourceType == .local &&
          skipShortAudioNotifier.value &&
          song.duration != null &&
          song.duration!.inSeconds > 0 &&
          song.duration!.inSeconds < minAudioSecondsNotifier.value) {
        library.id2Song.remove(id);
        return null;
      }
      // Fill in the local "added time" even when the metadata itself did not
      // change, so sorting by added time also works for a library that was
      // already scanned before this key existed.
      if (song.created == null) {
        song.created = created;
      }
      // A song read before the size column existed has none yet; stat the file
      // once so album and artist sizes are complete.
      if (song.size == null && sourceType == .local) {
        try {
          song.size = File(song.path!).lengthSync();
        } catch (_) {}
      }
      library.id2Song[id] = song;
    } else {
      library.id2Song.remove(id);
    }
    return song;
  }

  Future<void> sync() async {
    canModify = false;

    switch (sourceType) {
      case .local:
      case .webdav:
        if (sourceType == .local) {
          incompleteTagSongs.clear();
        }
        Map<String, DateTime> pathAndModified = {};
        Map<String, DateTime> pathAndCreated = {};

        final updateCount = sourceType == .local ? 1000 : 25;

        for (final folder in folderList) {
          folder.songList.clear();
          folder.changeNotifier.value++;
          await folder.setFileAndModified();
          pathAndModified.addAll(folder.pathAndModified);
          pathAndCreated.addAll(folder.pathAndCreated);
        }
        // A scan that found no files must not wipe a library that is there.
        // An unavailable SD card, a storage permission that has not been
        // granted yet or a folder list that did not load all look exactly like
        // "the user deleted every song"; keeping the library and trying again
        // on the next sync is the safe reading.
        if (pathAndModified.isEmpty &&
            songList.isNotEmpty &&
            folderList.isNotEmpty) {
          logger.output(
            '[library] scan found no files, keeping the current library',
          );
          canModify = true;
          return;
        }

        // Reading tags is per file and both I/O and CPU bound; a fixed six
        // workers left most cores idle during a first local scan.
        final pool = Pool(Platform.numberOfProcessors.clamp(4, 12));

        final tasks = <Future>[];

        Set<String> validId = {};
        final validHiddenId = <String>{};
        final hiddenTmp = <String, MyAudioMetadata>{};

        Future<void> syncOne(
          String id,
          String path,
          DateTime modified, {
          DateTime? created,
        }) async {
          final song = await _parseMetadataIfNeed(
            id,
            path,
            modified,
            created: created,
          );
          if (song != null) {
            if (_hiddenSongIds.contains(id)) {
              validHiddenId.add(id);
              hiddenTmp[id] = song;
              if (hiddenTmp.length % updateCount == 0) {
                _syncNotify();
              }
              return;
            }
            if (sourceType == .local &&
                skipIncompleteTagsNotifier.value &&
                songHasMissingTags(song)) {
              // Not in the library, but visible to the metadata-completion tool.
              incompleteTagSongs.add(song);
              return;
            }
            validId.add(id);
            songList.add(song);
            if (validId.length % updateCount == 0) {
              _syncNotify();
            }
          }
        }

        final songIdList = songList.map((e) => e.id).toList();
        songList.clear();

        changeNotifier.value++;

        for (final id in songIdList) {
          String path = id;

          DateTime? modified;
          DateTime? created;
          if (sourceType == .local) {
            if (Platform.isIOS) {
              path = revertIOSPath(path);
            }
            modified = pathAndModified.remove(path);
            created = pathAndCreated.remove(path);
          } else {
            if (webdavClient != null) {
              final relative = path.substring(
                webdavClient!.cleanBaseUrl.length,
              );
              modified = pathAndModified.remove(relative);
              created = pathAndCreated.remove(relative);
            }
          }

          if (modified != null) {
            tasks.add(
              pool.withResource(() async {
                await syncOne(id, path, modified!, created: created);
              }),
            );
          }
        }

        await Future.wait(tasks);

        for (final entry in pathAndModified.entries) {
          String path = entry.key;
          String id = path;
          if (sourceType == .webdav) {
            path = webdavClient!.cleanBaseUrl + path;
            id = path;
          } else if (Platform.isIOS) {
            id = convertIOSPath(path);
          }
          final created = pathAndCreated.remove(entry.key);
          tasks.add(
            pool.withResource(
              () => syncOne(id, path, entry.value, created: created),
            ),
          );
        }

        await Future.wait(tasks);

        await pool.close();

        id2Song.removeWhere((id, song) => !validId.contains(id));

        // Rebuild the hidden songs from what the scan actually found: a hidden
        // file that vanished from the folder or server drops out too.
        final hiddenChanges = _hiddenSongIds
            .where((id) => !validHiddenId.contains(id))
            .toList();
        if (hiddenChanges.isNotEmpty) {
          _hiddenSongIds.removeAll(hiddenChanges);
        }
        hiddenSongList
          ..clear()
          ..addAll(hiddenTmp.values);
        hiddenId2Song
          ..clear()
          ..addAll(hiddenTmp);
        if (hiddenChanges.isNotEmpty) {
          await _saveHiddenSongIds();
        }
        hiddenChangeNotifier.value++;

        if (sourceType == .webdav) {
          // "Added time" is not stored in the metadata database; keep the
          // server's creationdate in the same file the stream sources use so a
          // restart still sorts by it.
          await serverCreatedTimes.ensureLoaded();
          for (final song in songList) {
            serverCreatedTimes.record(song.id, song.created);
          }
          unawaited(serverCreatedTimes.flush());
        }

        for (final folder in folderList) {
          await folder.sync();
          folder.clearPathAndModified();
        }

        await _saveMetadata();
      default:
        Map<String, MyAudioMetadata> id2SongTmp = {};

        // feiniu does not contain playcount field, we keep it.
        if (sourceType == .feiniu) {
          id2SongTmp = Map.fromEntries([
            ...id2Song.entries.where((entry) => entry.value.playCount > 0),
            ...hiddenId2Song.entries.where(
              (entry) => entry.value.playCount > 0,
            ),
          ]);
        }

        hiddenId2Song.clear();
        hiddenSongList.clear();
        final hiddenTmp = <String, MyAudioMetadata>{};
        final hiddenSeenOnServer = <String>{};
        id2Song.clear();
        songList.clear();

        await _clearMetadata();

        int songCount = await streamClient?.getSongCount() ?? 0;

        int nextIndex = 0;
        final results = <int, List<MyAudioMetadata>>{};

        final pool = Pool(6);
        final tasks = <Future>[];
        final batchSize = 1000;
        for (int i = 0; i * batchSize < songCount; i++) {
          tasks.add(
            pool.withResource(() async {
              final songs =
                  await streamClient?.getSongs(batchSize, i * batchSize) ?? [];

              results[i] = songs;

              while (results.containsKey(nextIndex)) {
                final songs = results.remove(nextIndex)!;

                if (sourceType == .feiniu) {
                  for (final song in songs) {
                    song.playCount = id2SongTmp[song.id]?.playCount ?? 0;
                    song.lastPlayed = id2SongTmp[song.id]?.lastPlayed;
                  }
                }
                for (final song in songs) {
                  if (_hiddenSongIds.contains(song.id)) {
                    // The server still has it, but the listener hid it: keep
                    // its metadata in the hidden list instead of the library.
                    id2Song.remove(song.id);
                    hiddenTmp[song.id] = song;
                    hiddenSeenOnServer.add(song.id);
                  } else {
                    songList.add(song);
                  }
                }

                for (final song in songs) {
                  serverCreatedTimes.record(song.id, song.created);
                }
                unawaited(serverCreatedTimes.flush());

                await _saveBatchMetadata(songs);

                if (songList.length == batchSize ||
                    songList.length % 10000 == 0) {
                  _syncNotify();
                }

                nextIndex++;
              }
            }),
          );
        }
        await Future.wait(tasks);
        await pool.close();

        hiddenSongList
          ..clear()
          ..addAll(hiddenTmp.values);
        hiddenId2Song
          ..clear()
          ..addAll(hiddenTmp);
        final vanished = _hiddenSongIds
            .where((id) => !hiddenSeenOnServer.contains(id))
            .toList();
        if (vanished.isNotEmpty) {
          _hiddenSongIds.removeAll(vanished);
          await _saveHiddenSongIds();
        }
        hiddenChangeNotifier.value++;
    }

    canModify = true;
    _syncNotify();

    // What was just written is what the cache view reports.
    await _accumulateCache();
  }
}
