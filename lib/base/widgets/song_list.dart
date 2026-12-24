import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:auto_size_text/auto_size_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:smooth_corner/smooth_corner.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/services/download_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/keyboard.dart';
import 'package:lain/base/services/local_song_actions.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/media_query.dart';
import 'package:lain/base/utils/source_type.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/alphabet_index.dart';
import 'package:lain/base/widgets/auto_reveal_scrollbar.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/morph_icon.dart';
import 'package:lain/base/widgets/rediscovery_stats.dart';
import 'package:lain/base/data/folder.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/edit_metadata.dart';
import 'package:lain/base/widgets/cache_badge.dart';
import 'package:lain/base/widgets/quality_badge.dart';
import 'package:lain/base/widgets/my_divider.dart';
import 'package:lain/base/widgets/my_location.dart';
import 'package:lain/base/widgets/my_scaffold.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/library_organize_page.dart';
import 'package:lain/base/widgets/metadata_batch_deck_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/base/widgets/sort_sheet.dart';
import 'package:lain/base/widgets/themed_route.dart';
import 'package:lain/base/widgets/play_next_button.dart';
import 'package:lain/base/widgets/playlist_widgets.dart';
import 'package:lain/base/widgets/song_info.dart';
import 'package:lain/base/widgets/skeleton.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/landscape_view/title_bar.dart';
import 'package:lain/layer/albums_layer.dart';
import 'package:lain/layer/artists_layer.dart';
import 'package:lain/layer/folders_layer.dart';
import 'package:lain/layer/home_layer.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/layer/playlists_layer.dart';
import 'package:lain/portrait_view/my_search_field.dart';
import 'package:lain/portrait_view/play_bar.dart';
import 'package:text_scroll/text_scroll.dart';

part '../../landscape_view/panels/song_list_panel.dart';
part '../../portrait_view/pages/song_list_page.dart';

/// App-bar label of a detail opened as its own route; the leading action pops
/// the route instead of going back to a layer.
const pushedRouteLabel = '__pushed__';

/// Opens an album's page as a route on top of whatever is showing, so going
/// back returns there exactly. Used from a song's menu, the artist's album
/// strip and the search results.
void pushAlbumDetail(Album album) {
  _pushSongListRoute(
    (context) => SongList(album: album, isRoot: false, pushedRoute: true),
    album.picture,
  );
}

/// Opens an artist's page as a route; see [pushAlbumDetail].
void pushArtistDetail(Artist artist) {
  _pushSongListRoute(
    (context) => SongList(artist: artist, isRoot: false, pushedRoute: true),
    artist.picture,
  );
}

/// Opens a playlist's page as a route; see [pushAlbumDetail].
void pushPlaylistDetail(Playlist playlist) {
  _pushSongListRoute(
    (context) => SongList(playlist: playlist, isRoot: false, pushedRoute: true),
    playlist.picture,
  );
}

/// A detail page floats over the current page, themed and keeping the play bar.
void _pushSongListRoute(WidgetBuilder builder, MyPicture? picture) {
  globalNavigatorKey.currentState?.push(themedRoute(builder, picture: picture));
}

/// Set while a list is selecting songs. The Android back handler checks it so a
/// back gesture leaves selection instead of leaving the page.
final songListSelectionExit = ValueNotifier<VoidCallback?>(null);

class SongList extends StatefulWidget {
  final Playlist? playlist;
  final Artist? artist;
  final Album? album;
  final Folder? folder;
  final bool isFrequently;
  final bool isRediscovery;
  final bool isRecently;
  final bool isRecentlyAdded;
  final bool isRandom;

  final bool isRoot;

  final bool isHomeDetail;

  /// Whether this song list was opened as a plain route on the root navigator
  /// (an album or artist opened directly from a song's menu). Its back button
  /// then simply pops the route, which returns to exactly the page it was
  /// opened from - no layer switching, and no leftover page behind it.
  final bool pushedRoute;

  /// Label of the page this detail is mounted on, when it is not its own list
  /// (e.g. viewing an album from a song list). The back button then returns to
  /// that page.
  final String? mountedOnLabel;

  /// The songs to show, when they are not exactly [artist]'s stored list - an
  /// artist page re-decides who belongs to the artist on every build, so a
  /// stale membership cannot outlive a tag edit.
  final List<MyAudioMetadata>? songListOverride;

  const SongList({
    super.key,
    this.playlist,
    this.artist,
    this.album,
    this.folder,
    this.songListOverride,
    this.isFrequently = false,
    this.isRediscovery = false,
    this.isRecently = false,
    this.isRecentlyAdded = false,
    this.isRandom = false,
    this.isRoot = true,
    this.isHomeDetail = false,
    this.pushedRoute = false,
    this.mountedOnLabel,
  });

  @override
  State<StatefulWidget> createState() => _SongListState();
}

class _SongListState extends State<SongList> {
  String title = '';
  List<MyAudioMetadata> songList = [];
  List<MyAudioMetadata> tmpSongList = [];

  Playlist? playlist;
  Artist? artist;
  Album? album;
  Folder? folder;

  bool isLibrary = false;
  bool isFrequently = false;
  bool isRediscovery = false;
  bool isRecently = false;
  bool isRecentlyAdded = false;
  bool isRandom = false;

  /// Whether this song list gets the auto-revealing scrollbar.
  ///
  /// A playlist's songs and the library in any order but title are the lists
  /// the user scrolls through for a long time. The title orders already offer
  /// the alphabet index for jumping around, so they keep the plain list.
  bool wantsAutoRevealScrollbar(int sortType) =>
      playlist != null || (isLibrary && sortType != 1 && sortType != 2);

  bool canModify = false;

  Timer? timer;

  bool waitForSecondClick = false;
  Timer? doubleClicktimer;

  Timer? searchTimer;

  final currentSongListNotifier = ValueNotifier<List<MyAudioMetadata>>([]);

  final listIsScrollingNotifier = ValueNotifier(false);
  final scrollController = ScrollController();
  final textController = TextEditingController();

  String get searchValue => textController.text;

  bool isSearching = false;

  ValueNotifier<int> sortTypeNotifier = ValueNotifier(0);

  /// First song of the list as it is ordered, which is the list's cover. Kept
  /// apart from the shown list so that a search does not change the cover.
  final coverSongNotifier = ValueNotifier<MyAudioMetadata?>(null);
  ValueNotifier<int> changeNotifier = ValueNotifier(0);

  Map<MyAudioMetadata, ValueNotifier<bool>> isSelectedNotifierMap = {};

  int continuousSelectBeginIndex = 0;

  /// In-place multi-select. The list itself becomes the selection surface, so
  /// no second page is pushed: each row swaps its actions for a circle, tapping
  /// a row toggles it, and holding then sliding keeps selecting every row the
  /// finger passes over.
  final selectionModeNotifier = ValueNotifier<bool>(false);
  final selectedCountNotifier = ValueNotifier<int>(0);
  final dragSelectingNotifier = ValueNotifier<bool>(false);
  int _dragAnchorIndex = -1;
  double _dragAnchorY = 0;

  /// Height of one row while dragging over the list. Rows with a stats line are
  /// taller, so drag selection uses the current list's extent.
  double get _selectionRowExtent =>
      (isRediscovery ||
          isFrequently ||
          isRecently ||
          isRecentlyAdded ||
          sortTypeNotifier.value == 17 ||
          sortTypeNotifier.value == 18)
      ? 74
      : 60;

  List<MyAudioMetadata> get selectionSongs => currentSongListNotifier.value;

  bool isSelected(MyAudioMetadata song) =>
      isSelectedNotifierMap[song]?.value ?? false;

  void updateSelectedCount() {
    var count = 0;
    for (final song in selectionSongs) {
      if (isSelected(song)) {
        count++;
      }
    }
    selectedCountNotifier.value = count;
  }

  List<MyAudioMetadata> get selectedSongs => [
    for (final song in selectionSongs)
      if (isSelected(song)) song,
  ];

  void enterSelectionMode({MyAudioMetadata? song}) {
    tryVibrate();
    for (final notifier in isSelectedNotifierMap.values) {
      notifier.value = false;
    }
    if (song != null) {
      isSelectedNotifierMap[song]?.value = true;
    }
    selectionModeNotifier.value = true;
    songListSelectionExit.value = exitSelectionMode;
    songListSelectionPanelActive.value = true;
    updateSelectedCount();
  }

  void exitSelectionMode() {
    if (songListSelectionExit.value == exitSelectionMode) {
      songListSelectionExit.value = null;
    }
    selectionModeNotifier.value = false;
    songListSelectionPanelActive.value = false;
    for (final notifier in isSelectedNotifierMap.values) {
      notifier.value = false;
    }
    selectedCountNotifier.value = 0;
    _dragAnchorIndex = -1;
    dragSelectingNotifier.value = false;
  }

  void toggleSelected(MyAudioMetadata song) {
    final notifier = isSelectedNotifierMap[song];
    if (notifier == null) {
      return;
    }
    notifier.value = !notifier.value;
    if (notifier.value) {
      tryVibrateLight();
    }
    updateSelectedCount();
  }

  void toggleSelectAll() {
    final songs = selectionSongs;
    final select =
        !(songs.isNotEmpty && selectedCountNotifier.value == songs.length);
    for (final song in songs) {
      isSelectedNotifierMap[song]?.value = select;
    }
    updateSelectedCount();
  }

  void _selectRange(int anchor, int index) {
    final songs = selectionSongs;
    if (songs.isEmpty) {
      return;
    }
    final left = math.min(anchor, index);
    final right = math.max(anchor, index);
    for (var i = left; i <= right && i < songs.length; i++) {
      if (i >= 0) {
        isSelectedNotifierMap[songs[i]]?.value = true;
      }
    }
    updateSelectedCount();
  }

  /// While a long press is held, every row the finger passes over is selected.
  /// The anchor is the row where the press started; the delta is converted to a
  /// row offset with the list's own row height, so it also works on the taller
  /// stats rows.
  void _dragSelectTo(double dy) {
    if (_dragAnchorIndex < 0) {
      return;
    }
    final songs = selectionSongs;
    if (songs.isEmpty) {
      return;
    }
    final moved = ((dy - _dragAnchorY) / _selectionRowExtent).round();
    final target = (_dragAnchorIndex + moved).clamp(0, songs.length - 1);
    _selectRange(_dragAnchorIndex, target);
  }

  /// A row's long-press entry into selection, and the drag that follows it.
  Widget selectionDragDetector(Widget child, MyAudioMetadata song, int index) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (details) {
        if (!selectionModeNotifier.value) {
          enterSelectionMode(song: song);
        } else {
          isSelectedNotifierMap[song]?.value = true;
          updateSelectedCount();
        }
        _dragAnchorIndex = index;
        _dragAnchorY = details.globalPosition.dy;
        dragSelectingNotifier.value = true;
      },
      onLongPressMoveUpdate: (details) =>
          _dragSelectTo(details.globalPosition.dy),
      onLongPressEnd: (_) {
        _dragAnchorIndex = -1;
        dragSelectingNotifier.value = false;
      },
      onLongPressCancel: () {
        _dragAnchorIndex = -1;
        dragSelectingNotifier.value = false;
      },
      child: child,
    );
  }

  /// The circle that replaces a row's actions while selecting.
  Widget selectionCircle(MyAudioMetadata song) {
    return ValueListenableBuilder(
      valueListenable: isSelectedNotifierMap[song]!,
      builder: (context, selected, child) {
        return IconButton(
          onPressed: () => toggleSelected(song),
          icon: Icon(
            selected
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 23,
            color: selected ? iconColor.value : iconColor.value.withAlpha(130),
          ),
        );
      },
    );
  }

  Widget _bulkActionLabel(String label, Color color) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, color: color),
    );
  }

  /// Select-all / count / done row shown above the list while selecting.
  Widget selectionHeader(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          ValueListenableBuilder(
            valueListenable: selectedCountNotifier,
            builder: (context, selected, child) {
              final all =
                  selectionSongs.isNotEmpty &&
                  selected == selectionSongs.length;
              return InkResponse(
                onTap: toggleSelectAll,
                radius: 22,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(
                    all
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: all ? iconColor.value : textColor.withAlpha(140),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Text(l10n.selectAll, style: const TextStyle(fontSize: 15)),
          const Spacer(),
          ValueListenableBuilder(
            valueListenable: selectedCountNotifier,
            builder: (context, count, child) {
              return Text(
                l10n.selectedCount(count),
                style: TextStyle(fontSize: 13, color: textColor.withAlpha(150)),
              );
            },
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: l10n.complete,
            onPressed: exitSelectionMode,
            icon: Icon(Icons.done_rounded, size: 24, color: iconColor.value),
          ),
        ],
      ),
    );
  }

  /// Opaque surface of the selection bars: in vivid mode the page colour is a
  /// translucent wash over the cover, and a floating bar painted with it was
  /// unreadable over the song list. Blend it with the page's cover tint the
  /// way the bottom sheets do.
  Color _selectionBarColor(ValueListenable<Color?>? tint) {
    final coverTint = tint?.value;
    return mainPageThemeNotifier.value == .vivid && coverTint != null
        ? Color.alphaBlend(colorManager.getSpecificBgColor(), coverTint)
        : colorManager.getSpecificOpaqueBgColor();
  }

  /// What the selection surface redraws for: theme, page backdrop and the
  /// page's own cover tint.
  Listenable _selectionSurfaceListenable(ValueListenable<Color?>? tint) {
    return Listenable.merge([
      mainPageThemeNotifier,
      layersManager.backgroundChangeNotifier,
      pageBackgroundColor.valueNotifier,
      panelColor.valueNotifier,
      ?tint,
    ]);
  }

  /// The bulk actions row, without a surface of its own. Shared by the
  /// standalone bar and the merged bottom panel.
  Widget _selectionActionRow(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder(
      valueListenable: selectedCountNotifier,
      builder: (context, count, child) {
        final valid = count > 0;
        final color = valid ? iconColor.value : iconColor.value.withAlpha(120);
        Widget action(IconData icon, String label, VoidCallback onTap) {
          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: valid ? onTap : null,
                  icon: Icon(icon),
                  color: color,
                ),
                _bulkActionLabel(label, color),
              ],
            ),
          );
        }

        return SafeArea(
          top: false,
          child: SizedBox(
            height: 78,
            child: Row(
              children: [
                action(Icons.playlist_add_rounded, l10n.add2Queue, () {
                  tryVibrate();
                  final songs = selectedSongs;
                  for (final song in songs) {
                    audioHandler.add2Last(song);
                  }
                  showCenterMessage('Added to Play Queue');
                  audioHandler.saveAllStates();
                  exitSelectionMode();
                }),
                action(Icons.add_rounded, l10n.add2Playlist, () {
                  tryVibrate();
                  showAddPlaylistDialog(
                    context,
                    selectedSongs.reversed.toList(),
                  );
                  exitSelectionMode();
                }),
                if (isLocalLibrary)
                  action(Icons.search_rounded, l10n.batchSearchTags, () {
                    tryVibrate();
                    final songs = selectedSongs;
                    exitSelectionMode();
                    Navigator.of(context).push(
                      settingsPageRoute<void>(
                        () => MetadataBatchDeckPage(songs: songs),
                      ),
                    );
                  }),
                if (playlist != null)
                  action(
                    Icons.playlist_remove_rounded,
                    l10n.removeFromPlaylist,
                    () async {
                      tryVibrate();
                      final songs = selectedSongs;
                      if (await showConfirmDialog(
                        context,
                        l10n.removeFromPlaylist,
                      )) {
                        playlist!.remove(songs);
                        exitSelectionMode();
                      }
                    },
                  ),
                action(Icons.delete_rounded, l10n.removeFromLibrary, () async {
                  tryVibrate();
                  final songs = selectedSongs;
                  if (songs.isEmpty) {
                    return;
                  }
                  final confirmed = await showConfirmDialog(
                    context,
                    l10n.removeFromLibrary,
                  );
                  if (!confirmed) {
                    return;
                  }
                  await library.hideSongs(songs);
                  showCenterMessage(l10n.removedFromLibrary);
                  exitSelectionMode();
                  updateSongList();
                }),
                if (isLocalLibrary)
                  action(
                    Icons.delete_forever_rounded,
                    l10n.deleteFile,
                    () async {
                      tryVibrate();
                      final songs = selectedSongs;
                      final confirmed = await showConfirmDialog(
                        context,
                        l10n.deleteFile,
                        subtitle: l10n.deleteFileConfirm,
                      );
                      if (!confirmed) {
                        return;
                      }
                      var deleted = 0;
                      for (final song in songs) {
                        try {
                          if (await localSongActions.deleteFile(song)) {
                            deleted++;
                          }
                        } catch (e) {
                          debugPrint('[delete] ${song.path}: $e');
                        }
                      }
                      showCenterMessage('${l10n.fileDeleted} ($deleted)');
                      exitSelectionMode();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The bulk actions under the list while selecting, on their own opaque
  /// strip (landscape and other views that have no floating play bar to merge
  /// with).
  Widget selectionActionBar(BuildContext context) {
    final tint = surfaceTintOf(context);
    return ListenableBuilder(
      listenable: _selectionSurfaceListenable(tint),
      builder: (context, child) =>
          Material(color: _selectionBarColor(tint), child: child),
      child: _selectionActionRow(context),
    );
  }

  /// The merged bottom panel shown while selecting in the portrait list: the
  /// play row (when a song is loaded) sits above the bulk actions, sharing one
  /// opaque panel with rounded top corners instead of a floating pill plus a
  /// square strip.
  Widget selectionBottomPanel(BuildContext context) {
    final tint = surfaceTintOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        _selectionSurfaceListenable(tint),
        currentSongNotifier,
      ]),
      builder: (context, _) {
        final song = currentSongNotifier.value;
        return Material(
          color: _selectionBarColor(tint),
          clipBehavior: Clip.antiAlias,
          shape: SmoothRectangleBorder(
            smoothness: 1,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (song != null) ...[
                SizedBox(height: 60, child: PlayBarBody(song: song)),
                Container(
                  height: 0.5,
                  color: colorManager.getSpecificDividerColor().withAlpha(40),
                ),
              ],
              _selectionActionRow(context),
            ],
          ),
        );
      },
    );
  }

  void showSelectionLocalActions(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selected = selectedSongs;
    if (selected.isEmpty) {
      return;
    }
    showAnimationDialog<void>(
      context: context,
      child: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.drive_file_move_rounded,
                color: iconColor.value,
              ),
              title: Text(l10n.organizeSelected),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
                Navigator.of(context).push(
                  settingsPageRoute<void>(
                    () => LibraryOrganizePage(songs: selected),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.search_rounded, color: iconColor.value),
              title: Text(l10n.batchSearchTags),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
                Navigator.of(context).push(
                  settingsPageRoute<void>(
                    () => MetadataBatchDeckPage(songs: selected),
                  ),
                );
              },
            ),
            if (isStreamSource || sourceType == .webdav)
              ListTile(
                leading: Icon(Icons.download_rounded, color: iconColor.value),
                title: Text(l10n.downloadSelected),
                onTap: () async {
                  Navigator.of(context, rootNavigator: true).pop();
                  await downloadManager.startDownloads(selected);
                },
              ),
            ListTile(
              title: Text(l10n.cancel, textAlign: TextAlign.center),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  final showPlayButtonNotifierMap = <MyAudioMetadata, ValueNotifier<bool>>{};

  final padding = const EdgeInsets.symmetric(horizontal: 30);

  ValueNotifier<bool>? rootVisibleNotifier;
  Function()? backToRoot;

  bool hideOthers = false;

  String rootLabel = '';

  bool prepareing = true;

  /// A random order is a property of this visit, not of the library. The seed
  /// is chosen when the user picks "random" and every rebuild sorts by a hash
  /// of (seed, song id), so a background library update or a second frame does
  /// not reshuffle the list under the user's finger. Picking random again makes
  /// a new seed and therefore a new order.
  int _randomSeed = 0;

  int _randomKey(MyAudioMetadata song) => Object.hash(_randomSeed, song.id);

  void _reseedRandom() {
    _randomSeed = DateTime.now().microsecondsSinceEpoch;
  }

  List<String> similarArtistNames = [];

  /// Server description of the album being viewed, fetched once when the page
  /// opens (only Navidrome has one).
  String? albumDescription;

  /// Whether the album/artist page can be marked as a favourite.
  bool get canFavorite {
    if (album == null && artist == null) {
      return false;
    }
    if (isNotStreamSource) {
      return true;
    }
    return streamClient?.supportsEntityFavorites == true;
  }

  ArtistAlbumBase? get favoriteEntity => album ?? artist;

  bool get reorderable {
    return canModify &&
        searchValue.isEmpty &&
        sortTypeNotifier.value == 0 &&
        (playlist != null ||
            folder != null ||
            (isLibrary && isNotStreamSource));
  }

  bool get isFixed => isMobile || !reorderable;

  void updateHideOthers() {
    setState(() {
      hideOthers = rootVisibleNotifier!.value;
    });
  }

  String getTitleText(AppLocalizations l10n) {
    return isLibrary
        ? l10n.songs
        : playlist?.isFavorite == true
        ? l10n.favorites
        : isFrequently
        ? l10n.frequently
        : isRediscovery
        ? l10n.rediscovery
        : isRecently
        ? l10n.recently
        : isRecentlyAdded
        ? l10n.recentlyAdded
        : isRandom
        ? l10n.randomSongs
        : title;
  }

  MyPicture? get mainPicture {
    // A server-side playlist cover wins over any song's artwork.
    final playlistCover = playlist?.serverCover;
    if (playlistCover != null) {
      return playlistCover;
    }
    if (isStreamSource && album != null) {
      return album!.picture;
    }
    // An artist's picture is decided by Artist.picture for every source: it
    // falls back to the album cover on its own when there is no artist image,
    // so the detail page and the artist list always agree.
    if (artist != null) {
      return artist!.picture;
    }
    final song = coverSongNotifier.value ?? getFirstSong(songList);
    return song?.picture;
  }

  /// Albums of the artist being viewed, in the order their songs appear.
  List<Album> artistAlbums(List<MyAudioMetadata> songs) {
    final albums = <Album>[];
    for (final song in songs) {
      final album = artistAlbumManager.albumOf(song);
      if (album != null && !albums.contains(album)) {
        albums.add(album);
      }
    }
    return albums;
  }

  /// The songs grouped by album, each group ordered by track number.
  List<(String, List<MyAudioMetadata>)> artistSongGroups(
    List<MyAudioMetadata> songs,
  ) {
    final groups = <String, List<MyAudioMetadata>>{};
    for (final song in songs) {
      groups.putIfAbsent(getAlbum(song), () => []).add(song);
    }
    for (final group in groups.values) {
      group.sort((a, b) => (a.track ?? 9999).compareTo(b.track ?? 9999));
    }
    return [for (final entry in groups.entries) (entry.key, entry.value)];
  }

  /// The first letter of a song's sort key - pinyin for a Chinese title - so
  /// the edge index matches the order the list is actually in.
  String alphabetLetterOf(MyAudioMetadata song) {
    final value = song.compareTitle.trim().toUpperCase();
    if (value.isEmpty) {
      return '#';
    }
    final first = value[0];
    return first.codeUnitAt(0) >= 65 && first.codeUnitAt(0) <= 90 ? first : '#';
  }

  List<String> alphabetLettersOf(List<MyAudioMetadata> songs) {
    final seen = <String>{};
    final letters = <String>[];
    for (final song in songs) {
      final letter = alphabetLetterOf(song);
      if (seen.add(letter)) {
        letters.add(letter);
      }
    }
    letters.sort((a, b) {
      if (a == '#') {
        return 1;
      }
      if (b == '#') {
        return -1;
      }
      return a.compareTo(b);
    });
    return letters;
  }

  /// Jumping by fraction is close enough for a quick index: the list keeps its
  /// fixed row height, and the header only shifts the very first letters.
  void jumpToAlphabetLetter(String letter, List<MyAudioMetadata> songs) {
    if (!scrollController.hasClients || songs.isEmpty) {
      return;
    }
    final index = songs.indexWhere((song) => alphabetLetterOf(song) == letter);
    if (index < 0) {
      return;
    }
    final max = scrollController.position.maxScrollExtent;
    final target = (max * index / songs.length).clamp(0.0, max);
    scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// Top of [song]'s row in the artist view, or -1 when it is not shown: the
  /// album strip and one heading per album come before the songs, and each
  /// group is ordered by track number.
  double artistRowOffsetOf(MyAudioMetadata song, List<MyAudioMetadata> songs) {
    const stripHeight = 148.0;
    const headerHeight = 62.0;
    const rowHeight = 60.0;

    var offset = stripHeight;
    for (final group in artistSongGroups(songs)) {
      offset += headerHeight;
      for (final item in group.$2) {
        if (item == song) {
          return offset;
        }
        offset += rowHeight;
      }
    }
    return -1;
  }

  /// Opens an album of the artist: the albums layer owns album detail pages.
  Future<void> openArtistAlbum(Album album) async {
    pushAlbumDetail(album);
  }

  /// A scroll-reactive cover: as the page moves up, the header cover drifts a
  /// little faster and shrinks, giving the detail page a light parallax.
  Widget parallaxCover(Widget child) {
    return AnimatedBuilder(
      animation: scrollController,
      builder: (context, child) {
        final offset = scrollController.hasClients
            ? scrollController.offset.clamp(0.0, 320.0)
            : 0.0;
        final t = (offset / 320).clamp(0.0, 1.0);
        return Transform.translate(
          offset: Offset(0, -offset * 0.12),
          child: Transform.scale(scale: 1 - t * 0.05, child: child),
        );
      },
      child: child,
    );
  }

  /// The artist's most played songs, above the album groups.
  Widget artistTopSongs(BuildContext context, List<MyAudioMetadata> songs) {
    final top = [
      for (final song in songs)
        if (song.playCount > 0) song,
    ]..sort((a, b) => b.playCount.compareTo(a.playCount));
    if (top.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: Text(
            l10n.popularSongs,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        for (final song in top.take(5))
          SizedBox(
            height: 60,
            child: Center(child: songListTile(songs.indexOf(song), songs)),
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  /// Similar artists from the server, as a row of portraits that opens their
  /// page.
  ///
  /// A wrapping chip cloud was tried first: every name had its own width, so
  /// rows ended raggedly, the run spacing read as uneven holes, and the block
  /// pushed the songs below it further down the more names the server sent.
  /// Fixed-width tiles on one horizontal line keep a single rhythm and a
  /// stable height, and a portrait identifies the artist faster than a name
  /// inside a border.
  Widget artistSimilarSection(BuildContext context) {
    final artists = <Artist>[];
    for (final name in similarArtistNames) {
      final artist = artistAlbumManager.artistMap[name];
      if (artist != null) {
        artists.add(artist);
      }
    }
    if (artists.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    // The name line can grow with the system text size, and a horizontal list
    // needs a bounded height, so the tile is measured instead of hard-coded.
    final nameHeight = MediaQuery.textScalerOf(context).scale(12) * 1.4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: Text(
            l10n.similarArtists,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(
          height: 64 + 8 + nameHeight + 10,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
            physics: const BouncingScrollPhysics(),
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) =>
                _similarArtistTile(context, artists[index], textColor),
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  /// One portrait tile of [artistSimilarSection]: a round cover that falls
  /// back to an album cover, with the artist's name underneath.
  Widget _similarArtistTile(
    BuildContext context,
    Artist artist,
    Color textColor,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => pushArtistDetail(artist),
      child: SizedBox(
        width: 78,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CoverArtWidget(
              size: 64,
              borderRadius: 32,
              picture: artist.picture,
              fallbackPicture: artist.albumCoverPicture,
            ),
            const SizedBox(height: 8),
            Text(
              artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: textColor),
            ),
          ],
        ),
      ),
    );
  }

  /// Albums by the same artist, shown on an album page.
  Widget moreFromArtistSection(BuildContext context) {
    if (album == null || album!.songList.isEmpty) {
      return const SizedBox.shrink();
    }
    final artistName = getArtist(album!.songList.first);
    final artist = artistAlbumManager.artistMap[artistName];
    if (artist == null || artist.songList.isEmpty) {
      return const SizedBox.shrink();
    }
    final albums = artistAlbums(artist.songList);
    if (albums.length < 2) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
          child: Text(
            l10n.moreFromArtist,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        artistAlbumStrip(context, artist.songList, excludeAlbum: album!.name),
      ],
    );
  }

  /// Horizontal strip of the artist's albums; tapping one opens that album.
  Widget artistAlbumStrip(
    BuildContext context,
    List<MyAudioMetadata> songs, {
    String? excludeAlbum,
  }) {
    final albums = [
      for (final album in artistAlbums(songs))
        if (album.name != excludeAlbum) album,
    ];
    if (albums.isEmpty) {
      return const SizedBox.shrink();
    }
    final textColor = colorManager.getSpecificTextColor();
    return SizedBox(
      height: 148,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final album = albums[index];
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => openArtistAlbum(album),
              child: SizedBox(
                width: 108,
                child: Column(
                  children: [
                    CoverArtWidget(
                      size: 92,
                      borderRadius: 10,
                      picture: album.picture,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: textColor),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Heading of one album group: the album name and a button that puts just that
  /// album in the play queue (long press shuffles it).
  Widget artistGroupHeader(
    BuildContext context,
    String albumName,
    List<MyAudioMetadata> groupSongs,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 6, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              albumName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
          Text(
            '${groupSongs.length}',
            style: TextStyle(fontSize: 12, color: textColor.withAlpha(140)),
          ),
          IconButton(
            icon: Icon(Icons.play_arrow_rounded, color: textColor),
            onPressed: () => audioHandler.setPlayQueue(groupSongs, 0),
            onLongPress: () => audioHandler.setPlayQueue(groupSongs, 1),
          ),
        ],
      ),
    );
  }

  /// The backdrop of this page is generated from its cover, which follows the
  /// sort order, so it is recomputed when the order changes.
  void refreshBackdrop() {
    layersManager.updateBackground();
  }

  void resetSelectedAndUpdateSongList() {
    continuousSelectBeginIndex = 0;
    for (final tmp in isSelectedNotifierMap.values) {
      tmp.value = false;
    }
    updateSongList();
  }

  Future<void> _loadSimilarArtists(String artistId) async {
    try {
      final names = await streamClient?.getSimilarArtists(artistId) ?? const [];
      final usable = [
        for (final item in names)
          if (artistAlbumManager.artistMap.containsKey(item.name)) item.name,
      ];
      if (mounted && usable.isNotEmpty) {
        setState(() => similarArtistNames = usable.take(8).toList());
      }
    } catch (e) {
      debugPrint('[SongList] similar artists: $e');
    }
  }

  void _onRandomSongsUpdated() {
    songList = randomSongsNotifier.value;
    updateSongList();
  }

  void updateSongList() {
    prepareing = false;

    final currentSongList = List<MyAudioMetadata>.from(
      searchValue.isEmpty ? songList : tmpSongList,
    );
    // Hidden songs stay out of every normal list - including pages whose
    // source list (an artist's copy, a playlist, the queue-derived shelves)
    // was built before the listener hid them.
    currentSongList.removeWhere((song) => library.isHiddenSong(song.id));
    // Offline cached mode reaches playlists and history too: a page must not
    // show a song whose audio is not on disk.
    if (library.cachedOnly) {
      currentSongList.removeWhere((song) => !song.cacheExist);
    }

    for (var e in currentSongList) {
      showPlayButtonNotifierMap.putIfAbsent(e, () => ValueNotifier(false));
      isSelectedNotifierMap.putIfAbsent(e, () => ValueNotifier(false));
    }

    if (playlist != null) {
      canModify = playlist!.canModify;
    } else if (folder != null) {
      canModify = folder!.canModify;
    } else if (isLibrary) {
      canModify = library.canModify;
    }
    final sortType = sortTypeNotifier.value;
    if (sortType == 11) {
      if (_randomSeed == 0) {
        _reseedRandom();
      }
      currentSongList.sort((a, b) {
        final byKey = _randomKey(a).compareTo(_randomKey(b));
        return byKey != 0 ? byKey : a.id.compareTo(b.id);
      });
    } else {
      sortSongList(sortType, currentSongList, addedOrder: playlistAddedOrder);
    }
    currentSongListNotifier.value = currentSongList;
    if (selectionModeNotifier.value) {
      updateSelectedCount();
    }

    if (searchValue.isEmpty) {
      // The cover is the first song of the chosen order, so changing the sort
      // changes it.
      coverSongNotifier.value = currentSongList.isEmpty
          ? null
          : currentSongList.first;
    }
  }

  /// The order the songs were added in, oldest first: the playlist keeps its
  /// newest song first (a local one by its own inserts, a Navidrome one as
  /// the client fetches it), so [Playlist.addedOrder] is the whole answer.
  /// Other server playlists report no per-entry order and answer null, so
  /// "added time" there falls back to each song's own.
  List<MyAudioMetadata>? get playlistAddedOrder => playlist?.addedOrder;

  /// Background refresh of the list this page shows; see [initState].
  ///
  /// A null answer (the source cannot report the list, or the request failed)
  /// leaves everything as it is - the cached contents stay on screen.
  Future<void> _refreshFromServer() async {
    final client = streamClient;
    if (client == null) {
      return;
    }
    try {
      if (isRecentlyAdded) {
        final songs = await client.getNewestSongs(200);
        if (songs != null && songs.isNotEmpty) {
          await library.mergeFreshSongs(songs);
        }
      } else if (isFrequently) {
        final songs = await client.getMostPlayedSongs(200);
        if (songs != null) {
          history.applyFrequently(songs);
        }
      } else if (playlist != null) {
        await playlist!.sync();
      }
    } catch (e) {
      debugPrint('[SongList] refresh: $e');
    }
  }

  void startNewSearchIfNeed() {
    if (prepareing) {
      return;
    }
    searchTimer?.cancel();
    searchTimer = Timer(Duration(milliseconds: 300), () async {
      if (searchValue.isNotEmpty) {
        tmpSongList = filterSongList(songList, searchValue);
      }
      resetSelectedAndUpdateSongList();
    });
  }

  @override
  void initState() {
    super.initState();

    playlist = widget.playlist;
    artist = widget.artist;
    album = widget.album;
    folder = widget.folder;
    isFrequently = widget.isFrequently;
    isRediscovery = widget.isRediscovery;
    isRecently = widget.isRecently;
    isRecentlyAdded = widget.isRecentlyAdded;
    isRandom = widget.isRandom;

    if (playlist != null) {
      title = playlist!.name;
      songList = playlist!.songList;
      sortTypeNotifier = songSortTypeNotifier(playlist!.sortKey);
      changeNotifier = playlist!.changeNotifier;
      // The first build already shows the cover the home card showed, instead
      // of the list's insertion-order first song and a note that is replaced a
      // frame later.
      coverSongNotifier.value = getFirstSong(playlist!.sortedSongList);
      if (!widget.isRoot) {
        rootVisibleNotifier = playlistsVisibleNotifier;
        backToRoot = () {
          layersManager.popDetail('playlists');
        };
        rootLabel = 'playlists';
      }
    } else if (artist != null) {
      title = artist!.name;
      songList = widget.songListOverride ?? artist!.songList;
      sortTypeNotifier = songSortTypeNotifier('artist');
      rootVisibleNotifier = artistsVisibleNotifier;
      backToRoot = () {
        layersManager.popDetail('artists');
      };
      rootLabel = 'artists';
      changeNotifier = artist!.changeNotifier;
    } else if (album != null) {
      title = album!.name;
      songList = album!.songList;
      sortTypeNotifier = songSortTypeNotifier('album');
      rootLabel = 'albums';
      rootVisibleNotifier = albumsVisibleNotifier;
      backToRoot = () {
        layersManager.popDetail('albums');
      };
    } else if (folder != null) {
      title = folder!.id;
      songList = folder!.songList;
      sortTypeNotifier = songSortTypeNotifier(folder!.sortKey);
      changeNotifier = folder!.changeNotifier;
      rootVisibleNotifier = foldersVisibleNotifier;
      backToRoot = () {
        layersManager.popDetail('folders');
      };
      rootLabel = 'folders';
    } else if (isFrequently) {
      songList = history.frequentlySongList;
      history.frequentlyChangeNotifier.addListener(updateSongList);
    } else if (isRediscovery) {
      songList = history.rediscoverySongList;
      history.rediscoveryChangeNotifier.addListener(updateSongList);
    } else if (isRecently) {
      songList = history.recentlySongList;
      history.recentlyChangeNotifier.addListener(updateSongList);
    } else if (isRecentlyAdded) {
      songList = library.recentlyAddedSongList;
      library.changeNotifier.addListener(updateSongList);
    } else if (isRandom) {
      songList = randomSongsNotifier.value;
      changeNotifier = randomSongsChangeNotifier;
      randomSongsNotifier.addListener(_onRandomSongsUpdated);
    } else {
      isLibrary = true;
      songList = library.songList;
      sortTypeNotifier = songSortTypeNotifier(librarySortKey);
      library.changeNotifier.addListener(updateSongList);
    }

    if (widget.isHomeDetail) {
      rootVisibleNotifier = homeVisibleNotifier;
      rootLabel = 'home';
      backToRoot = () {
        layersManager.popDetail('home');
      };
    }

    // Opened from another page (a song list): that page owns this detail, so
    // the back button returns to it instead of the album/artist list, which is
    // not even shown underneath.
    final mountLabel = widget.mountedOnLabel;
    if (mountLabel != null && mountLabel.isNotEmpty) {
      rootLabel = mountLabel;
      rootVisibleNotifier =
          layersManager.rootVisibleNotifierOf(mountLabel) ??
          rootVisibleNotifier;
      backToRoot = () {
        layersManager.popDetail(mountLabel);
      };
    }

    // A detail opened as its own route has no layer of its own: its back button
    // is the route pop, handled by the app bar.
    if (widget.pushedRoute) {
      rootLabel = pushedRouteLabel;
      rootVisibleNotifier = null;
      backToRoot = () => globalNavigatorKey.currentState?.maybePop();
    }
    rootVisibleNotifier?.addListener(updateHideOthers);

    // An album's description and an artist's biography are extra information
    // shown on the page; both are fetched once, in the background, so the page
    // opens at once.
    if (album != null && sourceType == .navidrome) {
      final albumId = album!.sourceId;
      if (albumId != null) {
        // Navidrome's own API carries the album description its Subsonic
        // endpoint leaves out; fall back to the Subsonic notes if not.
        streamClient?.getAlbumDescription(albumId).then((description) async {
          var value = description;
          if (value == null || value.trim().isEmpty) {
            value = await streamClient?.getAlbumNotes(albumId);
          }
          if (value != null && value.trim().isNotEmpty && mounted) {
            setState(() => albumDescription = value);
          }
        });
      }
    }
    if (artist != null) {
      loadArtistInfoIfNeed(artist!).then((_) {
        if (mounted) setState(() {});
      });
      final artistId = artist!.sourceId;
      if (artistId != null && artistId.isNotEmpty && isStreamSource) {
        unawaited(_loadSimilarArtists(artistId));
      }
    }

    // The page opens on cached data; a streamed source may have newer
    // contents, so this list is asked for in the background and the page - it
    // listens to the list's own notifier - updates itself when the fresh
    // songs arrive. Playlists are re-synced (songs and membership, not
    // covers); the home-detail lists each ask their own endpoint.
    if (isStreamSource) {
      unawaited(_refreshFromServer());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      updateSongList();
    });

    sortTypeNotifier.addListener(resetSelectedAndUpdateSongList);
    sortTypeNotifier.addListener(refreshBackdrop);
    changeNotifier.addListener(updateSongList);
    library.changeNotifier.addListener(updateSongList);
    textController.addListener(startNewSearchIfNeed);
  }

  @override
  void dispose() {
    if (songListSelectionExit.value == exitSelectionMode) {
      songListSelectionExit.value = null;
      songListSelectionPanelActive.value = false;
    }
    rootVisibleNotifier?.removeListener(updateHideOthers);

    sortTypeNotifier.removeListener(resetSelectedAndUpdateSongList);
    sortTypeNotifier.removeListener(refreshBackdrop);
    changeNotifier.removeListener(updateSongList);
    library.changeNotifier.removeListener(updateSongList);
    randomSongsNotifier.removeListener(_onRandomSongsUpdated);
    textController.removeListener(startNewSearchIfNeed);
    scrollController.dispose();
    timer?.cancel();
    doubleClicktimer?.cancel();
    searchTimer?.cancel();
    super.dispose();
  }

  Widget mainCover(double size) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        currentSongListNotifier,
        coverSongNotifier,
        if (artist != null) artist!.changeNotifier,
      ]),
      builder: (_, _) {
        MyPicture? picture = mainPicture;
        return ListenableBuilder(
          listenable: Listenable.merge([
            picture?.changeNotifier,
            mainPageThemeNotifier,
            layersManager.backgroundChangeNotifier,
          ]),
          builder: (context, _) {
            final coverArt = CoverArtWidget(
              size: size,
              borderRadius: size / 10,
              picture: picture,
              fallbackPicture: artist?.albumCoverPicture,
              elevation: 5,
              // The page's own cover goes to the front of the load queue; it
              // must not wait behind the thumbnails of the song rows.
              priorityLoad: true,
              color: colorManager.getSpecificMainPageCoverArtBaseColorForm(
                picture,
              ), // keep stable color
            );

            // An artist's own header image can be refreshed here, the same
            // gesture the artist list offers, instead of having to go back to
            // the list for it.
            final content = artist == null || sourceType != .navidrome
                ? coverArt
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () async {
                      vibrateGestureFeedback();
                      final l10n = AppLocalizations.of(context);
                      final hasImage = await refreshArtistCache(artist!);
                      if (!context.mounted) {
                        return;
                      }
                      showCenterMessage(
                        hasImage
                            ? l10n.artistCacheRefreshed
                            : l10n.artistCacheNoImage,
                      );
                    },
                    child: coverArt,
                  );

            if (widget.isRoot) {
              return content;
            }
            return Hero(
              // A playlist's tag follows the playlist, not its cover: the
              // cover can change while the push transition is running
              // (the first song of the chosen order, a sync), and a tag
              // that changes mid-flight leaves the destination Hero
              // hidden - the blank header.
              tag: playlist != null
                  ? '${playlist!.heroTag}$rootLabel'
                  : (picture?.id ?? '') +
                        rootLabel +
                        getTitleText(AppLocalizations.of(context)),
              transitionOnUserGestures: true,
              flightShuttleBuilder:
                  (
                    flightContext,
                    animation,
                    flightDirection,
                    fromHeroContext,
                    toHeroContext,
                  ) => FittedBox(child: toHeroContext.widget),
              child: content,
            );
          },
        );
      },
    );
  }

  void moveToTop(int index) {
    final item = songList.removeAt(index);
    songList.insert(0, item);

    if (isLibrary) {
      library.update();
    } else if (folder != null) {
      folder!.update();
    } else {
      playlist!.update();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isTooNarrow(context)) {
      return pageView(context);
    }
    return panelView(context);
  }
}
