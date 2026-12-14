import 'dart:async';
import 'dart:math';

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:smooth_corner/smooth_corner.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/home_layout.dart';
import 'package:lain/base/data/home_snapshot_store.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/data/random_songs.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/server_stats.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/utils/media_query.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/my_navigator.dart';
import 'package:lain/base/widgets/my_scaffold.dart';
import 'package:lain/base/widgets/play_next_button.dart';
import 'package:lain/base/widgets/daily_recommendation_page.dart';
import 'package:lain/base/widgets/session_diary_page.dart';
import 'package:lain/base/widgets/rediscovery_stats.dart';
import 'package:lain/base/widgets/stats_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/landscape_view/title_bar.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/layer/lyrics_page_layer.dart';
import 'package:lain/base/widgets/themed_route.dart';
import 'package:lain/portrait_view/global_search_page.dart';
import 'package:lain/portrait_view/my_search_field.dart';

part '../landscape_view/panels/home_panel.dart';
part '../portrait_view/pages/home_page.dart';

final GlobalKey<NavigatorState> homeKey = GlobalKey();
final homeVisibleNotifier = ValueNotifier(true);

/// The songs a shelf draws: the rows restored from the previous session while
/// the library is still being read from disk, and the live list once that read
/// is done. The snapshot is trusted only while a load is in flight, so a row
/// that is genuinely empty after loading still disappears instead of going
/// stale.
List<MyAudioMetadata> homeSongsOrSnapshot(
  List<MyAudioMetadata> Function() live,
  List<MyAudioMetadata> snapshot,
) => homeSnapshot.overlayActive ? snapshot : live();

class HomeLayer extends StatefulWidget {
  const HomeLayer({super.key});

  @override
  State<StatefulWidget> createState() => HomeLayerState();
}

class HomeLayerState extends State<HomeLayer> {
  final albumsSC = ScrollController();
  final frequentlySC = ScrollController();
  final rediscoverySC = ScrollController();
  final recentlySC = ScrollController();
  final recentlyAddedSC = ScrollController();
  final playlistsSC = ScrollController();
  final randomSC = ScrollController();

  final albumsDisplayIconNotifier = ValueNotifier(false);
  final frequentlyDisplayIconNotifier = ValueNotifier(false);
  final rediscoveryDisplayIconNotifier = ValueNotifier(false);
  final recentlyDisplayIconNotifier = ValueNotifier(false);
  final recentlyAddedDisplayIconNotifier = ValueNotifier(false);
  final playlistsDisplayIconNotifier = ValueNotifier(false);
  final randomDisplayIconNotifier = ValueNotifier(false);

  final albumsChangeNotifier = ValueNotifier(0);
  final frequentlyChangeNotifier = ValueNotifier(0);
  final rediscoveryChangeNotifier = ValueNotifier(0);
  final recentlyChangeNotifier = ValueNotifier(0);
  final recentlyAddedChangeNotifier = ValueNotifier(0);
  final playlistsChangeNotifier = ValueNotifier(0);
  final randomChangeNotifier = ValueNotifier(0);

  final textController = TextEditingController();
  final searchChangeNotifier = ValueNotifier(0);

  Timer? searchTimer;

  /// Last counts computed from the loaded library, with the version they were
  /// computed at, so rebuilding the home page does not walk the whole library.
  _LocalLibraryStats? _localStatsCache;
  Library? _localStatsLibrary;
  int _localStatsLibraryVersion = -1;
  int _localStatsFolderVersion = -1;

  String get searchValue => textController.text;

  @override
  void initState() {
    super.initState();
    textController.addListener(onSearchChanged);
    // A source switch replaces the library but not this layer, so the new
    // source's home layout is applied here. Loader bumps its state at the start
    // of every switch and refresh; applying is a no-op while the source is
    // unchanged.
    Loader.stateNotifier.addListener(syncHomeLayoutSource);
    syncHomeLayoutSource();
  }

  void onSearchChanged() {
    searchTimer?.cancel();
    searchTimer = Timer(Duration(milliseconds: 300), () {
      for (final scrollController in [
        albumsSC,
        frequentlySC,
        rediscoverySC,
        recentlySC,
        playlistsSC,
        randomSC,
      ]) {
        if (scrollController.hasClients) {
          scrollController.jumpTo(0);
        }
      }
      albumsChangeNotifier.value++;
      frequentlyChangeNotifier.value++;
      rediscoveryChangeNotifier.value++;
      recentlyChangeNotifier.value++;
      playlistsChangeNotifier.value++;
      randomChangeNotifier.value++;
      searchChangeNotifier.value++;
    });
  }

  @override
  void dispose() {
    Loader.stateNotifier.removeListener(syncHomeLayoutSource);
    searchTimer?.cancel();
    textController.dispose();
    searchChangeNotifier.dispose();
    albumsSC.dispose();
    frequentlySC.dispose();
    rediscoverySC.dispose();
    recentlySC.dispose();
    playlistsSC.dispose();
    randomSC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return myNavigator(
      key: homeKey,
      visibleNotifier: homeVisibleNotifier,
      pageViewBuilder: () => pageView(context),
      panelViewBuilder: () => panelView(context),
    );
  }

  Widget content(BuildContext context) {
    final shortestSide = MediaQuery.of(context).size.shortestSide;
    double extraSize = max(0, (shortestSide - 750) * 0.2);

    // Which blocks the home page draws, and in which order, is the user's
    // choice (settings -> home layout) and kept per source, so the page
    // follows the active source's arrangement.
    return ListenableBuilder(
      listenable: Listenable.merge([
        homeButtonOrder,
        homeButtonHidden,
        homeShelfOrder,
        homeShelfHidden,
        displayLyricsPageNotifier,
        layersManager.backgroundChangeNotifier,
        homeSnapshot.changeNotifier,
      ]),
      builder: (context, child) {
        return ListView(
          // Room for the floating play bar while it is on screen, plus the
          // page's own bottom breathing space; no dead space on cold start.
          padding: EdgeInsets.only(
            bottom: contentBottomInset(context, base: 30),
          ),
          children: [
            if (visibleHomeButtons.isNotEmpty) hubRow(context),

            for (final shelf in visibleHomeShelves)
              ...shelfBlock(shelf, context, extraSize),

          ],
        );
      },
    );
  }

  /// The row of buttons at the very top. It spreads them across the page when
  /// they fit and scrolls sideways when the user kept more of them than fit,
  /// rather than overflowing.
  Widget hubRow(BuildContext context) {
    return SizedBox(
      height: 84,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth - 40),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final button in visibleHomeButtons)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: homeNavButtonFor(button, context),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget homeNavButtonFor(HomeButton button, BuildContext context) {
    final l10n = AppLocalizations.of(context);
    switch (button) {
      case HomeButton.artists:
        return homeNavButton(
          l10n.artists,
          Icons.person_outline_rounded,
          'artists',
        );
      case HomeButton.albums:
        return homeNavButton(l10n.albums, Icons.album_outlined, 'albums');
      case HomeButton.songs:
        return homeNavButton(l10n.songs, Icons.music_note_outlined, 'songs');
      case HomeButton.playlists:
        return homeNavButton(
          l10n.playlists,
          Icons.queue_music_rounded,
          'playlists',
        );
      case HomeButton.favorites:
        return homeNavButton(
          l10n.favorites,
          Icons.favorite_outline_rounded,
          '_Favorite',
        );
      case HomeButton.dailyMix:
        return homeNavAction(l10n.dailyMix, Icons.auto_awesome_rounded, () {
          globalNavigatorKey.currentState?.push(
            themedRoute(
              (context) => const DailyRecommendationPage(),
              picture: backgroundPicture,
            ),
          );
        });
      case HomeButton.sessionDiary:
        return homeNavAction(l10n.sessionDiary, Icons.history_rounded, () {
          globalNavigatorKey.currentState?.push(
            themedRoute(
              (context) => const SessionDiaryPage(),
              picture: backgroundPicture,
            ),
          );
        });
      case HomeButton.listeningReport:
        return homeNavAction(l10n.listeningReport, Icons.insights_rounded, () {
          globalNavigatorKey.currentState?.push(
            MaterialPageRoute(builder: (context) => const StatsPage()),
          );
        });
    }
  }

  /// One shelf: the heading that opens its full list, and the list itself.
  List<Widget> shelfBlock(
    HomeShelf shelf,
    BuildContext context,
    double extraSize,
  ) {
    final l10n = AppLocalizations.of(context);
    switch (shelf) {
      case HomeShelf.continuePlayback:
        return [_continuePlaybackShelf(context)];
      case HomeShelf.albums:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('albums');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.albums,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: SizedBox(
              height: 180 + extraSize,
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  artistAlbumManager.updateNotifier,
                  searchChangeNotifier,
                ]),
                builder: (context, child) {
                  final lowerValue = searchValue.toLowerCase();
                  final sourceAlbums = homeSnapshot.overlayActive
                      ? homeSnapshot.overlayAlbums
                      : artistAlbumManager.albumList;
                  final albumList = searchValue.isEmpty
                      ? sourceAlbums
                      : sourceAlbums
                            .where(
                              (album) =>
                                  album.name.toLowerCase().contains(lowerValue),
                            )
                            .toList();
                  return ListView.separated(
                    controller: albumsSC,
                    scrollDirection: .horizontal,
                    itemCount: albumList.length + 1,
                    separatorBuilder: (context, index) {
                      return SizedBox(width: 15);
                    },
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return SizedBox(width: 5);
                      }
                      index--;
                      final album = albumList[index];
                      return Column(
                        children: [
                          GestureDetector(
                            onTap: () {
                              // While the cold-start snapshot is on screen the
                              // album cards are built from the cache, so they
                              // only carry one representative song. If the real
                              // album is already classified, open that one.
                              final liveAlbum = album.songList.isEmpty
                                  ? null
                                  : artistAlbumManager.albumOf(
                                      album.songList.first,
                                    );
                              layersManager.pushDetail(
                                'home',
                                liveAlbum ?? album,
                              );
                            },
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Hero(
                                tag: '${album.picture.id}home${album.name}',
                                transitionOnUserGestures: true,
                                child: CoverArtWidget(
                                  size: 150 + extraSize,
                                  borderRadius: 15,
                                  picture: album.picture,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 5),
                          SizedBox(
                            width: 140 + extraSize,
                            child: Text(
                              album.name,
                              style: .new(overflow: .ellipsis, fontSize: 15),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            scrollController: albumsSC,
            displayIconNotifier: albumsDisplayIconNotifier,
            changeNotifier: albumsChangeNotifier,
            iconTop: 55 + extraSize / 2,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.frequently:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('frequently');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.frequently,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                history.frequentlyChangeNotifier,
                searchChangeNotifier,
              ]),
              builder: (context, child) {
                return songListView(
                  filterSongList(
                    homeSongsOrSnapshot(
                      () => history.frequentlySongList,
                      homeSnapshot.overlayFrequentlyPlayed,
                    ),
                    searchValue,
                  ),
                  frequentlySC,
                );
              },
            ),
            scrollController: frequentlySC,
            displayIconNotifier: frequentlyDisplayIconNotifier,
            changeNotifier: frequentlyChangeNotifier,
            iconTop: 67,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.recentlyAdded:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('recentlyAdded');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.recentlyAdded,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                library.changeNotifier,
                searchChangeNotifier,
              ]),
              builder: (context, child) {
                return songListView(
                  filterSongList(
                    homeSongsOrSnapshot(
                      () => library.recentlyAddedSongList,
                      homeSnapshot.overlayRecentlyAdded,
                    ),
                    searchValue,
                  ),
                  recentlyAddedSC,
                );
              },
            ),
            scrollController: recentlyAddedSC,
            displayIconNotifier: recentlyAddedDisplayIconNotifier,
            changeNotifier: recentlyAddedChangeNotifier,
            iconTop: 67,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.rediscovery:
        // Keep the shelf even when nothing qualifies yet. A local library
        // starts with an empty play history, and hiding the whole section made
        // "long time no see" look like a streaming-only feature; it fills in as
        // songs are listened to and then left alone.
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('rediscovery');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.rediscovery,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8),

          mouseRegionForScroll(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                history.rediscoveryChangeNotifier,
                searchChangeNotifier,
              ]),
              builder: (context, child) {
                final list = filterSongList(
                  homeSongsOrSnapshot(
                    () => history.rediscoverySongList,
                    homeSnapshot.overlayRediscovery,
                  ),
                  searchValue,
                );
                if (list.isEmpty) {
                  return const SizedBox.shrink();
                }
                return songListView(
                  list,
                  rediscoverySC,
                  showRediscoveryStats: true,
                );
              },
            ),
            scrollController: rediscoverySC,
            displayIconNotifier: rediscoveryDisplayIconNotifier,
            changeNotifier: rediscoveryChangeNotifier,
            iconTop: 67,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.recently:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('recently');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.recently,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                history.recentlyChangeNotifier,
                searchChangeNotifier,
              ]),
              builder: (context, child) {
                return songListView(
                  filterSongList(
                    homeSongsOrSnapshot(
                      () => history.recentlySongList,
                      homeSnapshot.overlayRecentlyPlayed,
                    ),
                    searchValue,
                  ),
                  recentlySC,
                );
              },
            ),
            scrollController: recentlySC,
            displayIconNotifier: recentlyDisplayIconNotifier,
            changeNotifier: frequentlyChangeNotifier,
            iconTop: 67,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.randomSongs:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('randomSongs');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.randomSongs,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.refresh,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                onPressed: () => refreshRandomSongs(force: true),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                randomSongsNotifier,
                searchChangeNotifier,
              ]),
              builder: (context, child) {
                return songListView(
                  filterSongList(
                    homeSongsOrSnapshot(
                      () => randomSongsNotifier.value,
                      homeSnapshot.overlayRandomSongs,
                    ),
                    searchValue,
                  ),
                  randomSC,
                );
              },
            ),
            scrollController: randomSC,
            displayIconNotifier: randomDisplayIconNotifier,
            changeNotifier: randomChangeNotifier,
            iconTop: 67,
          ),

          SizedBox(height: 15),
        ];
      case HomeShelf.playlists:
        return [
          Row(
            mainAxisSize: .min,
            children: [
              SizedBox(width: 20),
              GestureDetector(
                onTap: () {
                  layersManager.switchRootLayer('playlists');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    children: [
                      Text(
                        l10n.playlists,
                        style: .new(fontWeight: .bold, fontSize: 20),
                      ),
                      Icon(Icons.arrow_forward_ios_rounded, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),

          mouseRegionForScroll(
            child: SizedBox(
              height: 180 + extraSize,
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  playlistManager.updateNotifier,
                  searchChangeNotifier,
                ]),
                builder: (context, child) {
                  final lowerValue = searchValue.toLowerCase();
                  final sourcePlaylists = homeSnapshot.overlayActive
                      ? homeSnapshot.overlayPlaylists
                      : playlistManager.playlists;
                  final playlists = searchValue.isEmpty
                      ? sourcePlaylists
                      : sourcePlaylists
                            .where(
                              (playlist) =>
                                  (playlist.isFavorite
                                          ? l10n.favorites
                                          : playlist.name)
                                      .toLowerCase()
                                      .contains(lowerValue),
                            )
                            .toList();
                  return ListView.separated(
                    controller: playlistsSC,
                    scrollDirection: .horizontal,
                    itemCount: playlists.length + 1,
                    separatorBuilder: (context, index) {
                      return SizedBox(width: 15);
                    },
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return SizedBox(width: 5);
                      }
                      index--;
                      final playlist = playlists[index];
                      return ValueListenableBuilder(
                        valueListenable: playlist.changeNotifier,
                        builder: (context, value, child) {
                          return Column(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  // Snapshot playlists only carry their first
                                  // few songs; prefer the live object once it
                                  // has been loaded.
                                  layersManager.pushDetail(
                                    'home',
                                    playlistManager.playlistMap[playlist
                                            .name] ??
                                        playlist,
                                  );
                                },
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Hero(
                                    tag: '${playlist.heroTag}home',
                                    transitionOnUserGestures: true,
                                    child: CoverArtWidget(
                                      size: 150 + extraSize,
                                      borderRadius: 15,
                                      picture: playlist.picture,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: 5),
                              SizedBox(
                                width: 140 + extraSize,
                                child: Text(
                                  playlist.isFavorite
                                      ? l10n.favorites
                                      : playlist.name,
                                  style: .new(
                                    overflow: .ellipsis,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
            scrollController: playlistsSC,
            displayIconNotifier: playlistsDisplayIconNotifier,
            changeNotifier: playlistsChangeNotifier,
            iconTop: 55 + extraSize / 2,
          ),
          SizedBox(height: 15),
        ];
      case HomeShelf.stats:
        // Navidrome reports its whole library in one snapshot; every other
        // source - the local library included - is counted from what is loaded
        // here, so the card shows the same six tiles either way.
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 15, 20, 0),
            child:
                (sourceType == SourceType.navidrome ||
                        sourceType == SourceType.emby) &&
                    streamClient != null
                ? _statsShelf(context, streamClient!)
                : _localStatsShelf(context),
          ),
          SizedBox(height: 15),
        ];
    }
  }

  /// The most recent session that belongs to the source currently open.
  JournalSession? _continueSession() {
    final current = playbackJournal.current;
    final candidates = <JournalSession>[
      if (current != null) current,
      ...playbackJournal.history,
    ];
    for (final session in candidates) {
      if (session.queue.isEmpty) {
        continue;
      }
      if (session.sourceKey != playbackJournal.sourceKey) {
        continue;
      }
      final songs = _continueSongs(session);
      if (songs.isNotEmpty) {
        return session;
      }
    }
    return null;
  }

  List<MyAudioMetadata> _continueSongs(JournalSession session) => [
    for (final track in session.queue)
      if (library.id2Song[track.id] != null) library.id2Song[track.id]!,
  ];

  Widget _continuePlaybackShelf(BuildContext context) {
    return FutureBuilder<void>(
      future: playbackJournal.ensureLoaded(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }
        return ListenableBuilder(
          listenable: Listenable.merge([
            currentSongNotifier,
            isPlayingNotifier,
            library.changeNotifier,
          ]),
          builder: (context, child) {
            final session = _continueSession();
            if (session == null) {
              return const SizedBox.shrink();
            }
            final songs = _continueSongs(session);
            if (songs.isEmpty) {
              return const SizedBox.shrink();
            }
            final l10n = AppLocalizations.of(context);
            final textColor = colorManager.getSpecificTextColor();
            final target = session
                .queue[session.queueIndex.clamp(0, session.queue.length - 1)];
            final found = songs.indexWhere((item) => item.id == target.id);
            final index = found < 0 ? 0 : found;
            final song = songs[index];
            final duration = song.duration?.inMilliseconds ?? 0;
            final progress = duration <= 0
                ? 0.0
                : (session.positionMs / duration).clamp(0.0, 1.0);
            final playing =
                isPlayingNotifier.value &&
                currentSongNotifier.value?.id == song.id;
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: GestureDetector(
                onTap: () {
                  tryVibrate();
                  if (session == playbackJournal.current &&
                      currentSongNotifier.value?.id == song.id) {
                    if (isPlayingNotifier.value) {
                      audioHandler.pause();
                    } else {
                      audioHandler.play();
                    }
                  } else {
                    audioHandler.setPlayQueue(
                      songs,
                      session.playMode,
                      targetIndex: index,
                      startPosition: Duration(milliseconds: session.positionMs),
                      preserveOrder: true,
                    );
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: textColor.withAlpha(12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: textColor.withAlpha(18)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CoverArtWidget(
                          size: 62,
                          borderRadius: 10,
                          picture: song.picture,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.continuePlayback,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textColor.withAlpha(150),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              getTitle(song),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              getArtist(song),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: textColor.withAlpha(145),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 3,
                                backgroundColor: textColor.withAlpha(20),
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        playing
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_fill_rounded,
                        size: 36,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// The library statistics card as the stream source reports it: its values
  /// are the client's cached snapshot, so the card does not hammer the server
  /// every time the home page is rebuilt.
  Widget _statsShelf(BuildContext context, StreamClient client) {
    return FutureBuilder<ServerLibraryStats?>(
      future: client.libraryStats(),
      // The stored numbers draw the card on the first frame; the server's
      // answer replaces them when it arrives.
      initialData: homeSnapshot.stats,
      builder: (context, snapshot) {
        final stats = snapshot.data;
        return _statsCard(
          context,
          songCount: stats?.songCount,
          albumCount: stats?.albumCount,
          artistCount: stats?.artistCount,
          folderCount: stats?.folderCount,
          totalSize: stats?.totalSize,
          totalDuration: stats?.totalDuration,
        );
      },
    );
  }

  /// The same card, counted from the library in memory - what the local
  /// library shows, and what any source without a stats endpoint uses.
  Widget _localStatsShelf(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        library.changeNotifier,
        library.folderListChangeNotifier,
      ]),
      builder: (context, child) {
        final stats = _localLibraryStats();
        return _statsCard(
          context,
          songCount: stats.songCount,
          albumCount: stats.albumCount,
          artistCount: stats.artistCount,
          folderCount: stats.folderCount,
          totalSize: stats.totalSize,
          totalDuration: stats.totalDuration,
        );
      },
    );
  }

  /// Counts and totals of the loaded library. Albums and artists are the
  /// distinct values of the songs, grouped exactly as the artist and album
  /// lists group them, so the card agrees with those pages. A total is null
  /// when no song reports it, so the card shows a dash rather than a false 0.
  ///
  /// Cached per library and notifier version: a page rebuild must not walk a
  /// library of tens of thousands of songs.
  _LocalLibraryStats _localLibraryStats() {
    final cache = _localStatsCache;
    if (cache != null &&
        _localStatsLibrary == library &&
        _localStatsLibraryVersion == library.changeNotifier.value &&
        _localStatsFolderVersion == library.folderListChangeNotifier.value) {
      return cache;
    }

    var totalSize = 0;
    var hasSize = false;
    var totalDuration = Duration.zero;
    var hasDuration = false;
    final albumKeys = <String>{};
    final artistNames = <String>{};

    for (final song in library.songList) {
      final size = song.size;
      if (size != null) {
        totalSize += size;
        hasSize = true;
      }
      final duration = song.duration;
      if (duration != null) {
        totalDuration += duration;
        hasDuration = true;
      }
      albumKeys.add(albumKeyOf(song));
      artistNames.addAll(getArtists(getArtist(song)));
    }

    final stats = _LocalLibraryStats(
      songCount: library.songList.length,
      albumCount: albumKeys.length,
      artistCount: artistNames.length,
      folderCount: library.folderList.length,
      totalSize: hasSize ? totalSize : null,
      totalDuration: hasDuration ? totalDuration.inSeconds : null,
    );
    _localStatsCache = stats;
    _localStatsLibrary = library;
    _localStatsLibraryVersion = library.changeNotifier.value;
    _localStatsFolderVersion = library.folderListChangeNotifier.value;
    return stats;
  }

  /// The 2x3 grid of value + label tiles, without a heading. Both the server
  /// snapshot and the library's own counts are drawn through this.
  Widget _statsCard(
    BuildContext context, {
    required int? songCount,
    required int? albumCount,
    required int? artistCount,
    required int? folderCount,
    required int? totalSize,
    required int? totalDuration,
  }) {
    final l10n = AppLocalizations.of(context);
    final inDays = totalDuration != null && totalDuration >= 100 * 3600;
    final cells = <(String, String)>[
      (l10n.statsSongs, _groupNumber(songCount)),
      (l10n.albums, _groupNumber(albumCount)),
      (l10n.artists, _groupNumber(artistCount)),
      (l10n.folders, _groupNumber(folderCount)),
      (l10n.totalSize, totalSize == null ? '—' : formatLibrarySize(totalSize)),
      (
        l10n.totalDuration,
        totalDuration == null
            ? '—'
            : l10n.libraryDurationHours(
                formatLibraryDuration(totalDuration, inDays: inDays),
                inDays ? l10n.daysUnit : l10n.hoursUnit,
              ),
      ),
    ];

    // The colour depends on the theme and on whether the playing page is
    // up, and the home page is not rebuilt when such a page is dismissed,
    // so the card watches the palette itself.
    return ListenableBuilder(
      listenable: Listenable.merge([
        displayLyricsPageNotifier,
        textColor.valueNotifier,
        lyricsPageForegroundColor.valueNotifier,
        viewModeNotifier,
      ]),
      builder: (context, child) {
        final textColor = colorManager.getSpecificTextColor();
        return GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.5,
          children: [
            for (final (label, value) in cells)
              Container(
                decoration: ShapeDecoration(
                  color: textColor.withAlpha(20),
                  shape: SmoothRectangleBorder(
                    smoothness: 1,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withAlpha(160),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  /// `3,583`-style grouping; an unknown value shows a dash.
  String _groupNumber(int? value) {
    if (value == null) {
      return '—';
    }
    final text = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      buffer.write(text[i]);
      final remaining = text.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) {
        buffer.write(',');
      }
    }
    return buffer.toString();
  }

  Widget songListView(
    List<MyAudioMetadata> songList,
    ScrollController scrollController, {
    bool showRediscoveryStats = false,
  }) {
    // One column fills a phone's width, so the per-song overflow button ends up
    // on the right edge (as in the song lists) instead of roughly mid-screen;
    // wider screens keep the multi-column shelf.
    final available = MediaQuery.of(context).size.width - 15;
    final columns = (available / 300).floor().clamp(1, 4);
    final itemWidth = available / columns;

    return SizedBox(
      height: 180,
      child: MouseRegion(
        child: ListView.builder(
          padding: .zero,
          controller: scrollController,
          scrollDirection: .horizontal,
          itemCount: songList.length ~/ 3 + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return SizedBox(width: 15);
            }
            index -= 1;
            return SizedBox(
              width: itemWidth,
              child: Column(
                mainAxisSize: .min,
                children: List.generate(min(3, songList.length - index * 3), (
                  j,
                ) {
                  final song = songList[index * 3 + j];
                  return InkWell(
                    onTap: isMobile
                        ? () {
                            audioHandler.setPlayQueue(
                              songList,
                              0,
                              targetIndex: index * 3 + j,
                            );
                          }
                        : null,
                    onDoubleTap: isMobile
                        ? null
                        : () {
                            audioHandler.setPlayQueue(
                              songList,
                              0,
                              targetIndex: index * 3 + j,
                            );
                          },
                    customBorder: SmoothRectangleBorder(
                      smoothness: 1,
                      borderRadius: .circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Row(
                        children: [
                          SizedBox(width: 5),
                          CoverArtWidget(
                            size: 50,
                            borderRadius: 5,
                            picture: song.picture,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  getTitle(song),
                                  style: .new(
                                    fontSize: 15,
                                    overflow: .ellipsis,
                                  ),
                                ),
                                Text(
                                  '${getArtist(song)} - ${getAlbum(song)}',
                                  style: .new(
                                    fontSize: 12,
                                    overflow: .ellipsis,
                                  ),
                                ),
                                if (showRediscoveryStats)
                                  RediscoveryStats(song: song, fontSize: 10),
                              ],
                            ),
                          ),
                          playNextButton(context, song),
                          IconButton(
                            onPressed: () {
                              showSongOptions(
                                context: context,
                                song: song,
                                includeGoToArtist: true,
                                includeGoToAlbum: true,
                                useDialog: !isTooNarrow(context),
                              );
                            },
                            icon: Icon(Icons.more_vert_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget mouseRegionForScroll({
    required Widget child,
    required ScrollController scrollController,
    required ValueNotifier<bool> displayIconNotifier,
    required ValueNotifier<int> changeNotifier,
    required double iconTop,
  }) {
    bool isScrolling = false;
    final scrollDistance = MediaQuery.sizeOf(context).width / 2;
    return MouseRegion(
      onEnter: (event) {
        displayIconNotifier.value = true;
      },
      onExit: (event) {
        displayIconNotifier.value = false;
      },
      child: Stack(
        children: [
          child,
          ListenableBuilder(
            listenable: Listenable.merge([displayIconNotifier, changeNotifier]),
            builder: (context, child) {
              if (isMobile ||
                  !displayIconNotifier.value ||
                  scrollController.position.pixels == 0) {
                return SizedBox.shrink();
              }
              return Positioned(
                top: iconTop,
                left: 20,
                child: Center(
                  child: ValueListenableBuilder(
                    valueListenable: iconColor.valueNotifier,
                    builder: (context, value, child) {
                      return GlassContainer(
                        settings: LiquidGlassSettings(
                          glassColor: glassColor.value,
                        ),
                        shape: const LiquidRoundedSuperellipse(
                          borderRadius: 30,
                        ),
                        child: IconButton(
                          color: value,
                          onPressed: () async {
                            if (isScrolling) {
                              return;
                            }
                            isScrolling = true;
                            await scrollController.animateTo(
                              (scrollController.offset - scrollDistance).clamp(
                                0.0,
                                scrollController.position.maxScrollExtent,
                              ),
                              duration: Duration(milliseconds: 500),
                              curve: Curves.easeInOutCubic,
                            );
                            isScrolling = false;
                            changeNotifier.value++;
                          },
                          icon: Icon(Icons.arrow_back_ios_new_rounded),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),

          ListenableBuilder(
            listenable: Listenable.merge([displayIconNotifier, changeNotifier]),
            builder: (context, child) {
              if (isMobile ||
                  !scrollController.position.hasContentDimensions ||
                  !displayIconNotifier.value ||
                  scrollController.position.extentAfter <= 0) {
                return SizedBox.shrink();
              }
              return Positioned(
                top: iconTop,
                right: 20,
                child: Center(
                  child: ValueListenableBuilder(
                    valueListenable: iconColor.valueNotifier,
                    builder: (context, value, child) {
                      return GlassContainer(
                        settings: LiquidGlassSettings(
                          glassColor: glassColor.value,
                        ),
                        shape: const LiquidRoundedSuperellipse(
                          borderRadius: 30,
                        ),
                        child: IconButton(
                          color: value,
                          onPressed: () async {
                            if (isScrolling) {
                              return;
                            }
                            isScrolling = true;

                            await scrollController.animateTo(
                              (scrollController.offset + scrollDistance).clamp(
                                0.0,
                                scrollController.position.maxScrollExtent,
                              ),
                              duration: Duration(milliseconds: 500),
                              curve: Curves.easeInOutCubic,
                            );

                            isScrolling = false;
                            changeNotifier.value++;
                          },
                          icon: Icon(Icons.arrow_forward_ios_rounded),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Icon + label tile used by the home hub row.
Widget homeNavButton(String label, IconData icon, String layer) {
  return homeNavAction(label, icon, () => layersManager.switchRootLayer(layer));
}

/// [label] under [icon], doing [onTap] - a button of the home hub row, whether
/// it switches to a layer or opens a page.
Widget homeNavAction(String label, IconData icon, void Function() onTap) {
  // The row belongs to the home page, so it keeps the home palette even when
  // the player route is on top of it. Following the palette of the top-most
  // route painted the player's light lyrics foreground onto the row while the
  // player was dragged up and for the length of its closing animation.
  return ListenableBuilder(
    listenable: Listenable.merge([
      textColor.valueNotifier,
      miniViewForegroundColor.valueNotifier,
      viewModeNotifier,
    ]),
    builder: (context, child) {
      final foreground = viewModeNotifier.value == .mini
          ? miniViewForegroundColor.value
          : textColor.value;
      // Sized to its own content (no fixed slot), so the row still starts at the
      // page margin while the icon stays centred over its label.
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 26, color: foreground),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: foreground),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// What the home page's stats card shows for a library that has no stats
/// endpoint. A total is null when nothing in the library reports it.
class _LocalLibraryStats {
  final int songCount;
  final int albumCount;
  final int artistCount;
  final int folderCount;
  final int? totalSize;
  final int? totalDuration;

  const _LocalLibraryStats({
    required this.songCount,
    required this.albumCount,
    required this.artistCount,
    required this.folderCount,
    required this.totalSize,
    required this.totalDuration,
  });
}
