import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/folder.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/dynamic_detail_route.dart';
import 'package:lain/base/utils/media_query.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/layer/about_layer.dart';
import 'package:lain/layer/albums_layer.dart';
import 'package:lain/layer/artists_layer.dart';
import 'package:lain/layer/folders_layer.dart';
import 'package:lain/layer/font_picker_layer.dart';
import 'package:lain/layer/home_layer.dart';
import 'package:lain/layer/license_layer.dart';
import 'package:lain/layer/playlists_layer.dart';
import 'package:lain/layer/premium_layer.dart';
import 'package:lain/layer/frequently_layer.dart';
import 'package:lain/layer/recently_added_layer.dart';
import 'package:lain/layer/random_songs_layer.dart';
import 'package:lain/layer/recently_layer.dart';
import 'package:lain/layer/rediscovery_layer.dart';
import 'package:lain/layer/settings_layer.dart';
import 'package:lain/layer/single_album_layer.dart';
import 'package:lain/layer/single_artist_layer.dart';
import 'package:lain/layer/single_folder_layer.dart';
import 'package:lain/layer/single_playlist_layer.dart';
import 'package:lain/layer/songs_layer.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/utils/metadata_utils.dart';

/// Label of the layer currently shown as a root page. The sidebar that used to
/// highlight it is gone; the value still drives "back" (detail pop) handling.
final ValueNotifier<String> currentRootLabel = ValueNotifier('');

final layersManager = LayersManager();

class LayerInfo {
  MyPicture? backgroundPicture;
  Color backgroundCoverArtColor;

  /// The page's cover tint, in the form dialogs and sheets opened from it need.
  final tint = ValueNotifier<Color?>(null);

  final changeNotifier = ValueNotifier(0);
  LayerInfo(this.backgroundPicture, this.backgroundCoverArtColor) {
    tint.value = backgroundCoverArtColor;
  }
}

class LayersManager {
  final Map<Widget, LayerInfo> layerInfoMap = {};

  // lable -> rootLayer
  final Map<String, Widget> rootLayerMap = {};
  // rootLayer -> rootPage
  final Map<Widget, Widget> rootPageMap = {};

  // root -> detail
  final Map<Widget, Widget?> detailWidgetMap = {};
  final Map<Widget, Widget> parentWidgetMap = {};

  Widget? topRootLayer;

  Widget? topRootPage;
  Widget? bottomRootPage;

  /// True while the animation is a step back to the previous root page: the
  /// old page slides out instead of the new one sliding in.
  bool rootGoingBack = false;

  final backgroundChangeNotifier = ValueNotifier(0);
  final switchNotifier = ValueNotifier(0);

  Widget createPage(Widget layer) {
    final layerInfo = layerInfoMap.putIfAbsent(
      layer,
      () => LayerInfo(null, mainVividCoverTint(Colors.grey)),
    );
    return BackdropTintScope(
      tint: layerInfo.tint,
      child: Stack(
        key: GlobalKey(),
        fit: .expand,
        children: [
          ValueListenableBuilder(
            valueListenable: mainPageThemeNotifier,
            builder: (context, value, child) {
              if (value != .vivid) {
                return SizedBox.shrink();
              }
              return ValueListenableBuilder(
                valueListenable: layerInfo.changeNotifier,
                builder: (context, value, child) {
                  // A page with no cover (home before anything has played)
                  // would otherwise paint CoverArtWidget's fallback note
                  // stretched over a white sheet. Nothing to blur either, so
                  // the plain page surface below is the whole background.
                  if (layerInfo.backgroundPicture == null) {
                    return SizedBox.shrink();
                  }
                  return CoverArtWidget(
                    picture: layerInfo.backgroundPicture,
                    color: layerInfo.backgroundCoverArtColor,
                  );
                },
              );
            },
          ),
          ValueListenableBuilder(
            valueListenable: mainPageThemeNotifier,
            builder: (context, value, child) {
              if (value != .vivid) {
                return SizedBox.shrink();
              }

              // ClipRect is important
              return ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                  child: ValueListenableBuilder(
                    valueListenable: layerInfo.changeNotifier,
                    builder: (context, value, child) {
                      if (layerInfo.backgroundPicture == null) {
                        return SizedBox.shrink();
                      }
                      return Container(
                        color: layerInfo.backgroundCoverArtColor.withAlpha(mainVividOverlayAlpha()),
                      );
                    },
                  ),
                ),
              );
            },
          ),
          ListenableBuilder(
            listenable: Listenable.merge([
              pageBackgroundColor.valueNotifier,
              mainPageThemeNotifier,
              layerInfo.changeNotifier,
            ]),
            builder: (context, _) {
              // Vivid page backgrounds are translucent washes meant to sit on
              // top of the cover; with no cover they would show whatever is
              // underneath. Be plain white instead of a tinted haze.
              final vividWithoutArt =
                  mainPageThemeNotifier.value == .vivid &&
                  layerInfo.backgroundPicture == null;
              return Material(
                color: vividWithoutArt
                    ? Colors.white
                    : pageBackgroundColor.value,
                child: layer,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget getRootLayer(String label) {
    return rootLayerMap.putIfAbsent(label, () {
      if (label == 'artists') {
        return ArtistsLayer(key: GlobalKey());
      } else if (label == 'albums') {
        return AlbumsLayer(key: GlobalKey());
      } else if (label == 'folders') {
        return FoldersLayer(key: GlobalKey());
      } else if (label == 'home') {
        return HomeLayer(key: GlobalKey());
      } else if (label == 'songs') {
        return SongsLayer(key: GlobalKey());
      } else if (label == 'frequently') {
        return FrequentlyLayer(key: GlobalKey());
      } else if (label == 'recently') {
        return RecentlyLayer(key: GlobalKey());
      } else if (label == 'rediscovery') {
        return RediscoveryLayer(key: GlobalKey());
      } else if (label == 'recentlyAdded') {
        return RecentlyAddedLayer(key: GlobalKey());
      } else if (label == 'randomSongs') {
        return RandomSongsLayer(key: GlobalKey());
      } else if (label == 'playlists') {
        return PlaylistsLayer(key: GlobalKey());
      } else if (label == 'settings') {
        return SettingsLayer(key: GlobalKey());
      } else {
        return SinglePlaylistLayer(
          key: GlobalKey(),
          playlist: playlistManager.getPlaylistByName(label.substring(1))!,
          isRoot: true,
        );
      }
    });
  }

  /// Root layers are switched, not pushed, so nothing remembers the order they
  /// were visited in. Keeping it lets "back" return to the previous page (the
  /// home hub switches layers) instead of offering to quit the app.
  final List<String> _rootHistory = [];

  void switchRootLayer(String label, {bool record = true}) {
    // Going to a page on purpose means its list: not a detail left open on top
    // of it, and not the several a burst of taps used to leave behind. Stepping
    // back (record: false) keeps them, so "back" returns where the user was.
    if (record) {
      unawaited(_closeDetails(label));
    }

    Widget layer = getRootLayer(label);
    if (layer == topRootLayer) {
      return;
    }

    topRootLayer = layer;
    if (isMobile) {
      bottomRootPage = topRootPage;
      topRootPage = rootPageMap.putIfAbsent(
        topRootLayer!,
        () => createPage(topRootLayer!),
      );
    }

    rootGoingBack = !record;
    currentRootLabel.value = label;
    if (record) {
      // Like a browser: re-visiting a page drops whatever came after it.
      final index = _rootHistory.indexOf(label);
      if (index != -1) {
        _rootHistory.removeRange(index + 1, _rootHistory.length);
      } else {
        _rootHistory.add(label);
        if (_rootHistory.length > 12) {
          _rootHistory.removeAt(0);
        }
      }
    }
    switchNotifier.value++;
    updateBackground();
  }

  /// Goes back to the previously shown root layer. False when the current page
  /// is the first one (home), which is when "back" may leave the app.
  bool popRootLayer() {
    if (_rootHistory.length <= 1) {
      return false;
    }
    _rootHistory.removeLast();
    switchRootLayer(_rootHistory.last, record: false);
    return true;
  }

  void removeLayerIfNeed(dynamic target) async {
    if (target is Playlist) {
      String key = '_${target.name}';
      final rootLayer = getRootLayer('playlists');
      if ((detailWidgetMap[rootLayer] as SinglePlaylistLayer?)?.playlist ==
          target) {
        popDetail('playlists');
      }
      final removedLayer = rootLayerMap.remove(key);
      if (removedLayer == topRootLayer) {
        switchRootLayer('songs');
      }
      // prevent black screen appear
      await Future.delayed(Duration(milliseconds: 500));
      rootPageMap.remove(removedLayer);
    } else if (target is Artist) {
      final rootLayer = getRootLayer('artists');
      if ((detailWidgetMap[rootLayer] as SingleArtistLayer?)?.artist ==
          target) {
        popDetail('artists');
      }
    } else if (target is Album) {
      final rootLayer = getRootLayer('albums');
      if ((detailWidgetMap[rootLayer] as SingleAlbumLayer?)?.album == target) {
        popDetail('albums');
      }
    } else if (target is Folder) {
      final rootLayer = getRootLayer('folders');
      if ((detailWidgetMap[rootLayer] as SingleFolderLayer?)?.folder ==
          target) {
        popDetail('folders');
      }
    } else {
      assert(false);
    }
  }

  /// The song collection a detail layer stands for, or null for the ones that
  /// stand for none of them (the settings pages).
  Object? _detailTarget(Widget? layer) {
    if (layer is SingleArtistLayer) {
      return layer.artist;
    }
    if (layer is SingleAlbumLayer) {
      return layer.album;
    }
    if (layer is SingleFolderLayer) {
      return layer.folder;
    }
    if (layer is SinglePlaylistLayer) {
      return layer.playlist;
    }
    return null;
  }

  /// When the last detail was opened. A route takes a moment to appear, and a
  /// burst of taps inside that window used to stack page upon page.
  DateTime? _lastDetailPushAt;

  bool get _detailPushTooSoon =>
      _lastDetailPushAt != null &&
      DateTime.now().difference(_lastDetailPushAt!) <
          const Duration(milliseconds: 350);

  /// The navigator and visibility of a root page, by its label; null when the
  /// label names no page.
  (GlobalKey<NavigatorState>, ValueNotifier<bool>)? _rootTargetOf(
    String label,
  ) {
    switch (label) {
      case 'artists':
        return (artistsKey, artistsVisibleNotifier);
      case 'albums':
        return (albumsKey, albumsVisibleNotifier);
      case 'folders':
        return (foldersKey, foldersVisibleNotifier);
      case 'home':
        return (homeKey, homeVisibleNotifier);
      case 'playlists':
        return (playlistsKey, playlistsVisibleNotifier);
      case 'settings':
        return (settingsKey, settingsVisibleNotifier);
    }
    return null;
  }

  /// Visibility of the root page named [label], for a detail that has to keep
  /// the page it is mounted on out of sight. Null when the label names no page.
  ValueNotifier<bool>? rootVisibleNotifierOf(String label) =>
      _rootTargetOf(label)?.$2;

  void pushDetail(String label, dynamic detail, {String? mountOn}) async {
    if (viewModeNotifier.value == .bigPicture) {
      return;
    }
    if (_detailPushTooSoon) {
      return;
    }

    // A detail normally mounts inside its own list layer, so the list is the
    // page it slides in over. When the caller names the page it was opened
    // from, the detail mounts there instead - the page the user is on stays
    // behind it and going back returns to it, rather than to the list.
    var mountLabel = (mountOn != null && mountOn.isNotEmpty) ? mountOn : label;
    final mountedOn = mountLabel == label ? null : _rootTargetOf(mountLabel);
    if (mountedOn == null) {
      mountLabel = label;
    }
    final rootLayer = getRootLayer(mountLabel);

    // Tapping the same row again - before the page is even up, or after it has
    // settled - must not open a second copy of it.
    if (_detailTarget(detailWidgetMap[rootLayer]) == detail) {
      return;
    }
    _lastDetailPushAt = DateTime.now();

    late GlobalKey<NavigatorState> rootKey;
    late ValueNotifier<bool> visibleNotifier;
    late Widget detailLayer;
    // When the detail is mounted on another page, that page's label travels
    // with it: the detail's own back button has to pop the very layer the route
    // was pushed onto, not the list it belongs to.
    final ownMountLabel = mountedOn != null ? mountLabel : null;
    if (label == 'artists') {
      rootKey = artistsKey;
      visibleNotifier = artistsVisibleNotifier;
      detailLayer = SingleArtistLayer(
        artist: detail,
        mountedOnLabel: ownMountLabel,
      );
    } else if (label == 'albums') {
      rootKey = albumsKey;
      visibleNotifier = albumsVisibleNotifier;
      detailLayer = SingleAlbumLayer(
        album: detail,
        mountedOnLabel: ownMountLabel,
      );
    } else if (label == 'folders') {
      rootKey = foldersKey;
      visibleNotifier = foldersVisibleNotifier;
      detailLayer = SingleFolderLayer(folder: detail);
    } else if (label == 'home') {
      rootKey = homeKey;
      visibleNotifier = homeVisibleNotifier;
      if (detail is Album) {
        detailLayer = SingleAlbumLayer(album: detail, isHomeDetaile: true);
      } else {
        detailLayer = SinglePlaylistLayer(
          playlist: detail,
          isRoot: false,
          isHomeDetaile: true,
        );
      }
    } else if (label == 'playlists') {
      rootKey = playlistsKey;
      visibleNotifier = playlistsVisibleNotifier;
      detailLayer = SinglePlaylistLayer(playlist: detail, isRoot: false);
    } else {
      rootKey = settingsKey;
      visibleNotifier = settingsVisibleNotifier;
      if (detail == 'about') {
        detailLayer = AboutLayer();
      } else if (detail == 'license') {
        visibleNotifier = aboutVisibleNotifier;
        detailLayer = LicenseLayer();
      } else if (detail == 'premium') {
        detailLayer = PremiumLayer();
      } else {
        detailLayer = FontPickerLayer();
      }
    }
    if (detailWidgetMap[rootLayer] == null) {
      parentWidgetMap[detailLayer] = rootLayer;
    } else {
      parentWidgetMap[detailLayer] = detailWidgetMap[rootLayer]!;
    }
    detailWidgetMap[rootLayer] = detailLayer;

    // Mounted elsewhere than its own list: the page it was opened from owns the
    // navigator and the visibility, so its list is not revealed underneath.
    if (mountedOn != null) {
      rootKey = mountedOn.$1;
      visibleNotifier = mountedOn.$2;
    }

    final detailPage = createPage(detailLayer);
    rootKey.currentState?.push(
      DynamicDetailRoute(
        builder: (context) {
          if (isTooNarrow(context)) {
            return detailPage;
          }
          return detailLayer;
        },
        // The route carries the page it belongs to: popping it (by gesture or
        // by button) looks that page up to make it visible again.
        label: mountLabel,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      visibleNotifier.value = false;
    });

    // After the page is up: this waits for the new cover to load (it may have
    // to be downloaded), which must not hold the page back.
    await updateBackground();
  }

  Future<bool> popDetail(String label, {bool executePop = true}) async {
    // Leaving a page clears the guard in pushDetail: opening another one right
    // after going back is a normal thing to do.
    _lastDetailPushAt = null;

    if (rootLayerMap[label] == null) {
      return false;
    }
    final rootLayer = getRootLayer(label);
    if (detailWidgetMap[rootLayer] == null) {
      return false;
    }

    final detailLayer = detailWidgetMap.remove(rootLayer);
    final parentLayer = parentWidgetMap.remove(detailLayer);

    late GlobalKey<NavigatorState> rootKey;
    late ValueNotifier<bool> visibleNotifier;
    if (label == 'artists') {
      rootKey = artistsKey;
      visibleNotifier = artistsVisibleNotifier;
    } else if (label == 'albums') {
      rootKey = albumsKey;
      visibleNotifier = albumsVisibleNotifier;
    } else if (label == 'folders') {
      rootKey = foldersKey;
      visibleNotifier = foldersVisibleNotifier;
    } else if (label == 'home') {
      rootKey = homeKey;
      visibleNotifier = homeVisibleNotifier;
    } else if (label == 'playlists') {
      rootKey = playlistsKey;
      visibleNotifier = playlistsVisibleNotifier;
    } else {
      rootKey = settingsKey;
      visibleNotifier = settingsVisibleNotifier;
      if (detailLayer is LicenseLayer) {
        detailWidgetMap[rootLayer] = parentLayer;
        visibleNotifier = aboutVisibleNotifier;
      }
    }

    if ((rootKey.currentState?.canPop() ?? false) && executePop) {
      rootKey.currentState?.pop();
    }
    // Put whatever this detail was opened over back in place, so that page's
    // own back button still has something to pop (e.g. an album opened from a
    // song list returns to the song list, not to nowhere).
    detailWidgetMap[rootLayer] = parentLayer;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      visibleNotifier.value = true;
    });

    // After the pop, for the same reason as in pushDetail.
    await updateBackground();

    return true;
  }

  /// Closes every detail of [label], so that switching to that layer shows its
  /// list rather than whatever was left open on top of it.
  Future<void> _closeDetails(String label) async {
    while (await popDetail(label)) {}
  }

  /// Closes [label]'s details and only then switches to it. Awaiting matters:
  /// a detail pushed before the cleanup finishes would be popped by it.
  Future<void> switchRootLayerAndClose(String label) async {
    await _closeDetails(label);
    switchRootLayer(label);
  }

  Future<void> pushDetailIfNeed(dynamic detail, {String? mountOn}) async {
    final label = detail is Artist ? 'artists' : 'albums';
    final rootLayer = getRootLayer(mountOn ?? label);
    final shown = detailWidgetMap[rootLayer];

    final alreadyShown = detail is Artist
        ? shown is SingleArtistLayer && shown.artist == detail
        : shown is SingleAlbumLayer && shown.album == detail;
    if (alreadyShown) {
      return;
    }

    if (mountOn != null && mountOn.isNotEmpty) {
      // Opened from another page: there is no list of its own to clear, and the
      // page it came from has to stay behind it.
      pushDetail(label, detail, mountOn: mountOn);
      return;
    }

    await Future.delayed(Duration(milliseconds: 500));
    if (await popDetail(label)) {
      await Future.delayed(Duration(milliseconds: 500));
    }
    pushDetail(label, detail);
  }

  MyPicture? _getBackgroundPicture(Widget layer) {
    if (layer is SingleArtistLayer) {
      return layer.artist.picture;
    } else if (layer is SingleAlbumLayer) {
      return layer.album.picture;
    } else if (layer is SingleFolderLayer) {
      return layer.folder.picture;
    } else if (layer is SongsLayer) {
      return _sortedCover(library.songList, librarySortKey);
    } else if (layer is FrequentlyLayer) {
      return getFirstSong(history.frequentlySongList)?.picture;
    } else if (layer is RecentlyLayer) {
      return getFirstSong(history.recentlySongList)?.picture;
    } else if (layer is RecentlyAddedLayer) {
      return getFirstSong(library.recentlyAddedSongList)?.picture;
    } else if (layer is SinglePlaylistLayer) {
      return layer.playlist.picture;
    } else {
      return currentSongNotifier.value?.picture;
    }
  }

  /// Cover of a list that the user can reorder: its first song as the page in
  /// front of them shows it, so the backdrop follows the chosen order.
  MyPicture? _sortedCover(List<MyAudioMetadata> songs, String sortKey) {
    final ordered = List<MyAudioMetadata>.from(songs);
    sortSongList(songSortTypeNotifier(sortKey).value, ordered);
    return getFirstSong(ordered)?.picture;
  }

  void _updateLayerInfo(
    Widget layer,
    MyPicture? bgPicture,
    Color bgCoverArtColor,
  ) {
    final layerInfo = layerInfoMap.putIfAbsent(
      layer,
      () => LayerInfo(bgPicture, bgCoverArtColor),
    );
    if (layerInfo.backgroundPicture != bgPicture ||
        layerInfo.backgroundCoverArtColor != bgCoverArtColor) {
      layerInfo.backgroundPicture = bgPicture;
      layerInfo.backgroundCoverArtColor = bgCoverArtColor;
      layerInfo.tint.value = bgCoverArtColor;
      layerInfo.changeNotifier.value++;
    }
  }

  /// Gives a page opened as a route the same backdrop a root layer has, coloured
  /// from [picture]; the page is wrapped with createPage by the caller.
  Future<void> styleRouteLayer(Widget layer, MyPicture? picture) async {
    final color = mainVividCoverTint(await computeColor(picture));
    _updateLayerInfo(layer, picture, color);
  }

  Future<void> updateBackground() async {
    if (topRootLayer == null || viewModeNotifier.value == .bigPicture) {
      return;
    }

    Widget displayLayer = topRootLayer!;
    Widget? tmpLayer = detailWidgetMap[topRootLayer];
    if (tmpLayer != null) {
      displayLayer = tmpLayer;
      while ((tmpLayer = parentWidgetMap[tmpLayer]) != null) {
        final tmpBgPicture = _getBackgroundPicture(tmpLayer!);
        final tmpBgCoverArtColor = await computeColor(tmpBgPicture);
        _updateLayerInfo(tmpLayer, tmpBgPicture, tmpBgCoverArtColor);
      }
    }

    backgroundPicture = _getBackgroundPicture(displayLayer);
    backgroundCoverArtColor = mainVividCoverTint(
      await computeColor(backgroundPicture),
    );
    _updateLayerInfo(displayLayer, backgroundPicture, backgroundCoverArtColor);

    if (mainPageThemeNotifier.value == .vivid) {
      searchFieldColor.updateColor();
      buttonColor.updateColor();
      dividerColor.updateColor();
      selectedItemColor.updateColor();
      backgroundChangeNotifier.value++;
    }
  }

  /// Repaints every already-built vivid backdrop with the current cover-blend
  /// setting, without waiting for a page switch or a cover change.
  void refreshVividOverlay() {
    for (final info in layerInfoMap.values) {
      info.changeNotifier.value++;
    }
    backgroundChangeNotifier.value++;
  }

  void clearAll() async {
    popDetail('artists', executePop: false);
    popDetail('albums', executePop: false);
    popDetail('folders', executePop: false);
    popDetail('playlists', executePop: false);
    popDetail('home', executePop: false);
    while (await layersManager.popDetail('settings')) {}

    layerInfoMap.clear();
    rootLayerMap.clear();
    rootPageMap.clear();

    topRootLayer = null;
    topRootPage = null;
    bottomRootPage = null;

    switchNotifier.value++;
  }

  void clearDataLayers() {
    popDetail('artists', executePop: false);
    popDetail('albums', executePop: false);
    popDetail('folders', executePop: false);
    popDetail('playlists', executePop: false);
    popDetail('home', executePop: false);

    layerInfoMap.removeWhere((k, v) => k != topRootLayer);
    rootLayerMap.removeWhere((k, v) => k != 'settings');
    rootPageMap.removeWhere((k, v) => k != topRootLayer);

    switchNotifier.value++;

    bottomRootPage = null;
  }

  void clearArtistAlbum() {
    popDetail('artists', executePop: false);
    popDetail('albums', executePop: false);

    final artistsLayer = rootLayerMap['artists'];
    final albumLayer = rootLayerMap['albums'];

    layerInfoMap.removeWhere((k, v) => k == artistsLayer || k == albumLayer);
    rootPageMap.removeWhere((k, v) => k == artistsLayer || k == albumLayer);
    rootLayerMap.removeWhere((k, v) => k == 'artists' || k == 'albums');

    switchNotifier.value++;

    bottomRootPage = null;
  }
}
