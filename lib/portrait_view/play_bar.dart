import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/cover_backdrop_cache.dart';
import 'package:lain/base/services/cover_shadow_cache.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/mini_player_cover.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/play_queue_sheet.dart';
import 'package:lain/base/widgets/vinyl_disc.dart';
import 'package:lain/base/utils/dynamic_lyrics_page_route.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/layer/lyrics_page_layer.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:text_scroll/text_scroll.dart';

void _openQueue(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      return PlayQueueSheet();
    },
  );
}

class PlayBar extends StatelessWidget {
  const PlayBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: currentSongNotifier,
      builder: (_, currentSong, _) {
        if (currentSong == null) return const SizedBox.shrink();
        // Keep the vivid player's blurred backdrop ready before it opens, so
        // the first frame paints a bitmap instead of running a blur.
        unawaited(CoverBackdropCache.instance.prepare(currentSong.picture));
        // The square cover's shadow is also premade for the same reason: it
        // must be on screen from the first frame, not pop in after landing.
        final screenWidth = MediaQuery.widthOf(context);
        unawaited(
          CoverShadowCache.instance.prepare(
            screenWidth * 0.84,
            screenWidth * 0.04,
          ),
        );
        // The window-based prepare is the size the player page uses; call it
        // too so both agree even if the play bar's context reports a slightly
        // different width.
        unawaited(CoverShadowCache.instance.prepareForWindow());

        return ValueListenableBuilder<bool>(
          valueListenable: songListSelectionPanelActive,
          builder: (context, selecting, child) {
            // A selecting song list draws the play controls inside its own
            // bottom panel (see selectionBottomPanel); a floating bar on top
            // would leave two bars stacked on each other.
            if (selecting) return const SizedBox.shrink();
            return child!;
          },
          child: ListenableBuilder(
            listenable: Listenable.merge([
              layersManager.backgroundChangeNotifier,
              glassColor.valueNotifier,
              currentSong.picture.changeNotifier,
            ]),
            builder: (context, child) {
              // A cover that was fetched after the track started becomes ready
              // here; by the time the player opens its backdrop is prepared.
              unawaited(
                CoverBackdropCache.instance.prepare(currentSong.picture),
              );
              return GlassContainer(
                height: playBarHeight,
                settings: LiquidGlassSettings(glassColor: glassColor.value),
                // Half the height so both ends stay full semicircles.
                shape: LiquidRoundedSuperellipse(
                  borderRadius: playBarHeight / 2,
                ),
                clipBehavior: .antiAlias,
                child: child,
              );
            },
            child: PlayBarBody(song: currentSong),
          ),
        );
      },
    );
  }
}

/// The cover, two text lines and the two buttons of the mini player. Shared by
/// the floating glass bar and the selection panel's play row so both stay in
/// step.
class PlayBarBody extends StatelessWidget {
  final MyAudioMetadata song;

  const PlayBarBody({super.key, required this.song});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (details) {
        // A quick upward flick is the queue gesture; a slow drag is
        // left to the page behind, so scrolling near the bar still
        // works.
        if ((details.primaryVelocity ?? 0) < -250) {
          tryVibrateLight();
          _openQueue(context);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          InkWell(
            onTap: () {
              Navigator.push(
                context,
                DynamicLyricsPageRoute(
                  pageBuilder: (_, _, _) => LyricsPageLayer(),
                ),
              );
            },
            child: Row(
              children: [
                const SizedBox(width: 15),
                Hero(
                  tag: 'cover',
                  flightShuttleBuilder:
                      (
                        flightContext,
                        animation,
                        flightDirection,
                        fromHeroContext,
                        toHeroContext,
                      ) {
                        final source = fromHeroContext.widget;
                        final sourceChild = source is Hero
                            ? source.child
                            : source;
                        final target = toHeroContext.widget;
                        final targetChild = target is Hero
                            ? target.child
                            : target;
                        // Closing a vinyl player: keep the disc during the
                        // flight and crossfade into the square mini cover near
                        // the end, instead of popping from a disc to a square
                        // cover for the whole transition.
                        if (flightDirection == HeroFlightDirection.pop &&
                            sourceChild is VinylDisc) {
                          if (targetChild is VinylDisc) {
                            return FittedBox(
                              child: RepaintBoundary(child: targetChild),
                            );
                          }
                          return _VinylToMiniFlight(
                            vinyl: sourceChild,
                            cover: targetChild,
                            animation: animation,
                          );
                        }
                        // The target is rastered once; the flight only scales
                        // that layer, instead of repainting a large cover with
                        // its shadow on every frame. On a pop, keep the source
                        // (the player's square cover stack, shadow included)
                        // instead of the play-bar target: a pop interrupted by
                        // a push reuses this same shuttle while expanding back
                        // up, and swapping to the shadowless bar cover made the
                        // shadow disappear until the route landed.
                        return FittedBox(
                          child: RepaintBoundary(
                            child: flightDirection == HeroFlightDirection.pop
                                ? sourceChild
                                : targetChild,
                          ),
                        );
                      },
                  child: MiniPlayerCover(
                    picture: song.picture,
                    size: 35,
                  ),
                ),

                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextScroll(
                        getTitle(song),
                        key: ValueKey(
                          song.hashCode + MediaQuery.widthOf(context),
                        ),
                        velocity: const Velocity(
                          pixelsPerSecond: Offset(40, 0),
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.15,
                        ),
                        intervalSpaces: 10,
                        pauseBetween: Duration(seconds: 2),
                      ),
                      const SizedBox(height: 3),
                      // The current lyric line, so the collapsed bar still
                      // shows what is being sung; the row above keeps the song
                      // itself legible while the lyric is long or absent.
                      SizedBox(
                        height: 15,
                        child: ValueListenableBuilder(
                          valueListenable: currentLyricsIndexNotifier,
                          builder: (context, index, child) {
                            final lines = song.parsedLyrics?.lines;
                            final text =
                                (lines != null &&
                                    index >= 0 &&
                                    index < lines.length)
                                ? lines[index].text
                                : '';
                            if (text.trim().isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return Text(
                              text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.1,
                                color: colorManager
                                    .getSpecificTextColor()
                                    .withAlpha(150),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                // Play/Pause Button
                SizedBox(
                  width: 40,
                  child: IconButton(
                    icon: ValueListenableBuilder(
                      valueListenable: isPlayingNotifier,
                      builder: (_, isPlaying, _) {
                        return ImageIcon(
                          isPlaying ? pauseCircleImage : playCircleFillImage,
                          size: 25,
                        );
                      },
                    ),

                    onPressed: () {
                      tryVibrate();
                      audioHandler.togglePlay();
                    },
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: IconButton(
                    icon: Icon(Icons.playlist_play_rounded, size: 30),
                    onPressed: () {
                      tryVibrate();
                      _openQueue(context);
                    },
                  ),
                ),

                const SizedBox(width: 15),
              ],
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 2,
            child: StreamBuilder<Duration>(
              stream: audioHandler.getPositionStream(),
              builder: (context, snapshot) {
                final duration = audioHandler.getCurrentDuration();
                final position = snapshot.data ?? Duration.zero;
                if (duration <= Duration.zero) {
                  return const SizedBox.shrink();
                }
                final value =
                    (position.inMilliseconds / duration.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    );
                return ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: value,
                    minHeight: 2,
                    backgroundColor: colorManager
                        .getSpecificTextColor()
                        .withAlpha(28),
                    valueColor: AlwaysStoppedAnimation(
                      colorManager.getSpecificHighlightTextColor(),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The closing flight of a vinyl player: the disc shrinks towards the play
/// bar, and the 35 px square cover fades in over the last part of the move.
class _VinylToMiniFlight extends StatelessWidget {
  final VinylDisc vinyl;
  final Widget cover;
  final Animation<double> animation;

  const _VinylToMiniFlight({
    required this.vinyl,
    required this.cover,
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        // On pop the route's animation runs from 1 back to 0. The flight
        // starts at the player and ends at the play bar, so turn it back into
        // 0..1; otherwise the square mini cover appears for the first frames
        // and then fades away before the disc has moved.
        final t = Curves.easeInOutCubic.transform(1 - animation.value);
        final square = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(child: vinyl),
            Opacity(
              opacity: square,
              child: FittedBox(child: cover),
            ),
          ],
        );
      },
    );
  }
}
