import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/data/lyrics_display_settings.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/comment_server.dart';
import 'package:lain/base/data/comment_setting.dart';
import 'package:lain/base/data/ttml_setting.dart';
import 'package:lain/base/data/ttml_server.dart';
import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/data/scrape_server.dart';
import 'package:lain/base/data/scrape_setting.dart';
import 'package:lain/base/data/romaji_server.dart';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/quality_badge_setting.dart';
import 'package:lain/base/data/cache_download_settings.dart';
import 'package:lain/base/data/car_broadcast_settings.dart';
import 'package:lain/base/data/car_display.dart';
import 'package:lain/base/data/folder_scan_settings.dart';
import 'package:lain/base/data/home_layout.dart';
import 'package:lain/base/data/lan_direct_setting.dart';
import 'package:lain/base/data/library_naming.dart';
import 'package:lain/base/data/notice_setting.dart';
import 'package:lain/base/data/offline_setting.dart';
import 'package:lain/base/data/playback_effect_settings.dart';
import 'package:lain/base/data/personal_scrobble.dart';
import 'package:lain/base/data/playback_mode.dart';
import 'package:lain/base/data/player_cover_style.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/data/recommendation_weights.dart';
import 'package:lain/base/data/share_card_settings.dart';
import 'package:lain/base/data/settings_category.dart';
import 'package:lain/base/data/stream_quality.dart';
import 'package:lain/base/data/transition_settings.dart';
import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/widgets/manage_music_folders.dart';
import 'package:lain/portrait_view/portrait_view.dart';

final artistsIsListViewNotifier = ValueNotifier(true);
final artistsIsAscendingNotifier = ValueNotifier(true);
final artistsUseLargePictureNotifier = ValueNotifier(false);
final artistsRandomizeNotifier = ValueNotifier(false);

final albumsIsListViewNotifier = ValueNotifier(false);
final albumsIsAscendingNotifier = ValueNotifier(true);
final albumsUseLargePictureNotifier = ValueNotifier(false);
final albumsRandomizeNotifier = ValueNotifier(false);

/// Sort key of the album and artist lists, kept apart from the asc/desc switch
/// so "play count, descending" survives leaving the page. 0 is the name order
/// the list has always used.
final albumsSortKeyNotifier = ValueNotifier<int>(0);
final artistsSortKeyNotifier = ValueNotifier<int>(0);

final playlistsUseLargePictureNotifier = ValueNotifier(true);

final exitOnCloseNotifier = ValueNotifier(false);

/// Favourite albums and artists of a local library, keyed by name; a local
/// library has no server to star them on, so they live here.
final localAlbumFavorites = <String>{};
final localArtistFavorites = <String>{};

final setting = Setting();

/// Sort-order key of the whole library: a local library offers orders that a
/// streamed one does not, so the two are remembered apart.
String get librarySortKey =>
    isNotStreamSource ? 'library:local' : 'library:stream';

/// Sort order of each song list, keyed by the kind of list it belongs to.
///
/// The library, artist and album pages used to build a fresh notifier whenever
/// they were opened, so the chosen order went back to the default on every
/// visit - and lost for good when the source was switched.
final songSortTypes = <String, ValueNotifier<int>>{};

/// The remembered sort order for [kind], created on first use. Every change is
/// written to the settings file straight away.
ValueNotifier<int> songSortTypeNotifier(String kind, {int initial = 0}) {
  return songSortTypes.putIfAbsent(kind, () {
    final notifier = ValueNotifier<int>(initial);
    notifier.addListener(setting.save);
    return notifier;
  });
}

class Setting {
  File? file;

  Future<void> load() async {
    final target = File("${appSupportDir.path}/setting.json");
    file = target;
    initFile(target, false);

    final json = await readJsonMapFile(target);

    artistsIsListViewNotifier.value =
        json['artistsIsList'] as bool? ?? artistsIsListViewNotifier.value;

    artistsIsAscendingNotifier.value =
        json['artistsIsAscend'] as bool? ?? artistsIsAscendingNotifier.value;

    albumsIsListViewNotifier.value =
        json['albumsIsList'] as bool? ?? albumsIsListViewNotifier.value;

    artistsUseLargePictureNotifier.value =
        json['artistsUseLargePicture'] as bool? ??
        artistsUseLargePictureNotifier.value;

    artistsRandomizeNotifier.value =
        json['artistsRandomize'] as bool? ?? artistsRandomizeNotifier.value;

    albumsIsAscendingNotifier.value =
        json['albumsIsAscend'] as bool? ?? albumsIsAscendingNotifier.value;

    albumsRandomizeNotifier.value =
        json['albumsRandomize'] as bool? ?? albumsRandomizeNotifier.value;

    albumsUseLargePictureNotifier.value =
        json['albumsUseLargePicture'] as bool? ??
        albumsUseLargePictureNotifier.value;

    albumsSortKeyNotifier.value =
        json['albumsSortKey'] as int? ?? albumsSortKeyNotifier.value;

    artistsSortKeyNotifier.value =
        json['artistsSortKey'] as int? ?? artistsSortKeyNotifier.value;

    localAlbumFavorites
      ..clear()
      ..addAll(
        (json['localAlbumFavorites'] as List?)?.map((e) => e.toString()) ?? [],
      );
    localArtistFavorites
      ..clear()
      ..addAll(
        (json['localArtistFavorites'] as List?)?.map((e) => e.toString()) ?? [],
      );

    playlistsUseLargePictureNotifier.value =
        json['playlistsUseLargePicture'] as bool? ??
        playlistsUseLargePictureNotifier.value;

    endDrawerNotifier.value = json['endDrawer'] as bool? ?? false;

    vibrationOnNoitifier.value =
        json['vibrationOn'] as bool? ?? vibrationOnNoitifier.value;

    mobileDataWarningNotifier.value =
        json['mobileDataWarning'] as bool? ?? mobileDataWarningNotifier.value;

    offlineModeNotifier.value =
        json['offlineMode'] as bool? ?? offlineModeNotifier.value;
    offlineUseCachedLibraryNotifier.value =
        json['offlineUseCachedLibrary'] as bool? ??
        offlineUseCachedLibraryNotifier.value;
    offlineServerIdNotifier.value =
        json['offlineServerId'] as String? ?? offlineServerIdNotifier.value;

    lanDirectNotifier.value =
        json['lanDirect'] as bool? ?? lanDirectNotifier.value;

    final subdirectories = json['folderScanSubdirectories'];
    if (subdirectories is Map) {
      folderScanSubdirectories
        ..clear()
        ..addAll({
          for (final entry in subdirectories.entries)
            if (entry.value is bool) '${entry.key}': entry.value as bool,
        });
    }
    final blocked = json['blockedFolders'];
    if (blocked is List) {
      blockedFoldersNotifier.value = [
        for (final path in blocked)
          if (path.toString().isNotEmpty) path.toString(),
      ];
    }
    skipShortAudioNotifier.value =
        json['skipShortAudio'] as bool? ?? skipShortAudioNotifier.value;
    skipIncompleteTagsNotifier.value =
        json['skipIncompleteTags'] as bool? ?? skipIncompleteTagsNotifier.value;
    minAudioSecondsNotifier.value =
        json['minAudioSeconds'] as int? ?? minAudioSecondsNotifier.value;
    autoScanNotifier.value = json['autoScan'] as bool? ?? true;
    autoScanIntervalMinutesNotifier.value =
        json['autoScanIntervalMinutes'] as int? ??
        autoScanIntervalMinutesNotifier.value;

    final savedCategories = json['settingsCategoryOrder'];
    if (savedCategories is List) {
      final order = <SettingsCategory>[];
      for (final name in savedCategories) {
        final category = SettingsCategory.values.asNameMap()[name.toString()];
        if (category != null && !order.contains(category)) {
          order.add(category);
        }
      }
      // A category added by a later build still shows up.
      for (final category in SettingsCategory.values) {
        if (!order.contains(category)) {
          order.add(category);
        }
      }
      settingsCategoryOrderNotifier.value = order;
    }

    final languageCode = json['language'] as String? ?? '';

    if (languageCode.isNotEmpty) {
      localeNotifier.value = Locale(languageCode);
    }

    immersiveWideLayoutNotifier.value =
        json['immersiveWideLayout'] as bool? ?? true;

    wideShowTopSystemBarNotifier.value =
        json['wideShowTopSystemBar'] as bool? ??
        wideShowTopSystemBarNotifier.value;

    wideShowBottomSystemBarNotifier.value =
        json['wideShowBottomSystemBar'] as bool? ??
        wideShowBottomSystemBarNotifier.value;

    autoPlayOnStartupNotifier.value =
        json['autoPlayOnStartup'] as bool? ?? false;

    if (isPremiumNotifier.value) {
      fontFamilyNotifier.value = json['fontFamily'] as String?;
    }

    mainPageThemeNotifier.value = ThemeType.values.firstWhere(
      (e) => e.name == json['mainPageTheme'],
      orElse: () => ThemeType.vivid,
    );

    if (!isPremiumNotifier.value && mainPageThemeNotifier.value == .vivid) {
      mainPageThemeNotifier.value = .light;
    }

    updateHoverFocusColor();

    lyricsPageThemeNotifier.value = ThemeType.values.firstWhere(
      (e) => e.name == json['lyricsPageTheme'],
      orElse: () => ThemeType.vivid,
    );

    final savedLyricsOffset = json['lyricsFontSizeOffset'] as double?;
    final savedFullscreenOffset = json['lyricsFullscreenFontSizeOffset'];
    if (savedFullscreenOffset is num) {
      lyricsFullscreenFontSizeOffsetNotifier.value = savedFullscreenOffset
          .toDouble();
      lyricsFontSizeOffsetNotifier.value = savedLyricsOffset ?? 0;
    } else {
      // The old single offset was tuned on the full-screen page. Keep that
      // appearance there and give the cover page a neutral size.
      lyricsFullscreenFontSizeOffsetNotifier.value = savedLyricsOffset ?? 0;
      lyricsFontSizeOffsetNotifier.value = 0;
    }
    lyricsFontWeightNotifier.value = lyricsFontWeightFromValue(
      json['lyricsFontWeight'],
      fallback: lyricsFontWeightNotifier.value,
    );
    lyricsFullscreenFontWeightNotifier.value = lyricsFontWeightFromValue(
      json['lyricsFullscreenFontWeight'],
      fallback: lyricsFullscreenFontWeightNotifier.value,
    );
    lyricsTextAlignNotifier.value = lyricsTextAlignFromName(
      json['lyricsTextAlign'],
    );
    lyricsFullscreenTextAlignNotifier.value = lyricsTextAlignFromName(
      json['lyricsFullscreenTextAlign'],
    );
    lyricsAutoKaraokeNotifier.value =
        json['lyricsAutoKaraoke'] as bool? ?? false;
    lyricsCoverMotionNotifier.value =
        json['lyricsCoverMotion'] as bool? ?? true;
    lyricsMeshGradientNotifier.value =
        json['lyricsMeshGradient'] as bool? ?? true;

    exitOnCloseNotifier.value =
        json['exitOnClose'] as bool? ?? exitOnCloseNotifier.value;

    recursiveScanNotifier.value = json['recursiveScan'] as bool? ?? false;

    controlCenterLyricsNotifier.value =
        json['controlCenterLyrics'] as bool? ?? false;
    broadcastCoverNotifier.value = json['broadcastCover'] as bool? ?? true;

    preferFastestAddressNotifier.value =
        json['preferFastestAddress'] as bool? ?? true;
    autoCacheSongsNotifier.value = json['autoCacheSongs'] as bool? ?? true;
    prefetchNextSongNotifier.value = json['prefetchNextSong'] as bool? ?? true;
    autoCachePlaylistsNotifier.value =
        json['autoCachePlaylists'] as bool? ?? true;
    autoCacheArtistsNotifier.value = json['autoCacheArtists'] as bool? ?? true;
    cacheDirNotifier.value = json['cacheDir'] as String? ?? '';
    downloadDirNotifier.value = json['downloadDir'] as String? ?? '';
    cacheLimitGbNotifier.value = json['cacheLimitGb'] as int? ?? 2;
    downloadQualityNotifier.value = StreamQuality.fromName(
      json['downloadQuality'],
    );
    downloadOnMobileDataNotifier.value =
        json['downloadOnMobileData'] as bool? ?? false;
    songQualityBadgeNotifier.value = json['songQualityBadge'] as bool? ?? false;
    replayGainModeNotifier.value =
        ReplayGainMode.values.asNameMap()['${json['replayGainMode']}'] ??
        ReplayGainMode.off;
    playbackSpeedNotifier.value =
        (json['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
    audioFadeNotifier.value = json['audioFade'] as bool? ?? true;
    resumeOnSkipNotifier.value = json['resumeOnSkip'] as bool? ?? false;
    gaplessPlaybackNotifier.value = json['gaplessPlayback'] as bool? ?? true;
    trackTransitionModeNotifier.value =
        TrackTransitionMode.values
            .asNameMap()['${json['trackTransitionMode']}'] ??
        TrackTransitionMode.off;
    final transitionSeconds = json['trackTransitionSeconds'] as int? ?? 6;
    trackTransitionSecondsNotifier.value = transitionSeconds.clamp(2, 12);
    lastFmScrobbleModeNotifier.value = personalScrobbleModeFromName(
      json['lastFmScrobbleMode'] as String?,
    );
    listenBrainzScrobbleModeNotifier.value = personalScrobbleModeFromName(
      json['listenBrainzScrobbleMode'] as String?,
    );
    useServerRandomNotifier.value = json['useServerRandom'] as bool? ?? true;
    skipAwareRecommendationsNotifier.value =
        json['skipAwareRecommendations'] as bool? ?? true;
    playerCoverStyleNotifier.value =
        PlayerCoverStyle.values.asNameMap()['${json['playerCoverStyle']}'] ??
        PlayerCoverStyle.square;
    shareCardTopTextNotifier.value =
        json['shareCardTopText'] as String? ?? shareCardTopTextNotifier.value;
    shareCardBackgroundNotifier.value =
        ShareCardBackground.values
            .asNameMap()['${json['shareCardBackground']}'] ??
        ShareCardBackground.blur;
    shareCardTextSizeNotifier.value =
        (json['shareCardTextSize'] as num?)?.toDouble() ?? 22;
    shareCardCoverSizeNotifier.value =
        (json['shareCardCoverSize'] as num?)?.toDouble() ?? 164;
    shareCardShowTranslationNotifier.value =
        json['shareCardShowTranslation'] as bool? ?? false;
    carDisplayConfigNotifier.value = CarDisplayConfig.fromJson(
      json['carDisplay'],
    );

    streamQualityNotifier.value = StreamQuality.fromName(json['streamQuality']);
    streamFormatNotifier.value = StreamFormat.fromName(json['streamFormat']);

    // The layout used to be one global arrangement, and a fresh file still
    // starts from these defaults. Read them into the notifiers first: the
    // per-source map below inherits them for every source, so upgrading keeps
    // the layout its owner already chose.
    homeButtonOrder.value = restoredHomeOrder(
      json['homeButtons'],
      HomeButton.values,
    );
    homeButtonHidden.value = restoredHomeHidden(
      json['homeButtonsHidden'],
      HomeButton.values,
    );
    homeShelfOrder.value = restoredHomeShelfOrder(json['homeShelves']);
    homeShelfHidden.value = restoredHomeHidden(
      json['homeShelvesHidden'],
      HomeShelf.values,
    );
    loadHomeLayoutsFromJson(json['homeLayouts']);
    applyHomeLayoutForSource(sourceType);

    final sortTypes = json['songSortTypes'];
    if (sortTypes is Map) {
      for (final entry in sortTypes.entries) {
        final type = entry.value;
        if (type is int) {
          // Built with the stored value rather than assigned to it, so that
          // reading the settings does not immediately write them back.
          songSortTypeNotifier('${entry.key}', initial: type);
        }
      }
    }

    // Audio focus coexistence is now the only mode. The old exclusive/duck
    // choice is hidden and ignored, even if an older backup still contains it.
    playbackModeNotifier.value = AudioPlaybackMode.mix;

    final naming = LibraryNamingFormat.fromJson(json['libraryNaming']);
    libraryDirTemplateNotifier.value = naming.dirTemplate;
    libraryFileTemplateNotifier.value = naming.fileTemplate;
    libraryKeepFeatNotifier.value = naming.keepFeat;

    commentSwitchNotifier.value =
        json['commentSwitch'] as bool? ?? commentSwitchNotifier.value;

    // A server that cannot be read is dropped rather than stored half-filled.
    final servers = json['commentServers'];
    commentServers
      ..clear()
      ..addAll([
        if (servers is List)
          for (final raw in servers) ?CommentServer.fromJson(raw),
      ]);

    final activeId = json['commentActiveServerId']?.toString() ?? '';
    commentActiveServerIdNotifier.value = activeId.isEmpty ? null : activeId;

    // From here on a change to the comment notifiers writes the file itself.
    watchCommentSettings();

    // TTML lyric servers (lain-ttml-api), the same optional-server shape.
    final ttmlServersRaw = json['ttmlServers'];
    ttmlServers
      ..clear()
      ..addAll([
        if (ttmlServersRaw is List)
          for (final raw in ttmlServersRaw) ?TtmlServer.fromJson(raw),
      ]);
    ttmlSwitchNotifier.value =
        json['ttmlSwitch'] as bool? ?? ttmlSwitchNotifier.value;
    final ttmlActiveId = json['ttmlActiveServerId']?.toString() ?? '';
    ttmlActiveServerIdNotifier.value = ttmlActiveId.isEmpty
        ? null
        : ttmlActiveId;
    watchTtmlSettings();

    // Cover service (lain-cover-api), shared by every source: one cover per
    // artist/album, and the URL the car can open.
    coverSwitchNotifier.value =
        json['coverSwitch'] as bool? ?? coverSwitchNotifier.value;
    final coverServersRaw = json['coverServers'];
    coverServers
      ..clear()
      ..addAll([
        if (coverServersRaw is List)
          for (final raw in coverServersRaw) ?CoverServer.fromJson(raw),
      ]);
    final coverActiveId = json['coverActiveServerId']?.toString() ?? '';
    coverActiveServerIdNotifier.value = coverActiveId.isEmpty
        ? null
        : coverActiveId;
    watchCoverSettings();

    // Scrape service (lain-scrape-api): metadata search, with the built-in
    // providers kept as the fallback when it is off or unreachable.
    scrapeSwitchNotifier.value =
        json['scrapeSwitch'] as bool? ?? scrapeSwitchNotifier.value;
    final scrapeServersRaw = json['scrapeServers'];
    scrapeServers
      ..clear()
      ..addAll([
        if (scrapeServersRaw is List)
          for (final raw in scrapeServersRaw) ?ScrapeServer.fromJson(raw),
      ]);
    final scrapeActiveId = json['scrapeActiveServerId']?.toString() ?? '';
    scrapeActiveServerIdNotifier.value = scrapeActiveId.isEmpty
        ? null
        : scrapeActiveId;
    watchScrapeSettings();

    // Romaji service (lain-romaji-api): the phone's own engine handles the
    // conversion when it is off or unset, so an untouched switch costs nothing.
    romajiSwitchNotifier.value =
        json['romajiSwitch'] as bool? ?? romajiSwitchNotifier.value;
    final romajiServersRaw = json['romajiServers'];
    romajiServers
      ..clear()
      ..addAll([
        if (romajiServersRaw is List)
          for (final raw in romajiServersRaw) ?RomajiServer.fromJson(raw),
      ]);
    final romajiActiveId = json['romajiActiveServerId']?.toString() ?? '';
    romajiActiveServerIdNotifier.value = romajiActiveId.isEmpty
        ? null
        : romajiActiveId;
    watchRomajiSettings();

    // Per-source car broadcast settings. An older file has only the single
    // carDisplay/broadcastCover/controlCenterLyrics values loaded above; those
    // become every source's starting point just once.
    loadCarBroadcastFromJson(json['carBroadcastBySource']);
    applyCarBroadcastForSource(sourceType);
  }

  void save() {
    final target = file;

    // Until the settings have been read there is nowhere to write to.
    if (target == null) {
      return;
    }
    captureCarBroadcastForSource(sourceType);
    // The notifiers hold the active source's layout, so a save belongs to that
    // source: record the page's edits before the file is written.
    captureHomeLayoutForSource(sourceType);

    target.writeAsStringSync(
      jsonEncode({
        'artistsIsList': artistsIsListViewNotifier.value,
        'artistsIsAscend': artistsIsAscendingNotifier.value,
        'artistsUseLargePicture': artistsUseLargePictureNotifier.value,
        'artistsRandomize': artistsRandomizeNotifier.value,

        'albumsIsList': albumsIsListViewNotifier.value,
        'albumsIsAscend': albumsIsAscendingNotifier.value,
        'albumsRandomize': albumsRandomizeNotifier.value,
        'albumsUseLargePicture': albumsUseLargePictureNotifier.value,
        'albumsSortKey': albumsSortKeyNotifier.value,
        'artistsSortKey': artistsSortKeyNotifier.value,

        'localAlbumFavorites': localAlbumFavorites.toList(),
        'localArtistFavorites': localArtistFavorites.toList(),

        'playlistsUseLargePicture': playlistsUseLargePictureNotifier.value,

        'endDrawer': endDrawerNotifier.value,

        'vibrationOn': vibrationOnNoitifier.value,
        'mobileDataWarning': mobileDataWarningNotifier.value,
        'offlineMode': offlineModeNotifier.value,
        'offlineUseCachedLibrary': offlineUseCachedLibraryNotifier.value,
        'offlineServerId': offlineServerIdNotifier.value,
        'lanDirect': lanDirectNotifier.value,
        'folderScanSubdirectories': folderScanSubdirectories,
        'blockedFolders': blockedFoldersNotifier.value,
        'skipShortAudio': skipShortAudioNotifier.value,
        'skipIncompleteTags': skipIncompleteTagsNotifier.value,
        'minAudioSeconds': minAudioSecondsNotifier.value,
        'autoScan': autoScanNotifier.value,
        'autoScanIntervalMinutes': autoScanIntervalMinutesNotifier.value,
        'settingsCategoryOrder': [
          for (final category in settingsCategoryOrderNotifier.value)
            category.name,
        ],
        'language': localeNotifier.value?.languageCode,

        'immersiveWideLayout': immersiveWideLayoutNotifier.value,
        'wideShowTopSystemBar': wideShowTopSystemBarNotifier.value,
        'wideShowBottomSystemBar': wideShowBottomSystemBarNotifier.value,
        'autoPlayOnStartup': autoPlayOnStartupNotifier.value,

        'fontFamily': fontFamilyNotifier.value,

        'mainPageTheme': mainPageThemeNotifier.value.name,
        'lyricsPageTheme': lyricsPageThemeNotifier.value.name,

        'lyricsFontSizeOffset': lyricsFontSizeOffsetNotifier.value,
        'lyricsFullscreenFontSizeOffset':
            lyricsFullscreenFontSizeOffsetNotifier.value,
        'lyricsFontWeight': lyricsFontWeightNotifier.value.value,
        'lyricsFullscreenFontWeight':
            lyricsFullscreenFontWeightNotifier.value.value,
        'lyricsTextAlign': lyricsTextAlignNotifier.value.name,
        'lyricsFullscreenTextAlign':
            lyricsFullscreenTextAlignNotifier.value.name,
        'lyricsAutoKaraoke': lyricsAutoKaraokeNotifier.value,
        'lyricsCoverMotion': lyricsCoverMotionNotifier.value,
        'lyricsMeshGradient': lyricsMeshGradientNotifier.value,
        'exitOnClose': exitOnCloseNotifier.value,

        'recursiveScan': recursiveScanNotifier.value,

        'controlCenterLyrics': controlCenterLyricsNotifier.value,
        'broadcastCover': broadcastCoverNotifier.value,

        'preferFastestAddress': preferFastestAddressNotifier.value,

        'autoCacheSongs': autoCacheSongsNotifier.value,
        'prefetchNextSong': prefetchNextSongNotifier.value,
        'autoCachePlaylists': autoCachePlaylistsNotifier.value,
        'autoCacheArtists': autoCacheArtistsNotifier.value,
        'cacheDir': cacheDirNotifier.value,
        'downloadDir': downloadDirNotifier.value,
        'cacheLimitGb': cacheLimitGbNotifier.value,
        'downloadQuality': downloadQualityNotifier.value.name,
        'downloadOnMobileData': downloadOnMobileDataNotifier.value,
        'songQualityBadge': songQualityBadgeNotifier.value,
        'replayGainMode': replayGainModeNotifier.value.name,
        'playbackSpeed': playbackSpeedNotifier.value,
        'audioFade': audioFadeNotifier.value,
        'resumeOnSkip': resumeOnSkipNotifier.value,
        'gaplessPlayback': gaplessPlaybackNotifier.value,
        'trackTransitionMode': trackTransitionModeNotifier.value.name,
        'trackTransitionSeconds': trackTransitionSecondsNotifier.value,
        'lastFmScrobbleMode': lastFmScrobbleModeNotifier.value.name,
        'listenBrainzScrobbleMode': listenBrainzScrobbleModeNotifier.value.name,
        'useServerRandom': useServerRandomNotifier.value,
        'skipAwareRecommendations': skipAwareRecommendationsNotifier.value,
        'playerCoverStyle': playerCoverStyleNotifier.value.name,
        'shareCardTopText': shareCardTopTextNotifier.value,
        'shareCardBackground': shareCardBackgroundNotifier.value.name,
        'shareCardTextSize': shareCardTextSizeNotifier.value,
        'shareCardCoverSize': shareCardCoverSizeNotifier.value,
        'shareCardShowTranslation': shareCardShowTranslationNotifier.value,
        'carDisplay': carDisplayConfigNotifier.value.toJson(),
        'carBroadcastBySource': carBroadcastToJson(),

        'streamQuality': streamQualityNotifier.value.name,
        'streamFormat': streamFormatNotifier.value.name,

        // The old global keys still carry the active source's arrangement, so
        // an older build - or a backup restored into one - reads the same home
        // page it used to. The per-source map is what this build reads.
        'homeButtons': [
          for (final button in homeButtonOrder.value) button.name,
        ],
        'homeButtonsHidden': [
          for (final button in homeButtonHidden.value) button.name,
        ],
        'homeShelves': [for (final shelf in homeShelfOrder.value) shelf.name],
        'homeShelvesHidden': [
          for (final shelf in homeShelfHidden.value) shelf.name,
        ],
        'homeLayouts': homeLayoutsToJson(),

        'songSortTypes': {
          for (final entry in songSortTypes.entries)
            entry.key: entry.value.value,
        },

        'playbackMode': playbackModeNotifier.value.name,

        'libraryNaming': LibraryNamingFormat.current.toJson(),

        'commentSwitch': commentSwitchNotifier.value,
        'commentServers': [
          for (final server in commentServers) server.toJson(),
        ],
        'commentActiveServerId': commentActiveServerIdNotifier.value,

        'ttmlSwitch': ttmlSwitchNotifier.value,
        'ttmlServers': [for (final server in ttmlServers) server.toJson()],
        'ttmlActiveServerId': ttmlActiveServerIdNotifier.value,

        'coverSwitch': coverSwitchNotifier.value,
        'coverServers': [for (final server in coverServers) server.toJson()],
        'coverActiveServerId': coverActiveServerIdNotifier.value,

        'scrapeSwitch': scrapeSwitchNotifier.value,
        'scrapeServers': [for (final server in scrapeServers) server.toJson()],
        'scrapeActiveServerId': scrapeActiveServerIdNotifier.value,

        'romajiSwitch': romajiSwitchNotifier.value,
        'romajiServers': [for (final server in romajiServers) server.toJson()],
        'romajiActiveServerId': romajiActiveServerIdNotifier.value,
      }),
    );
  }
}
