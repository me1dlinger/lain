import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/font_manager.dart';
import 'package:lain/base/services/bookmark_service.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/comment_client.dart';
import 'package:lain/base/services/cover_client.dart';
import 'package:lain/base/services/cover_service.dart';
import 'package:lain/base/services/scrape_api_client.dart';
import 'package:lain/base/services/romaji_api_client.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/home_snapshot_store.dart';
import 'package:lain/base/services/lyric_index.dart';
import 'package:lain/base/services/personal_scrobble.dart';
import 'package:lain/base/services/source_health.dart';
import 'package:lain/base/data/music_server.dart';
import 'package:lain/base/data/offline_setting.dart';
import 'package:lain/base/data/comment_setting.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/data/scrape_setting.dart';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/data/setting.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/library_organizer.dart';
import 'package:lain/base/services/picture_load_scheduler.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/layer/layers_manager.dart';

bool firstLaunch = true;

class Loader {
  static bool _busy = false;

  static bool get busy => _busy;

  static final stateNotifier = ValueNotifier(0);

  /// Loads everything the first frame needs: the source, the settings, the
  /// colours and the home snapshot. Permissions and fonts are deliberately
  /// left out - [requestStartupPermissions] runs after the first frame, and
  /// [loadFonts] overlaps the audio service - so that a slow platform channel
  /// cannot hold the launch window back.
  static Future<void> init() async {
    if (Platform.isIOS) {
      try {
        await BookmarkService.init();
        File keepFile = File('${appDocsDir.path}/lain.keep');
        if (!keepFile.existsSync()) {
          keepFile.createSync();
        }
      } catch (e) {
        logger.output('[startup] bookmark init failed: $e');
      }
    }

    // Each step is independent: a corrupt or unreadable one leaves the rest of
    // the startup defaults in place instead of aborting before runApp.
    try {
      _handleLegacyVersionData();
    } catch (e) {
      logger.output('[startup] legacy migration failed: $e');
    }

    try {
      await config.load();
    } catch (e) {
      logger.output('[startup] config load failed: $e');
    }
    try {
      await setting.load();
    } catch (e) {
      logger.output('[startup] settings load failed: $e');
    }
    unawaited(personalScrobble.start());
    unawaited(sourceHealth.start());

    // A comment server that answered is written through to the settings, so
    // the next launch asks it first instead of probing both addresses. The
    // client holds the hook; the settings layer holds the write.
    CommentClient.rememberAddress = markCommentServerAlive;
    CoverClient.rememberAddress = markCoverServerAlive;
    ScrapeApiClient.rememberAddress = markScrapeServerAlive;
    RomajiApiClient.rememberAddress = markRomajiServerAlive;

    // Remembered cover URLs are read once, before playback can start, so the
    // first track of a cached album announces its URL without a request.
    try {
      await coverService.ensureLoaded();
    } catch (e) {
      logger.output('[startup] cover url cache load failed: $e');
    }

    // Offline mode is persisted, so a launch that would otherwise come up on
    // the last server always starts on the local library instead - unless the
    // user chose that server's cached songs, which needs no network.
    if (offlineModeNotifier.value && offlineUseCachedLibraryNotifier.value) {
      MusicServer? wanted;
      for (final server in config.servers) {
        if (server.id == offlineServerIdNotifier.value) {
          wanted = server;
          break;
        }
      }
      wanted ??= config.servers.isEmpty ? null : config.servers.first;
      // A previous offline launch may have switched to the local library and
      // cleared the active server; bring the cached library's server back
      // without probing it.
      if (sourceType == .local && wanted != null) {
        try {
          await config.activateServerOffline(wanted);
        } catch (e) {
          logger.output('[startup] restore cached server failed: $e');
        }
      }
    } else if (offlineModeNotifier.value && sourceType != .local) {
      try {
        await config.activateLocal();
      } catch (e) {
        logger.output('[startup] activate local failed: $e');
      }
    }

    // One cached library used to be shared by every server of a kind; give it
    // to the server that is active now so the upgrade does not need a full
    // download.
    try {
      await _adoptLegacyLibrary();
    } catch (e) {
      logger.output('[startup] library scope migration failed: $e');
    }

    colorManager.updateColors();
    if (Platform.isAndroid) {
      unawaited(HomeWidgetService.updateWidgetSettings());
    }

    // Read the last session's home page here, before runApp. It is a tiny JSON
    // file, so this costs a few milliseconds; with it the home page's first
    // frame already has rows instead of waiting for Loader.load() to read the
    // library. The live load replaces it afterwards.
    try {
      await homeSnapshot.restore();
    } catch (e) {
      logger.output('[startup] home snapshot restore failed: $e');
    }
  }

  /// Before libraries were kept per server, every server of a kind shared
  /// one. Hand the old files to the active server, so the first launch after
  /// the upgrade opens the cached library instead of downloading it again.
  static Future<void> _adoptLegacyLibrary() async {
    if (!isStreamSource || config.activeServerId == null) {
      return;
    }
    final scope = getLibraryScope(sourceType);
    if (scope == sourceType.name) {
      return;
    }
    final legacyDir = Directory('${appSupportDir.path}/${sourceType.name}');
    final scopeDir = Directory('${appSupportDir.path}/$scope');
    if (await scopeDir.exists() || !await legacyDir.exists()) {
      return;
    }
    if (!await File('${legacyDir.path}/metadata.db').exists()) {
      return;
    }
    await scopeDir.create(recursive: true);
    await for (final entity in legacyDir.list()) {
      if (entity is! File) {
        continue;
      }
      final name = entity.path.substring(
        entity.path.lastIndexOf(Platform.pathSeparator) + 1,
      );
      final legacy =
          name.startsWith('metadata.db') ||
          name == 'created_times.json' ||
          name == 'synced.keep';
      if (legacy) {
        await entity.rename('${scopeDir.path}/$name');
      }
    }
  }

  /// Asks for the storage/audio permissions. Called right after the first
  /// frame: the home page does not need them, and on a first launch the dialog
  /// used to delay the launch window.
  static Future<void> requestStartupPermissions() async {
    if (!Platform.isAndroid) {
      return;
    }
    // Best-effort and time limited: a permission dialog that is dismissed by
    // the system (or an activity that is rebuilt while it is open) must not
    // keep the app on the launch window forever.
    await _requestPermission(Permission.storage);
    await _requestPermission(Permission.audio);
  }

  /// Loads the user's imported fonts. Started alongside the audio service so
  /// the font registration overlaps the service start instead of preceding it.
  static Future<void> loadFonts() async {
    try {
      await fontManager.loadFonts();
    } catch (e) {
      logger.output('[startup] font load failed: $e');
    }
  }

  static Future<void> _requestPermission(Permission permission) async {
    try {
      await permission.request().timeout(const Duration(seconds: 20));
    } catch (e) {
      logger.output('[startup] permission request failed: $e');
    }
  }

  static Future<void> load({bool restorePlayback = false}) async {
    _busy = true;
    stateNotifier.value++;

    // try/finally: an early return (a first sync, an interrupted scan) and a
    // throw both used to leave `_busy` true for the life of the process, which
    // silently disabled every action guarded by it.
    try {
      // The library read below is what fills the home page; until it finishes
      // the shelves draw the stored snapshot from the last session.
      await homeSnapshot.beginLoading();

      library.cachedOnly =
          offlineModeNotifier.value &&
          offlineUseCachedLibraryNotifier.value &&
          (isStreamSource || sourceType == .webdav);

      if (!library.cachedOnly && isStreamSource && streamClient != null) {
        if (!File(getSyncedFilePath(sourceType)).existsSync()) {
          await firstSync();
          return;
        }
      }

      // A local file move that was interrupted is put back before the library
      // reads the database, so the rows and the files agree again.
      if (sourceType == .local) {
        await LibraryOrganizer.instance.recoverJournal();
      }

      await library.load();
      unawaited(library.enforceCacheLimit());
      unawaited(refreshRandomSongs());

      if (isNotStreamSource &&
          library.songList.isEmpty &&
          library.folderList.isNotEmpty) {
        // Nothing is indexed, yet folders are configured: the previous scan was
        // interrupted (the app was closed while it ran), so build the library now
        // instead of leaving an empty page behind.
        await firstSync();
        return;
      }

      await audioHandler.loadStates(restorePlayback: restorePlayback);

      // Read before the lists are built, so a local library can show what
      // Navidrome cached for the same artists. Navidrome's own artist list then
      // fills the cache (biographies, and whether each artist has an image) in
      // one go, so the artist lists are decided from the first frame.
      try {
        await loadArtistInfoCache();
      } catch (e) {
        logger.output('[startup] artist cache load failed: $e');
      }

      artistAlbumManager.classify();
      lyricIndex.schedule();

      try {
        await history.load();
      } catch (e) {
        logger.output('[startup] history load failed: $e');
      }

      try {
        await playlistManager.load();
      } catch (e) {
        logger.output('[startup] playlist load failed: $e');
      }

      // The artist biography/image prefetch hits the network; run it after the
      // cached data has been put on screen, so a cold start with an online
      // source shows its lists first instead of an empty page. The call reads
      // the same disk cache again (idempotent) and bumps the artist list's
      // notifier when the fresh summaries arrive.
      if (!library.cachedOnly) {
        unawaited(prefetchArtistInfo());
      }

      // The cached lists are what is on screen; the server may have newer data
      // (songs added there, plays scrobbled elsewhere, playlists edited).
      // Refresh the dynamic lists in the background - never blocking the first
      // paint - so the home page is up to date without a manual sync. Covers
      // are the sync's job and stay untouched.
      if (!library.cachedOnly) {
        unawaited(refreshServerLists());
      }
    } catch (e) {
      logger.output('[startup] load failed: $e');
    } finally {
      // The live notifiers now hold what this load gives them: stop drawing the
      // snapshot, and write a new one for the next cold start.
      homeSnapshot.finishLoading();
      _busy = false;
      stateNotifier.value++;
    }
  }

  /// Fetches the lists the home page shows straight from the server and
  /// updates what is on screen: the newest songs (merged into the library),
  /// the most played, and the playlists' contents. Every step is best-effort: a source that cannot answer one of them keeps the
  /// list it already shows.
  static Future<void> refreshServerLists() async {
    final client = streamClient;
    if (client == null || !isStreamSource) {
      return;
    }

    final newest = await client.getNewestSongs(100);
    if (newest != null && newest.isNotEmpty) {
      try {
        await library.mergeFreshSongs(newest);
      } catch (e) {
        logger.output('[refresh] newest songs: $e');
      }
    }

    final mostPlayed = await client.getMostPlayedSongs(100);
    if (mostPlayed != null) {
      history.applyFrequently(mostPlayed);
    }

    // Playlists: the list of them and each one's songs, fresh from the
    // server. The covers stay as cached - they are only re-downloaded by a
    // full sync.
    try {
      await playlistManager.sync();
    } catch (e) {
      logger.output('[refresh] playlists: $e');
    }

    // The rows above are now fresher than the load's snapshot.
    unawaited(homeSnapshot.capture());
  }

  /// True when the current source already has its library database on disk:
  /// switching to it can open that copy at once and skip the download.
  static bool hasCachedLibrary() {
    if (!isStreamSource) {
      return false;
    }
    return File(
      '${appSupportDir.path}/${getLibraryScope(sourceType)}/metadata.db',
    ).existsSync();
  }

  static Future<void> reload() async {
    if (viewModeNotifier.value == .normal) {
      layersManager.clearDataLayers();
    }
    pictureLoadScheduler.clear();
    await audioHandler.detachForSourceSwitch();

    globalPictureList = [];
    invalidateRandomSongs();

    library = Library();
    artistAlbumManager.clear();
    history.clear();
    playlistManager.reset();

    await load(restorePlayback: true);
  }

  /// Switches to the local library and scans it. Used when enabling offline
  /// mode and when scanning from the local-music settings page.
  static Future<void> switchToLocal() async {
    if (sourceType == .local) {
      return;
    }
    await config.activateLocal();
    layersManager.clearDataLayers();
    await audioHandler.detachForSourceSwitch();
    invalidateRandomSongs();
    library = Library();
    await library.initFolders();
    await sync(restorePlayback: true);
  }

  /// Syncs the current library. Returns false when it failed; the caller can
  /// report the result. `_busy` is cleared even then, so a failed sync does not
  /// leave the app unable to try again.
  static Future<bool> sync({bool restorePlayback = false}) async {
    _busy = true;
    stateNotifier.value++;

    try {
      // A sync clears the library and reads it again, so the home page would be
      // empty meanwhile; keep drawing the stored rows until it is done.
      await homeSnapshot.beginLoading();

      if (viewModeNotifier.value == .normal) {
        layersManager.clearDataLayers();
      }

      globalPictureList = [];

      artistAlbumManager.clear();

      history.clear();

      await library.sync();
      unawaited(refreshRandomSongs(force: true));

      // A playlist is not thrown away because the library was empty while the
      // scan ran: its file still lists every id, and the songs that resolve
      // now are put back on screen.
      playlistManager.resolveAfterLibraryLoad();

      audioHandler.sync();

      // Read before the lists are built, so a local library can show what
      // Navidrome cached for the same artists. Navidrome's own artist list then
      // fills the cache (biographies, and whether each artist has an image) in
      // one go, so the artist lists are decided from the first frame.
      await loadArtistInfoCache();

      artistAlbumManager.classify();
      lyricIndex.schedule();

      await history.load();

      if (isStreamSource) {
        File syncedFile = File(getSyncedFilePath(sourceType));

        if (streamClient != null && !syncedFile.existsSync()) {
          syncedFile.createSync(recursive: true);
        }

        if (streamClient == null && syncedFile.existsSync()) {
          syncedFile.deleteSync(recursive: true);
        }
      }

      // Everything below is a network refresh of data the lists can already
      // show without it: artist pictures, then each playlist and its songs.
      // Letting them run here made a source switch wait for them; they fill in
      // as the pages rebuild.
      unawaited(prefetchArtistInfo());
      unawaited(playlistManager.sync());
      if (restorePlayback) {
        await audioHandler.loadStates(restorePlayback: true);
      }

      return true;
    } catch (e) {
      logger.output('[sync] $e');
      return false;
    } finally {
      homeSnapshot.finishLoading();
      _busy = false;
      stateNotifier.value++;
    }
  }

  /// A scan that runs on its own: no page teardown, no sync messages, and
  /// nothing happens when the app is already busy or the source is not the
  /// local library. Files that did not change are not read again.
  static Future<bool> autoSync() async {
    if (_busy || !isLocalLibrary || library.folderList.isEmpty || loadingSong) {
      return false;
    }
    _busy = true;
    stateNotifier.value++;
    try {
      await library.sync();
      playlistManager.resolveAfterLibraryLoad();
      // The queue holds song objects from before the scan; swap in the current
      // ones so a re-read tag or a removed file is reflected there too.
      audioHandler.sync();
      artistAlbumManager.classify();
      lyricIndex.schedule();
      return true;
    } catch (e) {
      logger.output('[auto scan] $e');
      return false;
    } finally {
      _busy = false;
      stateNotifier.value++;
    }
  }

  static Future<void> firstSync() async {
    _busy = true;
    stateNotifier.value++;

    logger.output('${sourceType.name} first sync');

    layersManager.switchRootLayer('songs');

    await library.sync();
    unawaited(refreshRandomSongs(force: true));

    // Read the playlist list from disk (not reset: a scan after an upgrade
    // must not delete the user's playlists) and resolve what the fresh scan
    // made available.
    await playlistManager.load();
    playlistManager.resolveAfterLibraryLoad();

    audioHandler.loadStates();

    // Read before the lists are built, so a local library can show what
    // Navidrome cached for the same artists. Navidrome's own artist list then
    // fills the cache (biographies, and whether each artist has an image) in
    // one go, so the artist lists are decided from the first frame.
    await loadArtistInfoCache();
    // Artist pictures (and default detection) depend on this, so it finishes
    // before the artist list is built.
    await prefetchArtistInfo();

    artistAlbumManager.classify();
    lyricIndex.schedule();

    await history.load();

    await playlistManager.sync();

    if (isStreamSource) {
      File syncedFile = File(getSyncedFilePath(sourceType));

      if (streamClient != null && !syncedFile.existsSync()) {
        syncedFile.createSync(recursive: true);
      }

      if (streamClient == null && syncedFile.existsSync()) {
        syncedFile.deleteSync(recursive: true);
      }
    }

    _busy = false;
    stateNotifier.value++;
  }

  static void _handleLegacyVersionData() {
    // The album/artist ids are saved with the library from now on. A library
    // written before that has none, so its sync marker is dropped once and the
    // library is fetched from the server again (the old rows were deleted by
    // the database migration).
    final metaFlag = File('${appSupportDir.path}/meta_v8.keep');
    if (!metaFlag.existsSync()) {
      for (final type in SourceType.values) {
        final synced = File(getSyncedFilePath(type));
        if (synced.existsSync()) {
          synced.deleteSync();
        }
      }
      metaFlag.createSync(recursive: true);
    }

    // Covers are now requested at a sensible size; the ones cached from before
    // (a playlist cover used to be a multi-megabyte original) would still be
    // decoded on every visit, so they are dropped once.
    final coversFlag = File('${appSupportDir.path}/covers_v600.keep');
    if (!coversFlag.existsSync()) {
      for (final type in SourceType.values) {
        final dir = Directory(getPicturesPath(type));
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      }
      final artistDir = Directory('${appSupportDir.path}/artist_images');
      if (artistDir.existsSync()) {
        artistDir.deleteSync(recursive: true);
      }
      coversFlag.createSync(recursive: true);
    }

    final versionFile = File('${appSupportDir.path}/version.json');
    String? storedVersion;
    if (versionFile.existsSync()) {
      firstLaunch = false;
      try {
        final raw = jsonDecode(versionFile.readAsStringSync());
        if (raw is String && raw.isNotEmpty) {
          storedVersion = raw;
        }
      } catch (_) {}
    }

    // The app version was deliberately reset to 1.0.0-beta1. The pre-4.x
    // migrations must not run again on that "downgrade"; one of them removes
    // the server data directories. They already ran on 4.x installations.
    final legacyFlag = File('${appSupportDir.path}/legacy_pre_4.3.keep');
    if (!legacyFlag.existsSync()) {
      final isReset =
          storedVersion != null &&
          (storedVersion == versionNumber || storedVersion.contains('-'));
      if (!isReset && storedVersion != null) {
        if (compareVersion('4.0.1', storedVersion) > 0) {
          File playlistsFile = File(
            "${getPlaylistConfigPath(.local)}/lain_playlists.json",
          );
          if (playlistsFile.existsSync()) {
            final content = playlistsFile.readAsStringSync();
            final list = jsonDecode(content) as List;
            if (list.isNotEmpty && list[0] == 'Favorite') {
              playlistsFile.writeAsStringSync(
                jsonEncode(list.skip(1).toList()),
              );
            }
          }

          playlistsFile = File(
            "${getPlaylistConfigPath(.webdav)}/lain_playlists.json",
          );
          if (playlistsFile.existsSync()) {
            final content = playlistsFile.readAsStringSync();
            final list = jsonDecode(content) as List;
            if (list.isNotEmpty && list[0] == 'Favorite') {
              playlistsFile.writeAsStringSync(
                jsonEncode(list.skip(1).toList()),
              );
            }
          }
        }

        if (compareVersion('4.2.0', storedVersion) > 0) {
          Directory tmpDir = Directory('${appSupportDir.path}/subsonic');
          if (tmpDir.existsSync()) {
            tmpDir.deleteSync(recursive: true);
          }

          tmpDir = Directory('${appSupportDir.path}/navidrome');
          if (tmpDir.existsSync()) {
            tmpDir.deleteSync(recursive: true);
          }

          tmpDir = Directory('${appSupportDir.path}/emby');
          if (tmpDir.existsSync()) {
            tmpDir.deleteSync(recursive: true);
          }
        }
      }
      legacyFlag.createSync(recursive: true);
    }
    versionFile.writeAsStringSync(jsonEncode(versionNumber));
  }
}
