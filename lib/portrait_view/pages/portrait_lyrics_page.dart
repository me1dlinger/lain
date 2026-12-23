import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/utils/dynamic_lyrics_page_route.dart';
import 'package:lain/base/widgets/ab_loop_sheet.dart';
import 'package:lain/base/widgets/action_menu.dart';
import 'package:lain/base/data/playback_effect_settings.dart';
import 'package:lain/base/data/player_cover_style.dart';
import 'package:lain/base/widgets/playback_options.dart';
import 'package:lain/base/widgets/my_switch.dart';
import 'package:lain/base/widgets/buttons.dart';
import 'package:lain/base/widgets/morph_icon.dart';
import 'package:lain/base/widgets/breathing_cover.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/cover_backdrop.dart';
import 'package:lain/base/widgets/cover_shadow.dart';
import 'package:lain/base/services/cover_shadow_cache.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';
import 'package:lain/base/widgets/vinyl_disc.dart';
import 'package:lain/base/widgets/playlist_widgets.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/data/transition_settings.dart';
import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/portrait_view/sleep_timer.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';
import 'package:lain/base/widgets/lyric_share_dialog.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/lyrics_style_sheet.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/widgets/seekbar.dart';
import 'package:lain/base/data/comment_setting.dart';
import 'package:lain/base/widgets/comment_page.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/portrait_view/pages/driving_mode_page.dart';
import 'package:smooth_corner/smooth_corner.dart';
import 'package:text_scroll/text_scroll.dart';

class PortraitLyricsPage extends StatefulWidget {
  const PortraitLyricsPage({super.key});

  @override
  State<PortraitLyricsPage> createState() => _PortraitLyricsPageState();
}

class _PortraitLyricsPageState extends State<PortraitLyricsPage> {
  final dragOffsetNotifier = ValueNotifier(0.0);

  final canDragNotifier = ValueNotifier(false);

  final draggingNotifier = ValueNotifier(false);

  int _animationDuration = 0;

  Timer? concealRouteTimer;

  Animation<double>? _routeAnimation;

  /// The two lyric views (cover page and full lyric page) keep their list
  /// state across the route transition. Toggling the fade mask used to swap the
  /// subtree, recreating the list, which painted the first line for a frame
  /// before jumping to the current one; fresh keys per song still start a new
  /// list for a new track.
  MyAudioMetadata? _lyricsKeySong;
  GlobalKey _coverLyricsKey = GlobalKey();
  GlobalKey _expandedLyricsKey = GlobalKey();

  void _syncLyricsKeys() {
    final song = currentSongNotifier.value;
    if (identical(song, _lyricsKeySong)) {
      return;
    }
    _lyricsKeySong = song;
    _coverLyricsKey = GlobalKey();
    _expandedLyricsKey = GlobalKey();
  }

  /// The route transition is still moving the whole player. Cheaper drawing is
  /// used while this is true: the lyric fade mask is left out and the flowing
  /// mesh is paused, so the slide only moves cached layers.
  final _routeAnimatingNotifier = ValueNotifier<bool>(true);

  final enableAllNotifier = ValueNotifier(Platform.isAndroid ? false : true);

  /// PageView position, 0 on the controls and 1 on the full lyrics. The cover
  /// drifts and shrinks slightly as the page is swiped, then returns.
  final pageController = PageController();
  final pageOffsetNotifier = ValueNotifier<double>(0);

  void _onPageOffset() {
    if (!pageController.hasClients) {
      return;
    }
    pageOffsetNotifier.value = (pageController.page ?? 0).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    concealRouteTimer?.cancel();
    _routeAnimation?.removeListener(_syncMeshPause);
    meshGradientPausedNotifier.value = false;
    _routeAnimatingNotifier.dispose();
    currentSongNotifier.removeListener(_syncLyricsKeys);
    pageController.removeListener(_onPageOffset);
    pageController.dispose();
    pageOffsetNotifier.dispose();
    draggingNotifier.dispose();
    dragOffsetNotifier.dispose();
    canDragNotifier.dispose();
    enableAllNotifier.dispose();
    super.dispose();
  }

  /// The mesh keeps repainting every frame while the whole player layer is
  /// moving (drag or route transition). Freezing it for that window is what
  /// lets the motion stay at screen rate instead of a repaint-bound 30 fps.
  void _syncMeshPause() {
    final animating = _routeAnimation?.isAnimating ?? false;
    meshGradientPausedNotifier.value = draggingNotifier.value || animating;
    if (_routeAnimatingNotifier.value != animating) {
      _routeAnimatingNotifier.value = animating;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (animation != _routeAnimation) {
      _routeAnimation?.removeListener(_syncMeshPause);
      _routeAnimation = animation;
      _routeAnimation?.addListener(_syncMeshPause);
      _syncMeshPause();
    }
  }

  @override
  void initState() {
    super.initState();
    pageController.addListener(_onPageOffset);
    currentSongNotifier.addListener(_syncLyricsKeys);
    _syncLyricsKeys();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(Duration(milliseconds: 500));
      if (Platform.isAndroid) {
        enableAllNotifier.value = true;
      }
      canDragNotifier.value = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.heightOf(context);
    final screenWidth = MediaQuery.widthOf(context);

    bool isShort = screenHeight - 400 < screenWidth * 0.85;

    return PopScope<void>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          leavePlayerPalette();
        }
      },
      child: ValueListenableBuilder(
        valueListenable: canDragNotifier,
        builder: (context, value, child) {
          return GestureDetector(
            onVerticalDragStart: value
                ? (_) {
                    draggingNotifier.value = true;
                    _syncMeshPause();
                    concealRouteTimer?.cancel();
                    final route = ModalRoute.of(context);
                    if (route is DynamicLyricsPageRoute) {
                      route.revealRoutesBelow();
                    }
                  }
                : null,
            onVerticalDragUpdate: value
                ? (details) {
                    _animationDuration = 0;
                    dragOffsetNotifier.value += details.delta.dy;
                    dragOffsetNotifier.value = dragOffsetNotifier.value.clamp(
                      0.0,
                      screenHeight,
                    );
                  }
                : null,

            onVerticalDragEnd: value
                ? (details) {
                    double velocity = details.primaryVelocity ?? 0;

                    if (dragOffsetNotifier.value * 3 > screenHeight ||
                        velocity > 500) {
                      Navigator.pop(context);
                    } else {
                      _animationDuration = 250;
                      dragOffsetNotifier.value = 0.0;
                      concealRouteTimer = Timer(
                        Duration(milliseconds: 250),
                        () {
                          draggingNotifier.value = false;
                          _syncMeshPause();
                          final route = ModalRoute.of(context);
                          if (route is DynamicLyricsPageRoute) {
                            route.concealRoutesBelow();
                          }
                        },
                      );
                    }
                  }
                : null,
            onVerticalDragCancel: value
                ? () {
                    _animationDuration = 250;
                    dragOffsetNotifier.value = 0.0;
                    concealRouteTimer = Timer(Duration(milliseconds: 250), () {
                      draggingNotifier.value = false;
                      _syncMeshPause();
                      final route = ModalRoute.of(context);
                      if (route is DynamicLyricsPageRoute) {
                        route.concealRoutesBelow();
                      }
                    });
                  }
                : null,
            child: child,
          );
        },
        child: ValueListenableBuilder(
          valueListenable: dragOffsetNotifier,
          builder: (context, value, child) {
            return AnimatedContainer(
              duration: Duration(milliseconds: _animationDuration),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(0, value, 0),
              child: child,
            );
          },
          child: RepaintBoundary(child: content(isShort)),
        ),
      ),
    );
  }

  Widget content(bool isShort) {
    return ValueListenableBuilder(
      valueListenable: currentSongNotifier,
      builder: (context, currentSong, child) {
        return AnnotatedRegion(
          value: lyricsPageForegroundColor.value.computeLuminance() > 0.5
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: ValueListenableBuilder(
            valueListenable: draggingNotifier,
            builder: (context, value, child) {
              return Material(
                color: Colors.transparent,
                shape: SmoothRectangleBorder(
                  smoothness: 0.6,
                  borderRadius: .only(
                    topLeft: Radius.circular(value ? screenTopLeftRadius : 0),
                    topRight: Radius.circular(value ? screenTopRightRadius : 0),
                  ),
                ),
                clipBehavior: value ? .antiAliasWithSaveLayer : .antiAlias,
                child: child,
              );
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (lyricsPageThemeNotifier.value == .vivid) ...[
                  // An opaque base under the cover and its blur: when the
                  // artwork is not decoded yet, the player must show its own
                  // colour instead of letting the page underneath show through
                  // a BackdropFilter - which read as a grey glass sheet over
                  // settings before the player arrived.
                  Positioned.fill(
                    child: ColoredBox(
                      color: colorManager
                          .getSpecificLyricsPageCoverArtBaseColor(),
                    ),
                  ),
                  // A pre-blurred copy of the cover (prepared while the song
                  // is playing) is stretched over the page: it is there on the
                  // first frame without a full-screen Gaussian blur stalling
                  // the slide, and without waiting for the route to settle
                  // (which showed a flat colour first).
                  Positioned.fill(
                    child: CoverBackdrop(picture: currentSong?.picture),
                  ),
                  RepaintBoundary(
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: 300),
                      curve: Curves.easeInOutCubic,
                      color: currentCoverArtColor.withAlpha(180),
                    ),
                  ),
                ],
                PlayerBackgroundSurface(
                  color: lyricsPageBackgroundColor.value,
                  child: Column(
                    children: [
                      SizedBox(height: MediaQuery.of(context).padding.top + 15),
                      if (isShort)
                        Row(
                          children: [
                            SizedBox(width: 20),
                            Hero(
                              tag: 'cover',
                              flightShuttleBuilder:
                                  (
                                    flightContext,
                                    animation,
                                    flightDirection,
                                    fromHeroContext,
                                    toHeroContext,
                                  ) => FittedBox(
                                    child: RepaintBoundary(
                                      child: toHeroContext.widget,
                                    ),
                                  ),
                              child: CoverArtWidget(
                                size: 80,
                                borderRadius: 8,
                                picture: currentSong?.picture,
                                useResize: false,
                              ),
                            ),
                            SizedBox(width: 15),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  TextScroll(
                                    getTitle(currentSong),
                                    velocity: const Velocity(
                                      pixelsPerSecond: Offset(40, 0),
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 20,
                                      color: lyricsPageHighlightTextColor.value,
                                      overflow: .ellipsis,
                                    ),
                                    intervalSpaces: 10,
                                    pauseBetween: Duration(seconds: 2),
                                  ),
                                  SizedBox(height: 10),
                                  TextScroll(
                                    '${getArtist(currentSong)} - ${getAlbum(currentSong)}',
                                    velocity: const Velocity(
                                      pixelsPerSecond: Offset(40, 0),
                                    ),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: lyricsPageForegroundColor.value,
                                      overflow: .ellipsis,
                                    ),
                                    intervalSpaces: 10,
                                    pauseBetween: Duration(seconds: 2),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(width: 20),
                          ],
                        )
                      else ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 30),
                          child: SizedBox(
                            height: 36,
                            child: ValueListenableBuilder(
                              valueListenable: enableAllNotifier,
                              builder: (context, value, child) {
                                final data = getTitle(currentSong);
                                final textStyle = TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 20,
                                  color: lyricsPageHighlightTextColor.value,
                                  overflow: .ellipsis,
                                );
                                if (!value) {
                                  return Text(data, style: textStyle);
                                }
                                return TextScroll(
                                  textAlign: .center,
                                  data,
                                  velocity: const Velocity(
                                    pixelsPerSecond: Offset(40, 0),
                                  ),
                                  style: textStyle,
                                  intervalSpaces: 10,
                                  pauseBetween: Duration(seconds: 2),
                                );
                              },
                            ),
                          ),
                        ),

                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 30),
                          child: SizedBox(
                            height: 28,
                            child: ValueListenableBuilder(
                              valueListenable: enableAllNotifier,
                              builder: (context, value, child) {
                                final data =
                                    '${getArtist(currentSong)} - ${getAlbum(currentSong)}';
                                final textStyle = TextStyle(
                                  fontSize: 14,
                                  color: lyricsPageForegroundColor.value,
                                  overflow: .ellipsis,
                                );
                                if (!value) {
                                  return Text(data, style: textStyle);
                                }
                                return TextScroll(
                                  textAlign: .center,
                                  data,
                                  velocity: const Velocity(
                                    pixelsPerSecond: Offset(40, 0),
                                  ),
                                  style: textStyle,
                                  intervalSpaces: 10,
                                  pauseBetween: Duration(seconds: 2),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                      SizedBox(height: 10),

                      Expanded(
                        child: PageView(
                          controller: pageController,
                          children: [
                            controlsPage(context, currentSong, isShort),
                            ValueListenableBuilder(
                              valueListenable: enableAllNotifier,
                              builder: (context, value, child) {
                                if (!value) {
                                  return SizedBox.shrink();
                                }
                                return expandedLyricsPage(context, currentSong);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget lyricWidget(
    MyAudioMetadata? currentSong,
    EdgeInsetsGeometry padding,
    bool expanded,
  ) {
    final lyricBody = currentSong == null
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: lyricsRevisionNotifier,
            builder: (context, child) {
              final parsed = currentSong.parsedLyrics;
              return LyricsListView(
                key: expanded ? _expandedLyricsKey : _coverLyricsKey,
                expanded: expanded,
                lines: parsed?.lines ?? const [],
                isKaraoke: parsed?.isKaraoke ?? false,
              );
            },
          );

    // Isolate the lyric strip: adding/removing the fade mask around the route
    // transition then repaints only this block, not the whole player.
    return Expanded(
      child: RepaintBoundary(
        child: Padding(
          padding: padding,
          child: ValueListenableBuilder<bool>(
            valueListenable: _routeAnimatingNotifier,
            builder: (context, animating, child) {
              // The mask is a saveLayer with a gradient shader. During the
              // route animation the page is already sliding; skipping the mask
              // keeps those first frames cheap, and it comes back the moment
              // the page lands. The list keeps its state (and scroll offset)
              // through the swap, so no wrong line flashes in.
              if (animating) {
                return child!;
              }
              return ShaderMask(
                shaderCallback: (rect) {
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent, // fade out at top
                      Colors.grey.shade50, // fully visible
                      Colors.grey.shade50, // fully visible
                      Colors.transparent, // fade out at bottom
                    ],
                    stops: [0.0, 0.1, 0.8, 1.0], // adjust fade height
                  ).createShader(rect);
                },
                blendMode: BlendMode.dstIn,
                child: child!,
              );
            },
            child: lyricBody,
          ),
        ),
      ),
    );
  }

  Widget controlsPage(
    BuildContext context,
    MyAudioMetadata? currentSong,
    bool isShort,
  ) {
    final mobileWidth = MediaQuery.widthOf(context);

    return Column(
      children: [
        if (!isShort) ...[
          ListenableBuilder(
            listenable: Listenable.merge([
              pageOffsetNotifier,
              lyricsCoverMotionNotifier,
            ]),
            builder: (context, child) {
              // A small drift opposite to the swipe: the cover lags behind the
              // page and settles back when the controls page returns. Turning
              // the motion setting off keeps it still.
              final offset = lyricsCoverMotionNotifier.value
                  ? pageOffsetNotifier.value
                  : 0.0;
              return Transform.translate(
                offset: Offset(-24 * offset, 0),
                child: Transform.scale(scale: 1 - 0.05 * offset, child: child),
              );
            },
            child: ValueListenableBuilder<PlayerCoverStyle>(
              valueListenable: playerCoverStyleNotifier,
              builder: (context, style, child) {
                final hero = Hero(
                  tag: 'cover',
                  flightShuttleBuilder:
                      (
                        flightContext,
                        animation,
                        flightDirection,
                        fromHeroContext,
                        toHeroContext,
                      ) => FittedBox(child: toHeroContext.widget),
                  child: style == PlayerCoverStyle.vinyl
                      ? VinylDisc(
                          picture: currentSong?.picture,
                          size: mobileWidth * 0.84,
                        )
                      // The shadow lives behind the cover as a premade bitmap,
                      // present from the first frame of the slide instead of
                      // appearing when the route lands (and without rastering
                      // a large blurred shadow during the animation).
                      : Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: -CoverShadowCache.padding,
                              top: -CoverShadowCache.padding,
                              width:
                                  mobileWidth * 0.84 +
                                  CoverShadowCache.padding * 2,
                              height:
                                  mobileWidth * 0.84 +
                                  CoverShadowCache.padding * 2,
                              child: IgnorePointer(
                                child: CoverShadow(
                                  size: mobileWidth * 0.84,
                                  borderRadius: mobileWidth * 0.04,
                                ),
                              ),
                            ),
                            CoverArtWidget(
                              size: mobileWidth * 0.84,
                              borderRadius: mobileWidth * 0.04,
                              picture: currentSong?.picture,
                              color: colorManager
                                  .getSpecificLyricsPageCoverArtBaseColor(),
                              useResize: false,
                            ),
                          ],
                        ),
                );
                // A vinyl disc must not breathe: at its largest it would grow
                // past the page edge and lose a slice of the circle.
                return style == PlayerCoverStyle.vinyl
                    ? hero
                    // The layer is rastered once and only moved by the
                    // breathing transform; without it every frame repaints a
                    // large shadowed cover.
                    : BreathingCover(child: RepaintBoundary(child: hero));
              },
            ),
          ),

          const SizedBox(height: 30),
        ],

        lyricWidget(
          currentSong,
          EdgeInsets.symmetric(horizontal: isShort ? 0 : 40),
          false,
        ),

        Row(
          children: [
            SizedBox(width: 25),
            FavoriteButton(),
            IconButton(
              color: lyricsPageForegroundColor.value,
              onPressed: () {
                displayTimedPauseSetting(context);
              },
              icon: ImageIcon(timerImage, size: 25),
            ),
            remainTimesText(textColor: lyricsPageForegroundColor.value),

            // Only when the feature is switched on and a server can
            // answer: an entry that opens a page that can only fail is
            // worse than no entry.
            ValueListenableBuilder(
              valueListenable: commentSwitchNotifier,
              builder: (_, commentEnabled, _) {
                if (!commentEnabled ||
                    activeCommentServer == null ||
                    currentSong == null) {
                  return const SizedBox.shrink();
                }
                return IconButton(
                  color: lyricsPageForegroundColor.value,
                  // Outlined, to match the linear timer icon beside it instead
                  // of a solid block.
                  icon: const Icon(Icons.forum_outlined, size: 25),
                  onPressed: () {
                    tryVibrate();
                    Navigator.push(context, CommentPageView.route(currentSong));
                  },
                );
              },
            ),
            Spacer(),

            // The font size moved to this row's menu ("adjust lyrics"), so it no
            // longer takes two permanent buttons next to the seek bar.
            moreButton(currentSong),

            SizedBox(width: 25),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: ValueListenableBuilder(
            valueListenable: lyricsPageForegroundColor.valueNotifier,
            builder: (context, value, child) {
              return SeekBar(color: value, widgetHeight: 60, seekBarHeight: 40);
            },
          ),
        ),

        playControls(),

        SizedBox(height: 40),
      ],
    );
  }

  String? _currentShareLyric(MyAudioMetadata song) {
    final lines = song.parsedLyrics?.lines;
    final index = currentLyricsIndexNotifier.value;
    if (lines != null && index >= 0 && index < lines.length) {
      final text = lines[index].text.trim();
      if (text.isNotEmpty) {
        return text;
      }
    }
    return null;
  }

  String? _currentShareTranslation(MyAudioMetadata song) {
    final lines = song.parsedLyrics?.lines;
    final index = currentLyricsIndexNotifier.value;
    if (lines != null && index >= 0 && index < lines.length) {
      final text = lines[index].translates.join(' / ').trim();
      if (text.isNotEmpty) {
        return text;
      }
    }
    return null;
  }

  Widget moreButton(MyAudioMetadata? currentSong) {
    final l10n = AppLocalizations.of(context);
    return IconButton(
      onPressed: () {
        tryVibrate();
        showActionMenuSheet(
          context,
          Builder(
            builder: (sheetContext) {
              return ListenableBuilder(
                listenable: Listenable.merge([
                  replayGainModeNotifier,
                  playbackSpeedNotifier,
                  gaplessPlaybackNotifier,
                  resumeOnSkipNotifier,
                  trackTransitionModeNotifier,
                  trackTransitionSecondsNotifier,
                  playerCoverStyleNotifier,
                ]),
                builder: (context, child) {
                  final textColor = lyricsPageForegroundColor.value;
                  final chevron = Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: textColor.withAlpha(120),
                  );
                  return ActionMenuSheet(
                    title: getTitle(currentSong),
                    onClose: () => Navigator.pop(sheetContext),
                    info: currentSong == null
                        ? null
                        : SongMenuInfo(
                            song: currentSong,
                            onCopy: () {
                              final pageContext = Navigator.of(
                                sheetContext,
                                rootNavigator: true,
                              ).context;
                              Navigator.pop(sheetContext);
                              showSongCopySheet(pageContext, currentSong);
                            },
                          ),
                    actions: [
                      ActionMenuTile(
                        icon: Icons.add_rounded,
                        label: l10n.add2Playlist,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          if (currentSong != null) {
                            showAddPlaylistDialog(pageContext, [currentSong]);
                          }
                        },
                      ),
                      ActionMenuTile(
                        icon: Icons.info_outline_rounded,
                        label: l10n.songInfo,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          if (currentSong != null) {
                            showSongInformation(pageContext, currentSong);
                          }
                        },
                      ),
                      if (currentSong != null) ...[
                        ActionMenuTile(
                          icon: Icons.people_outline_rounded,
                          label: l10n.go2Artist,
                          onTap: () {
                            final pageContext = Navigator.of(
                              sheetContext,
                              rootNavigator: true,
                            ).context;
                            Navigator.pop(sheetContext);
                            goToArtist(currentSong, pageContext);
                          },
                        ),
                        ActionMenuTile(
                          icon: Icons.album_outlined,
                          label: l10n.go2Album,
                          onTap: () {
                            final pageContext = Navigator.of(
                              sheetContext,
                              rootNavigator: true,
                            ).context;
                            Navigator.pop(sheetContext);
                            goToAlbum(currentSong, context: pageContext);
                          },
                        ),
                      ],
                      ActionMenuTile(
                        icon: Icons.lyrics_outlined,
                        label: l10n.adjustLyrics,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          showLyricsStyleSheet(pageContext);
                        },
                      ),
                      ActionMenuTile(
                        icon: Icons.repeat_on_rounded,
                        label: l10n.abLoop,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          showAbLoopSheet(pageContext);
                        },
                      ),
                      ActionMenuTile(
                        icon: Icons.share_rounded,
                        label: l10n.lyricShareCard,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          if (currentSong != null) {
                            showLyricShareDialog(
                              pageContext,
                              currentSong,
                              lyric: _currentShareLyric(currentSong),
                              translation: _currentShareTranslation(
                                currentSong,
                              ),
                            );
                          }
                        },
                      ),
                      ActionMenuTile(
                        icon: Icons.album_rounded,
                        label: l10n.playerCoverStyle,
                        subtitle: playerCoverStyleLabel(
                          l10n,
                          playerCoverStyleNotifier.value,
                        ),
                        trailing: chevron,
                        onTap: () => showPlayerCoverStyleDialog(sheetContext),
                      ),
                      // Cover motion only applies to the square cover; the
                      // vinyl style already turns on its own motion.
                      if (playerCoverStyleNotifier.value ==
                          PlayerCoverStyle.square)
                        ActionMenuTile(
                          icon: Icons.animation_rounded,
                          label: l10n.playerCoverMotion,
                          trailing: SizedBox(
                            width: 50,
                            child: MySwitch(
                              valueNotifier: lyricsCoverMotionNotifier,
                              onToggleCallBack: () => setting.save(),
                            ),
                          ),
                        ),
                      ActionMenuTile(
                        icon: Icons.gradient_rounded,
                        label: l10n.meshGradient,
                        trailing: SizedBox(
                          width: 50,
                          child: MySwitch(
                            valueNotifier: lyricsMeshGradientNotifier,
                            onToggleCallBack: () => setting.save(),
                          ),
                        ),
                      ),
                      ActionMenuTile(
                        icon: Icons.directions_car_rounded,
                        label: l10n.drivingMode,
                        onTap: () {
                          final pageContext = Navigator.of(
                            sheetContext,
                            rootNavigator: true,
                          ).context;
                          Navigator.pop(sheetContext);
                          Navigator.push(
                            pageContext,
                            MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => const DrivingModePage(),
                            ),
                          );
                        },
                      ),
                      ActionMenuSectionTitle(title: l10n.playbackSettings),
                      ActionMenuTile(
                        icon: Icons.hearing_rounded,
                        label: l10n.replayGain,
                        subtitle: replayGainLabel(
                          l10n,
                          replayGainModeNotifier.value,
                        ),
                        trailing: chevron,
                        onTap: () => showReplayGainDialog(sheetContext),
                      ),
                      ActionMenuTile(
                        icon: Icons.speed_rounded,
                        label: l10n.playbackSpeed,
                        subtitle: playbackSpeedLabel(
                          playbackSpeedNotifier.value,
                        ),
                        trailing: chevron,
                        onTap: () => showPlaybackSpeedDialog(sheetContext),
                      ),
                      ActionMenuTile(
                        icon: Icons.link_rounded,
                        label: l10n.gaplessPlayback,
                        trailing: SizedBox(
                          width: 50,
                          child: MySwitch(
                            valueNotifier: gaplessPlaybackNotifier,
                            onToggleCallBack: () {
                              if (gaplessPlaybackNotifier.value &&
                                  trackTransitionModeNotifier.value !=
                                      TrackTransitionMode.off) {
                                trackTransitionModeNotifier.value =
                                    TrackTransitionMode.off;
                              }
                              setting.save();
                              tryVibrateLight();
                            },
                          ),
                        ),
                      ),
                      ActionMenuTile(
                        icon: Icons.play_circle_outline_rounded,
                        label: l10n.resumeOnSkip,
                        trailing: SizedBox(
                          width: 50,
                          child: MySwitch(
                            valueNotifier: resumeOnSkipNotifier,
                            onToggleCallBack: setting.save,
                          ),
                        ),
                      ),
                      ActionMenuTile(
                        icon: Icons.compare_arrows_rounded,
                        label: l10n.trackTransition,
                        subtitle: _transitionSubtitle(l10n),
                        trailing: chevron,
                        onTap: () => showTrackTransitionDialog(
                          sheetContext,
                          textColor: lyricsPageForegroundColor.value,
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        );
      },
      icon: Icon(Icons.more_vert, color: lyricsPageForegroundColor.value),
    );
  }

  String _transitionSubtitle(AppLocalizations l10n) {
    final mode = trackTransitionModeNotifier.value;
    return switch (mode) {
      TrackTransitionMode.off => l10n.transitionOff,
      TrackTransitionMode.fixed =>
        '${l10n.transitionFixed} · ${trackTransitionSecondsNotifier.value}s',
      TrackTransitionMode.adaptive => l10n.transitionAdaptive,
    };
  }

  void showAdjustLyrics(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final l10n = AppLocalizations.of(context);

        return MySheet(
          height: 200,
          ValueListenableBuilder(
            valueListenable: lyricsPageForegroundColor.valueNotifier,
            builder: (context, value, child) {
              return Column(
                children: [
                  SizedBox(height: 10),
                  Row(
                    children: [
                      SizedBox(width: 20),
                      Text(
                        l10n.fontSize,
                        style: .new(fontWeight: .bold, color: value),
                      ),
                      Spacer(),

                      IconButton(
                        color: value,
                        onPressed: () {
                          if (lyricsFontSizeOffsetNotifier.value < -2) {
                            return;
                          }
                          lyricsFontSizeOffsetNotifier.value -= 2;
                          setting.save();
                        },
                        icon: ImageIcon(minimizeImage),
                      ),
                      ValueListenableBuilder(
                        valueListenable: lyricsFontSizeOffsetNotifier,
                        builder: (context, fontSizeOffset, child) {
                          return SizedBox(
                            width: 50,
                            child: Text(
                              textAlign: .center,
                              fontSizeOffset.toString(),
                              style: .new(fontWeight: .bold, color: value),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        color: value,
                        onPressed: () {
                          lyricsFontSizeOffsetNotifier.value += 2;
                          setting.save();
                        },
                        icon: Icon(Icons.add),
                      ),
                      SizedBox(width: 20),
                    ],
                  ),

                  StatefulBuilder(
                    builder: (context, thisSetState) {
                      bool saving = false;
                      final currentSong = currentSongNotifier.value!;
                      return Row(
                        children: [
                          SizedBox(width: 20),
                          Text(
                            l10n.offset,
                            style: .new(fontWeight: .bold, color: value),
                          ),
                          Spacer(),

                          IconButton(
                            color: value,
                            onPressed: () async {
                              if (saving) {
                                return;
                              }
                              currentSong.lyricsTimeOffset -= 100;

                              saving = true;
                              await library.updateLyricsTimeOffset(currentSong);

                              thisSetState(() {});
                            },
                            icon: ImageIcon(minimizeImage),
                          ),
                          SizedBox(
                            width: 50,
                            child: Text(
                              textAlign: .center,
                              '${currentSong.lyricsTimeOffset / 1000} s',
                              style: .new(fontWeight: .bold, color: value),
                            ),
                          ),
                          IconButton(
                            color: value,
                            onPressed: () async {
                              if (saving) {
                                return;
                              }
                              currentSong.lyricsTimeOffset += 100;

                              saving = true;
                              await library.updateLyricsTimeOffset(currentSong);

                              thisSetState(() {});
                            },
                            icon: Icon(Icons.add),
                          ),

                          SizedBox(width: 20),
                        ],
                      );
                    },
                  ),

                  Row(
                    children: [
                      SizedBox(width: 20),
                      Text(
                        l10n.fontWeight,
                        style: .new(fontWeight: .bold, color: value),
                      ),
                      Expanded(
                        child: ValueListenableBuilder<FontWeight>(
                          valueListenable: lyricsFontWeightNotifier,
                          builder: (context, weight, _) {
                            final fontWeights = [
                              FontWeight.w100,
                              FontWeight.w200,
                              FontWeight.w300,
                              FontWeight.w400,
                              FontWeight.w500,
                              FontWeight.w600,
                              FontWeight.w700,
                              FontWeight.w800,
                              FontWeight.w900,
                            ];
                            final index = fontWeights.indexOf(weight);

                            return SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,

                                activeTrackColor: value,
                                inactiveTrackColor: value,

                                thumbColor: value,

                                overlayColor: Colors.transparent,

                                tickMarkShape: const RoundSliderTickMarkShape(
                                  tickMarkRadius: 1.5,
                                ),
                                activeTickMarkColor:
                                    value.computeLuminance() > 0.5
                                    ? Colors.black
                                    : Colors.white,
                                inactiveTickMarkColor:
                                    value.computeLuminance() > 0.5
                                    ? Colors.black
                                    : Colors.white,

                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 4,
                                ),
                              ),
                              child: Slider(
                                value: index.toDouble(),
                                min: 0,
                                max: (fontWeights.length - 1).toDouble(),
                                divisions: fontWeights.length - 1,
                                onChanged: (value) {
                                  lyricsFontWeightNotifier.value =
                                      fontWeights[value.round()];
                                },
                              ),
                            );
                          },
                        ),
                      ),

                      SizedBox(width: 5),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget playControls() {
    final value = lyricsPageForegroundColor.value;
    return Row(
      children: [
        SizedBox(width: 25),

        playModeButton(32, iconColor: value),

        Spacer(),

        skip2PreviousButton(32, iconColor: value),

        Spacer(),

        playOrPauseButton(50, iconColor: value),

        Spacer(),

        skip2NextButton(32, iconColor: value),

        Spacer(),

        showPlayQueueButton(32, iconColor: value),

        SizedBox(width: 25),
      ],
    );
  }

  Widget expandedLyricsPage(
    BuildContext context,
    MyAudioMetadata? currentSong,
  ) {
    return Stack(
      children: [
        Column(
          children: [
            lyricWidget(currentSong, .zero, true),
            SizedBox(height: 50),
          ],
        ),

        Positioned(
          left: 25,
          bottom: 40,
          child: ValueListenableBuilder(
            valueListenable: lyricsPageForegroundColor.valueNotifier,
            builder: (context, value, child) {
              return IconButton(
                color: value,
                tooltip: AppLocalizations.of(context).adjustLyrics,
                icon: const Icon(Icons.text_fields_rounded, size: 28),
                onPressed: () {
                  tryVibrate();
                  showLyricsStyleSheet(context, fullscreen: true);
                },
              );
            },
          ),
        ),

        Positioned(
          right: 25,
          bottom: 40,
          child: ValueListenableBuilder(
            valueListenable: lyricsPageForegroundColor.valueNotifier,
            builder: (context, value, child) {
              return IconButton(
                color: value,
                icon: ValueListenableBuilder(
                  valueListenable: isPlayingNotifier,
                  builder: (_, isPlaying, _) {
                    return Icon(
                      isPlaying
                          ? Icons.pause_circle_rounded
                          : Icons.play_circle_rounded,
                      size: 48,
                    );
                  },
                ),
                onPressed: () => audioHandler.togglePlay(),
              );
            },
          ),
        ),
      ],
    );
  }
}

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: currentSongNotifier,
      builder: (_, currentSong, _) {
        if (currentSong == null) return SizedBox();
        return ValueListenableBuilder(
          valueListenable: currentSong.isFavoriteNotifier,
          builder: (_, value, _) {
            return IconButton(
              color: lyricsPageForegroundColor.value,

              onPressed: () {
                tryVibrate();
                toggleFavoriteState(currentSong);
              },
              icon: Transform.scale(
                scale: 1.1,
                child: MorphFavoriteIcon(
                  active: value,
                  size: 25,
                  activeColor: Colors.red,
                  inactiveColor: lyricsPageForegroundColor.value,
                ),
              ),
            );
          },
        );
      },
    );
  }
}
