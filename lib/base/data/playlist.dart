import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/data/single_flight.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/layer/layers_manager.dart';

final playlistManager = PlaylistManager();

class PlaylistManager {
  late File _playlistsFile;

  List<Playlist> playlists = [];
  Map<String, Playlist> playlistMap = {};
  ValueNotifier<int> updateNotifier = ValueNotifier(0);

  /// Which source the playlists in memory were built for. A playlist's song
  /// file and its server identity belong to one source, so after a switch the
  /// old objects must not be reused - that is how a stream home page ended up
  /// showing local playlist names (and the other way round).
  String? _builtForKey;

  /// Coalesces concurrent refreshes: the loader's background refresh and a
  /// manual sync must not walk the same playlists at once.
  final _syncFlight = SingleFlight();

  PlaylistManager() {
    addPlaylist(Playlist(name: 'Favorite'));
  }

  String get _sourceKey =>
      '${sourceType.name}:${streamClient?.baseUrl ?? ''}';

  /// Clears the in-memory list when the active source (or server) is not the
  /// one the playlists were built for. Files are untouched: the new source's
  /// own list is read right after this.
  void _rebuildForSource() {
    final key = _sourceKey;
    if (_builtForKey == key) {
      return;
    }
    _builtForKey = key;
    playlists.clear();
    playlistMap.clear();
    addPlaylist(Playlist(name: 'Favorite'));
    updateNotifier.value++;
  }

  Future<void> _prepareForLoad() async {
    _rebuildForSource();
    _playlistsFile = File(
      "${getPlaylistConfigPath(sourceType)}/lain_playlists.json",
    );
    initFile(_playlistsFile, true);

    final contentList = await readJsonListFile(_playlistsFile);
    for (final content in contentList) {
      if (isNotStreamSource) {
        final playlist = Playlist(name: content);
        addPlaylist(playlist);
      } else {
        final playlist = Playlist(name: content['name'], id: content['id']);
        addPlaylist(playlist);
      }
    }
    updateNotifier.value++;
  }

  Future<void> _prepareForSync() async {
    _rebuildForSource();
    _playlistsFile = File(
      "${getPlaylistConfigPath(sourceType)}/lain_playlists.json",
    );
    initFile(_playlistsFile, true);
    if (isStreamSource) {
      final tmpPlaylist = await streamClient?.getPlaylists();
      for (final playlist in tmpPlaylist ?? <Playlist>[]) {
        if (playlist.name == '_lain_play_queue_') {
          streamClient?.deletePlaylist(playlist.id!);
          continue;
        }
        if (playlistMap[playlist.name] == null) {
          addPlaylist(playlist);
        }
        playlistMap[playlist.name]!.id = playlist.id;
      }
      // A playlist deleted on the server is gone from the list here too; the
      // favourites list is built locally and always stays.
      final keep = {for (final p in tmpPlaylist ?? <Playlist>[]) p.name};
      final stale = [
        for (final p in playlists)
          if (!p.isFavorite && !keep.contains(p.name)) p,
      ];
      for (final p in stale) {
        playlists.remove(p);
        playlistMap.remove(p.name);
      }
      update();
    } else {
      final contentList = await readJsonListFile(_playlistsFile);
      for (final content in contentList) {
        if (playlistMap[content] == null) {
          addPlaylist(Playlist(name: content));
        }
      }

      updateNotifier.value++;
    }
  }

  Future<void> load() async {
    await _prepareForLoad();
    for (final playlist in playlists) {
      await playlist.load();
    }

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }
  }

  Future<void> sync() => _syncFlight.run(_syncOnce);

  Future<void> _syncOnce() async {
    await _prepareForSync();
    for (final playlist in playlists) {
      await playlist.sync();
    }

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }
  }

  Playlist getPlaylistByIndex(int index) {
    assert(index >= 0 && index < playlists.length);
    return playlists[index];
  }

  Playlist? getPlaylistByName(String name) {
    return playlistMap[name];
  }

  /// Removes [song] from every playlist after it is taken out of the library.
  /// A playlist is the listener's own data, but it should not keep showing a
  /// song they just removed; the stored id goes with it so a reload cannot
  /// bring it back.
  Future<void> forgetSong(MyAudioMetadata song) async {
    for (final playlist in List<Playlist>.of(playlists)) {
      if (playlist.songList.any((item) => item.id == song.id)) {
        await playlist.forgetSong(song);
      }
    }
  }

  void addPlaylist(Playlist playlist) {
    playlists.add(playlist);
    playlistMap[playlist.name] = playlist;
  }

  Future<void> createPlaylist(String name) async {
    for (Playlist playlist in playlists) {
      // check whether the name exists
      if (name == playlist.name) {
        showCenterMessage('Playlist exists');
        return;
      }
    }

    final playlist = Playlist(name: name);
    if (isStreamSource) {
      playlist.id = await streamClient?.createPlaylist(name);

      // failed
      if (playlist.id == null) {
        showCenterMessage('Create playlist failed');
        return;
      }
    }
    addPlaylist(playlist);

    update();

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }
  }

  /// Renames a playlist that lives here: its songs file is renamed with it, the
  /// lookup key moves, and the name list on disk is rewritten. A server playlist
  /// is left alone - its name belongs to the server - as is the favourites list.
  Future<bool> renamePlaylist(Playlist playlist, String newName) async {
    final name = newName.trim();

    if (name.isEmpty || name == playlist.name) {
      return false;
    }
    if (playlist.isFavorite || isStreamSource) {
      return false;
    }
    if (playlistMap[name] != null) {
      showCenterMessage('Playlist exists');
      return false;
    }

    final oldFile = playlist.songListFile;
    final newFile = File('${getPlaylistConfigPath(sourceType)}/$name.json');

    try {
      if (await oldFile.exists()) {
        await oldFile.rename(newFile.path);
      } else {
        initFile(newFile, true);
      }
    } catch (e) {
      showCenterMessage('Rename failed');
      return false;
    }

    playlistMap.remove(playlist.name);
    playlist.songListFile = newFile;
    playlist.name = name;
    playlistMap[name] = playlist;

    update();

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }

    return true;
  }

  Future<void> deletePlaylist(Playlist playlist) async {
    playlist.songListFile.deleteSync();

    if (playlist.id != null && streamClient != null) {
      if (!await streamClient!.deletePlaylist(playlist.id!)) {
        showCenterMessage('Delete playlist failed');
        return;
      }
    }

    playlists.remove(playlist);
    playlistMap.remove(playlist.name);

    update();

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }
  }

  void update() {
    _playlistsFile.writeAsStringSync(
      jsonEncode(
        playlists
            .map(
              (pl) => isStreamSource ? {'id': pl.id, 'name': pl.name} : pl.name,
            )
            .skip(1)
            .toList(),
      ),
    );

    updateNotifier.value++;
  }

  /// Lets every playlist resolve the ids it could not resolve when it was
  /// read - after a library scan that filled the song map.
  void resolveAfterLibraryLoad() {
    for (final playlist in playlists) {
      playlist.resolveAfterLibraryLoad();
    }
  }

  void reset() {
    _builtForKey = null;
    playlists.clear();
    playlistMap.clear();
    addPlaylist(Playlist(name: 'Favorite'));
    updateNotifier.value++;
  }
}

class Playlist {
  String name;

  String? id;

  late File songListFile;

  List<MyAudioMetadata> songList = [];

  /// The ids as they are stored in this playlist's file. They are kept even
  /// when the library cannot resolve one (a scan that has not finished, a
  /// database migration that emptied the library): the file is the user's
  /// data, and dropping an id because the library was momentarily empty is
  /// what deleted playlists and favourites on an upgrade.
  final List<String> _storedIds = [];

  /// One server refresh at a time for this list. A second caller joins the
  /// running refresh (and asks for one more run) instead of starting another
  /// fetch whose answer could be appended on top of the first.
  final _syncFlight = SingleFlight();

  /// The disk read currently running, so a sync can wait for it and two loads
  /// share one read.
  Future<void>? _loadInFlight;

  late bool isFavorite;
  late bool isNotFavorite;

  final changeNotifier = ValueNotifier(0);

  bool canModify = true;

  Playlist({required this.name, this.id}) {
    songListFile = File("${getPlaylistConfigPath(sourceType)}/$name.json");
    initFile(songListFile, true);

    isFavorite = name == 'Favorite';
    isNotFavorite = !isFavorite;
  }

  /// Key of this playlist's remembered sort order, shared with the song list
  /// page (see [songSortTypeNotifier]).
  String get sortKey => 'playlist:${id ?? name}';
  /// The Hero tag the home card and the detail page share.
  ///
  /// It is built from the playlist's identity, not from its current cover: the
  /// cover can change (the first song in the chosen order changes, a sync
  /// replaces the list) while the page transition is still running, and a Hero
  /// whose tag changes mid-flight leaves its destination hidden - a blank
  /// cover that only a restart repairs.
  String get heroTag => 'playlist:${id ?? name}';

  MyPicture? _serverCover;

  /// The server's own artwork for this playlist, if it has any: both Navidrome
  /// and Emby keep it under the playlist's id, so it downloads like any other
  /// cover. The favourited-songs list is built locally and has no id at all.
  MyPicture? get serverCover {
    if (sourceType != .navidrome && sourceType != .emby) {
      return null;
    }
    final coverId = id;
    if (coverId == null || coverId.isEmpty) {
      return null;
    }
    return _serverCover ??= MyPicture.form(coverId);
  }

  /// The songs in the order chosen for this playlist. A copy, since the stored
  /// list is also what gets written back to the server.
  List<MyAudioMetadata> get sortedSongList {
    final songs = List<MyAudioMetadata>.from(songList);
    sortSongList(songSortTypeNotifier(sortKey).value, songs, addedOrder: addedOrder);
    return songs;
  }

  /// The playlist's own order of addition, oldest first, for the lists that
  /// have one: both a local playlist and a Navidrome one keep their newest song
  /// first, so the added order is the reverse of the stored list. Inside such a
  /// list "added time" means when the song joined *it* - not when its file was
  /// created. Other sources report no per-entry order, so they answer null and
  /// sorting falls back to each song's own added time.
  List<MyAudioMetadata>? get addedOrder {
    if (isFavorite) {
      return null;
    }
    if (isStreamSource && sourceType != .navidrome) {
      return null;
    }
    return songList.reversed.toList();
  }

  MyPicture? get picture =>
      serverCover ?? getFirstSong(sortedSongList)?.picture;

  int get totalCount => songList.length;

  Future<void> load() async {
    final running = _loadInFlight;
    if (running != null) {
      return running;
    }
    final refresh = _syncFlight.inFlight;
    if (refresh != null) {
      // A server refresh is already building this list; use its result rather
      // than racing it with the cached ids.
      try {
        await refresh;
        if (songList.isNotEmpty || _storedIds.isNotEmpty) {
          return;
        }
        // The refresh had no answer; fall through to the cached read.
      } catch (_) {
        // Fall through to the cached read when the refresh failed.
      }
      final again = _loadInFlight;
      if (again != null) {
        return again;
      }
    }

    final future = _loadOnce();
    _loadInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_loadInFlight, future)) {
        _loadInFlight = null;
      }
    }
  }

  Future<void> _loadOnce() async {
    canModify = false;
    changeNotifier.value++;

    final decoded = await readJsonListFile(songListFile);
    // Read first, assign after the await: no cached half-list is ever visible.
    _storedIds
      ..clear()
      ..addAll(decoded.whereType<String>());
    _resolveStoredIds();

    // Nothing is written back here. The old code wrote the *resolved* list,
    // so a library that was empty at that moment (a database migration, an
    // unfinished scan) turned the playlist into an empty file - a data loss
    // that a restart could not undo.
    canModify = true;
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  /// Rebuilds [songList] from [_storedIds] in the stored order, keeping only
  /// what the library can resolve right now.
  void _resolveStoredIds() {
    final songs = <MyAudioMetadata>[];
    final seen = <String>{};
    for (final id in _storedIds) {
      final song = library.id2Song[id];
      if (song == null || !seen.add(id)) {
        continue;
      }
      songs.add(song);
      if (isFavorite) {
        song.isFavoriteNotifier.value = true;
      }
    }
    songList
      ..clear()
      ..addAll(songs);
  }

  /// Called after the library has been (re)built: ids that could not be
  /// resolved when the playlist was read get their songs now.
  void resolveAfterLibraryLoad() {
    if (_storedIds.isEmpty) {
      return;
    }
    final before = songList.length;
    _resolveStoredIds();
    if (songList.length != before) {
      changeNotifier.value++;
    }
  }

  /// Replaces [oldId] with [newId] in this playlist and writes the file.
  ///
  /// A local library stores songs by path, so a renamed file has to be carried
  /// through every playlist - favourites included - or the song disappears
  /// from them.
  Future<void> replaceSongId(String oldId, String newId) async {
    if (oldId == newId) {
      return;
    }
    var changed = false;
    final seen = <String>{};
    final ids = <String>[];
    for (final id in _storedIds) {
      final mapped = id == oldId ? newId : id;
      if (mapped != id) {
        changed = true;
      }
      if (seen.add(mapped)) {
        ids.add(mapped);
      }
    }
    if (!changed) {
      return;
    }
    _storedIds
      ..clear()
      ..addAll(ids);
    _resolveStoredIds();
    if (isFavorite) {
      library.id2Song[newId]?.isFavoriteNotifier.value = true;
    }
    changeNotifier.value++;
    await songListFile.writeAsString(jsonEncode(_storedIds));
  }

  Future<void> sync() => _syncFlight.run(_syncWork);

  Future<void> _syncWork() async {
    // A disk read that started before this refresh must finish first: its
    // cached ids would otherwise be written over the fresh server answer.
    final loading = _loadInFlight;
    if (loading != null) {
      try {
        await loading;
      } catch (_) {}
    }
    await _syncOnce();
  }

  Future<void> _syncOnce() async {
    if (isNotStreamSource) {
      // Reload from disk. An id the library cannot resolve stays in the file
      // untouched, so a later library load brings the song back.
      await _loadOnce();
      return;
    }

    canModify = false;
    changeNotifier.value++;
    List<MyAudioMetadata>? fetched;
    try {
      fetched = isFavorite
          ? await streamClient?.getStarredSongs()
          : await streamClient?.getPlaylistSongs(id!);
    } finally {
      canModify = true;
      changeNotifier.value++;
    }
    if (fetched == null) {
      // No answer: keep what is on screen and on disk instead of replacing a
      // real list with an empty one.
      return;
    }

    final newSongs = List<MyAudioMetadata>.of(fetched);
    if (isFavorite) {
      for (final song in newSongs) {
        song.isFavoriteNotifier.value = true;
      }
    }
    final newIds = <String>[for (final song in newSongs) song.id];

    // Both assignments happen after every await, in one step: the list can
    // never hold the old songs plus the new answer, which is what duplicated
    // every song when two syncs were in flight.
    songList
      ..clear()
      ..addAll(newSongs);
    _storedIds
      ..clear()
      ..addAll(newIds);

    changeNotifier.value++;
    layersManager.updateBackground();
    await songListFile.writeAsString(jsonEncode(_storedIds));
  }

  Future<void> add(List<MyAudioMetadata> songList) async {
    if (!canModify) {
      showCenterMessage('Can not modify, it\'s updating');
      return;
    }
    for (MyAudioMetadata song in songList) {
      final targetSongList = this.songList;
      // Identity is enough within one source, but a server playlist can hand
      // back a fresh instance for the same id; compare by id so a bulk add
      // from another playlist never creates a second row for the same song.
      if (targetSongList.any((item) => item.id == song.id)) {
        continue;
      }
      targetSongList.insert(0, song);
      if (!_storedIds.contains(song.id)) {
        _storedIds.insert(0, song.id);
      }

      if (isFavorite) {
        song.isFavoriteNotifier.value = true;
      }
    }
    await update();
  }

  Future<void> remove(List<MyAudioMetadata> songList) async {
    if (!canModify) {
      showCenterMessage('Can not modify, it\'s updating');
      return;
    }
    for (MyAudioMetadata song in songList) {
      final targetSongList = this.songList;
      targetSongList.remove(song);
      _storedIds.remove(song.id);

      if (isFavorite) {
        song.isFavoriteNotifier.value = false;
      }
    }
    await update();
  }

  /// Drops a song that was removed from the library.
  ///
  /// This is deliberately stronger than [remove]: the stored id is removed
  /// too, so a later reload cannot resolve the song back into the playlist.
  /// (Loading a playlist keeps ids it cannot resolve, because a half-finished
  /// scan must not erase the user's data; an explicit library removal is
  /// different - the listener asked for the song to be gone.)
  Future<void> forgetSong(MyAudioMetadata song) async {
    if (!canModify) {
      return;
    }
    final hadStoredId = _storedIds.remove(song.id);
    final before = songList.length;
    songList.removeWhere((item) => item.id == song.id);
    if (!hadStoredId && songList.length == before) {
      return;
    }
    if (isFavorite) {
      song.isFavoriteNotifier.value = false;
    }
    await update();
  }

  Future<void> update() async {
    if (!canModify) {
      showCenterMessage('Can not modify, it\'s updating');
      return;
    }
    canModify = false;
    changeNotifier.value++;
    playlistManager.updateNotifier.value++;

    if (Platform.isIOS) {
      HomeWidgetService.updatePlaylistsWidget();
    }

    layersManager.updateBackground();

    // The stored ids are authoritative: a song whose id is not resolvable
    // right now must not be dropped by an unrelated edit.
    final songIds = List<String>.of(_storedIds);
    await songListFile.writeAsString(jsonEncode(songIds));
    if (isStreamSource) {
      late bool success;
      if (isFavorite) {
        success = await streamClient?.updateStarredSongs(songIds) ?? false;
      } else {
        success =
            await streamClient?.updatePlaylistSongs(id!, songIds) ?? false;
      }
      if (!success) {
        showCenterMessage('Update playlist failed');
      }
    }
    canModify = true;
    changeNotifier.value++;
  }
}

void toggleFavoriteState(MyAudioMetadata song) async {
  final favorite = playlistManager.playlists.first;
  if (!favorite.canModify) {
    return;
  }
  final isFavorite = song.isFavoriteNotifier;
  if (isFavorite.value) {
    favorite.remove([song]);
  } else {
    favorite.add([song]);
  }
  if (Platform.isIOS && song == currentSongNotifier.value) {
    HomeWidgetService.updateIsFavorite();
  }
}
